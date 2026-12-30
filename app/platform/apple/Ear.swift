
/// Listens until the user has finished one thing, and turns it into words with Apple's own speech recognition.
/// CollabRater keeps no sound. Where the device can do it alone, the voice never leaves it.
final class Ear {
  static let one = Ear()
  private let engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var quiet: Timer?
  private var words = ""
  private var waiting: FlutterResult?
  /// Which listening this is, so a late answer from an older one is not mixed in.
  private var turn = 0

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) -> Bool {
    switch call.method {
    case "speakSound":
      LocalVoice.one.play(call.arguments, result)
    case "stopPlaying":
      LocalVoice.one.stop()
      result(nil)
    case "listen":
      LocalVoice.one.stop()
      listen((call.arguments as? [String: Any])?["language"] as? String ?? "en-US", result)
    case "finishListening":
      finish()
      result(nil)
    case "stopListening":
      words = ""
      finish()
      result(nil)
    default:
      return false
    }
    return true
  }

  private func listen(_ language: String, _ result: @escaping FlutterResult) {
    words = ""
    finish()
    turn += 1
    let mine = turn
    waiting = result
    SFSpeechRecognizer.requestAuthorization { speech in
      AVCaptureDevice.requestAccess(for: .audio) { microphone in
        DispatchQueue.main.async {
          guard mine == self.turn, self.waiting != nil else { return }
          guard speech == .authorized, microphone else { return self.finish("not_allowed") }
          self.begin(language, mine)
        }
      }
    }
  }

  private func begin(_ language: String, _ mine: Int) {
    guard let helper = SFSpeechRecognizer(locale: Locale(identifier: language)) else { return finish("no_language") }
    guard helper.isAvailable else { return finish("not_ready") }
    let ask = SFSpeechAudioBufferRecognitionRequest()
    ask.shouldReportPartialResults = true
    if helper.supportsOnDeviceRecognition { ask.requiresOnDeviceRecognition = true }
    do {
      #if os(iOS)
        let sound = AVAudioSession.sharedInstance()
        try sound.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        try sound.setActive(true, options: .notifyOthersOnDeactivation)
      #endif
      let microphone = engine.inputNode
      let format = microphone.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else { return finish("no_microphone") }
      request = ask
      microphone.installTap(onBus: 0, bufferSize: 1024, format: format) { part, _ in ask.append(part) }
      engine.prepare()
      try engine.start()
    } catch {
      return finish("no_microphone")
    }
    wait(8)
    task = helper.recognitionTask(with: ask) { heard, problem in
      DispatchQueue.main.async {
        guard mine == self.turn, self.waiting != nil else { return }
        if let heard {
          self.words = heard.bestTranscription.formattedString
          if heard.isFinal { return self.finish() }
          // The user has finished when nothing new comes for a moment.
          if !self.words.isEmpty { self.wait(1.6) }
        } else if problem != nil {
          self.finish()
        }
      }
    }
  }

  private func wait(_ seconds: TimeInterval) {
    quiet?.invalidate()
    quiet = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish() }
  }

  /// Answers once, and always lets go of the microphone.
  private func finish(_ problem: String? = nil) {
    quiet?.invalidate()
    quiet = nil
    if request != nil {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
      request?.endAudio()
      task?.cancel()
      #if os(iOS)
        // Back to reading aloud, also with the silent switch on.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
      #endif
    }
    request = nil
    task = nil
    let result = waiting
    waiting = nil
    if let problem {
      result?(FlutterError(code: problem, message: nil, details: nil))
    } else {
      result?(words.isEmpty ? nil : words)
    }
  }
}


/// Plays the app's own synthesized PCM, in memory on iOS and macOS.
final class LocalVoice: NSObject, AVAudioPlayerDelegate {
  static let one = LocalVoice()
  private var player: AVAudioPlayer?
  private var waiting: FlutterResult?

  func play(_ arguments: Any?, _ result: @escaping FlutterResult) {
    stop()
    guard let all = arguments as? [String: Any],
          let wave = all["bytes"] as? FlutterStandardTypedData else {
      result(false)
      return
    }
    do {
      #if os(iOS)
      try AVAudioSession.sharedInstance().setCategory(.playback)
      try AVAudioSession.sharedInstance().setActive(true)
      #endif
      let audio = try AVAudioPlayer(data: wave.data)
      audio.enableRate = true
      audio.rate = Float(max(0.5, min(2, all["speed"] as? Double ?? 1)))
      audio.delegate = self
      player = audio
      waiting = result
      if !audio.play() { finish(false) }
    } catch {
      result(false)
    }
  }

  func stop() {
    player?.stop()
    finish(false)
  }

  private func finish(_ played: Bool) {
    player?.delegate = nil
    player = nil
    let answer = waiting
    waiting = nil
    answer?(played)
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    if self.player === player { finish(flag) }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    if self.player === player { finish(false) }
  }
}

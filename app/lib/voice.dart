import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// The languages the voice inside the app speaks.
const speaksInside = {'ar', 'bg', 'cs', 'da', 'de', 'el', 'en', 'es', 'et', 'fi', 'fr', 'hi', 'hr', 'hu', 'it', 'ja', 'lt', 'lv', 'nl', 'pl', 'pt', 'ro', 'ru', 'sk', 'sl', 'sv', 'tr', 'uk'};

/// Languages with a voice of their own, because the first voice does not know them. Chinese is one voice for both ways of writing.
/// Bengali, Irish and Maltese: Coqui. Chinese: MeloTTS. Their licenses are in voice_licenses.dart. Each has one speaker, so every AI sounds the same there.
const extraVoices = {
  'bn': ['voice-bn.onnx', 'voice-bn-tokens.txt'],
  'ga': ['voice-ga.onnx', 'voice-ga-tokens.txt'],
  'mt': ['voice-mt.onnx', 'voice-mt-tokens.txt'],
  'zh': ['voice-zh.onnx', 'voice-zh-tokens.txt', 'voice-zh-words.txt', 'voice-zh-numbers.fst', 'voice-zh-dates.fst'],
};

/// The languages the ear inside the app understands. English first; the others follow when they are tested.
const hearsInside = {'en'};

/// The languages the second ear understands: Omnilingual from Meta, Apache 2.0. It is only in copies built with WORLD_EAR=1, because it is large.
/// Only those that wrote at least 90 of 100 letters right in our try are here. Estonian (80) and Hindi (wrong letters) failed it,
/// and Bengali, Irish, Maltese and Chinese could not be tried yet. See records/TEST_RESULTS.md.
const worldHears = {'ar', 'bg', 'cs', 'da', 'de', 'el', 'es', 'fi', 'fr', 'hr', 'hu', 'it', 'ja', 'lt', 'lv', 'nl', 'pl', 'pt', 'ro', 'ru', 'sk', 'sl', 'sv', 'tr', 'uk'};
const worldParts = ['world-ear.onnx', 'world-tokens.txt'];

/// The parts of the ear and of the voice. tools/get_voice.sh puts them into assets/voice before a build.
const earParts = ['ear-encoder.ort', 'ear-decoder.ort', 'ear-tokens.txt'];
const voiceParts = ['voice-duration.onnx', 'voice-text.onnx', 'voice-estimator.onnx', 'voice-vocoder.onnx', 'voice-tts.json', 'voice-letters.bin', 'voice-styles.bin'];

/// How long each part of a spoken answer took, counted from the moment the user stopped speaking.
class TalkTimes {
  final _since = Stopwatch();
  Duration? words, answer, sound;

  /// The user stopped speaking [ago].
  void stopped([Duration ago = Duration.zero]) {
    _early = ago;
    words = answer = sound = _asked = null;
    _since
      ..reset()
      ..start();
  }

  Duration _early = Duration.zero;
  Duration get _now => _since.elapsed + _early;
  void gotWords() => words ??= _since.isRunning ? _now : null;
  void gotAnswer() => answer ??= words == null ? null : _now;

  /// The player was asked to play the first sentence. It needs a moment before anything can be heard.
  void askedToPlay() => _asked ??= words == null ? null : _now;
  Duration? _asked;

  /// The first sentence was heard to its end, and it is [long]. So this is when it really began.
  void gotSound([Duration long = Duration.zero]) {
    if (words == null || sound != null) return;
    final began = _now - long, asked = _asked;
    sound = asked != null && began < asked ? asked : began;
    _since.stop();
  }
}

/// How long a sound of our own plays. Null for a sound in another form, which does not say it so simply.
Duration? lengthOf(Uint8List wav) {
  if (wav.length < 44 || String.fromCharCodes(wav.take(4)) != 'RIFF') return null;
  final each = ByteData.sublistView(wav).getUint32(28, Endian.little);
  return each == 0 ? null : Duration(milliseconds: (wav.length - 44) * 1000 ~/ each);
}

final talkTimes = TalkTimes();

/// CollabRater's own ear and voice. Both run on the device. No sound and no words go to any company for this, and it works without internet.
class InsideVoice {
  InsideVoice({this.folder, this.library});

  /// Only for tests: where the parts already are, and where the engine is.
  final String? folder, library;
  Future<String?>? _place;
  Isolate? _worker;
  Future<SendPort>? _line;
  ReceivePort? _back;
  final _waiting = <int, Completer<Object?>>{};
  int _next = 0;
  Timer? _rest;

  /// True when this copy of the app has the ear and the voice in it.
  Future<bool> get here async => await (_place ??= _unpack()) != null;

  /// True when the second ear is in this copy.
  bool _world = false;
  bool hears(String language) => hearsInside.contains(language) || (_world && worldHears.contains(language));

  /// The extra voices that are in this copy.
  final _extra = <String>{};
  bool speaks(String language) => speaksInside.contains(language) || _extra.contains(language);

  /// An extra voice is only copied out when its language is used, so the others take no more room on the device.
  final _brought = <String, Future<bool>>{};
  Future<bool> _bring(String language) => _brought[language] ??= () async {
        final parts = extraVoices[language];
        if (parts == null || folder != null) return true;
        try {
          final to = await (_place ??= _unpack());
          final done = File('$to/done-$language');
          if (to == null) return false;
          if (await done.exists()) return true;
          for (final p in parts) {
            final data = await rootBundle.load('assets/voice/$p');
            await File('$to/$p').writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
          }
          await done.writeAsString('1');
          return true;
        } catch (_) {
          _brought.remove(language)?.ignore(); // Perhaps the device was full. Next time it tries again.
          return false;
        }
      }();

  /// The engine reads files, so the parts are copied out of the app once.
  Future<String?> _unpack() async {
    if (folder != null) {
      _world = worldParts.every((p) => File('$folder/$p').existsSync());
      _extra.addAll([for (final v in extraVoices.entries) if (v.value.every((p) => File('$folder/$p').existsSync())) v.key]);
      return folder;
    }
    try {
      final inside = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
      const all = [...earParts, ...voiceParts];
      if (!all.every((p) => inside.contains('assets/voice/$p'))) return null;
      final to = Directory('${(await getApplicationSupportDirectory()).path}/voice-1');
      final done = File('${to.path}/done');
      if (!await done.exists()) {
        await to.create(recursive: true);
        for (final p in all) {
          final data = await rootBundle.load('assets/voice/$p');
          await File('${to.path}/$p').writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        }
        await done.writeAsString('1');
      }
      _extra.addAll([for (final v in extraVoices.entries) if (v.value.every((p) => inside.contains('assets/voice/$p'))) v.key]);
      if (worldParts.every((p) => inside.contains('assets/voice/$p'))) {
        final ready = File('${to.path}/done-world');
        if (!await ready.exists()) {
          for (final p in worldParts) {
            final data = await rootBundle.load('assets/voice/$p');
            await File('${to.path}/$p').writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
          }
          await ready.writeAsString('1');
        }
        _world = true;
      }
      return to.path;
    } catch (_) {
      _place = null; // Perhaps the device was full. Next time it tries again.
      return null;
    }
  }

  Future<SendPort> _start() async {
    final place = await (_place ??= _unpack());
    if (place == null) throw StateError('no voice in this copy');
    final back = _back = ReceivePort(), ready = Completer<SendPort>();
    back.listen((m) {
      if (m is SendPort) return ready.complete(m);
      if (m is! List || m.length != 2) return;
      if (m[0] is int) return _waiting.remove(m[0])?.complete(m[1]);
      // The engine broke down. Nobody may wait for it for ever.
      _end();
      if (!ready.isCompleted) ready.completeError(StateError('engine'));
    });
    _worker = await Isolate.spawn(_work, (back.sendPort, place, library), onError: back.sendPort);
    return ready.future;
  }

  void _end() {
    _rest?.cancel();
    _worker?.kill(priority: Isolate.immediate);
    _back?.close();
    _worker = null;
    _line = null;
    _back = null;
    for (final w in _waiting.values) {
      w.complete(null);
    }
    _waiting.clear();
  }

  Future<Object?> _ask(List<Object?> job) async {
    _rest?.cancel();
    try {
      final line = await (_line ??= _start());
      final id = _next++;
      final answer = _waiting[id] = Completer<Object?>();
      line.send([id, ...job]);
      return await answer.future;
    } catch (_) {
      _line = null;
      return null;
    } finally {
      // The engine takes a few hundred megabytes of memory. After ten quiet minutes it gives them back.
      _rest?.cancel();
      _rest = Timer(const Duration(minutes: 10), () {
        if (_waiting.isEmpty) _end();
      });
    }
  }

  /// Wakes the ear and the voice while the user is still speaking, so nobody waits for them later.
  void wake(String language, {required bool voice}) {
    if (hears(language)) unawaited(_ask(['wake ear', language]));
    if (voice && speaks(language)) {
      unawaited(_bring(language).then((here) => here ? _ask(['wake voice', language]) : null));
    }
  }

  /// The words in a recording from the app's own microphone, or null when the ear failed.
  Future<String?> words(Uint8List wav, {String language = 'en'}) async => await _ask(['hear', wav, language]) as String?;

  /// The sound of these words as a wav file, or null when the voice failed. Every AI at the table has its own voice.
  /// With [speed] it speaks faster or slower by itself, so the voice stays as high as it is.
  Future<Uint8List?> say(String text, String language, int who, {double speed = 1}) async =>
      await _bring(language) ? await _ask(['say', text, language, who, speed.clamp(.5, 2.0)]) as Uint8List? : null;

  void close() => _end();
}

/// The app has one ear and one voice.
final insideVoice = InsideVoice();

/// The sound in a wav file that Ear.kt made: 16,000 numbers a second, after 44 letters of heading.
Float32List soundOf(Uint8List wav) {
  final data = ByteData.sublistView(wav);
  return Float32List.fromList([for (var i = 44; i + 1 < wav.length; i += 2) data.getInt16(i, Endian.little) / 32768]);
}

/// One of the extra voices is very quiet. This makes them all as loud as the first one.
Float32List asLoud(Float32List sound) {
  var top = 0.0;
  for (final x in sound) {
    if (x.abs() > top) top = x.abs();
  }
  if (top < .01) return sound;
  return Float32List.fromList([for (final x in sound) x * .8 / top]);
}

Uint8List wavOf(Float32List sound, int rate) {
  final size = sound.length * 2;
  final out = ByteData(44 + size);
  void word(int at, String s) {
    for (var i = 0; i < 4; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  word(0, 'RIFF');
  out.setUint32(4, 36 + size, Endian.little);
  word(8, 'WAVE');
  word(12, 'fmt ');
  out
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  word(36, 'data');
  out.setUint32(40, size, Endian.little);
  for (var i = 0; i < sound.length; i++) {
    out.setInt16(44 + i * 2, (sound[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Works apart from the screen, so nothing freezes while it listens or speaks.
void _work((SendPort, String, String?) from) {
  final (back, place, library) = from;
  sherpa.initBindings(library);
  final threads = (Platform.numberOfProcessors / 2).floor().clamp(1, 4);
  sherpa.OfflineRecognizer? ear;
  sherpa.OfflineTts? voice;
  bool? forEnglish;
  // Only one ear at a time, so a small phone keeps its memory.
  sherpa.OfflineRecognizer theEar(String language) {
    final english = hearsInside.contains(language);
    if (ear != null && forEnglish == english) return ear!;
    ear?.free();
    ear = null;
    forEnglish = english;
    if (!english) {
      return ear = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          omnilingual: sherpa.OfflineOmnilingualAsrCtcModelConfig(model: '$place/world-ear.onnx'),
          tokens: '$place/world-tokens.txt',
          numThreads: threads,
          debug: false,
        ),
      ));
    }
    return ear = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          moonshine: sherpa.OfflineMoonshineModelConfig(encoder: '$place/ear-encoder.ort', mergedDecoder: '$place/ear-decoder.ort'),
          tokens: '$place/ear-tokens.txt',
          numThreads: threads,
          debug: false,
        ),
      ));
  }
  String? spoken;
  // Only one voice at a time as well.
  sherpa.OfflineTts theVoice(String language) {
    final own = extraVoices.containsKey(language) ? language : '';
    if (voice != null && spoken == own) return voice!;
    voice?.free();
    voice = null;
    spoken = own;
    if (own.isNotEmpty) {
      return voice = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(
            model: '$place/voice-$own.onnx',
            tokens: '$place/voice-$own-tokens.txt',
            lexicon: own == 'zh' ? '$place/voice-zh-words.txt' : '',
          ),
          numThreads: threads,
          debug: false,
        ),
        ruleFsts: own == 'zh' ? '$place/voice-zh-dates.fst,$place/voice-zh-numbers.fst' : '',
      ));
    }
    return voice = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          supertonic: sherpa.OfflineTtsSupertonicModelConfig(
            durationPredictor: '$place/voice-duration.onnx',
            textEncoder: '$place/voice-text.onnx',
            vectorEstimator: '$place/voice-estimator.onnx',
            vocoder: '$place/voice-vocoder.onnx',
            ttsJson: '$place/voice-tts.json',
            unicodeIndexer: '$place/voice-letters.bin',
            voiceStyle: '$place/voice-styles.bin',
          ),
          numThreads: threads,
          debug: false,
        ),
      ));
  }
  final jobs = ReceivePort();
  back.send(jobs.sendPort);
  jobs.listen((m) {
    final job = m as List;
    Object? done;
    try {
      switch (job[1]) {
        case 'wake ear':
          theEar(job[2] as String);
        case 'wake voice':
          theVoice(job[2] as String);
        case 'hear':
          final it = theEar(job[3] as String), sound = soundOf(job[2] as Uint8List);
          // The second ear takes 40 seconds at most, so a long speech goes in pieces.
          final most = hearsInside.contains(job[3]) ? sound.length : 16000 * 35;
          final words = <String>[];
          for (var from = 0; from < sound.length; from += most) {
            final stream = it.createStream();
            try {
              stream.acceptWaveform(samples: Float32List.sublistView(sound, from, min(sound.length, from + most)), sampleRate: 16000);
              it.decode(stream);
              words.add(it.getResult(stream).text.trim());
            } finally {
              stream.free();
            }
          }
          done = words.join(' ').trim();
        case 'say':
          final language = job[3] as String, speed = job[5] as double, tts = theVoice(language);
          final one = extraVoices.containsKey(language);
          final made = tts.generateWithConfig(
            // The extra voices know the straight apostrophe only.
            text: one ? (job[2] as String).replaceAll('\u2019', "'") : job[2] as String,
            config: one
                ? sherpa.OfflineTtsGenerationConfig(sid: 0, speed: speed)
                : sherpa.OfflineTtsGenerationConfig(sid: (job[4] as int) % min(10, tts.numSpeakers), numSteps: 5, speed: 1.05 * speed, extra: {'lang': language}),
          );
          if (made.samples.isNotEmpty) done = wavOf(one ? asLoud(made.samples) : made.samples, made.sampleRate);
      }
    } catch (_) {
      done = null;
    }
    back.send([job[0], done]);
  });
}

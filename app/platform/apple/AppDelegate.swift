import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let help = DeviceHelp()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    help.begin(engineBridge.applicationRegistrar.messenger())
  }
}

/// The few things the app needs from the iPhone or iPad itself.
final class DeviceHelp: NSObject, UIDocumentPickerDelegate {
  private var channel: FlutterMethodChannel?
  private var waiting: FlutterResult?
  private var folder: URL?

  func begin(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "collabrater/device", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      if Ear.one.handle(call, result) { return }
      switch call.method {
      case "awake":
        UIApplication.shared.isIdleTimerDisabled = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
        result(nil)
      case "id": result(UIDevice.current.identifierForVendor?.uuidString)
      case "save": self?.save(call.arguments, result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Apple's own window, where the user picks the place. The app needs no access to other files.
  private func save(_ arguments: Any?, _ result: @escaping FlutterResult) {
    finish(false)
    guard let all = arguments as? [String: Any], let name = all["name"] as? String,
      let bytes = all["bytes"] as? FlutterStandardTypedData, let screen = topScreen()
    else { return result(FlutterError(code: "failed", message: nil, details: nil)) }
    do {
      let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
      folder = place
      let file = place.appendingPathComponent(name)
      try bytes.data.write(to: file, options: .completeFileProtection)
      waiting = result
      let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      picker.delegate = self
      screen.present(picker, animated: true)
    } catch {
      finish(false)
      result(FlutterError(code: "failed", message: nil, details: nil))
    }
  }

  private func topScreen() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  /// Answers once, and removes the copy that was only made for Apple's window.
  private func finish(_ saved: Bool) {
    waiting?(saved)
    waiting = nil
    if let folder { try? FileManager.default.removeItem(at: folder) }
    folder = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(!urls.isEmpty) }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }
}

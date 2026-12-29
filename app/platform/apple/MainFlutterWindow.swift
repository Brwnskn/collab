import Cocoa
import FlutterMacOS
import IOKit

class MainFlutterWindow: NSWindow {
  private var channel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "CollabRater"
    self.minSize = NSSize(width: 380, height: 520)
    self.setContentSize(NSSize(width: 1200, height: 760))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    channel = FlutterMethodChannel(name: "collabrater/device", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel?.setMethodCallHandler { call, result in
      if Ear.one.handle(call, result) { return }
      call.method == "id" ? result(MainFlutterWindow.number()) : result(FlutterMethodNotImplemented)
    }

    super.awakeFromNib()
  }

  /// The number that belongs to this one Mac. Only read, never sent anywhere.
  private static func number() -> String? {
    let mac = IOServiceGetMatchingService(0, IOServiceMatching("IOPlatformExpertDevice"))
    guard mac != 0 else { return nil }
    defer { IOObjectRelease(mac) }
    return IORegistryEntryCreateCFProperty(mac, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
  }
}

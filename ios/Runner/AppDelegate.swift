import AVKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(
      name: "sh.naji.gramix/phone",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "open":
        guard let text = call.arguments as? String, let url = URL(string: text) else {
          return result(false)
        }
        UIApplication.shared.open(url) { result($0) }
      case "noBackup":
        guard let path = call.arguments as? String else { return result(false) }
        var folder = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        result((try? folder.setResourceValues(values)) != nil)
      case "musicFolder":
        result(
          FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path)
      case "musicChanged":
        // Leave the song out of iCloud, as Telegram still has it.
        guard let path = call.arguments as? String else { return result(false) }
        var file = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        result((try? file.setResourceValues(values)) != nil)
      case "openFolder":
        // Opens the Files app.
        var files = URLComponents()
        files.scheme = "shareddocuments"
        files.host = ""
        files.path = call.arguments as? String ?? ""
        guard let url = files.url else { return result(false) }
        UIApplication.shared.open(url) { result($0) }
      case "output":
        result(self?.pickOutput() ?? false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private let routes = AVRoutePickerView()

  /// There is no call that shows this list, so press its button.
  private func pickOutput() -> Bool {
    let window = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.windows.first(where: \.isKeyWindow) }
      .first
    if routes.superview == nil {
      routes.isHidden = true
      window?.addSubview(routes)
    }
    guard let button = routes.subviews.compactMap({ $0 as? UIButton }).first else {
      return false
    }
    button.sendActions(for: .touchUpInside)
    return true
  }
}

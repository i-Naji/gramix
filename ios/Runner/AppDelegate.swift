import AVKit
import CoreText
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
      case "missingLetters":
        DispatchQueue.global(qos: .userInitiated).async {
          let ranges = missingLetters()
          DispatchQueue.main.async { result(ranges) }
        }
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

/// The characters without a font, as sorted ranges.
private func missingLetters() -> [Int] {
  let font = CTFontCreateUIFontForLanguage(.system, 16, nil)!
  let blocks: [ClosedRange<UInt32>] = [
    0x860...0x2fff, 0xa000...0xabff, 0xe000...0xf8ff, 0xfb00...0xffef,
    0x10000...0x16fff, 0x1cc00...0x1ceff, 0x1d000...0x1d7ff, 0x1e000...0x1fbff,
  ]
  var ranges: [Int] = []
  for code in blocks.joined() {
    guard let letter = Unicode.Scalar(code) else { continue }
    switch letter.properties.generalCategory {
    // These have no shape of their own.
    case .nonspacingMark, .enclosingMark, .spacingMark, .format, .control,
      .spaceSeparator, .lineSeparator, .paragraphSeparator:
      continue
    default: break
    }
    if letter.properties.generalCategory != .unassigned {
      let text = String(Character(letter))
      let used = CTFontCreateForString(
        font, text as CFString, CFRange(location: 0, length: text.utf16.count))
      guard (CTFontCopyPostScriptName(used) as String).contains("LastResort") else { continue }
    }
    if let last = ranges.last, last == Int(code) - 1 {
      ranges[ranges.count - 1] = Int(code)
    } else {
      ranges += [Int(code), Int(code)]
    }
  }
  return ranges
}

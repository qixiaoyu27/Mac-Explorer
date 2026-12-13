import AppKit
import ExplorerCore
import UniformTypeIdentifiers

@MainActor
enum NativeTerminal {
  static let preferenceKey = "terminalApplication"
  static let selectionChanged = Notification.Name("NativeTerminal.selectionChanged")
  private static let customKey = "customTerminalApplication"

  struct CustomApplication: Equatable {
    let path: String
    let identifier: String
  }

  static func savedApplication(in defaults: UserDefaults) -> CustomApplication? {
    guard let saved = defaults.dictionary(forKey: customKey),
          let path = saved["path"] as? String, path.hasPrefix("/"),
          let identifier = saved["identifier"] as? String else { return nil }
    return CustomApplication(path: path, identifier: identifier)
  }

  static func select(_ value: String, in defaults: UserDefaults) {
    defaults.set(value, forKey: preferenceKey)
    NotificationCenter.default.post(name: selectionChanged, object: defaults)
  }

  private static let customSelection = "custom"
  static let applications = [("Terminal", "com.apple.Terminal"), ("Warp", "dev.warp.Warp-Stable"), ("iTerm2", "com.googlecode.iterm2"), ("Ghostty", "com.mitchellh.ghostty")]

  static func options(selected: String, custom: CustomApplication? = nil, lookup: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) -> [(String, String)] {
    var values = [(NL("自动选择"), "")]
    for (name, identifier) in applications {
      if lookup(identifier) != nil { values.append((name, identifier)) }
      else if selected == identifier { values.append((NL("{0}（未安装）", name), identifier)) }
    }
    if let custom {
      let url = URL(fileURLWithPath: custom.path, isDirectory: true)
      let name = url.deletingPathExtension().lastPathComponent
      let title = NL("自定义（{0}）", name)
      if resolve(custom) != nil { values.append((title, customSelection)) }
      else if selected == customSelection { values.append((NL("{0}（未安装）", title), customSelection)) }
    }
    if !values.contains(where: { $0.1 == selected }) { values.append((NL("所选终端不可用"), selected)) }
    return values
  }

  static func selectCustomApplication(_ url: URL, in defaults: UserDefaults) -> Bool {
    guard url.isFileURL, let identifier = applicationIdentifier(at: url) else { return false }
    defaults.set(["path": url.path, "identifier": identifier], forKey: customKey)
    select(customSelection, in: defaults)
    return true
  }

  static func request(directory: URL, selected: String, custom: CustomApplication? = nil, lookup: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) throws -> (directory: URL, application: URL) {
    var isDirectory: ObjCBool = false
    guard directory.isFileURL, FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
      throw NSError(domain: "NativeTerminal", code: 1, userInfo: [NSLocalizedDescriptionKey: NL("请选择文件夹打开终端。")])
    }
    let application: URL?
    if selected.isEmpty { application = NSWorkspace.shared.urlForApplication(toOpen: UTType.unixExecutable) }
    else {
      let installed: URL?
      if selected == customSelection { installed = resolve(custom) }
      else { installed = applications.contains(where: { $0.1 == selected }) ? lookup(selected) : nil }
      guard let installed else {
        throw NSError(domain: "NativeTerminal", code: 2, userInfo: [NSLocalizedDescriptionKey: NL("所选终端未安装，请在设置中重新选择。")])
      }
      application = installed
    }
    guard let application else { throw NSError(domain: "NativeTerminal", code: 3, userInfo: [NSLocalizedDescriptionKey: NL("没有可用的终端应用")]) }
    return (directory, application)
  }

  private static func resolve(_ custom: CustomApplication?) -> URL? {
    guard let custom else { return nil }
    let url = URL(fileURLWithPath: custom.path, isDirectory: true)
    return applicationIdentifier(at: url) == custom.identifier ? url : nil
  }

  private static func applicationIdentifier(at url: URL) -> String? {
    // Read the current plist because Bundle may cache metadata after a replacement.
    guard url.pathExtension.lowercased() == "app",
          let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
          let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty,
          let executable = Bundle(url: url)?.executableURL,
          FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
    return identifier
  }
}

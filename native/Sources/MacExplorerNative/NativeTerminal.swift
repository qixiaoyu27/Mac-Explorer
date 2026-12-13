import AppKit
import ExplorerCore
import UniformTypeIdentifiers

@MainActor
enum NativeTerminal {
  static let preferenceKey = "terminalApplication"
  static let customPathKey = "customTerminalApplicationPath"
  private static let customSelection = "custom"
  static let applications = [("Terminal", "com.apple.Terminal"), ("Warp", "dev.warp.Warp-Stable"), ("iTerm2", "com.googlecode.iterm2"), ("Ghostty", "com.mitchellh.ghostty")]

  static func options(selected: String, customPath: String? = nil, lookup: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) -> [(String, String)] {
    var values = [(NL("自动选择"), "")]
    for (name, identifier) in applications {
      if lookup(identifier) != nil { values.append((name, identifier)) }
      else if selected == identifier { values.append((NL("{0}（未安装）", name), identifier)) }
    }
    if let customPath, customPath.hasPrefix("/") {
      let url = URL(fileURLWithPath: customPath, isDirectory: true)
      let name = url.deletingPathExtension().lastPathComponent
      let title = NL("自定义（{0}）", name)
      if customApplication(at: customPath) != nil { values.append((title, customSelection)) }
      else if selected == customSelection { values.append((NL("{0}（未安装）", title), customSelection)) }
    }
    if !values.contains(where: { $0.1 == selected }) { values.append((NL("所选终端不可用"), selected)) }
    return values
  }

  static func selectCustomApplication(_ url: URL, in defaults: UserDefaults) -> Bool {
    guard url.isFileURL, let application = customApplication(at: url.path) else { return false }
    defaults.set(application.path, forKey: customPathKey)
    defaults.set(customSelection, forKey: preferenceKey)
    return true
  }

  static func request(directory: URL, selected: String, customPath: String? = nil, lookup: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) throws -> (directory: URL, application: URL) {
    var isDirectory: ObjCBool = false
    guard directory.isFileURL, FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
      throw NSError(domain: "NativeTerminal", code: 1, userInfo: [NSLocalizedDescriptionKey: NL("请选择文件夹打开终端。")])
    }
    let application: URL?
    if selected.isEmpty { application = NSWorkspace.shared.urlForApplication(toOpen: UTType.unixExecutable) }
    else {
      let installed: URL?
      if selected == customSelection { installed = customApplication(at: customPath) }
      else { installed = applications.contains(where: { $0.1 == selected }) ? lookup(selected) : nil }
      guard let installed else {
        throw NSError(domain: "NativeTerminal", code: 2, userInfo: [NSLocalizedDescriptionKey: NL("所选终端未安装，请在设置中重新选择。")])
      }
      application = installed
    }
    guard let application else { throw NSError(domain: "NativeTerminal", code: 3, userInfo: [NSLocalizedDescriptionKey: NL("没有可用的终端应用")]) }
    return (directory, application)
  }

  private static func customApplication(at path: String?) -> URL? {
    guard let path, path.hasPrefix("/") else { return nil }
    let url = URL(fileURLWithPath: path, isDirectory: true)
    guard url.pathExtension.lowercased() == "app", let executable = Bundle(url: url)?.executableURL,
          FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
    return url
  }
}

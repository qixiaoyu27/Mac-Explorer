import AppKit
import ExplorerCore

/// Windows App publishes local URLs under Data/tmp/<UUID>. The normal copy
/// engine needs read access to the source AND its parent directory.
struct WindowsAppPaste {
  var root = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Containers/com.microsoft.rdc.macos/Data/tmp", isDirectory: true)
  static let bookmarkKey = "windowsAppPasteReadAccess"
  var requestFolder: @MainActor (NSWindow, URL) async -> URL? = { window, root in
    let panel = NSOpenPanel()
    panel.canChooseFiles = false; panel.canChooseDirectories = true
    panel.canCreateDirectories = false; panel.allowsMultipleSelection = false
    panel.directoryURL = root
    panel.message = NL("粘贴远程文件需要读取 Windows App 的临时文件夹。请选择当前的“tmp”文件夹。")
    panel.prompt = NL("允许访问")
    return await withCheckedContinuation { continuation in
      panel.beginSheetModal(for: window) { continuation.resume(returning: $0 == .OK ? panel.url : nil) }
    }
  }

  func matches(_ url: URL) -> Bool {
    guard url.isFileURL, url.baseURL == nil, url.user == nil, url.password == nil, url.port == nil,
          url.host?.isEmpty != false || url.host == "localhost", url.query == nil, url.fragment == nil,
          !url.path.contains("\0"), url.path == url.standardizedFileURL.path else { return false }
    let folder = url.deletingLastPathComponent()
    return folder.deletingLastPathComponent().path == root.path &&
      UUID(uuidString: folder.lastPathComponent) != nil && !url.lastPathComponent.isEmpty
  }

  /// Keep only scopes that we actually acquired and balance every successful
  /// start on all paths, including cancellation and window closure.
  final class Access {
    private var active: [URL] = []
    func include(_ url: URL) {
      if url.startAccessingSecurityScopedResource() { active.append(url) }
    }
    deinit { for url in active { url.stopAccessingSecurityScopedResource() } }
  }

  typealias Failure = WindowsAppClipboard.Failure
  var requiresPermission: @Sendable ([URL]) throws -> Bool = { try WindowsAppClipboard.requiresPermission($0) }

  @MainActor func access(to sources: [URL], in window: NSWindow, defaults: UserDefaults) async throws -> Access {
    let access = Access()
    for source in sources { access.include(source) }
    let check = requiresPermission
    func blocked() async throws -> Bool { try await Task.detached { try check(sources) }.value }
    guard try await blocked() else { return access }
    if let data = defaults.data(forKey: Self.bookmarkKey) {
      var stale = false
      if let saved = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                              relativeTo: nil, bookmarkDataIsStale: &stale), !stale, sameFolder(saved) {
        access.include(saved)
        if try await !blocked() { return access }
      }
      defaults.removeObject(forKey: Self.bookmarkKey)
    }
    guard let selected = await requestFolder(window, root) else { throw CancellationError() }
    guard sameFolder(selected) else { throw Failure.wrongFolder }
    access.include(selected)
    guard try await !blocked() else { throw Failure.denied }
    if let data = try? selected.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                             includingResourceValuesForKeys: nil, relativeTo: nil) {
      defaults.set(data, forKey: Self.bookmarkKey)
    }
    return access
  }

  private func sameFolder(_ url: URL) -> Bool {
    url.isFileURL && url.standardizedFileURL.path == root.path && url.resolvingSymlinksInPath().path == root.path
  }
}

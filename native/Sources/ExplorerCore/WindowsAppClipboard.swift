import Foundation
import Darwin

public enum WindowsAppClipboard {
  public enum Failure: LocalizedError {
    case denied, changed, wrongFolder
    public var errorDescription: String? {
      switch self {
      case .denied: return NL("请在“隐私与安全 → 文件与文件夹 → Mac Explorer”中允许访问 Windows App。")
      case .changed: return NL("远程文件已变化，请在 Windows 中重新复制。")
      case .wrongFolder: return NL("请选择 Windows App 的 Data/tmp 文件夹。")
      }
    }
  }

  // Reject symbolic links rather than expanding what a pasted URL may request.
  // Only a read denial can lead to an authorization sheet.
  public static func requiresPermission(_ sources: [URL]) throws -> Bool {
    for source in sources {
      let folder = source.deletingLastPathComponent()
      guard folder.resolvingSymlinksInPath().path == folder.path else { throw Failure.changed }
      for url in [source, folder] {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
          if errno == EPERM || errno == EACCES { return true }
          throw Failure.changed
        }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || (url == source && type == S_IFREG) else { throw Failure.changed }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
          if errno == EPERM || errno == EACCES { return true }
          throw Failure.changed
        }
        close(fd)
      }
    }
    return false
  }

  // Check descendants while the presenter has relinquished the directory.
  // FileManager enumerates hidden items and packages without following links.
  private static func deliveredTree(_ root: URL, control: FileTransferControl) -> Bool {
    var failed = false
    guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [],
      errorHandler: { _, _ in failed = true; return false }) else { return false }
    for case let child as URL in entries {
      var info = stat()
      guard !control.isCancelled, lstat(child.path, &info) == 0 else { return false }
      switch info.st_mode & S_IFMT {
      case S_IFREG: if info.st_size > 0 && info.st_blocks == 0 { return false }
      case S_IFDIR: continue
      default: return false
      }
    }
    return !failed
  }

  // The advertised size can belong to an empty placeholder. Windows App
  // supplies the bytes when its NSFilePresenter relinquishes the item.
  public static func copy(_ sources: [URL], remote: Set<URL>, to target: URL, control: FileTransferControl,
                          testTrash: URL? = nil, trashStore: TrashStore? = nil) -> FileActionResult {
    var seen = Set<URL>(), succeeded: [URL] = [], errors: [String] = []
    var changes: [FileActionChange] = [], transfers: [FileTransferItem] = []
    func transfer(_ url: URL) {
      let result = FileActions.transfer([url], to: target, move: false, control: control, testTrash: testTrash, trashStore: trashStore)
      succeeded += result.succeeded; changes += result.changes; errors += result.errors; transfers += result.transfers
    }
    for source in sources where seen.insert(source).inserted {
      if control.isCancelled { break }
      guard remote.contains(source) else { transfer(source); continue }
      var before = stat()
      guard lstat(source.path, &before) == 0 else { errors.append(Failure.changed.localizedDescription); continue }
      var error: NSError?, copied = false
      let coordinator = NSFileCoordinator(filePresenter: nil)
      coordinator.coordinate(readingItemAt: source, options: [], error: &error) { readable in
        guard !control.isCancelled, readable.path == source.path else { return }
        var item = stat()
        guard lstat(readable.path, &item) == 0, item.st_mode & S_IFMT == before.st_mode & S_IFMT else { return }
        // Some expired promises leave a correctly sized, entirely sparse file.
        // Genuine zero-length files remain valid. This check is RDP-only.
        if item.st_mode & S_IFMT == S_IFREG {
          guard before.st_size == 0 || item.st_size == before.st_size,
                item.st_size == 0 || item.st_blocks > 0 else { return }
        } else {
          guard item.st_mode & S_IFMT == S_IFDIR, deliveredTree(readable, control: control) else { return }
        }
        copied = true
        transfer(readable)
      }
      if !copied && !control.isCancelled { errors.append(Failure.changed.localizedDescription) }
    }
    if control.isCancelled && errors.isEmpty { errors.append(NL("已取消")) }
    return FileActionResult(succeeded: succeeded, errors: errors, changes: changes, transfers: transfers)
  }
}

import AppKit
import Carbon
import Darwin

// Manual benchmark only. Finder can display its own progress window.
// Neither implementation receives a user-supplied source or destination.
private struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

private enum Scenario: String, CaseIterable {
  case copyFolder, copyGroups, copySelection, moveFolder, moveGroups, moveSelection
  var groups: Bool { self == .copyGroups || self == .moveGroups }
  var nested: Bool { folder || groups }
  var files: Int { nested ? 20_000 : 1_000 }
  var folder: Bool { self == .copyFolder || self == .moveFolder }
  var move: Bool { self == .moveSelection || self == .moveFolder || self == .moveGroups }
}

private struct Sample: Encodable {
  let operation: String
  let trial: Int
  let engine: String
  let milliseconds: Double
  let files: Int
  let targetDirectoryChangeMs: Double
}

@main
private enum FinderComparison {
  static let fm = FileManager.default
  static let rounds = 4

  static func checkPermission() throws {
    let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
    for command: UInt32 in [0x636c6f6e, 0x6d6f7665] { // core/clon, core/move
      let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, 0x636f7265, command, false)
      guard status == noErr else { throw Failure("Finder automation unavailable (\(status))") }
    }
  }

  static func script(_ operation: Scenario, from source: URL, to target: URL) throws -> NSAppleScript {
    func quoted(_ url: URL) -> String {
      let escaped = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
      return "(POSIX file \"\(escaped)\") as alias"
    }
    let command = operation.move ? "move" : "duplicate"
    let input = operation.folder ? "src" : (operation.groups ? "every folder of src" : "every file of src")
    let text = """
      set src to \(quoted(source))
      set dst to \(quoted(target))
      tell application id "com.apple.finder"
        with timeout of 300 seconds
          \(command) \(input) to dst without replacing
        end timeout
      end tell
      return 1
      """
    var error: NSDictionary?
    guard let script = NSAppleScript(source: text), script.compileAndReturnError(&error) else {
      throw Failure("Cannot compile Finder command: \(String(describing: error))")
    }
    return script
  }

  static func relativePath(_ index: Int, nested: Bool) -> String {
    (nested ? "dir-\(index / 100)/" : "") + "item-\(index).dat"
  }

  static func payload(_ index: Int) -> Data {
    var bytes = Data(repeating: UInt8(truncatingIfNeeded: index), count: 4096)
    withUnsafeBytes(of: UInt64(index).littleEndian) { bytes.replaceSubrange(0..<8, with: $0) }
    return bytes
  }

  static func populate(_ folder: URL, nested: Bool, files: Int) throws {
    for i in 0..<files {
      let file = folder.appendingPathComponent(relativePath(i, nested: nested), isDirectory: false)
      if nested && i % 100 == 0 {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: false)
      }
      try payload(i).write(to: file, options: .withoutOverwriting)
    }
  }

  static func entries(_ dir: URL) throws -> [String] {
    try fm.contentsOfDirectory(atPath: dir.path).filter { $0 != ".DS_Store" }
  }

  static func verify(_ root: URL, nested: Bool, files: Int) throws {
    if nested {
      let names = Set((0..<((files + 99) / 100)).map { "dir-\($0)" })
      guard try Set(entries(root)) == names else { throw Failure("Unexpected folder set") }
      for name in names {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              try entries(folder).count == 100 else { throw Failure("Unexpected subfolder contents") }
      }
    } else if try entries(root).count != files { throw Failure("Unexpected file count") }
    for i in 0..<files {
      try autoreleasepool {
        let file = root.appendingPathComponent(relativePath(i, nested: nested), isDirectory: false)
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size == 4096, try Data(contentsOf: file) == payload(i) else {
          throw Failure("Wrong file or contents at index \(i)")
        }
      }
    }
  }

  static func measure(_ operation: Scenario, finder: Bool, trial: Int, files: Int) throws -> Sample {
    let root = fm.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("ExplorerComparison-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    // Preserve this isolated directory on error, including an ambiguous Finder timeout.
    let source = root.appendingPathComponent("source", isDirectory: true)
    let target = root.appendingPathComponent("target", isDirectory: true)
    let output = operation.folder ? target.appendingPathComponent("source", isDirectory: true) : target
    for dir in [source, target] { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
    try populate(source, nested: operation.nested, files: files)
    let action = finder ? try script(operation, from: source, to: target) : nil
    let wallStart = Date().timeIntervalSince1970
    let start = DispatchTime.now().uptimeNanoseconds
    if let action {
      var error: NSDictionary?
      let result = action.executeAndReturnError(&error)
      guard error == nil, result.int32Value == 1 else {
        throw Failure("Finder command failed: \(String(describing: error))")
      }
    } else {
      let input = operation.folder ? [source] : try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
      let result = FileActions.transfer(input, to: target, move: operation.move, control: FileTransferControl())
      guard result.errors.isEmpty, result.succeeded.count == (operation.folder ? 1 : (operation.groups ? files / 100 : files)) else {
        throw Failure("Transfer failed: \(result.errors.prefix(2))")
      }
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    // Diagnostic only. A directory mtime is not a guarantee of data readiness.
    var info = stat()
    guard lstat(target.path, &info) == 0 else { throw Failure("Cannot stat test destination") }
    let changed = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
    if operation.folder {
      guard try entries(target) == ["source"] else { throw Failure("Wrong destination folder") }
    }
    try verify(output, nested: operation.nested, files: files)
    if !operation.move {
      try verify(source, nested: operation.nested, files: files)
    } else if operation.folder {
      guard try entries(root) == ["target"] else { throw Failure("Source folder remains") }
    } else {
      guard try entries(source).isEmpty else { throw Failure("Source files remain") }
    }
    try fm.removeItem(at: root)
    return Sample(operation: operation.rawValue, trial: trial, engine: finder ? "Finder" : "Mac Explorer",
                  milliseconds: elapsed, files: files, targetDirectoryChangeMs: (changed - wallStart) * 1000)
  }

  static func main() {
    guard CommandLine.arguments.dropFirst().elementsEqual(["--allow-finder-progress"]) else {
      fputs("Manual only. Requires permission for Finder progress windows.\n", stderr)
      exit(2)
    }
    do {
      try checkPermission()
      NativeLanguage.mode = "zh-CN"
      for scenario in Scenario.allCases {
        // A small excluded preflight per engine, then counterbalance which one runs first.
        for trial in 0...rounds {
          for finder in [trial % 2 == 1, trial % 2 == 0] {
            let sample = try autoreleasepool {
              try measure(scenario, finder: finder, trial: trial, files: trial == 0 ? 100 : scenario.files)
            }
            fputs("\(scenario.rawValue) round \(trial) \(sample.engine) \(sample.milliseconds) ms verified\n", stderr)
            if trial > 0 {
              let encoder = JSONEncoder()
              encoder.outputFormatting = [.sortedKeys]
              print(String(decoding: try encoder.encode(sample), as: UTF8.self))
              fflush(stdout)
            }
          }
        }
      }
    } catch {
      fputs("Benchmark stopped: \(error.localizedDescription)\n", stderr)
      exit(1)
    }
  }
}

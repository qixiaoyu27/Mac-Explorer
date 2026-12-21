import Foundation
import CryptoKit
import Darwin

public struct TrashItemSnapshot: Codable, Sendable {
  public let path: String
  public let identity: String
  public let parentIdentity: String
}
public struct TrashStore: Sendable {
  public let roots: [URL]
  public let records: URL
  private struct Origin: Codable {
    let path: String
    let identity: String
    let rootPath: String
    let rootIdentity: String
    let originalParentPath: String
    let originalParentIdentity: String?
  }
  public init(roots: [URL], records: URL) { self.roots = roots; self.records = records }
  private func record(_ url: URL) -> URL {
    records.appendingPathComponent(SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined() + ".json")
  }
  public static func identity(_ url: URL) throws -> String { try FileActions.identity(url) }
  private func local(_ input: URL) throws -> URL {
    guard input.isFileURL, input.baseURL == nil, input.user == nil, input.password == nil, input.port == nil, input.path.hasPrefix("/"), !input.path.contains("\0"), input.query == nil, input.fragment == nil, input.host == nil || input.host == "" || input.host == "localhost" else { throw failure(NL("只能操作回收站内的项目。")) }
    let url = input.standardizedFileURL
    guard url.path != "/" else { throw failure(NL("只能操作回收站内的项目。")) }
    // Canonicalize parents only: the final component may be a dangling symlink object.
    let parent = url.deletingLastPathComponent()
    if let resolved = parent.path.withCString({ Darwin.realpath($0, nil) }) {
      defer { free(resolved) }
      return URL(fileURLWithPath: String(cString: resolved)).appendingPathComponent(url.lastPathComponent)
    }
    if errno == ENOENT { return url }
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: parent.path])
  }
  private func realPath(_ url: URL) throws -> String {
    guard let resolved = url.path.withCString({ Darwin.realpath($0, nil) }) else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path]) }
    defer { free(resolved) }
    return String(cString: resolved)
  }
  private func info(_ url: URL) throws -> stat? {
    var value = stat()
    if url.path.withCString({ Darwin.lstat($0, &value) }) == 0 { return value }
    if errno == ENOENT { return nil }
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
  }
  private func inside(_ root: String, _ path: String) -> Bool { path == root || path.hasPrefix(root + "/") }
  private func root(for url: URL, directory: Bool = false) throws -> URL {
    let candidates = roots.compactMap { try? local($0) }.filter { url.path.hasPrefix($0.path + "/") || directory && url.path == $0.path }.sorted { $0.path.count > $1.path.count }
    guard let root = candidates.first else { throw failure(NL("只能操作回收站内的项目。")) }
    guard let value = try info(root) else { throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: root.path]) }
    guard value.st_mode & S_IFMT != S_IFLNK else { throw failure(NL("回收站根目录不能是符号链接。")) }
    guard value.st_mode & S_IFMT == S_IFDIR else { throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: root.path]) }
    return root
  }
  public func validate(_ input: URL, directory: Bool = false) throws -> URL {
    let url = try local(input), root = try root(for: url, directory: directory)
    let resolvedRoot = try realPath(root)
    let parent = try realPath(directory ? url : url.deletingLastPathComponent())
    guard inside(resolvedRoot, parent) else { throw failure(NL("不能操作指向回收站外部的路径。")) }
    return url
  }
  public func remember(_ trashed: URL, original: URL) throws {
    let trashed = try validate(trashed), original = try local(original), root = try root(for: trashed)
    let parent = original.deletingLastPathComponent()
    let records = try local(records)
    try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard let value = try info(records), value.st_mode & S_IFMT == S_IFDIR else { throw failure(NL("来源记录目录无效。")) }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: records.path)
    let destination = record(trashed)
    if let value = try info(destination), value.st_mode & S_IFMT != S_IFREG { throw failure(NL("来源记录无效。")) }
    let origin = Origin(path: original.path, identity: try Self.identity(trashed), rootPath: root.path, rootIdentity: try Self.identity(root), originalParentPath: parent.path, originalParentIdentity: try? Self.identity(parent))
    try JSONEncoder().encode(origin).write(to: destination, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
  }
  private func origin(_ input: URL) -> Origin? {
    guard let url = try? validate(input), let root = try? root(for: url), let records = try? local(records),
      let recordRoot = try? info(records), recordRoot.st_mode & S_IFMT == S_IFDIR,
      let metadata = try? info(record(url)), metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size <= 16_384,
      let data = try? Data(contentsOf: record(url)), let origin = try? JSONDecoder().decode(Origin.self, from: data),
      origin.identity == (try? Self.identity(url)), origin.rootPath == root.path, origin.rootIdentity == (try? Self.identity(root)),
      let original = try? local(URL(fileURLWithPath: origin.path)), original.path == origin.path else { return nil }
    return origin
  }
  public func original(_ trashed: URL) -> URL? { origin(trashed).map { URL(fileURLWithPath: $0.path) } }
  public func list(_ directory: URL? = nil) throws -> DirectorySnapshot {
    if let directory { return try DirectoryReader.read(validate(directory, directory: true)) }
    var entries: [FileEntry] = [], skipped = 0, seen: Set<String> = []
    for input in roots {
      do {
        let root = try local(input)
        if !seen.insert(root.path).inserted { continue }
        if try info(root) == nil { continue }
        let result = try DirectoryReader.read(validate(root, directory: true))
        entries += result.entries; skipped += result.skippedCount
      } catch { skipped += 1 }
    }
    return DirectorySnapshot(directory: URL(string: "explorer://trash")!, entries: entries, skippedCount: skipped, elapsedMilliseconds: 0)
  }
  private static func identityFromStat(_ value: stat) -> String {
    "\(value.st_dev):\(value.st_ino):\(value.st_birthtimespec.tv_sec):\(value.st_birthtimespec.tv_nsec)"
  }

  private func recordFileName(forPath path: String) -> String {
    SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined() + ".json"
  }

  /// Enumerate direct children of a validated trash root FD using getattrlistbulk(2)
  /// with automatic readdir+fstatat fallback on filesystems returning ENOTSUP.
  private static func enumerateTrashRoot(fd: Int32, canonicalRoot: String, parentIdentity: String) throws -> [TrashItemSnapshot] {
    var list = attrlist()
    list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    var cmn: attrgroup_t = 0
    cmn |= attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
    cmn |= attrgroup_t(ATTR_CMN_NAME)
    cmn |= attrgroup_t(ATTR_CMN_DEVID)
    cmn |= attrgroup_t(ATTR_CMN_CRTIME)
    cmn |= attrgroup_t(ATTR_CMN_FILEID)
    list.commonattr = cmn

    let requiredMask: attrgroup_t = attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_CRTIME) | attrgroup_t(ATTR_CMN_FILEID)
    var buffer = [UInt8](repeating: 0, count: 128 * 1024)
    var snapshots: [TrashItemSnapshot] = []
    var bulkFailed = false
    let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"

    while true {
      let count = buffer.withUnsafeMutableBytes { ptr in
        getattrlistbulk(fd, &list, ptr.baseAddress!, ptr.count, 0)
      }
      if count < 0 {
        let code = errno
        if code == ENOTSUP || code == EINVAL {
          bulkFailed = true
          break
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: canonicalRoot])
      }
      if count == 0 { break }

      var needFallback = false
      buffer.withUnsafeBytes { raw in
        var offset = 0
        for _ in 0..<Int(count) {
          let recLen = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
          var cur = offset + 4
          let returned = raw.loadUnaligned(fromByteOffset: cur, as: attribute_set_t.self)
          cur += MemoryLayout<attribute_set_t>.size

          if (returned.commonattr & requiredMask) != requiredMask {
            needFallback = true
            break
          }

          let nameRef = raw.loadUnaligned(fromByteOffset: cur, as: attrreference_t.self)
          let nameStart = cur + Int(nameRef.attr_dataoffset)
          let namePtr = raw.baseAddress!.advanced(by: nameStart).assumingMemoryBound(to: CChar.self)
          let name = String(cString: namePtr)
          cur += MemoryLayout<attrreference_t>.size

          let dev = raw.loadUnaligned(fromByteOffset: cur, as: dev_t.self)
          cur += MemoryLayout<dev_t>.size

          let crtime = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self)
          cur += MemoryLayout<timespec>.size

          let fileID = raw.loadUnaligned(fromByteOffset: cur, as: UInt64.self)
          cur += MemoryLayout<UInt64>.size

          if name != "." && name != ".." {
            let itemIdentity = "\(dev):\(fileID):\(crtime.tv_sec):\(crtime.tv_nsec)"
            snapshots.append(TrashItemSnapshot(path: prefix + name, identity: itemIdentity, parentIdentity: parentIdentity))
          }
          offset += recLen
        }
      }
      if needFallback {
        bulkFailed = true
        break
      }
    }

    if !bulkFailed { return snapshots }

    // Fallback: dup + fdopendir + fstatat (still zero realpath per file)
    snapshots.removeAll(keepingCapacity: false)
    let dupFD = dup(fd)
    guard dupFD >= 0 else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: canonicalRoot])
    }
    guard let stream = fdopendir(dupFD) else {
      let code = errno
      Darwin.close(dupFD)
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: canonicalRoot])
    }
    defer { closedir(stream) }
    rewinddir(stream)
    errno = 0
    while let entry = readdir(stream) {
      let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
      }
      if name == "." || name == ".." { errno = 0; continue }
      var st = stat()
      guard fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: prefix + name])
      }
      snapshots.append(TrashItemSnapshot(path: prefix + name, identity: identityFromStat(st), parentIdentity: parentIdentity))
      errno = 0
    }
    if errno != 0 {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: canonicalRoot])
    }
    return snapshots
  }

  /// Recursively remove a confirmed top-level trash directory via open directory FDs.
  /// Never follows symlinks (uses O_NOFOLLOW and d_type / AT_SYMLINK_NOFOLLOW).
  private static func removeConfirmedDirectoryTree(parentFD: Int32, name: String, expectedIdentity: String, fullPath: String) throws {
    let dirFD = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard dirFD >= 0 else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: fullPath])
    }
    var dirStat = stat()
    guard fstat(dirFD, &dirStat) == 0 else {
      let code = errno
      Darwin.close(dirFD)
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: fullPath])
    }
    guard identityFromStat(dirStat) == expectedIdentity else {
      Darwin.close(dirFD)
      throw NSError(domain: "NativeTrash", code: 1, userInfo: [NSLocalizedDescriptionKey: NL("项目已发生变化，已跳过；请刷新后重试。")])
    }
    if dirStat.st_mode & 0o700 != 0o700 {
      _ = fchmod(dirFD, (dirStat.st_mode & 0o7777) | 0o700)
    }

    func removeRecursive(fd: Int32, path: String) throws {
      let dupFD = dup(fd)
      guard dupFD >= 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
      }
      guard let stream = fdopendir(dupFD) else {
        let code = errno
        Darwin.close(dupFD)
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
      }
      defer { closedir(stream) }
      var subdirs: [String] = []
      errno = 0
      while let entry = readdir(stream) {
        let dType = entry.pointee.d_type
        let child = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
          pointer.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
        }
        if child == "." || child == ".." { errno = 0; continue }
        var isDir = false
        if dType == UInt8(DT_DIR) {
          isDir = true
        } else if dType == UInt8(DT_UNKNOWN) {
          var st = stat()
          if fstatat(fd, child, &st, AT_SYMLINK_NOFOLLOW) == 0 && (st.st_mode & S_IFMT) == S_IFDIR {
            isDir = true
          }
        }
        if isDir {
          subdirs.append(child)
        } else {
          if unlinkat(fd, child, 0) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path + "/" + child])
          }
        }
        errno = 0
      }
      if errno != 0 {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
      }
      for sub in subdirs {
        let subFD = openat(fd, sub, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard subFD >= 0 else {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path + "/" + sub])
        }
        var subStat = stat()
        if fstat(subFD, &subStat) == 0 && (subStat.st_mode & 0o700) != 0o700 {
          _ = fchmod(subFD, (subStat.st_mode & 0o7777) | 0o700)
        }
        do {
          try removeRecursive(fd: subFD, path: path + "/" + sub)
        } catch {
          Darwin.close(subFD)
          throw error
        }
        Darwin.close(subFD)
        if unlinkat(fd, sub, AT_REMOVEDIR) != 0 {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path + "/" + sub])
        }
      }
    }

    // Read top-level children of the confirmed trash folder; parallelize across up to 4 workers when >= 4 children.
    let topDup = dup(dirFD)
    guard topDup >= 0 else {
      let code = errno
      Darwin.close(dirFD)
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: fullPath])
    }
    guard let topStream = fdopendir(topDup) else {
      let code = errno
      Darwin.close(topDup)
      Darwin.close(dirFD)
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: fullPath])
    }
    var topEntries: [(name: String, isDir: Bool)] = []
    errno = 0
    while let entry = readdir(topStream) {
      let dType = entry.pointee.d_type
      let child = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
      }
      if child == "." || child == ".." { errno = 0; continue }
      var isDir = false
      if dType == UInt8(DT_DIR) {
        isDir = true
      } else if dType == UInt8(DT_UNKNOWN) {
        var st = stat()
        if fstatat(dirFD, child, &st, AT_SYMLINK_NOFOLLOW) == 0 && (st.st_mode & S_IFMT) == S_IFDIR {
          isDir = true
        }
      }
      topEntries.append((child, isDir))
      errno = 0
    }
    let readErr = errno
    closedir(topStream)
    if readErr != 0 {
      Darwin.close(dirFD)
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(readErr), userInfo: [NSFilePathErrorKey: fullPath])
    }

    func removeTopChild(_ item: (name: String, isDir: Bool)) throws {
      if item.isDir {
        let subFD = openat(dirFD, item.name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard subFD >= 0 else {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: fullPath + "/" + item.name])
        }
        var subStat = stat()
        if fstat(subFD, &subStat) == 0 && (subStat.st_mode & 0o700) != 0o700 {
          _ = fchmod(subFD, (subStat.st_mode & 0o7777) | 0o700)
        }
        do {
          try removeRecursive(fd: subFD, path: fullPath + "/" + item.name)
        } catch {
          Darwin.close(subFD)
          throw error
        }
        Darwin.close(subFD)
        if unlinkat(dirFD, item.name, AT_REMOVEDIR) != 0 {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: fullPath + "/" + item.name])
        }
      } else {
        if unlinkat(dirFD, item.name, 0) != 0 {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: fullPath + "/" + item.name])
        }
      }
    }

    do {
      if topEntries.count >= 4 {
        let lock = NSLock()
        var nextIdx = 0
        var firstError: Error? = nil
        let workers = min(4, topEntries.count)
        DispatchQueue.concurrentPerform(iterations: workers) { _ in
          while true {
            lock.lock()
            if firstError != nil || nextIdx >= topEntries.count {
              lock.unlock()
              return
            }
            let idx = nextIdx
            nextIdx += 1
            lock.unlock()
            do {
              try removeTopChild(topEntries[idx])
            } catch {
              lock.lock()
              if firstError == nil { firstError = error }
              lock.unlock()
              return
            }
          }
        }
        if let firstError { throw firstError }
      } else {
        for item in topEntries {
          try removeTopChild(item)
        }
      }
    } catch {
      Darwin.close(dirFD)
      throw error
    }

    Darwin.close(dirFD)
    if unlinkat(parentFD, name, AT_REMOVEDIR) != 0 {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: fullPath])
    }
  }

  public func snapshot() throws -> [TrashItemSnapshot] {
    var result: [TrashItemSnapshot] = [], seen: Set<String> = []
    if PerfConfig.o7BatchTransferAndTrash {
      for input in roots {
        do {
          let root = try local(input)
          if !seen.insert(root.path).inserted { continue }
          if try info(root) == nil { continue }
          _ = try validate(root, directory: true)
          let canonicalRoot = try realPath(root)
          let fd = open(canonicalRoot, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
          guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: root.path])
          }
          defer { Darwin.close(fd) }
          var rootStat = stat()
          guard fstat(fd, &rootStat) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: root.path])
          }
          let parent = Self.identityFromStat(rootStat)
          let items = try Self.enumerateTrashRoot(fd: fd, canonicalRoot: canonicalRoot, parentIdentity: parent)
          guard try Self.identity(root) == parent else { throw failure(NL("项目已发生变化，已跳过；请刷新后重试。")) }
          result.append(contentsOf: items)
        } catch { throw failure(NL("部分回收站无法读取，请检查访问权限后再清空。") + "\n" + input.path + "：" + error.localizedDescription) }
      }
      return result
    }
    for input in roots {
      do {
        let root = try local(input)
        if !seen.insert(root.path).inserted { continue }
        if try info(root) == nil { continue }
        _ = try validate(root, directory: true)
        let parent = try Self.identity(root)
        for name in try FileManager.default.contentsOfDirectory(atPath: root.path) {
          let url = try validate(root.appendingPathComponent(name))
          result.append(TrashItemSnapshot(path: url.path, identity: try Self.identity(url), parentIdentity: parent))
        }
        guard try Self.identity(root) == parent else { throw failure(NL("项目已发生变化，已跳过；请刷新后重试。")) }
      } catch { throw failure(NL("部分回收站无法读取，请检查访问权限后再清空。") + "\n" + input.path + "：" + error.localizedDescription) }
    }
    return result
  }

  public func empty(_ snapshot: [TrashItemSnapshot]) -> FileActionResult {
    if PerfConfig.o7BatchTransferAndTrash && !snapshot.isEmpty {
      final class ValidRoot {
        let canonicalPath: String
        let fd: Int32
        let identity: String
        init(canonicalPath: String, fd: Int32, identity: String) {
          self.canonicalPath = canonicalPath
          self.fd = fd
          self.identity = identity
        }
        deinit { Darwin.close(fd) }
      }

      var validRoots: [String: ValidRoot] = [:]
      for input in roots {
        guard let localRoot = try? local(input),
              let st = try? info(localRoot),
              (st.st_mode & S_IFMT) == S_IFDIR,
              let resolved = try? realPath(localRoot),
              validRoots[resolved] == nil else { continue }
        let fd = open(resolved, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd >= 0 {
          var fSt = stat()
          if fstat(fd, &fSt) == 0 && (fSt.st_mode & S_IFMT) == S_IFDIR {
            validRoots[resolved] = ValidRoot(canonicalPath: resolved, fd: fd, identity: Self.identityFromStat(fSt))
          } else {
            Darwin.close(fd)
          }
        }
      }

      // Check once whether records directory exists and contains any entries.
      var recordsFD: Int32 = -1
      var hasRecords = false
      if let localRecords = try? local(records),
         let recSt = try? info(localRecords),
         (recSt.st_mode & S_IFMT) == S_IFDIR {
        let fd = open(localRecords.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd >= 0 {
          let dupFD = dup(fd)
          if dupFD >= 0, let stream = fdopendir(dupFD) {
            while let entry = readdir(stream) {
              let isDot = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { cstr in
                  (cstr[0] == 46 && cstr[1] == 0) || (cstr[0] == 46 && cstr[1] == 46 && cstr[2] == 0)
                }
              }
              if !isDot { hasRecords = true; break }
            }
            closedir(stream)
          } else if dupFD >= 0 {
            Darwin.close(dupFD)
          }
          if hasRecords { recordsFD = fd } else { Darwin.close(fd) }
        }
      }
      defer { if recordsFD >= 0 { Darwin.close(recordsFD) } }

      enum SlotOutcome {
        case skippedDuplicate
        case success(URL)
        case failure(String)
        case pending(root: ValidRoot, name: String, url: URL, item: TrashItemSnapshot)
      }

      var outcomes: [SlotOutcome] = []
      outcomes.reserveCapacity(snapshot.count)
      var pendingIndices: [Int] = []
      pendingIndices.reserveCapacity(snapshot.count)
      var seen: Set<String> = []
      seen.reserveCapacity(snapshot.count)

      for item in snapshot {
        let rawPath = item.path
        // Fast path: canonical top-level path directly under a known valid root
        if rawPath.hasPrefix("/"), !rawPath.contains("\0"), !rawPath.hasSuffix("/"),
           let slash = rawPath.lastIndex(of: "/"), slash > rawPath.startIndex {
          let parentPath = String(rawPath[..<slash])
          let name = String(rawPath[rawPath.index(after: slash)...])
          if !name.isEmpty, name != ".", name != "..", let root = validRoots[parentPath] {
            guard seen.insert(rawPath).inserted else {
              outcomes.append(.skippedDuplicate)
              continue
            }
            if root.identity != item.parentIdentity {
              outcomes.append(.failure("\(item.path)：\(failure(NL("项目已发生变化，已跳过；请刷新后重试。")).localizedDescription)"))
              continue
            }
            let url = URL(fileURLWithPath: rawPath)
            pendingIndices.append(outcomes.count)
            outcomes.append(.pending(root: root, name: name, url: url, item: item))
            continue
          }
        }
        // Fallback: full validate() path for unusual / symlinked / forged paths
        do {
          let url = try validate(URL(fileURLWithPath: item.path))
          let parent = url.deletingLastPathComponent()
          guard seen.insert(url.path).inserted else {
            outcomes.append(.skippedDuplicate)
            continue
          }
          guard try roots.map(local).contains(where: { $0.path == parent.path }) else { throw failure(NL("只能清理回收站顶层项目。")) }
          guard try Self.identity(url) == item.identity, try Self.identity(parent) == item.parentIdentity else { throw failure(NL("项目已发生变化，已跳过；请刷新后重试。")) }
          try FileManager.default.removeItem(at: url)
          if hasRecords { try? FileManager.default.removeItem(at: record(url)) }
          outcomes.append(.success(url))
        } catch {
          outcomes.append(.failure("\(item.path)：\(error.localizedDescription)"))
        }
      }

      let processPending: (Int) -> SlotOutcome = { slotIdx in
        guard case let .pending(root, name, url, item) = outcomes[slotIdx] else { return outcomes[slotIdx] }
        do {
          var st = stat()
          guard fstatat(root.fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
          }
          guard Self.identityFromStat(st) == item.identity else {
            throw self.failure(NL("项目已发生变化，已跳过；请刷新后重试。"))
          }
          if (st.st_mode & S_IFMT) == S_IFDIR {
            try Self.removeConfirmedDirectoryTree(parentFD: root.fd, name: name, expectedIdentity: item.identity, fullPath: url.path)
          } else {
            // Unlinks regular files, symlinks (including dangling/escape links without traversal), etc.
            guard unlinkat(root.fd, name, 0) == 0 else {
              throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
            }
          }
          if hasRecords && recordsFD >= 0 {
            _ = unlinkat(recordsFD, self.recordFileName(forPath: url.path), 0)
          }
          return .success(url)
        } catch {
          return .failure("\(item.path)：\(error.localizedDescription)")
        }
      }

      if pendingIndices.count >= 8 {
        var results = [SlotOutcome?](repeating: nil, count: pendingIndices.count)
        let lock = NSLock()
        var nextIdx = 0
        let workers = min(4, pendingIndices.count)
        results.withUnsafeMutableBufferPointer { buf in
          let base = buf.baseAddress!
          DispatchQueue.concurrentPerform(iterations: workers) { _ in
            while true {
              lock.lock()
              if nextIdx >= pendingIndices.count { lock.unlock(); return }
              let start = nextIdx
              let end = min(nextIdx + 64, pendingIndices.count)
              nextIdx = end
              lock.unlock()
              for i in start..<end {
                base[i] = processPending(pendingIndices[i])
              }
            }
          }
        }
        for (i, slotIdx) in pendingIndices.enumerated() {
          if let r = results[i] { outcomes[slotIdx] = r }
        }
      } else {
        for slotIdx in pendingIndices {
          outcomes[slotIdx] = processPending(slotIdx)
        }
      }

      var succeeded: [URL] = []
      var errors: [String] = []
      succeeded.reserveCapacity(pendingIndices.count)
      for outcome in outcomes {
        switch outcome {
        case .skippedDuplicate, .pending: break
        case .success(let url): succeeded.append(url)
        case .failure(let message): errors.append(message)
        }
      }
      return FileActionResult(succeeded: succeeded, errors: errors, changes: [])
    }

    var succeeded: [URL] = [], errors: [String] = [], seen: Set<String> = []
    for item in snapshot {
      do {
        let url = try validate(URL(fileURLWithPath: item.path)), parent = url.deletingLastPathComponent()
        guard seen.insert(url.path).inserted else { continue }
        guard try roots.map(local).contains(where: { $0.path == parent.path }) else { throw failure(NL("只能清理回收站顶层项目。")) }
        guard try Self.identity(url) == item.identity, try Self.identity(parent) == item.parentIdentity else { throw failure(NL("项目已发生变化，已跳过；请刷新后重试。")) }
        // removeItem unlinks symlink objects; descendants of a confirmed folder belong to that item.
        try FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: record(url)); succeeded.append(url)
      } catch { errors.append("\(item.path)：\(error.localizedDescription)") }
    }
    return FileActionResult(succeeded: succeeded, errors: errors, changes: [])
  }
  public func restore(_ inputs: [URL], to directory: URL? = nil, control: FileTransferControl? = nil) -> FileActionResult {
    var succeeded: [URL] = [], errors: [String] = [], unique: [URL] = []
    var transfers: [FileTransferItem] = []
    for input in inputs {
      do { let url = try validate(input); if !unique.contains(where: { $0.path == url.path }) { unique.append(url) } }
      catch { errors.append("\(input.path)：\(error.localizedDescription)") }
    }
    for url in unique where !unique.contains(where: { $0.path != url.path && url.path.hasPrefix($0.path + "/") }) {
      if control?.isCancelled == true { if errors.isEmpty { errors.append(NL("已取消")) }; break }
      do {
        let origin = origin(url), original = origin.map { URL(fileURLWithPath: $0.path) }
        guard let target = try directory.map({ try local($0).appendingPathComponent(original?.lastPathComponent ?? url.lastPathComponent) }) ?? original else { throw failure(NL("无法确定原位置，请使用“还原到…”选择文件夹。")) }
        let parent = URL(fileURLWithPath: try realPath(target.deletingLastPathComponent()))
        if directory == nil {
          guard let origin, let expected = origin.originalParentIdentity, origin.originalParentPath == parent.path, try Self.identity(parent) == expected else { throw failure(NL("原位置已发生变化，请使用“还原到…”选择文件夹。")) }
        }
        guard try !roots.map(local).contains(where: { inside((try? realPath($0)) ?? $0.path, parent.path) }) else { throw failure(NL("请选择回收站之外的还原位置。")) }
        let change = FileActionChange(source: target, destination: url, kind: .trash)
        if let origin { guard change.destinationIdentity == origin.identity else { throw failure(NL("项目已发生变化，已跳过；请刷新后重试。")) } }
        let result = FileActions.undo([change], control: control)
        if !result.succeeded.isEmpty { try? FileManager.default.removeItem(at: record(url)); succeeded.append(url) }
        errors += result.errors
        transfers += result.transfers
      } catch { errors.append("\(url.path)：\(error.localizedDescription)") }
    }
    return FileActionResult(succeeded: succeeded, errors: errors, changes: [], transfers: transfers)
  }
  private func failure(_ text: String) -> NSError { NSError(domain: "NativeTrash", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}

import Foundation
import Darwin

public enum FileTransferOutcome: String, Sendable { case copied, moved, failed, sourceRetained, cleanupIncomplete, cancelled }
public enum FileTransferMethod: String, Sendable { case rename, systemCopy, serverSideCopy, noOp }

/// contentVerified is false for system copies: no application-level checksum is implied.
public struct FileTransferItem: Sendable {
  public let source: URL
  public let destination: URL
  public let outcome: FileTransferOutcome
  public let method: FileTransferMethod
  public let contentVerified: Bool
  public let datesVerified: Bool
  public let recoveryLocations: [URL]
  public let message: String?
  var diagnostic: String? = nil
}

struct FileTransferFailure: LocalizedError {
  let item: FileTransferItem
  var handled = false
  var retryRequested = false
  var errorDescription: String? { item.message }
}

enum TransferCheckpoint { case beforeCopy, afterCopy, afterDates, beforePublish, afterPublish, beforeCleanup, beforeRemove }

/// Per-operation injection, never a process-wide switch or a production environment variable.
struct TransferHooks {
  var forceCopyMove = false
  var checkpoint: ((TransferCheckpoint, URL, URL) throws -> Void)?
  var restoreDates: ((Int32, TransferStamp) throws -> Void)?
  var control: FileTransferControl?
  var copy: ((URL, URL) throws -> Void)?
  var exclusiveRename: ((URL, URL) throws -> Void)?
  var descriptorCopy = false
  var nativeCopy = NativeTransferCopy.Hooks()
}

struct TransferMoment: Equatable {
  let seconds: Int
  let nanos: Int
  init(_ time: timespec) { seconds = time.tv_sec; nanos = time.tv_nsec }
  var timespecValue: timespec { timespec(tv_sec: seconds, tv_nsec: nanos) }
  func matches(_ other: Self, precision: Int) -> Bool {
    guard abs(seconds - other.seconds) <= 1 else { return false }
    return abs((seconds - other.seconds) * 1_000_000_000 + nanos - other.nanos) < precision
  }
}

struct TransferStamp: Equatable {
  let device: Int32
  let inode: UInt64
  let type: mode_t
  let mode: mode_t
  let size: Int64
  let birth: TransferMoment
  let modified: TransferMoment
  let changed: TransferMoment
  let precision: Int
  init(_ value: stat, precision: Int = 1) {
    self.precision = precision
    device = value.st_dev; inode = value.st_ino; type = value.st_mode & S_IFMT; mode = value.st_mode
    size = value.st_size; birth = TransferMoment(value.st_birthtimespec)
    modified = TransferMoment(value.st_mtimespec); changed = TransferMoment(value.st_ctimespec)
  }
  init(device: Int32, inode: UInt64, type: mode_t, mode: mode_t, size: Int64, birth: TransferMoment, modified: TransferMoment, changed: TransferMoment, precision: Int = 1) {
    self.device = device; self.inode = inode; self.type = type; self.mode = mode; self.size = size
    self.birth = birth; self.modified = modified; self.changed = changed; self.precision = precision
  }
  var identity: String { "\(device):\(inode):\(birth.seconds):\(birth.nanos)" }
  func sameObject(_ other: Self) -> Bool { device == other.device && inode == other.inode && type == other.type && birth.matches(other.birth, precision: max(precision, other.precision)) }
  func unchanged(_ other: Self, ignoreChangeTime: Bool = false) -> Bool {
    // SMB servers may expose ChangeTime as LastWriteTime after an attribute refresh,
    // while the client's recent setattr cache reports "now". It is not a stable
    // change token. Identity, mode, size, mtime, and tree membership still apply.
    // SMB may first report a symlink's text length, then its on-disk reparse
    // record length after reopening. Link text is compared by sameLayout; only
    // regular-file size is a stable content guard across these attribute refreshes.
    sameObject(other) && mode == other.mode && (type != S_IFREG || size == other.size) && modified.matches(other.modified, precision: max(precision, other.precision)) && (ignoreChangeTime || precision == 100 && other.precision == 100 || changed.matches(other.changed, precision: max(precision, other.precision)))
  }
  func requireUnchanged(_ other: Self, control: FileTransferControl?, stage: String) throws {
    guard !unchanged(other) else { return }
    let unit = max(precision, other.precision)
    // Record differing fields, never file identities, timestamps, names or paths.
    control?.recordTiming(stage, seconds: 0, succeeded: false, metrics: [
      "device": device == other.device ? 0 : 1, "inode": inode == other.inode ? 0 : 1,
      "type": type == other.type ? 0 : 1, "mode": mode == other.mode ? 0 : 1,
      "size": type != S_IFREG || size == other.size ? 0 : 1,
      "birth": birth.matches(other.birth, precision: unit) ? 0 : 1,
      "mtime": modified.matches(other.modified, precision: unit) ? 0 : 1,
      "ctime": changed.matches(other.changed, precision: unit) ? 0 : 1,
    ])
    throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。")
  }
}

final class TransferFD {
  let raw: Int32
  init(_ raw: Int32) throws { guard raw >= 0 else { throw VerifiedTransfer.posix() }; self.raw = raw }
  deinit { Darwin.close(raw) }
  var stamp: TransferStamp { get throws { var value = stat(); guard fstat(raw, &value) == 0 else { throw VerifiedTransfer.posix() }; return TransferStamp(value, precision: try AppleDoubleCompanion.usesSidecars(raw) ? 100 : 1) } }
  func stamp(usesSidecars: Bool) throws -> TransferStamp {
    var value = stat()
    guard fstat(raw, &value) == 0 else { throw VerifiedTransfer.posix() }
    return TransferStamp(value, precision: usesSidecars ? 100 : 1)
  }
}

final class TransferAnchor {
  let url: URL
  let fd: TransferFD
  let usesSidecars: Bool
  let fsName: String
  let original: TransferStamp
  init(_ url: URL) throws {
    self.url = url.resolvingSymlinksInPath().standardizedFileURL
    fd = try TransferFD(open(self.url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
    var filesystem = statfs()
    guard fstatfs(fd.raw, &filesystem) == 0 else { throw VerifiedTransfer.posix() }
    let name = withUnsafePointer(to: &filesystem.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) } }
    fsName = name
    let sidecars = (name == "smbfs")
    usesSidecars = sidecars
    original = PerfConfig.o6UIAndTransferTightening ? try fd.stamp(usesSidecars: sidecars) : try fd.stamp
  }
  var recoveryURL: URL {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    return buffer.withUnsafeMutableBufferPointer { pointer in
      fcntl(fd.raw, F_GETPATH, pointer.baseAddress!) == 0 ? URL(fileURLWithPath: String(cString: pointer.baseAddress!)) : url
    }
  }
  func validate() throws {
    var info = stat()
    let fdStamp = PerfConfig.o6UIAndTransferTightening ? try fd.stamp(usesSidecars: usesSidecars) : try fd.stamp
    guard lstat(url.path, &info) == 0, original.sameObject(TransferStamp(info, precision: original.precision)), original.sameObject(fdStamp) else { throw VerifiedTransfer.failure("文件夹已发生变化，已停止操作。") }
  }
  func entry(_ name: String) throws -> TransferStamp {
    var info = stat()
    guard fstatat(fd.raw, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw VerifiedTransfer.posix() }
    return TransferStamp(info, precision: original.precision)
  }
  /// Single-syscall stat + extended ACL presence check via getattrlistat(2), with conservative fstatat fallback.
  func entryWithExtendedSecurity(_ name: String) throws -> (stamp: TransferStamp, hasExtendedSecurity: Bool) {
    if !usesSidecars {
      var list = attrlist()
      list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
      var cmn: attrgroup_t = 0
      cmn |= attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
      cmn |= attrgroup_t(ATTR_CMN_DEVID)
      cmn |= attrgroup_t(ATTR_CMN_OBJTYPE)
      cmn |= attrgroup_t(ATTR_CMN_CRTIME)
      cmn |= attrgroup_t(ATTR_CMN_MODTIME)
      cmn |= attrgroup_t(ATTR_CMN_CHGTIME)
      cmn |= attrgroup_t(ATTR_CMN_ACCESSMASK)
      cmn |= attrgroup_t(ATTR_CMN_EXTENDED_SECURITY)
      cmn |= attrgroup_t(ATTR_CMN_FILEID)
      list.commonattr = cmn
      list.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)

      let reqCommon: attrgroup_t = attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE)
        | attrgroup_t(ATTR_CMN_CRTIME) | attrgroup_t(ATTR_CMN_MODTIME)
        | attrgroup_t(ATTR_CMN_CHGTIME) | attrgroup_t(ATTR_CMN_ACCESSMASK) | attrgroup_t(ATTR_CMN_FILEID)
      var buf = [UInt8](repeating: 0, count: 4096)
      let rc = buf.withUnsafeMutableBytes { ptr in
        getattrlistat(fd.raw, name, &list, ptr.baseAddress!, ptr.count, UInt(FSOPT_NOFOLLOW))
      }
      if rc == 0 {
        let parsed: (TransferStamp, Bool)? = buf.withUnsafeBytes { raw in
          var cur = 4
          let ret = raw.loadUnaligned(fromByteOffset: cur, as: attribute_set_t.self)
          cur += MemoryLayout<attribute_set_t>.size
          guard (ret.commonattr & reqCommon) == reqCommon else { return nil }
          let dev = raw.loadUnaligned(fromByteOffset: cur, as: dev_t.self); cur += MemoryLayout<dev_t>.size
          let objType = raw.loadUnaligned(fromByteOffset: cur, as: fsobj_type_t.self); cur += MemoryLayout<fsobj_type_t>.size
          let expectedType: mode_t
          switch objType {
          case UInt32(VREG.rawValue): expectedType = S_IFREG
          case UInt32(VDIR.rawValue): expectedType = S_IFDIR
          case UInt32(VLNK.rawValue): expectedType = S_IFLNK
          default: return nil
          }
          let cr = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let mod = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let chg = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let accessMask = raw.loadUnaligned(fromByteOffset: cur, as: UInt32.self); cur += MemoryLayout<UInt32>.size
          var hasExtSec = false
          if (ret.commonattr & attrgroup_t(ATTR_CMN_EXTENDED_SECURITY)) != 0 {
            let ref = raw.loadUnaligned(fromByteOffset: cur, as: attrreference_t.self)
            hasExtSec = ref.attr_length > 0
            cur += MemoryLayout<attrreference_t>.size
          }
          let ino = raw.loadUnaligned(fromByteOffset: cur, as: UInt64.self); cur += MemoryLayout<UInt64>.size
          var size: off_t = 0
          if expectedType == S_IFREG {
            guard (ret.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH)) != 0 else { return nil }
            size = raw.loadUnaligned(fromByteOffset: cur, as: off_t.self)
          }
          let rawMode = mode_t(accessMask & 0xffff)
          let mode: mode_t = (rawMode & S_IFMT) == expectedType ? rawMode : (rawMode & 0o7777) | expectedType
          let stamp = TransferStamp(
            device: dev, inode: ino, type: expectedType, mode: mode, size: size,
            birth: TransferMoment(cr), modified: TransferMoment(mod), changed: TransferMoment(chg),
            precision: 1
          )
          return (stamp, hasExtSec)
        }
        if let parsed { return parsed }
      } else if errno == ENOENT {
        throw VerifiedTransfer.posix(ENOENT)
      }
    }
    return (try entry(name), true)
  }
  func requireAbsent(_ name: String) throws {
    var info = stat()
    if fstatat(fd.raw, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { throw VerifiedTransfer.posix(EEXIST) }
    guard errno == ENOENT else { throw VerifiedTransfer.posix() }
  }
}

private struct TransferNode {
  let relative: String
  let stamp: TransferStamp
  let link: String?
  var companion: TransferStamp? = nil
  var hasExtendedSecurity: Bool = true
}

/// Reads and cleanup walk open directory descriptors and never follow a tree's symlinks.
private struct TransferTree {
  let parent: TransferAnchor
  let name: String
  var url: URL { parent.url.appendingPathComponent(name) }

  static func names(_ directory: Int32) throws -> [String] {
    let duplicate = dup(directory)
    guard duplicate >= 0 else { throw VerifiedTransfer.posix() }
    guard let stream = fdopendir(duplicate) else { Darwin.close(duplicate); throw VerifiedTransfer.posix() }
    defer { closedir(stream) }
    rewinddir(stream)
    var names: [String] = []
    errno = 0
    while let entry = readdir(stream) {
      let value = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(validatingUTF8: $0) }
      }
      guard let value else { throw VerifiedTransfer.failure("文件名无法读取，已停止操作。") }
      if value != "." && value != ".." { names.append(value) }
      errno = 0
    }
    guard errno == 0 else { throw VerifiedTransfer.posix() }
    return names.sorted()
  }

  static func stamp(_ parent: Int32, _ name: String, knownUsesSidecars: Bool? = nil) throws -> TransferStamp {
    var value = stat()
    guard fstatat(parent, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else { throw VerifiedTransfer.posix() }
    let sidecars: Bool
    if PerfConfig.o6UIAndTransferTightening, let knownUsesSidecars { sidecars = knownUsesSidecars }
    else { sidecars = try AppleDoubleCompanion.usesSidecars(parent) }
    return TransferStamp(value, precision: sidecars ? 100 : 1)
  }

  private static func readLinkTarget(_ directory: Int32, _ name: String) throws -> String {
    if !PerfConfig.o6UIAndTransferTightening {
      var buffer = [CChar](repeating: 0, count: 1_048_576)
      let count = buffer.withUnsafeMutableBufferPointer { readlinkat(directory, name, $0.baseAddress!, $0.count) }
      guard count >= 0, count < buffer.count else { throw VerifiedTransfer.posix() }
      let bytes = buffer.prefix(count).map { UInt8(bitPattern: $0) }
      guard let link = String(bytes: bytes, encoding: .utf8) else { throw VerifiedTransfer.failure("文件名无法读取，已停止操作。") }
      return link
    }
    var capacity = 4096
    while capacity <= 1_048_576 {
      var buffer = [CChar](repeating: 0, count: capacity)
      let count = buffer.withUnsafeMutableBufferPointer { readlinkat(directory, name, $0.baseAddress!, $0.count) }
      guard count >= 0 else { throw VerifiedTransfer.posix() }
      if count < capacity {
        let link = buffer.prefix(count).withUnsafeBytes { String(decoding: $0, as: UTF8.self) }
        // Validate strict UTF-8
        let strict = buffer.prefix(count).map { UInt8(bitPattern: $0) }
        guard String(bytes: strict, encoding: .utf8) != nil else { throw VerifiedTransfer.failure("文件名无法读取，已停止操作。") }
        return link
      }
      capacity *= 4
    }
    throw VerifiedTransfer.posix(ENAMETOOLONG)
  }

  private struct BulkEntry {
    let name: String
    let stamp: TransferStamp
    let hasExtendedSecurity: Bool
  }

  /// Bulk-read direct children of an open local directory FD via getattrlistbulk(2).
  /// Returns `nil` when the filesystem does not support required attributes (triggering clean fallback).
  private static func bulkReadDirectory(_ directory: Int32) throws -> [BulkEntry]? {
    var list = attrlist()
    list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    var cmn: attrgroup_t = 0
    cmn |= attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
    cmn |= attrgroup_t(ATTR_CMN_NAME)
    cmn |= attrgroup_t(ATTR_CMN_DEVID)
    cmn |= attrgroup_t(ATTR_CMN_OBJTYPE)
    cmn |= attrgroup_t(ATTR_CMN_CRTIME)
    cmn |= attrgroup_t(ATTR_CMN_MODTIME)
    cmn |= attrgroup_t(ATTR_CMN_CHGTIME)
    cmn |= attrgroup_t(ATTR_CMN_ACCESSMASK)
    cmn |= attrgroup_t(ATTR_CMN_EXTENDED_SECURITY)
    cmn |= attrgroup_t(ATTR_CMN_FILEID)
    list.commonattr = cmn
    list.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)

    let reqCommon: attrgroup_t = attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_DEVID)
      | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_CRTIME) | attrgroup_t(ATTR_CMN_MODTIME)
      | attrgroup_t(ATTR_CMN_CHGTIME) | attrgroup_t(ATTR_CMN_ACCESSMASK) | attrgroup_t(ATTR_CMN_FILEID)

    var buffer = [UInt8](repeating: 0, count: 128 * 1024)
    var entries: [BulkEntry] = []

    while true {
      let count = buffer.withUnsafeMutableBytes { ptr in
        getattrlistbulk(directory, &list, ptr.baseAddress!, ptr.count, 0)
      }
      if count < 0 {
        let code = errno
        if code == ENOTSUP || code == EINVAL { return nil }
        throw VerifiedTransfer.posix(code)
      }
      if count == 0 { break }

      var fallback = false
      var parseError: Error? = nil
      buffer.withUnsafeBytes { raw in
        var offset = 0
        for _ in 0..<Int(count) {
          let recLen = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
          var cur = offset + 4
          let ret = raw.loadUnaligned(fromByteOffset: cur, as: attribute_set_t.self)
          cur += MemoryLayout<attribute_set_t>.size

          if (ret.commonattr & reqCommon) != reqCommon {
            fallback = true
            break
          }

          let nameRef = raw.loadUnaligned(fromByteOffset: cur, as: attrreference_t.self)
          let nameStart = cur + Int(nameRef.attr_dataoffset)
          let namePtr = raw.baseAddress!.advanced(by: nameStart).assumingMemoryBound(to: CChar.self)
          guard let name = String(validatingUTF8: namePtr) else {
            parseError = VerifiedTransfer.failure("文件名无法读取，已停止操作。")
            break
          }
          cur += MemoryLayout<attrreference_t>.size

          let dev = raw.loadUnaligned(fromByteOffset: cur, as: dev_t.self); cur += MemoryLayout<dev_t>.size
          let objType = raw.loadUnaligned(fromByteOffset: cur, as: fsobj_type_t.self); cur += MemoryLayout<fsobj_type_t>.size
          let cr = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let mod = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let chg = raw.loadUnaligned(fromByteOffset: cur, as: timespec.self); cur += MemoryLayout<timespec>.size
          let accessMask = raw.loadUnaligned(fromByteOffset: cur, as: UInt32.self); cur += MemoryLayout<UInt32>.size

          var hasExtSec = false
          if (ret.commonattr & attrgroup_t(ATTR_CMN_EXTENDED_SECURITY)) != 0 {
            let secRef = raw.loadUnaligned(fromByteOffset: cur, as: attrreference_t.self)
            hasExtSec = secRef.attr_length > 0
            cur += MemoryLayout<attrreference_t>.size
          }

          let ino = raw.loadUnaligned(fromByteOffset: cur, as: UInt64.self); cur += MemoryLayout<UInt64>.size
          var size: off_t = 0
          if (ret.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH)) != 0 {
            size = raw.loadUnaligned(fromByteOffset: cur, as: off_t.self)
            cur += MemoryLayout<off_t>.size
          }

          if name != "." && name != ".." {
            let expectedType: mode_t
            switch objType {
            case UInt32(VREG.rawValue): expectedType = S_IFREG
            case UInt32(VDIR.rawValue): expectedType = S_IFDIR
            case UInt32(VLNK.rawValue): expectedType = S_IFLNK
            default:
              parseError = VerifiedTransfer.failure("不支持安全传输此文件类型。")
              return
            }
            if expectedType == S_IFREG && (ret.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH)) == 0 {
              fallback = true
              return
            }
            let rawMode = mode_t(accessMask & 0xffff)
            let mode: mode_t = (rawMode & S_IFMT) == expectedType ? rawMode : (rawMode & 0o7777) | expectedType
            let stamp = TransferStamp(
              device: dev, inode: ino, type: expectedType, mode: mode, size: size,
              birth: TransferMoment(cr), modified: TransferMoment(mod), changed: TransferMoment(chg),
              precision: 1
            )
            entries.append(BulkEntry(name: name, stamp: stamp, hasExtendedSecurity: hasExtSec))
          }
          offset += recLen
        }
      }
      if let parseError { throw parseError }
      if fallback { return nil }
    }
    entries.sort { $0.name < $1.name }
    return entries
  }

  func capture(control: FileTransferControl? = nil) throws -> [TransferNode] {
    try parent.validate()
    var nodes: [TransferNode] = []
    let sidecars = parent.usesSidecars
    let useFast = PerfConfig.o6UIAndTransferTightening
    let useBulk = PerfConfig.o7BatchTransferAndTrash && !sidecars

    if useBulk {
      try control?.check()
      let (rootStamp, rootExtSec) = try parent.entryWithExtendedSecurity(name)
      let rootDevice = rootStamp.device
      guard [S_IFREG, S_IFDIR, S_IFLNK].contains(rootStamp.type) else {
        throw VerifiedTransfer.failure("不支持安全传输此文件类型。")
      }

      func walkFallback(_ directory: Int32, _ entryName: String, _ relative: String, _ depth: Int) throws {
        try control?.check()
        guard depth < 512 else { throw VerifiedTransfer.failure("文件夹层级过深，已停止操作。") }
        var before = try Self.stamp(directory, entryName, knownUsesSidecars: false)
        guard before.device == rootDevice else { throw VerifiedTransfer.failure("文件夹包含其他磁盘，已停止操作。") }
        guard [S_IFREG, S_IFDIR, S_IFLNK].contains(before.type) else { throw VerifiedTransfer.failure("不支持安全传输此文件类型。") }
        let index = nodes.count
        if before.type == S_IFLNK {
          let link = try Self.readLinkTarget(directory, entryName)
          let file = try TransferFD(openat(directory, entryName, O_RDONLY | O_SYMLINK | O_CLOEXEC))
          let opened = try file.stamp(usesSidecars: false)
          guard before.device == opened.device, before.inode == opened.inode, before.type == opened.type else {
            throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。")
          }
          before = opened
          nodes.append(TransferNode(relative: relative, stamp: before, link: link, companion: nil, hasExtendedSecurity: true))
        } else if before.type == S_IFDIR {
          try walkDirectory(directory, entryName, relative, depth, initial: before, hasExtSec: true)
          return
        } else {
          nodes.append(TransferNode(relative: relative, stamp: before, link: nil, companion: nil, hasExtendedSecurity: true))
        }
        guard try nodes[index].stamp.unchanged(Self.stamp(directory, entryName, knownUsesSidecars: false)) else {
          throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。")
        }
      }

      func walkDirectory(_ directory: Int32, _ entryName: String, _ relative: String, _ depth: Int, initial: TransferStamp, hasExtSec: Bool) throws {
        try control?.check()
        guard depth < 512 else { throw VerifiedTransfer.failure("文件夹层级过深，已停止操作。") }
        guard initial.device == rootDevice else { throw VerifiedTransfer.failure("文件夹包含其他磁盘，已停止操作。") }
        let file = try TransferFD(openat(directory, entryName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | O_DIRECTORY))
        let opened = try file.stamp(usesSidecars: false)
        guard initial.device == opened.device, initial.inode == opened.inode, initial.type == opened.type else {
          throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。")
        }
        let dirIndex = nodes.count
        nodes.append(TransferNode(relative: relative, stamp: opened, link: nil, companion: nil, hasExtendedSecurity: hasExtSec))
        if let children = try Self.bulkReadDirectory(file.raw) {
          nodes.reserveCapacity(nodes.count + children.count)
          for child in children {
            try control?.check()
            guard depth + 1 < 512 else { throw VerifiedTransfer.failure("文件夹层级过深，已停止操作。") }
            guard child.stamp.device == rootDevice else { throw VerifiedTransfer.failure("文件夹包含其他磁盘，已停止操作。") }
            let childRel = relative.isEmpty ? child.name : relative + "/" + child.name
            if child.stamp.type == S_IFREG {
              nodes.append(TransferNode(relative: childRel, stamp: child.stamp, link: nil, companion: nil, hasExtendedSecurity: child.hasExtendedSecurity))
            } else if child.stamp.type == S_IFDIR {
              try walkDirectory(file.raw, child.name, childRel, depth + 1, initial: child.stamp, hasExtSec: child.hasExtendedSecurity)
            } else if child.stamp.type == S_IFLNK {
              try walkFallback(file.raw, child.name, childRel, depth + 1)
            } else {
              throw VerifiedTransfer.failure("不支持安全传输此文件类型。")
            }
          }
        } else {
          for child in try Self.names(file.raw) {
            try walkFallback(file.raw, child, relative.isEmpty ? child : relative + "/" + child, depth + 1)
          }
        }
        let afterOpen = try file.stamp(usesSidecars: false)
        guard opened.unchanged(afterOpen) else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
        guard try nodes[dirIndex].stamp.unchanged(Self.stamp(directory, entryName, knownUsesSidecars: false)) else {
          throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。")
        }
      }

      if rootStamp.type == S_IFREG {
        nodes.append(TransferNode(relative: "", stamp: rootStamp, link: nil, companion: nil, hasExtendedSecurity: rootExtSec))
      } else if rootStamp.type == S_IFDIR {
        try walkDirectory(parent.fd.raw, name, "", 0, initial: rootStamp, hasExtSec: rootExtSec)
      } else {
        try walkFallback(parent.fd.raw, name, "", 0)
      }
      try parent.validate()
      return nodes
    }

    let rootDevice = try parent.entry(name).device
    func walk(_ directory: Int32, _ name: String, _ relative: String, _ depth: Int) throws {
      try control?.check()
      guard depth < 512 else { throw VerifiedTransfer.failure("文件夹层级过深，已停止操作。") }
      var before = try Self.stamp(directory, name, knownUsesSidecars: useFast ? sidecars : nil)
      guard before.device == rootDevice else { throw VerifiedTransfer.failure("文件夹包含其他磁盘，已停止操作。") }
      guard [S_IFREG, S_IFDIR, S_IFLNK].contains(before.type) else { throw VerifiedTransfer.failure("不支持安全传输此文件类型。") }
      let index = nodes.count
      if before.type == S_IFLNK {
        let link = try Self.readLinkTarget(directory, name)
        let file = try TransferFD(openat(directory, name, O_RDONLY | O_SYMLINK | O_CLOEXEC))
        let opened = useFast ? try file.stamp(usesSidecars: sidecars) : try file.stamp
        guard before.device == opened.device, before.inode == opened.inode, before.type == opened.type else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
        before = opened
        nodes.append(TransferNode(relative: relative, stamp: before, link: link, companion: try AppleDoubleCompanion.stamp(in: directory, primary: name, knownUsesSidecars: useFast ? sidecars : nil)))
      } else {
        let flags = O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | (before.type == S_IFDIR ? O_DIRECTORY : 0)
        let file = try TransferFD(openat(directory, name, flags))
        // Opening an SMB entry refreshes attributes which lstat may still have cached
        // from before the writer closed. Establish the snapshot from the held object.
        let opened = useFast ? try file.stamp(usesSidecars: sidecars) : try file.stamp
        guard before.device == opened.device, before.inode == opened.inode, before.type == opened.type else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
        before = opened
        nodes.append(TransferNode(relative: relative, stamp: before, link: nil, companion: try AppleDoubleCompanion.stamp(in: directory, primary: name, knownUsesSidecars: useFast ? sidecars : nil)))
        if before.type == S_IFDIR {
          for child in try Self.names(file.raw) where try !AppleDoubleCompanion.isMetadata(child, in: file.raw, knownUsesSidecars: useFast ? sidecars : nil) { try walk(file.raw, child, relative.isEmpty ? child : relative + "/" + child, depth + 1) }
        }
        let afterOpen = useFast ? try file.stamp(usesSidecars: sidecars) : try file.stamp
        guard before.unchanged(afterOpen) else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
      }
      guard try nodes[index].stamp.unchanged(Self.stamp(directory, name, knownUsesSidecars: useFast ? sidecars : nil)) else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
    }
    try walk(parent.fd.raw, name, "", 0)
    try parent.validate()
    return nodes
  }

  func withParent<T>(_ relative: String, expected: [String: TransferNode], _ body: (Int32, String) throws -> T) throws -> T {
    try parent.validate()
    let components = relative.isEmpty ? [name] : [name] + relative.split(separator: "/").map(String.init)
    var directory = parent.fd.raw
    let sidecars = parent.usesSidecars
    let useFast = PerfConfig.o6UIAndTransferTightening
    var held: [TransferFD] = []
    for (index, component) in components.dropLast().enumerated() {
      let key = index == 0 ? "" : components[1...index].joined(separator: "/")
      guard let node = expected[key], try node.stamp.sameObject(Self.stamp(directory, component, knownUsesSidecars: useFast ? sidecars : nil)) else { throw VerifiedTransfer.failure("文件夹已发生变化，已停止操作。") }
      let next = try TransferFD(openat(directory, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
      let nextStamp = useFast ? try next.stamp(usesSidecars: sidecars) : try next.stamp
      guard node.stamp.sameObject(nextStamp) else { throw VerifiedTransfer.failure("文件夹已发生变化，已停止操作。") }
      held.append(next); directory = next.raw
    }
    return try withExtendedLifetime(held) { try body(directory, components.last!) }
  }

  /// Keep a bounded working set per tree. Workers retain the returned handle
  /// through their last syscall, even if another worker evicts it.
  private final class DirectoryCache {
    private let tree: TransferTree
    private let lock = NSLock()
    private var directories: [String: TransferFD] = [:]
    private let capacity: Int

    init(_ tree: TransferTree) throws {
      try tree.parent.validate()
      self.tree = tree
      var limit = rlimit()
      let soft = getrlimit(RLIMIT_NOFILE, &limit) == 0 ? limit.rlim_cur : 256
      capacity = Int(min(64, soft / 8))
    }

    func parent(of relative: String, expected: [String: TransferNode]) throws -> (TransferFD, String) {
      // The tree itself lives in the anchor. All other keys are real paths,
      // including the empty string for children of the tree root.
      if relative.isEmpty { return (tree.parent.fd, tree.name) }
      let key: String, leaf: String
      if let slash = relative.lastIndex(of: "/") {
        key = String(relative[..<slash])
        leaf = String(relative[relative.index(after: slash)...])
      } else {
        key = ""
        leaf = relative
      }
      lock.lock()
      defer { lock.unlock() }
      if let cached = directories[key] { return (cached, leaf) }
      if directories.count >= capacity { directories.removeAll(keepingCapacity: true) }
      guard let node = expected[key], node.stamp.type == S_IFDIR else {
        throw VerifiedTransfer.failure("文件夹已发生变化，已停止操作。")
      }
      let handle = try tree.withParent(key, expected: expected) { fd, name -> TransferFD in
        let opened = try TransferFD(openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        guard try node.stamp.sameObject(opened.stamp(usesSidecars: tree.parent.usesSidecars)) else {
          throw VerifiedTransfer.failure("文件夹已发生变化，已停止操作。")
        }
        return opened
      }
      if capacity > 0 { directories[key] = handle }
      return (handle, leaf)
    }
  }

  func restore(_ source: [TransferNode], from tree: TransferTree, target: [TransferNode], hooks: TransferHooks, updated: ((TransferNode) -> Void)? = nil) throws {
    let index = Dictionary(uniqueKeysWithValues: target.map { ($0.relative, $0) })
    let sourceIndex = Dictionary(uniqueKeysWithValues: source.map { ($0.relative, $0) })
    let useFast = PerfConfig.o6UIAndTransferTightening && hooks.checkpoint == nil
    let targetDirs = useFast ? try DirectoryCache(self) : nil
    let sourceDirs = useFast ? try DirectoryCache(tree) : nil
    let destSidecars = parent.usesSidecars
    let srcSidecars = tree.parent.usesSidecars

    for node in source.reversed() {
      try hooks.control?.check()
      guard let original = index[node.relative] else { throw VerifiedTransfer.failure("文件内容校验失败，来源已保留。") }
      func restoreIn(targetParent: Int32, targetName: String, sourceParent: Int32, sourceName: String) throws {
        // O7b: On local non-SMB filesystems where copyfile(CLONE|STAT) already preserved exact
        // nanosecond dates and kernel confirmed zero extended ACLs, skip redundant openat/fsetattrlist/acl_get_fd_np
        // while keeping unchanged-target, unchanged-source, and read-only mode checks intact.
        if PerfConfig.o7BatchTransferAndTrash && useFast && !destSidecars && !srcSidecars
            && hooks.restoreDates == nil && !node.hasExtendedSecurity
            && original.stamp.birth == node.stamp.birth && original.stamp.modified == node.stamp.modified {
          let tStamp = try Self.stamp(targetParent, targetName, knownUsesSidecars: false)
          try original.stamp.requireUnchanged(tStamp, control: hooks.control, stage: "properties.target_changed")
          let sStamp = try Self.stamp(sourceParent, sourceName, knownUsesSidecars: false)
          try node.stamp.requireUnchanged(sStamp, control: hooks.control, stage: "properties.source_changed")
          if node.stamp.type != S_IFLNK, node.stamp.mode & 0o222 == 0, tStamp.mode & 0o222 != 0 {
            throw VerifiedTransfer.failure("无法保留只读权限，来源已保留。")
          }
          return
        }
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | (node.stamp.type == S_IFLNK ? O_SYMLINK : O_NOFOLLOW)
        let file = try TransferFD(openat(targetParent, targetName, flags))
        let fileStamp = useFast ? try file.stamp(usesSidecars: destSidecars) : try file.stamp
        try original.stamp.requireUnchanged(fileStamp, control: hooks.control, stage: "properties.target_changed")
        defer {
          if let stamp = useFast ? (try? file.stamp(usesSidecars: destSidecars)) : (try? file.stamp) {
            updated?(TransferNode(relative: node.relative, stamp: stamp, link: original.link, companion: try? AppleDoubleCompanion.stamp(in: targetParent, primary: targetName, knownUsesSidecars: useFast ? destSidecars : nil), hasExtendedSecurity: node.hasExtendedSecurity))
          }
        }
        if let restore = hooks.restoreDates { try restore(file.raw, node.stamp) }
        else { try VerifiedTransfer.restoreDates(file.raw, node.stamp) }
        let from = try TransferFD(openat(sourceParent, sourceName, flags))
        let fromStamp = useFast ? try from.stamp(usesSidecars: srcSidecars) : try from.stamp
        try node.stamp.requireUnchanged(fromStamp, control: hooks.control, stage: "properties.source_changed")
        if node.stamp.type != S_IFLNK, node.stamp.mode & 0o222 == 0 {
          let afterMode = useFast ? try file.stamp(usesSidecars: destSidecars).mode : try file.stamp.mode
          if afterMode & 0o222 != 0 { throw VerifiedTransfer.failure("无法保留只读权限，来源已保留。") }
        }
        if let expected = try NativeTransferCopy.explicitACL(from.raw), try NativeTransferCopy.explicitACL(file.raw) != expected {
          throw VerifiedTransfer.failure("目标校验失败，来源已保留。")
        }
      }

      if let targetDirs, let sourceDirs {
        let (to, tLeaf) = try targetDirs.parent(of: node.relative, expected: index)
        let (from, sLeaf) = try sourceDirs.parent(of: node.relative, expected: sourceIndex)
        try withExtendedLifetime((to, from)) {
          try restoreIn(targetParent: to.raw, targetName: tLeaf, sourceParent: from.raw, sourceName: sLeaf)
        }
      } else {
        try withParent(node.relative, expected: index) { tParent, tName in
          try tree.withParent(node.relative, expected: sourceIndex) { sParent, sName in
            try restoreIn(targetParent: tParent, targetName: tName, sourceParent: sParent, sourceName: sName)
          }
        }
      }
    }
  }

  /// Compatibility path: reserve each entry atomically, then copy through held descriptors.
  /// No check-then-rename overwrite window and no second pass over file contents.
  func copyReserved(_ source: TransferTree, nodes: [TransferNode], hooks: TransferHooks, moving: Bool, owned: inout [String: TransferNode]) throws -> Bool {
    let sourceIndex = Dictionary(uniqueKeysWithValues: nodes.map { ($0.relative, $0) })
    let useFast = PerfConfig.o6UIAndTransferTightening && hooks.checkpoint == nil && hooks.nativeCopy.descriptorCopy == nil
    let destSidecars = parent.usesSidecars
    let srcSidecars = source.parent.usesSidecars
    var lost = false

    if useFast {
      let destDirFDs = try DirectoryCache(self)
      for node in nodes {
        try hooks.control?.check()
        let (directory, leaf) = try destDirFDs.parent(of: node.relative, expected: owned)
        defer { withExtendedLifetime(directory) {} }
        let dirFD = directory.raw
        if destSidecars {
          var companionInfo = stat()
          guard fstatat(dirFD, "._" + leaf, &companionInfo, AT_SYMLINK_NOFOLLOW) != 0 else { throw VerifiedTransfer.posix(EEXIST) }
          guard errno == ENOENT else { throw VerifiedTransfer.posix() }
        }
        let file: TransferFD
        if node.stamp.type == S_IFDIR {
          guard mkdirat(dirFD, leaf, 0o700) == 0 else { throw VerifiedTransfer.posix() }
          file = try TransferFD(openat(dirFD, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        } else if node.stamp.type == S_IFLNK {
          guard let link = node.link, symlinkat(link, dirFD, leaf) == 0 else { throw VerifiedTransfer.posix() }
          file = try TransferFD(openat(dirFD, leaf, O_RDWR | O_SYMLINK | O_CLOEXEC))
        } else {
          file = try TransferFD(openat(dirFD, leaf, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600))
        }
        owned[node.relative] = TransferNode(relative: node.relative, stamp: try file.stamp(usesSidecars: destSidecars), link: node.link, companion: try AppleDoubleCompanion.stamp(in: dirFD, primary: leaf, knownUsesSidecars: destSidecars))
      }

      let sourceDirFDs = try DirectoryCache(source)
      let regularNodes = nodes.filter { $0.stamp.type == S_IFREG }
      let nonRegularNodes = nodes.reversed().filter { $0.stamp.type != S_IFREG }

      // Bounded concurrent descriptor copy for independent regular files
      if regularNodes.count >= 8 && hooks.control?.serverSideCopy == nil {
        let stateLock = NSLock()
        var firstError: Error? = nil
        var anyLost = false
        var updatedNodes: [(String, TransferNode)] = []
        updatedNodes.reserveCapacity(regularNodes.count)
        let ownedSnapshot = owned
        let workers = min(4, regularNodes.count)
        var nextIdx = 0

        DispatchQueue.concurrentPerform(iterations: workers) { _ in
          while true {
            stateLock.lock()
            if firstError != nil || nextIdx >= regularNodes.count {
              stateLock.unlock()
              return
            }
            let node = regularNodes[nextIdx]
            nextIdx += 1
            stateLock.unlock()

            do {
              try hooks.control?.check()
              let (sHandle, sLeaf) = try sourceDirFDs.parent(of: node.relative, expected: sourceIndex)
              defer { withExtendedLifetime(sHandle) {} }
              let sDir = sHandle.raw
              let from = try TransferFD(openat(sDir, sLeaf, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW))
              try node.stamp.requireUnchanged(from.stamp(usesSidecars: srcSidecars), control: hooks.control, stage: "copy.source_changed")
              let (dHandle, dLeaf) = try destDirFDs.parent(of: node.relative, expected: ownedSnapshot)
              defer { withExtendedLifetime(dHandle) {} }
              let dDir = dHandle.raw
              let to = try TransferFD(openat(dDir, dLeaf, O_RDWR | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW))
              guard let expected = ownedSnapshot[node.relative], try expected.stamp.sameObject(to.stamp(usesSidecars: destSidecars)) else {
                throw VerifiedTransfer.posix(ESTALE)
              }
              let fromURL = node.relative.isEmpty ? source.url : source.url.appendingPathComponent(node.relative)
              let toURL = node.relative.isEmpty ? url : url.appendingPathComponent(node.relative)
              let fileLost = try NativeTransferCopy.copyDescriptors(from.raw, to: to.raw, sourceURL: fromURL, destinationURL: toURL, total: node.stamp.size, control: hooks.control, moving: moving, link: false, hooks: hooks.nativeCopy)
              let newStamp = try to.stamp(usesSidecars: destSidecars)
              let newComp = try AppleDoubleCompanion.stamp(in: dDir, primary: dLeaf, knownUsesSidecars: destSidecars)
              stateLock.lock()
              if fileLost { anyLost = true }
              updatedNodes.append((node.relative, TransferNode(relative: node.relative, stamp: newStamp, link: nil, companion: newComp)))
              stateLock.unlock()
            } catch {
              stateLock.lock()
              if firstError == nil { firstError = error }
              stateLock.unlock()
              return
            }
          }
        }
        for (rel, updated) in updatedNodes { owned[rel] = updated }
        if anyLost { lost = true }
        if let firstError { throw firstError }
      } else {
        for node in regularNodes {
          try hooks.control?.check()
          let (sHandle, sLeaf) = try sourceDirFDs.parent(of: node.relative, expected: sourceIndex)
          defer { withExtendedLifetime(sHandle) {} }
          let sDir = sHandle.raw
          let from = try TransferFD(openat(sDir, sLeaf, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW))
          try node.stamp.requireUnchanged(from.stamp(usesSidecars: srcSidecars), control: hooks.control, stage: "copy.source_changed")
          let (dHandle, dLeaf) = try destDirFDs.parent(of: node.relative, expected: owned)
          defer { withExtendedLifetime(dHandle) {} }
          let dDir = dHandle.raw
          let to = try TransferFD(openat(dDir, dLeaf, O_RDWR | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW))
          guard let expected = owned[node.relative], try expected.stamp.sameObject(to.stamp(usesSidecars: destSidecars)) else { throw VerifiedTransfer.posix(ESTALE) }
          defer { if let stamp = try? to.stamp(usesSidecars: destSidecars) { owned[node.relative] = TransferNode(relative: node.relative, stamp: stamp, link: nil, companion: try? AppleDoubleCompanion.stamp(in: dDir, primary: dLeaf, knownUsesSidecars: destSidecars)) } }
          let fromURL = node.relative.isEmpty ? source.url : source.url.appendingPathComponent(node.relative)
          let toURL = node.relative.isEmpty ? url : url.appendingPathComponent(node.relative)
          if try NativeTransferCopy.copyDescriptors(from.raw, to: to.raw, sourceURL: fromURL, destinationURL: toURL, total: node.stamp.size, control: hooks.control, moving: moving, link: false, hooks: hooks.nativeCopy) { lost = true }
        }
      }

      // Apply symlink & directory metadata bottom-up after all regular files are written
      for node in nonRegularNodes {
        try hooks.control?.check()
        let (sHandle, sLeaf) = try sourceDirFDs.parent(of: node.relative, expected: sourceIndex)
        defer { withExtendedLifetime(sHandle) {} }
        let sDir = sHandle.raw
        let from = try TransferFD(openat(sDir, sLeaf, O_RDONLY | O_CLOEXEC | O_NONBLOCK | (node.stamp.type == S_IFLNK ? O_SYMLINK : O_NOFOLLOW)))
        try node.stamp.requireUnchanged(from.stamp(usesSidecars: srcSidecars), control: hooks.control, stage: "copy.source_changed")
        let (dHandle, dLeaf) = try destDirFDs.parent(of: node.relative, expected: owned)
        defer { withExtendedLifetime(dHandle) {} }
        let dDir = dHandle.raw
        let to = try TransferFD(openat(dDir, dLeaf, O_CLOEXEC | O_NONBLOCK | (node.stamp.type == S_IFDIR ? O_RDONLY | O_DIRECTORY | O_NOFOLLOW : O_RDWR | O_SYMLINK)))
        guard let expected = owned[node.relative], try expected.stamp.sameObject(to.stamp(usesSidecars: destSidecars)) else { throw VerifiedTransfer.posix(ESTALE) }
        defer { if let stamp = try? to.stamp(usesSidecars: destSidecars) { owned[node.relative] = TransferNode(relative: node.relative, stamp: stamp, link: node.link, companion: try? AppleDoubleCompanion.stamp(in: dDir, primary: dLeaf, knownUsesSidecars: destSidecars)) } }
        let fromURL = node.relative.isEmpty ? source.url : source.url.appendingPathComponent(node.relative)
        let toURL = node.relative.isEmpty ? url : url.appendingPathComponent(node.relative)
        if try NativeTransferCopy.copyDescriptors(from.raw, to: to.raw, sourceURL: fromURL, destinationURL: toURL, total: 0, control: hooks.control, moving: moving, link: node.stamp.type == S_IFLNK, hooks: hooks.nativeCopy) { lost = true }
      }
      return lost
    }

    for node in nodes {
      try hooks.control?.check()
      try withParent(node.relative, expected: owned) { directory, name in
        if try AppleDoubleCompanion.usesSidecars(directory) {
          var companionInfo = stat()
          guard fstatat(directory, "._" + name, &companionInfo, AT_SYMLINK_NOFOLLOW) != 0 else { throw VerifiedTransfer.posix(EEXIST) }
          guard errno == ENOENT else { throw VerifiedTransfer.posix() }
        }
        let file: TransferFD
        if node.stamp.type == S_IFDIR {
          guard mkdirat(directory, name, 0o700) == 0 else { throw VerifiedTransfer.posix() }
          file = try TransferFD(openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        } else if node.stamp.type == S_IFLNK {
          guard let link = node.link, symlinkat(link, directory, name) == 0 else { throw VerifiedTransfer.posix() }
          file = try TransferFD(openat(directory, name, O_RDWR | O_SYMLINK | O_CLOEXEC))
        } else {
          file = try TransferFD(openat(directory, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600))
        }
        owned[node.relative] = TransferNode(relative: node.relative, stamp: try file.stamp, link: node.link, companion: try AppleDoubleCompanion.stamp(in: directory, primary: name))
      }
    }
    // Directory permissions and metadata are applied after their children are written.
    for node in nodes.reversed() {
      try hooks.control?.check()
      try source.withParent(node.relative, expected: sourceIndex) { directory, name in
        let from = try TransferFD(openat(directory, name, O_RDONLY | O_CLOEXEC | O_NONBLOCK | (node.stamp.type == S_IFLNK ? O_SYMLINK : O_NOFOLLOW)))
        try node.stamp.requireUnchanged(from.stamp, control: hooks.control, stage: "copy.source_changed")
        try withParent(node.relative, expected: owned) { directory, name in
          let to = try TransferFD(openat(directory, name, O_CLOEXEC | O_NONBLOCK | (node.stamp.type == S_IFDIR ? O_RDONLY | O_DIRECTORY | O_NOFOLLOW : node.stamp.type == S_IFLNK ? O_RDWR | O_SYMLINK : O_RDWR | O_NOFOLLOW)))
          guard let expected = owned[node.relative], try expected.stamp.sameObject(to.stamp) else { throw VerifiedTransfer.posix(ESTALE) }
          defer { if let stamp = try? to.stamp { owned[node.relative] = TransferNode(relative: node.relative, stamp: stamp, link: node.link, companion: try? AppleDoubleCompanion.stamp(in: directory, primary: name)) } }
          let fromURL = node.relative.isEmpty ? source.url : source.url.appendingPathComponent(node.relative)
          let toURL = node.relative.isEmpty ? url : url.appendingPathComponent(node.relative)
          if try NativeTransferCopy.copyDescriptors(from.raw, to: to.raw, sourceURL: fromURL, destinationURL: toURL, total: node.stamp.type == S_IFREG ? node.stamp.size : 0, control: hooks.control, moving: moving, link: node.stamp.type == S_IFLNK, hooks: hooks.nativeCopy) { lost = true }
        }
      }
    }
    return lost
  }

  /// Remove only individually reserved entries. Unknown or changed children stop cleanup.
  func discardReserved(_ owned: [String: TransferNode]) throws {
    for node in owned.values.sorted(by: { $0.relative.split(separator: "/").count > $1.relative.split(separator: "/").count }) {
      try withParent(node.relative, expected: owned) { directory, name in
        let current = try Self.stamp(directory, name)
        guard node.stamp.sameObject(current), node.stamp.type == S_IFDIR || node.stamp.unchanged(current) else { throw VerifiedTransfer.posix(ESTALE) }
        guard unlinkat(directory, name, node.stamp.type == S_IFDIR ? AT_REMOVEDIR : 0) == 0 else { throw VerifiedTransfer.posix() }
        try AppleDoubleCompanion.remove(in: directory, primary: name, expected: node.companion)
        if try AppleDoubleCompanion.usesSidecars(directory) {
          var leftover = stat()
          if fstatat(directory, "._" + name, &leftover, AT_SYMLINK_NOFOLLOW) == 0 { throw VerifiedTransfer.posix(ESTALE) }
          guard errno == ENOENT else { throw VerifiedTransfer.posix() }
        }
      }
    }
  }

  func removeVerified(_ expected: [TransferNode], hooks: TransferHooks, destination: TransferTree, target: [TransferNode], removed: inout Int) throws {
    let index = Dictionary(uniqueKeysWithValues: expected.map { ($0.relative, $0) })
    let targetIndex = Dictionary(uniqueKeysWithValues: target.map { ($0.relative, $0) })
    var removedIdentities = Set<String>()
    for node in expected.reversed() {
      var entryRemoved = false
      while true {
        do {
          try hooks.control?.check()
          try hooks.checkpoint?(.beforeRemove, node.relative.isEmpty ? url : url.appendingPathComponent(node.relative), destination.url)
          try destination.withParent(node.relative, expected: targetIndex) { directory, name in
            guard let verified = targetIndex[node.relative], try verified.stamp.unchanged(Self.stamp(directory, name)) else { throw VerifiedTransfer.failure("目标校验失败，来源已保留。") }
          }
          try withParent(node.relative, expected: index) { directory, name in
            if !entryRemoved {
              let current = try Self.stamp(directory, name)
              guard node.stamp.sameObject(current), node.stamp.type == S_IFDIR || node.stamp.unchanged(current, ignoreChangeTime: removedIdentities.contains(node.stamp.identity)) else { throw VerifiedTransfer.failure("项目在传输期间发生变化，已停止操作。") }
              guard unlinkat(directory, name, node.stamp.type == S_IFDIR ? AT_REMOVEDIR : 0) == 0 else { throw VerifiedTransfer.posix() }
              entryRemoved = true; removed += 1; removedIdentities.insert(node.stamp.identity)
            } else {
              var occupant = stat()
              guard fstatat(directory, name, &occupant, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else { throw VerifiedTransfer.posix(ESTALE) }
            }
            try AppleDoubleCompanion.remove(in: directory, primary: name, expected: node.companion)
          }
          break
        } catch {
          if error is CancellationError { throw error }
          let problem = FileTransferProblem(source: url, destination: destination.url, message: error.localizedDescription, propertyLoss: false)
          switch hooks.control?.decide(problem) ?? .skip {
          case .retry: continue
          case .cancel: throw CancellationError()
          default: throw error
          }
        }
      }
    }
  }

  /// Only used inside this operation's owned private stage. Never follow symlinks.
  func discard() throws {
    try parent.validate()
    func walk(_ directory: Int32, _ name: String) throws {
      let before = try Self.stamp(directory, name)
      if before.type == S_IFDIR {
        let file = try TransferFD(openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        guard try before.sameObject(file.stamp), fchmod(file.raw, before.mode | 0o700) == 0 else { throw VerifiedTransfer.posix(ESTALE) }
        for child in try Self.names(file.raw) { try walk(file.raw, child) }
      }
      let companion = try AppleDoubleCompanion.stamp(in: directory, primary: name)
      guard try before.sameObject(Self.stamp(directory, name)), unlinkat(directory, name, before.type == S_IFDIR ? AT_REMOVEDIR : 0) == 0 else { throw VerifiedTransfer.posix() }
      try AppleDoubleCompanion.remove(in: directory, primary: name, expected: companion)
    }
    try walk(parent.fd.raw, name)
  }

}

enum VerifiedTransfer {
  static func posix(_ code: Int32 = errno, function: String = #function, line: Int = #line) -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSDebugDescriptionErrorKey: "\(function):\(line)"])
  }
  static func failure(_ key: String) -> NSError { NSError(domain: "MacExplorer.Transfer", code: 1, userInfo: [NSLocalizedDescriptionKey: NL(key)]) }

  static func restoreDates(_ descriptor: Int32, _ stamp: TransferStamp) throws {
    var attributes = attrlist()
    attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    attributes.commonattr = attrgroup_t(ATTR_CMN_CRTIME | ATTR_CMN_MODTIME)
    var times = [stamp.birth.timespecValue, stamp.modified.timespecValue]
    let result = times.withUnsafeMutableBytes { fsetattrlist(descriptor, &attributes, $0.baseAddress!, $0.count, 0) }
    guard result == 0 else { throw failure("无法恢复文件日期，来源已保留。") }
  }

  private static func sameLayout(_ before: [TransferNode], _ after: [TransferNode]) -> Bool {
    before.count == after.count && zip(before, after).allSatisfy { a, b in
      a.relative == b.relative && a.stamp.type == b.stamp.type && a.link == b.link
        && (a.stamp.type != S_IFREG || a.stamp.size == b.stamp.size)
    }
  }
  private static func sourceUnchanged(_ before: [TransferNode], _ after: [TransferNode]) -> Bool {
    sameLayout(before, after) && zip(before, after).allSatisfy { a, b in
      guard a.stamp.unchanged(b.stamp) else { return false }
      // On APFS, literal ._ files are verified as ordinary tree entries, not SMB metadata.
      if a.stamp.precision != 100 { return true }
      switch (a.companion, b.companion) {
      case (nil, nil): return true
      case let (.some(a), .some(b)): return a.unchanged(b)
      default: return false
      }
    }
  }
  private static func datesMatch(_ source: [TransferNode], _ target: [TransferNode], filesystem: String) -> Bool {
    let birthUnit: Int64 = filesystem == "msdos" ? 10_000_000 : ["smbfs", "ntfs"].contains(filesystem) ? 100 : 1
    let modifiedUnit: Int64 = filesystem == "msdos" ? 2_000_000_000 : birthUnit == 100 ? 100 : 1
    func equal(_ a: TransferMoment, _ b: TransferMoment, unit: Int64) -> Bool {
      if unit > 1_000_000_000 { return Int(floor(Double(a.seconds) / 2)) == Int(floor(Double(b.seconds) / 2)) }
      return a.seconds == b.seconds && Int64(a.nanos) / unit == Int64(b.nanos) / unit
    }
    return sameLayout(source, target) && zip(source, target).allSatisfy {
      equal($0.stamp.birth, $1.stamp.birth, unit: birthUnit) && equal($0.stamp.modified, $1.stamp.modified, unit: modifiedUnit)
    }
  }
  private static func rename(_ source: TransferTree, _ destination: TransferTree, hooks: TransferHooks) throws {
    try source.parent.validate(); try destination.parent.validate(); try destination.parent.requireAbsent(destination.name)
    if let rename = hooks.exclusiveRename { try rename(source.url, destination.url); return }
    guard renameatx_np(source.parent.fd.raw, source.name, destination.parent.fd.raw, destination.name, UInt32(RENAME_EXCL)) == 0 else { throw posix() }
  }

  /// Test the actual primitive with an empty owned directory before copying any data.
  /// SMB can leave the volume-capability valid bit unset; unknown is not "supported".
  private static func canPublish(in stage: TransferAnchor, hooks: TransferHooks) throws -> Bool {
    guard mkdirat(stage.fd.raw, "rename-probe", 0o700) == 0 else { throw posix() }
    let from = TransferTree(parent: stage, name: "rename-probe")
    let to = TransferTree(parent: stage, name: "rename-probe-moved")
    do { try rename(from, to, hooks: hooks); try to.discard(); return true }
    catch {
      let code = error as NSError
      guard code.domain == NSPOSIXErrorDomain && [ENOTSUP, ENOSYS].contains(Int32(code.code)) else { throw error }
      try from.discard(); return false
    }
  }

  static func datesMatchSingle(_ source: TransferStamp, _ target: TransferStamp, filesystem: String) -> Bool {
    let birthUnit: Int64 = filesystem == "msdos" ? 10_000_000 : ["smbfs", "ntfs"].contains(filesystem) ? 100 : 1
    let modifiedUnit: Int64 = filesystem == "msdos" ? 2_000_000_000 : birthUnit == 100 ? 100 : 1
    func equal(_ a: TransferMoment, _ b: TransferMoment, unit: Int64) -> Bool {
      if unit > 1_000_000_000 { return Int(floor(Double(a.seconds) / 2)) == Int(floor(Double(b.seconds) / 2)) }
      return a.seconds == b.seconds && Int64(a.nanos) / unit == Int64(b.nanos) / unit
    }
    return equal(source.birth, target.birth, unit: birthUnit) && equal(source.modified, target.modified, unit: modifiedUnit)
  }

  /// Batch-scoped transfer state sharing validated parent/destination anchors, one staging
  /// directory, and a single publish-capability probe across thousands of loose files.
  final class BatchContext {
    let destinationURL: URL
    let destAnchor: TransferAnchor
    private let anchorLock = NSLock()
    private var sourceAnchors: [String: TransferAnchor] = [:]
    private let stageLock = NSLock()
    private var sharedStage: TransferAnchor?
    private var sharedStageDirect: Bool?
    private var payloadCounter: Int = 0
    private var retainStageForRecovery = false

    init(destinationURL: URL) throws {
      self.destinationURL = destinationURL
      self.destAnchor = try TransferAnchor(destinationURL)
    }

    func sourceAnchor(for parentURL: URL) throws -> TransferAnchor {
      let key = parentURL.path
      anchorLock.lock()
      if let cached = sourceAnchors[key] {
        anchorLock.unlock()
        return cached
      }
      anchorLock.unlock()
      let anchor = try TransferAnchor(parentURL)
      anchorLock.lock()
      if sourceAnchors.count >= 64 { sourceAnchors.removeAll(keepingCapacity: true) }
      sourceAnchors[key] = anchor
      anchorLock.unlock()
      return anchor
    }

    /// Lazily create ONE shared private staging directory and probe RENAME_EXCL ONCE per batch.
    func ensureSharedStage(hooks: TransferHooks) throws -> (stage: TransferAnchor, direct: Bool) {
      stageLock.lock()
      if let stage = sharedStage, let direct = sharedStageDirect {
        stageLock.unlock()
        return (stage, direct)
      }
      defer { stageLock.unlock() }
      if let stage = sharedStage, let direct = sharedStageDirect {
        return (stage, direct)
      }
      try destAnchor.validate()
      let stageName = ".mac-explorer-transfer-" + UUID().uuidString
      guard mkdirat(destAnchor.fd.raw, stageName, 0o700) == 0 else { throw VerifiedTransfer.posix() }
      let stage = try TransferAnchor(destAnchor.url.appendingPathComponent(stageName))
      let direct = try hooks.nativeCopy.synchronizedMetadata || destAnchor.usesSidecars
        || !FileTransferControl.measure(hooks.control, "publish.probe", phase: .preparing) { try VerifiedTransfer.canPublish(in: stage, hooks: hooks) }
      sharedStage = stage
      sharedStageDirect = direct
      return (stage, direct)
    }

    func nextPayloadName() -> String {
      stageLock.lock()
      payloadCounter += 1
      let id = payloadCounter
      stageLock.unlock()
      return "p-\(id)"
    }

    func markRecoveryRetained() {
      stageLock.lock()
      retainStageForRecovery = true
      stageLock.unlock()
    }

    func cleanup() {
      stageLock.lock()
      let stage = sharedStage
      let retain = retainStageForRecovery
      sharedStage = nil
      stageLock.unlock()
      guard let stage, !retain else { return }
      do {
        try stage.validate()
        try destAnchor.validate()
        guard try stage.original.sameObject(destAnchor.entry(stage.url.lastPathComponent)) else { return }
        _ = unlinkat(destAnchor.fd.raw, stage.url.lastPathComponent, AT_REMOVEDIR)
      } catch {
        // Leave stage untouched if non-empty or parent changed.
      }
    }
  }

  /// Verified single-regular-file local APFS/HFS+ copy reusing batch anchors and a shared staging directory.
  /// Preserves every verification gate (initial capture, exclusive staged copy, layout/date/readonly/ACL checks,
  /// pre-publish source & target verification, atomic RENAME_EXCL publish, post-publish verification, owned cleanup).
  static func performFastLooseFileCopy(
    sourceParent: TransferAnchor,
    sourceName: String,
    sourceURL: URL,
    expectedSource: TransferStamp,
    destAnchor: TransferAnchor,
    destName: String,
    destURL: URL,
    stage: TransferAnchor,
    payloadName: String,
    control: FileTransferControl?
  ) throws -> (item: FileTransferItem, destinationIdentity: String) {
    try control?.check()
    var copiedOwnedStamp: TransferStamp? = nil
    var published = false
    let payloadURL = stage.url.appendingPathComponent(payloadName)
    let fsName = destAnchor.fsName

    // A published file or a payload we cannot prove we own must never be
    // retried as an ordinary collision. Preserve it and report its location.
    func recoverAfterFailure() -> URL? {
      if published { return destAnchor.recoveryURL.appendingPathComponent(destName) }
      var info = stat()
      if fstatat(stage.fd.raw, payloadName, &info, AT_SYMLINK_NOFOLLOW) == 0 {
        if let owned = copiedOwnedStamp, owned.sameObject(TransferStamp(info)),
           unlinkat(stage.fd.raw, payloadName, 0) == 0 { return nil }
      } else if errno == ENOENT {
        return nil
      }
      return stage.recoveryURL.appendingPathComponent(payloadName)
    }

    do {
      let (before, hasExtSec) = try FileTransferControl.measure(control, "capture.source.initial", phase: .preparing) {
        try sourceParent.entryWithExtendedSecurity(sourceName)
      }
      guard before.type == S_IFREG, expectedSource.unchanged(before) else {
        throw failure("项目在传输期间发生变化，已停止操作。")
      }
      try destAnchor.requireAbsent(destName)

      // Bind both sides to the directories validated at preflight. Even a
      // transient rename of a parent must not redirect the bytes being copied.
      let from = try TransferFD(openat(sourceParent.fd.raw, sourceName, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW))
      try before.requireUnchanged(from.stamp(usesSidecars: false), control: control, stage: "copy.source_changed")
      var warning: String?
      try FileTransferControl.measure(control, "copy.entries", phase: .copying) {
        try control?.check()
        if before.device == stage.original.device && fsName == "apfs" {
          control?.report(sourceURL, completed: 0, total: before.size)
          try control?.check()
          let cloned = FileTransferControl.measure(control, "copy.system", phase: .copying) {
            fclonefileat(from.raw, stage.fd.raw, payloadName, UInt32(CLONE_ACL | CLONE_NOOWNERCOPY))
          }
          if cloned == 0 {
            control?.report(sourceURL, completed: before.size, total: before.size)
            return
          }
        }
        let target = try TransferFD(openat(stage.fd.raw, payloadName, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600))
        defer { copiedOwnedStamp = try? target.stamp(usesSidecars: false) }
        if try NativeTransferCopy.copyDescriptors(from.raw, to: target.raw, sourceURL: sourceURL, destinationURL: payloadURL,
                                                  total: before.size, control: control, moving: false, link: false) {
          warning = NL("部分文件属性无法保留：{0}", destURL.path)
        }
      }

      let copied = try FileTransferControl.measure(control, "capture.target.copied", phase: .verifying) {
        try stage.entry(payloadName)
      }
      copiedOwnedStamp = copied
      guard copied.type == S_IFREG, copied.size == before.size else {
        throw failure("文件内容校验失败，来源已保留。")
      }

      var expectedTarget = copied
      var datesVerified = false
      try FileTransferControl.measure(control, "properties.restore", phase: .properties) {
        if copied.birth == before.birth && copied.modified == before.modified && !hasExtSec {
          if before.mode & 0o222 == 0 && copied.mode & 0o222 != 0 {
            throw failure("无法保留只读权限，来源已保留。")
          }
        } else {
          let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW
          let file = try TransferFD(openat(stage.fd.raw, payloadName, flags))
          try copied.requireUnchanged(file.stamp(usesSidecars: false), control: control, stage: "properties.target_changed")
          if copied.birth != before.birth || copied.modified != before.modified {
            try restoreDates(file.raw, before)
          }
          try before.requireUnchanged(from.stamp(usesSidecars: false), control: control, stage: "properties.source_changed")
          let afterStamp = try file.stamp(usesSidecars: false)
          if before.mode & 0o222 == 0 && afterStamp.mode & 0o222 != 0 {
            throw failure("无法保留只读权限，来源已保留。")
          }
          if hasExtSec, let expectedACL = try NativeTransferCopy.explicitACL(from.raw),
             try NativeTransferCopy.explicitACL(file.raw) != expectedACL {
            throw failure("目标校验失败，来源已保留。")
          }
          copiedOwnedStamp = afterStamp
          expectedTarget = afterStamp
        }
      }

      datesVerified = try FileTransferControl.measure(control, "capture.target.dates", phase: .verifying) {
        let afterDates = expectedTarget == copied ? copied : try stage.entry(payloadName)
        return datesMatchSingle(before, afterDates, filesystem: fsName)
      }
      guard datesVerified else { throw failure("文件日期校验失败，来源已保留。") }

      try control?.check()
      let sourceCheck = try FileTransferControl.measure(control, "capture.source.before_publish", phase: .verifying) {
        try sourceParent.entry(sourceName)
      }
      guard before.unchanged(sourceCheck) else { throw failure("项目在传输期间发生变化，已停止操作。") }

      let staged = try FileTransferControl.measure(control, "capture.target.before_publish", phase: .verifying) {
        try stage.entry(payloadName)
      }
      guard staged.type == S_IFREG, staged.size == before.size,
            expectedTarget.unchanged(staged),
            datesMatchSingle(before, staged, filesystem: fsName) else {
        throw failure("文件内容校验失败，来源已保留。")
      }

      try FileTransferControl.measure(control, "publish", phase: .publishing) {
        try control?.check()
        try sourceParent.validate()
        var current = stat()
        guard lstat(sourceURL.path, &current) == 0, before.unchanged(TransferStamp(current)) else {
          throw failure("项目在传输期间发生变化，已停止操作。")
        }
        try stage.validate()
        try destAnchor.validate()
        guard renameatx_np(stage.fd.raw, payloadName, destAnchor.fd.raw, destName, UInt32(RENAME_EXCL)) == 0 else {
          throw posix()
        }
      }
      published = true

      let final = try FileTransferControl.measure(control, "capture.target.final", phase: .verifying) {
        try destAnchor.entry(destName)
      }
      guard final.type == S_IFREG, final.size == before.size,
            staged.unchanged(final, ignoreChangeTime: true),
            datesMatchSingle(before, final, filesystem: fsName) else {
        throw failure("目标校验失败，来源已保留。")
      }

      let item = FileTransferItem(
        source: sourceURL, destination: destURL, outcome: .copied, method: .systemCopy,
        contentVerified: false, datesVerified: true, recoveryLocations: [], message: warning
      )
      return (item, final.identity)
    } catch {
      let recovery = recoverAfterFailure()
      let cancelled = error is CancellationError || control?.isCancelled == true
      guard recovery != nil || cancelled || (error as? NativeTransferCopy.Failure)?.handled == true else {
        throw error
      }
      let detail = cancelled ? NL("已取消") : error.localizedDescription
      let message = detail + (recovery.map { " " + NL("恢复位置：{0}", $0.path) } ?? "")
      throw FileTransferFailure(item: FileTransferItem(
        source: sourceURL, destination: destURL,
        outcome: cancelled ? .cancelled : recovery == nil || published ? .failed : .cleanupIncomplete,
        method: .systemCopy, contentVerified: false, datesVerified: false,
        recoveryLocations: recovery.map { [$0] } ?? [], message: message
      ), handled: true)
    }
  }

  static func perform(_ input: URL, to output: URL, move: Bool, hooks: TransferHooks = TransferHooks()) throws -> FileTransferItem {
    try hooks.control?.check()
    hooks.control?.setPhase(.preparing)
    let source = TransferTree(parent: try TransferAnchor(input.deletingLastPathComponent()), name: input.lastPathComponent)
    let destination = TransferTree(parent: try TransferAnchor(output.deletingLastPathComponent()), name: output.lastPathComponent)
    try destination.parent.requireAbsent(destination.name)
    if try AppleDoubleCompanion.usesSidecars(destination.parent.fd.raw) { try destination.parent.requireAbsent("._" + destination.name) }
    if move && !hooks.forceCopyMove {
      do {
        try FileTransferControl.measure(hooks.control, "publish.rename", phase: .publishing) { try rename(source, destination, hooks: hooks) }
        return FileTransferItem(source: input, destination: output, outcome: .moved, method: .rename, contentVerified: false, datesVerified: false, recoveryLocations: [], message: nil)
      } catch {
        let error = error as NSError
        guard error.domain == NSPOSIXErrorDomain && [EXDEV, ENOTSUP, ENOSYS].contains(Int32(error.code)) else { throw error }
      }
    }
    var stage: TransferAnchor?
    var published = false, datesVerified = false, removed = 0
    var handled = false
    var warning: String?
    var direct = false
    var owned: [String: TransferNode] = [:]
    func item(_ outcome: FileTransferOutcome, _ message: String? = nil, _ recovery: [URL] = []) -> FileTransferItem {
      FileTransferItem(source: input, destination: output, outcome: outcome, method: hooks.control?.usedServerSideCopy(under: input) == true ? .serverSideCopy : .systemCopy, contentVerified: false, datesVerified: datesVerified, recoveryLocations: recovery, message: message)
    }
    func cleanupStage(removePayload: Bool = true) throws {
      guard let stage else { return }
      try stage.validate()
      if removePayload {
        var info = stat()
        if fstatat(stage.fd.raw, "payload", &info, AT_SYMLINK_NOFOLLOW) == 0 { try TransferTree(parent: stage, name: "payload").discard() }
        else if errno != ENOENT { throw posix() }
      }
      try destination.parent.validate()
      let companion = try AppleDoubleCompanion.stamp(in: destination.parent.fd.raw, primary: stage.url.lastPathComponent)
      guard try stage.original.sameObject(destination.parent.entry(stage.url.lastPathComponent)) else { throw failure("文件夹已发生变化，已停止操作。") }
      guard unlinkat(destination.parent.fd.raw, stage.url.lastPathComponent, AT_REMOVEDIR) == 0 else { throw posix() }
      try AppleDoubleCompanion.remove(in: destination.parent.fd.raw, primary: stage.url.lastPathComponent, expected: companion)
    }
    do {
      let before = try FileTransferControl.measure(hooks.control, "capture.source.initial", phase: .preparing) { try source.capture(control: hooks.control) }
      let stageName = ".mac-explorer-transfer-" + UUID().uuidString
      try destination.parent.validate()
      guard mkdirat(destination.parent.fd.raw, stageName, 0o700) == 0 else { throw posix() }
      stage = try TransferAnchor(destination.parent.url.appendingPathComponent(stageName))
      guard let stage else { throw posix(EIO) }
      // SMB can derive inode numbers from paths, so a successful rename can change
      // identity. Reserve final names and flush data before restoring metadata.
      direct = try hooks.nativeCopy.synchronizedMetadata || AppleDoubleCompanion.usesSidecars(destination.parent.fd.raw)
        || !FileTransferControl.measure(hooks.control, "publish.probe", phase: .preparing) { try canPublish(in: stage, hooks: hooks) }
      let payload = direct ? destination : TransferTree(parent: stage, name: "payload")
      try hooks.checkpoint?(.beforeCopy, source.url, payload.url)
      try source.parent.validate(); try stage.validate()
      // A recursive path copy would also copy SMB's raw AppleDouble entries onto
      // APFS as extra files. Copy the captured logical entries through descriptors.
      try FileTransferControl.measure(hooks.control, "copy.entries", phase: .copying) {
        let sourceUsesSidecars = try AppleDoubleCompanion.usesSidecars(source.parent.fd.raw)
        if direct || hooks.descriptorCopy || sourceUsesSidecars || hooks.control?.serverSideCopy?.isCandidate(source: source.url, destination: payload.url) == true {
          if try payload.copyReserved(source, nodes: before, hooks: hooks, moving: move, owned: &owned) {
            warning = move ? NL("部分文件属性无法保留：{0}", output.path) : NL("已复制，但部分属性未保留：{0}", output.path)
          }
        } else if let copy = hooks.copy { try copy(source.url, payload.url) }
        else if try NativeTransferCopy.copy(source.url, to: payload.url, total: before.filter { $0.stamp.type == S_IFREG }.reduce(0) { $0 + $1.stamp.size }, control: hooks.control, moving: move, recursive: !PerfConfig.o7BatchTransferAndTrash || before.first?.stamp.type == S_IFDIR) { warning = NL("部分文件属性无法保留：{0}", output.path) }
      }
      try hooks.checkpoint?(.afterCopy, source.url, payload.url)
      let copied = try FileTransferControl.measure(hooks.control, "capture.target.copied", phase: .verifying) { try payload.capture(control: hooks.control) }
      guard sameLayout(before, copied) else { throw failure("文件内容校验失败，来源已保留。") }
      guard owned.isEmpty || sourceUnchanged(before.compactMap { owned[$0.relative] }, copied) else { throw failure("目标校验失败，来源已保留。") }
      // Only our metadata writes may update this baseline; rereading the path would trust a replacement.
      var expectedTarget = Dictionary(uniqueKeysWithValues: copied.map { ($0.relative, $0) })
      let fsName: String
      if PerfConfig.o7BatchTransferAndTrash {
        fsName = stage.fsName
      } else {
        var filesystem = statfs()
        guard fstatfs(stage.fd.raw, &filesystem) == 0 else { throw posix() }
        fsName = withUnsafePointer(to: &filesystem.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) } }
      }
      while true {
        do {
          try FileTransferControl.measure(hooks.control, "properties.restore", phase: .properties) {
            try payload.restore(before, from: source, target: before.compactMap { expectedTarget[$0.relative] }, hooks: hooks, updated: {
              expectedTarget[$0.relative] = $0
              if direct { owned[$0.relative] = $0 }
            })
          }
          try hooks.checkpoint?(.afterDates, source.url, payload.url)
          datesVerified = datesMatch(before, try FileTransferControl.measure(hooks.control, "capture.target.dates", phase: .verifying) { try payload.capture(control: hooks.control) }, filesystem: fsName)
          guard datesVerified else { throw failure("文件日期校验失败，来源已保留。") }
          break
        } catch {
          if error is CancellationError { throw error }
          let problem = FileTransferProblem(source: input, destination: output, message: error.localizedDescription, propertyLoss: true, moving: move)
          handled = hooks.control != nil
          switch hooks.control?.decide(problem) ?? .skip {
          case .retry: continue
          case .continueWithoutProperties: warning = NL("部分文件属性无法保留：{0}", output.path)
          case .cancel: throw CancellationError()
          case .skip, .keepBoth, .replace: throw error
          }
          break
        }
      }
      // One final source snapshot after the checkpoint covers the same changes as the
      // former back-to-back snapshots, without another complete metadata walk on SMB.
      try hooks.checkpoint?(.beforePublish, source.url, payload.url)
      try hooks.control?.check()
      guard try sourceUnchanged(before, FileTransferControl.measure(hooks.control, "capture.source.before_publish", phase: .verifying) { try source.capture(control: hooks.control) }) else { throw failure("项目在传输期间发生变化，已停止操作。") }
      let staged = try FileTransferControl.measure(hooks.control, "capture.target.before_publish", phase: .verifying) { try payload.capture(control: hooks.control) }
      guard sameLayout(before, staged), sourceUnchanged(before.compactMap { expectedTarget[$0.relative] }, staged), !datesVerified || datesMatch(before, staged, filesystem: fsName) else { throw failure("文件内容校验失败，来源已保留。") }
      try FileTransferControl.measure(hooks.control, "publish", phase: .publishing) { if !direct { try rename(payload, destination, hooks: hooks) } }
      published = true
      try hooks.checkpoint?(.afterPublish, source.url, destination.url)
      let final = try FileTransferControl.measure(hooks.control, "capture.target.final", phase: .verifying) { try destination.capture(control: hooks.control) }
      guard sameLayout(staged, final), zip(staged, final).allSatisfy({ $0.stamp.unchanged($1.stamp, ignoreChangeTime: !direct && $0.relative.isEmpty) }), !datesVerified || datesMatch(before, final, filesystem: fsName) else { throw failure("目标校验失败，来源已保留。") }
      if move {
        while true {
          do {
            try hooks.control?.check()
            try hooks.checkpoint?(.beforeCleanup, source.url, destination.url)
            try FileTransferControl.measure(hooks.control, "capture.before_remove", phase: .verifying) {
              guard try sourceUnchanged(before, source.capture(control: hooks.control)), try sourceUnchanged(final, destination.capture(control: hooks.control)) else { throw failure("项目在传输期间发生变化，已停止操作。") }
            }
            break
          } catch {
            if error is CancellationError { throw error }
            handled = hooks.control != nil
            switch hooks.control?.decide(FileTransferProblem(source: input, destination: output, message: error.localizedDescription, propertyLoss: false)) ?? .skip {
            case .retry: continue
            case .cancel: throw CancellationError()
            default: throw error
            }
          }
        }
        try FileTransferControl.measure(hooks.control, "source.remove", phase: .removingSource) { try source.removeVerified(before, hooks: hooks, destination: destination, target: final, removed: &removed) }
      }
      do { try FileTransferControl.measure(hooks.control, "stage.cleanup", phase: .finishing) { try cleanupStage() } }
      catch { return item(move ? .moved : .copied, NL("操作已完成，但暂存记录无法清理：{0}", stage.recoveryURL.path) + " " + error.localizedDescription, [stage.recoveryURL]) }
      return item(move ? .moved : .copied, warning)
    } catch {
      var recovery = [URL]()
      if published { recovery.append(output); datesVerified = false }
      let uncertain = (error as? ServerSideCopyError)?.isUncertain == true
      if uncertain { recovery.append(direct ? output : stage?.recoveryURL ?? output) }
      if !uncertain && direct && !published && !owned.isEmpty {
        do { try destination.discardReserved(owned) }
        catch { recovery.append(destination.parent.recoveryURL.appendingPathComponent(destination.name)) }
      }
      // In the direct path the server can only write output, never this unused
      // stage. Remove its empty directory only; unknown children must be retained
      // and reported rather than traversed during uncertain-status cleanup.
      if !uncertain || direct { do { try cleanupStage(removePayload: !uncertain) } catch { if let stage { recovery.append(stage.recoveryURL) } } }
      let outcome: FileTransferOutcome = uncertain ? .cleanupIncomplete : error is CancellationError ? .cancelled : removed > 0 ? .cleanupIncomplete : published && move ? .sourceRetained : .failed
      let detail = error is CancellationError ? NL("已取消") : error.localizedDescription
      let recoveryText = recovery.isEmpty ? "" : NL("恢复位置：{0}", recovery.map(\.path).joined(separator: "；"))
      var failed = item(outcome, NL("操作未完成，请检查来源和目标。") + " " + detail + (recoveryText.isEmpty ? "" : " " + recoveryText), recovery)
      failed.diagnostic = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
      throw FileTransferFailure(item: failed, handled: handled || (error as? NativeTransferCopy.Failure)?.handled == true, retryRequested: error is NativeTransferCopy.Retry && recovery.isEmpty && !published && removed == 0)
    }
  }
}

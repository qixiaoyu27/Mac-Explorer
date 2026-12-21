import Foundation
import Darwin
import UniformTypeIdentifiers

public enum DirectoryReader {
  private static let resourceKeys: Set<URLResourceKey> = [
    .nameKey,
    .isDirectoryKey,
    .isSymbolicLinkKey,
    .isPackageKey,
    .fileSizeKey,
    .contentModificationDateKey,
    .creationDateKey,
    .addedToDirectoryDateKey,
    .isHiddenKey,
    .fileResourceIdentifierKey,
  ]

  private static let packageExtLock = NSLock()
  private static var packageExtCache: [String: Bool] = [
    "app": true,
    "bundle": true,
    "framework": true,
    "pkg": true,
    "mpkg": true,
    "kext": true,
    "plugin": true,
    "xcodeproj": true,
    "xcworkspace": true,
    "playground": true,
    "rtfd": true,
    "pages": true,
    "numbers": true,
    "key": true,
    "photoslibrary": true,
    "appex": true,
    "prefpane": true,
    "qlgenerator": true,
    "mdimporter": true,
    "saver": true,
    "scptd": true,
    "workflow": true,
  ]

  static func isPackageExtension(_ ext: Substring) -> Bool {
    guard !ext.isEmpty else { return false }
    let lower = ext.lowercased()
    packageExtLock.lock()
    if let cached = packageExtCache[lower] {
      packageExtLock.unlock()
      return cached
    }
    packageExtLock.unlock()
    let result = UTType(filenameExtension: lower)?.conforms(to: .package) ?? false
    packageExtLock.lock()
    packageExtCache[lower] = result
    packageExtLock.unlock()
    return result
  }

  /// Synchronous filesystem work; callers should run this away from the main thread.
  public static func read(_ directory: URL) throws -> DirectorySnapshot {
    try Task.checkCancellation()
    let started = ProcessInfo.processInfo.systemUptime
    let host = directory.host?.lowercased() ?? ""
    guard directory.isFileURL,
      directory.baseURL == nil,
      directory.path.hasPrefix("/"),
      !directory.path.contains("\0"),
      host.isEmpty || host == "localhost",
      directory.user == nil,
      directory.password == nil,
      directory.port == nil,
      directory.query == nil,
      directory.fragment == nil
    else {
      throw ReadError.invalidURL
    }

    let resolvedDirectory = directory.resolvingSymlinksInPath()
    if PerfConfig.o2BulkDirectoryRead {
      if let snapshot = try readBulk(directory: directory, resolvedDirectory: resolvedDirectory, started: started) {
        return snapshot
      }
    }
    return try readFoundation(directory: directory, resolvedDirectory: resolvedDirectory, started: started)
  }

  private static func readFoundation(directory: URL, resolvedDirectory: URL, started: TimeInterval) throws -> DirectorySnapshot {
    let manager = FileManager.default
    let directoryValues = try resolvedDirectory.resourceValues(forKeys: [.isDirectoryKey])
    guard directoryValues.isDirectory == true else { throw ReadError.notDirectory }
    try Task.checkCancellation()

    let urls = try manager.contentsOfDirectory(
      at: resolvedDirectory,
      includingPropertiesForKeys: Array(resourceKeys),
      options: []
    )
    var entries: [FileEntry] = []
    entries.reserveCapacity(urls.count)
    var skippedCount = 0

    for url in urls {
      try Task.checkCancellation()
      do {
        let values = try url.resourceValues(forKeys: resourceKeys)
        guard let isLink = values.isSymbolicLink,
          var isDirectory = values.isDirectory
        else {
          skippedCount += 1
          continue
        }
        var isPackage = values.isPackage ?? false
        if isLink {
          var targetIsDirectory: ObjCBool = false
          isDirectory = manager.fileExists(atPath: url.path, isDirectory: &targetIsDirectory)
            && targetIsDirectory.boolValue
          isPackage = false
          if isDirectory {
            isPackage = (try? url.resolvingSymlinksInPath().resourceValues(
              forKeys: [.isPackageKey]
            ).isPackage) ?? false
          }
        }
        entries.append(FileEntry(
          url: directory.appendingPathComponent(url.lastPathComponent, isDirectory: isDirectory),
          name: values.name ?? url.lastPathComponent,
          isDirectory: isDirectory,
          isSymbolicLink: isLink,
          isPackage: isDirectory && isPackage,
          size: isDirectory ? 0 : Int64(values.fileSize ?? 0),
          modified: values.contentModificationDate,
          isHidden: (values.isHidden ?? false) || url.lastPathComponent.hasPrefix("."),
          created: values.creationDate,
          resourceIdentifier: values.fileResourceIdentifier as? Data,
          added: values.addedToDirectoryDate
        ))
      } catch {
        skippedCount += 1
      }
    }
    try Task.checkCancellation()

    return DirectorySnapshot(
      directory: directory,
      entries: entries,
      skippedCount: skippedCount,
      elapsedMilliseconds: (ProcessInfo.processInfo.systemUptime - started) * 1_000
    )
  }

  /// Bulk directory enumeration using macOS getattrlistbulk(2), returning nil to fall back if unsupported.
  private static func readBulk(directory: URL, resolvedDirectory: URL, started: TimeInterval) throws -> DirectorySnapshot? {
    let dirPath = resolvedDirectory.path
    let fd = open(dirPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    if fd < 0 {
      let err = errno
      if err == ENOTDIR { throw ReadError.notDirectory }
      if err == ENOENT || err == EACCES || err == EPERM {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(err), userInfo: [NSFilePathErrorKey: dirPath])
      }
      return nil
    }
    defer { Darwin.close(fd) }

    var dirStat = stat()
    guard fstat(fd, &dirStat) == 0 else { return nil }
    let volumeDev = UInt64(bitPattern: Int64(dirStat.st_dev))

    var attrList = attrlist()
    attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    var commonMask: attrgroup_t = 0
    commonMask |= attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
    commonMask |= attrgroup_t(ATTR_CMN_NAME)
    commonMask |= attrgroup_t(ATTR_CMN_OBJTYPE)
    commonMask |= attrgroup_t(ATTR_CMN_CRTIME)
    commonMask |= attrgroup_t(ATTR_CMN_MODTIME)
    commonMask |= attrgroup_t(ATTR_CMN_FNDRINFO)
    commonMask |= attrgroup_t(ATTR_CMN_FLAGS)
    commonMask |= attrgroup_t(ATTR_CMN_FILEID)
    commonMask |= attrgroup_t(ATTR_CMN_ADDEDTIME)
    attrList.commonattr = commonMask
    attrList.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)

    let bufferSize = 128 * 1024
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    defer { buffer.deallocate() }

    let basePath = directory.path == "/" ? "/" : (directory.path.hasSuffix("/") ? directory.path : directory.path + "/")
    var entries: [FileEntry] = []
    entries.reserveCapacity(128)
    var skippedCount = 0

    let maskName = attrgroup_t(ATTR_CMN_NAME)
    let maskObjType = attrgroup_t(ATTR_CMN_OBJTYPE)
    let maskCrTime = attrgroup_t(ATTR_CMN_CRTIME)
    let maskModTime = attrgroup_t(ATTR_CMN_MODTIME)
    let maskFndrInfo = attrgroup_t(ATTR_CMN_FNDRINFO)
    let maskFlags = attrgroup_t(ATTR_CMN_FLAGS)
    let maskFileID = attrgroup_t(ATTR_CMN_FILEID)
    let maskAddedTime = attrgroup_t(ATTR_CMN_ADDEDTIME)
    let maskDataLen = attrgroup_t(ATTR_FILE_DATALENGTH)
    let vdirRaw = UInt32(VDIR.rawValue)
    let vlnkRaw = UInt32(VLNK.rawValue)

    while true {
      try Task.checkCancellation()
      let count = getattrlistbulk(fd, &attrList, buffer, bufferSize, 0)
      if count == 0 { break }
      if count < 0 {
        let err = errno
        if err == EINTR { continue }
        if err == ENOTSUP || err == EINVAL || err == ENOSYS { return nil }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(err), userInfo: [NSFilePathErrorKey: dirPath])
      }

      if entries.capacity < entries.count + Int(count) {
        entries.reserveCapacity(max(entries.capacity * 2, entries.count + Int(count)))
      }

      var cursor = UnsafeRawPointer(buffer)
      for _ in 0..<count {
        let recordLen = Int(cursor.loadUnaligned(as: UInt32.self))
        let nextRecord = cursor.advanced(by: recordLen)
        defer { cursor = nextRecord }

        var field = cursor.advanced(by: MemoryLayout<UInt32>.size)
        let returned = field.loadUnaligned(as: attribute_set_t.self)
        field = field.advanced(by: MemoryLayout<attribute_set_t>.size)

        let common = returned.commonattr
        let fileAttrs = returned.fileattr

        // 1. ATTR_CMN_NAME
        guard (common & maskName) != 0 else { skippedCount += 1; continue }
        let nameRef = field.loadUnaligned(as: attrreference_t.self)
        let namePtr = field.advanced(by: Int(nameRef.attr_dataoffset))
        let nameLen = Int(nameRef.attr_length)
        field = field.advanced(by: MemoryLayout<attrreference_t>.size)

        guard nameLen > 0 else { skippedCount += 1; continue }
        let rawBytes = UnsafeBufferPointer(start: namePtr.assumingMemoryBound(to: UInt8.self), count: nameLen)
        let utf8Len = rawBytes.last == 0 ? nameLen - 1 : nameLen
        guard utf8Len > 0 else { skippedCount += 1; continue }
        let name = String(decoding: UnsafeBufferPointer(start: rawBytes.baseAddress, count: utf8Len), as: UTF8.self)
        if name == "." || name == ".." { continue }

        // 2. ATTR_CMN_OBJTYPE
        guard (common & maskObjType) != 0 else { skippedCount += 1; continue }
        let objType = field.loadUnaligned(as: UInt32.self)
        field = field.advanced(by: MemoryLayout<UInt32>.size)

        // 3. ATTR_CMN_CRTIME
        var created: Date? = nil
        if (common & maskCrTime) != 0 {
          let ts = field.loadUnaligned(as: timespec.self)
          field = field.advanced(by: MemoryLayout<timespec>.size)
          if ts.tv_sec != 0 || ts.tv_nsec != 0 {
            created = Date(timeIntervalSince1970: Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9)
          }
        }

        // 4. ATTR_CMN_MODTIME
        var modified: Date? = nil
        if (common & maskModTime) != 0 {
          let ts = field.loadUnaligned(as: timespec.self)
          field = field.advanced(by: MemoryLayout<timespec>.size)
          if ts.tv_sec != 0 || ts.tv_nsec != 0 {
            modified = Date(timeIntervalSince1970: Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9)
          }
        }

        // 5. ATTR_CMN_FNDRINFO (32 bytes; finder flags at bytes 8..9 big-endian)
        var finderInvisible = false
        var finderHasBundle = false
        if (common & maskFndrInfo) != 0 {
          let hi = UInt16(field.loadUnaligned(fromByteOffset: 8, as: UInt8.self))
          let lo = UInt16(field.loadUnaligned(fromByteOffset: 9, as: UInt8.self))
          let fndrFlags = (hi << 8) | lo
          finderInvisible = (fndrFlags & 0x4000) != 0
          finderHasBundle = (fndrFlags & 0x2000) != 0
          field = field.advanced(by: 32)
        }

        // 6. ATTR_CMN_FLAGS
        var bsdFlags: UInt32 = 0
        if (common & maskFlags) != 0 {
          bsdFlags = field.loadUnaligned(as: UInt32.self)
          field = field.advanced(by: MemoryLayout<UInt32>.size)
        }

        // 7. ATTR_CMN_FILEID
        var resourceID: Data? = nil
        if (common & maskFileID) != 0 {
          let fileID = field.loadUnaligned(as: UInt64.self)
          field = field.advanced(by: MemoryLayout<UInt64>.size)
          var pair = (volumeDev, fileID)
          resourceID = withUnsafeBytes(of: &pair) { Data($0) }
        }

        // 8. ATTR_CMN_ADDEDTIME
        var added: Date? = nil
        if (common & maskAddedTime) != 0 {
          let ts = field.loadUnaligned(as: timespec.self)
          field = field.advanced(by: MemoryLayout<timespec>.size)
          if ts.tv_sec != 0 || ts.tv_nsec != 0 {
            added = Date(timeIntervalSince1970: Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9)
          }
        }

        // 9. ATTR_FILE_DATALENGTH
        var fileSize: Int64 = 0
        if (fileAttrs & maskDataLen) != 0 {
          fileSize = field.loadUnaligned(as: Int64.self)
          field = field.advanced(by: MemoryLayout<Int64>.size)
        }

        let isLink = objType == vlnkRaw
        var isDirectory = objType == vdirRaw
        var isPackage = false

        if isLink {
          var targetStat = stat()
          if fstatat(fd, name, &targetStat, 0) == 0 {
            isDirectory = (targetStat.st_mode & S_IFMT) == S_IFDIR
            if isDirectory {
              let resolvedTarget = resolvedDirectory.appendingPathComponent(name).resolvingSymlinksInPath()
              isPackage = (try? resolvedTarget.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            }
          } else {
            isDirectory = false
          }
        } else if isDirectory {
          if finderHasBundle {
            isPackage = true
          } else {
            let ext = FileEntry.fastExtension(of: name)
            if !ext.isEmpty {
              isPackage = isPackageExtension(ext)
            }
          }
        }

        let isHidden = (bsdFlags & UInt32(UF_HIDDEN)) != 0 || finderInvisible || rawBytes[0] == 46 // '.'
        let entryURL = URL(fileURLWithPath: basePath + name, isDirectory: isDirectory)
        entries.append(FileEntry(
          url: entryURL,
          name: name,
          isDirectory: isDirectory,
          isSymbolicLink: isLink,
          isPackage: isDirectory && isPackage,
          size: isDirectory ? 0 : fileSize,
          modified: modified,
          isHidden: isHidden,
          created: created,
          resourceIdentifier: resourceID,
          added: added
        ))
      }
    }

    try Task.checkCancellation()
    return DirectorySnapshot(
      directory: directory,
      entries: entries,
      skippedCount: skippedCount,
      elapsedMilliseconds: (ProcessInfo.processInfo.systemUptime - started) * 1_000
    )
  }

  private enum ReadError: LocalizedError {
    case invalidURL
    case notDirectory

    var errorDescription: String? {
      switch self {
      case .invalidURL: return NL("文件夹地址无效")
      case .notDirectory: return NL("路径不是文件夹")
      }
    }
  }
}

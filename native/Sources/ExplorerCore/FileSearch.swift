import Foundation
import Darwin

public struct FileSearchResult: Sendable {
  public let entries: [FileEntry]
  public let truncated: Bool
  public let skipped: Int
}
public enum FileSearchMode: String, Sendable {
  case text, wildcard, regex
}

public enum FileSearchScope: String, CaseIterable, Sendable { case folder, descendants }
public enum FileSearchKind: String, CaseIterable, Sendable { case any, file, folder, image, video, document, archive }
public enum FileSearchDate: String, CaseIterable, Sendable { case any, today, week, month }
public enum FileSearchSize: String, CaseIterable, Sendable { case any, empty, small, medium, large }

public struct FileSearchFilters: Equatable, Sendable {
  public var scope: FileSearchScope
  public var kind: FileSearchKind
  public var date: FileSearchDate
  public var size: FileSearchSize
  public var tag: String

  static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tif", "tiff", "bmp", "svg"]
  static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm"]
  static let documentExtensions: Set<String> = ["pdf", "txt", "md", "rtf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "pages", "numbers", "key"]
  static let archiveExtensions: Set<String> = ["zip", "zipx", "7z", "rar", "tar", "tgz", "tbz", "tbz2", "txz", "gz", "bz2", "xz"]

  public init(scope: FileSearchScope = .descendants, kind: FileSearchKind = .any, date: FileSearchDate = .any, size: FileSearchSize = .any, tag: String = "") {
    self.scope = scope; self.kind = kind; self.date = date; self.size = size; self.tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var isDefault: Bool { self == FileSearchFilters() }
  public var propertyList: [String: String] { ["scope": scope.rawValue, "kind": kind.rawValue, "date": date.rawValue, "size": size.rawValue, "tag": tag] }
  public init(propertyList: Any?) {
    let values = propertyList as? [String: String] ?? [:]
    self.init(scope: FileSearchScope(rawValue: values["scope"] ?? "") ?? .descendants,
              kind: FileSearchKind(rawValue: values["kind"] ?? "") ?? .any,
              date: FileSearchDate(rawValue: values["date"] ?? "") ?? .any,
              size: FileSearchSize(rawValue: values["size"] ?? "") ?? .any,
              tag: values["tag"] ?? "")
  }

  public func matches(_ entry: FileEntry, now: Date = Date()) -> Bool {
    guard matchesKind(entry), matchesDate(entry, now: now), matchesSize(entry) else { return false }
    return tag.isEmpty || FinderTags.matches(entry.url, query: tag)
  }

  func matchesKindRaw(name: String, isDirectory: Bool, isPackage: Bool) -> Bool {
    switch kind {
    case .any: return true
    case .file: return !isDirectory
    case .folder: return isDirectory && !isPackage
    case .image: return Self.imageExtensions.contains(FileEntry.fastExtension(of: name).lowercased())
    case .video: return Self.videoExtensions.contains(FileEntry.fastExtension(of: name).lowercased())
    case .document: return Self.documentExtensions.contains(FileEntry.fastExtension(of: name).lowercased())
    case .archive: return Self.archiveExtensions.contains(FileEntry.fastExtension(of: name).lowercased())
    }
  }

  private func matchesKind(_ entry: FileEntry) -> Bool {
    if PerfConfig.o5TwoStageParallelSearch {
      return matchesKindRaw(name: entry.name, isDirectory: entry.isDirectory, isPackage: entry.isPackage)
    }
    switch kind {
    case .any: return true
    case .file: return !entry.isDirectory
    case .folder: return entry.isDirectory && !entry.isPackage
    case .image: return ["png", "jpg", "jpeg", "heic", "gif", "webp", "tif", "tiff", "bmp", "svg"].contains(entry.url.pathExtension.lowercased())
    case .video: return ["mp4", "mov", "m4v", "mkv", "avi", "webm"].contains(entry.url.pathExtension.lowercased())
    case .document: return ["pdf", "txt", "md", "rtf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "pages", "numbers", "key"].contains(entry.url.pathExtension.lowercased())
    case .archive: return ["zip", "zipx", "7z", "rar", "tar", "tgz", "tbz", "tbz2", "txz", "gz", "bz2", "xz"].contains(entry.url.pathExtension.lowercased())
    }
  }

  private func matchesDate(_ entry: FileEntry, now: Date) -> Bool {
    guard date != .any else { return true }
    guard let value = entry.modified else { return false }
    let calendar = Calendar.current
    switch date {
    case .any: return true
    case .today: return calendar.isDate(value, inSameDayAs: now)
    case .week: return value >= calendar.date(byAdding: .day, value: -7, to: now)!
    case .month: return value >= calendar.date(byAdding: .day, value: -30, to: now)!
    }
  }

  func matchesDateFast(_ entry: FileEntry, todayStart: Double, todayEnd: Double, weekCutoff: Double, monthCutoff: Double) -> Bool {
    guard date != .any else { return true }
    guard let value = entry.modified else { return false }
    let t = value.timeIntervalSinceReferenceDate
    switch date {
    case .any: return true
    case .today: return t >= todayStart && t < todayEnd
    case .week: return t >= weekCutoff
    case .month: return t >= monthCutoff
    }
  }

  func matchesSize(_ entry: FileEntry) -> Bool {
    guard size != .any else { return true }
    guard !entry.isDirectory else { return false }
    switch size {
    case .any: return true
    case .empty: return entry.size == 0
    case .small: return entry.size > 0 && entry.size < 10 * 1024 * 1024
    case .medium: return entry.size >= 10 * 1024 * 1024 && entry.size < 100 * 1024 * 1024
    case .large: return entry.size >= 100 * 1024 * 1024
    }
  }
}

public enum FileSearch {
  private static let stage2Keys: Set<URLResourceKey> = [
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

  public static func search(in directory: URL, query: String, showHidden: Bool, mode: FileSearchMode = .text, filters: FileSearchFilters = .init()) throws -> FileSearchResult {
    let expression: NSRegularExpression?
    if query.isEmpty || mode == .text { expression = nil } else {
      let pattern = mode == .wildcard
        ? "\\A" + query.map { $0 == "*" ? ".*" : $0 == "?" ? "." : NSRegularExpression.escapedPattern(for: String($0)) }.joined() + "\\z"
        : query
      do { expression = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) }
      catch { throw NSError(domain: "FileSearch", code: 1, userInfo: [NSLocalizedDescriptionKey: NL("正则表达式无效")]) }
    }

    if !PerfConfig.o5TwoStageParallelSearch {
      return try searchBaseline(in: directory, query: query, showHidden: showHidden, expression: expression, filters: filters)
    }
    return try searchTwoStageParallel(in: directory, query: query, showHidden: showHidden, mode: mode, expression: expression, filters: filters)
  }

  private static func searchBaseline(in directory: URL, query: String, showHidden: Bool, expression: NSRegularExpression?, filters: FileSearchFilters) throws -> FileSearchResult {
    var queue = [directory], cursor = 0, visited = 0, skipped = 0
    var matches: [FileEntry] = []
    while cursor < queue.count && visited < 30_000 && matches.count < 1_000 {
      try Task.checkCancellation()
      let current = queue[cursor]; cursor += 1
      let snapshot: DirectorySnapshot
      do { snapshot = try DirectoryReader.read(current) }
      catch is CancellationError { throw CancellationError() }
      catch { if cursor == 1 { throw error }; skipped += 1; continue }
      skipped += snapshot.skippedCount
      for entry in snapshot.entries where showHidden || !entry.isHidden {
        try Task.checkCancellation(); visited += 1
        let matched: Bool
        if let expression {
          var found = false, timedOut = false
          let started = ProcessInfo.processInfo.systemUptime
          expression.enumerateMatches(in: entry.name, options: .reportProgress, range: NSRange(entry.name.startIndex..., in: entry.name)) { result, _, stop in
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime - started > 0.05 {
              timedOut = true; stop.pointee = true
            } else if result != nil { found = true; stop.pointee = true }
          }
          try Task.checkCancellation()
          if timedOut { throw NSError(domain: "FileSearch", code: 2, userInfo: [NSLocalizedDescriptionKey: NL("搜索表达式过于复杂")]) }
          matched = found
        } else { matched = query.isEmpty || entry.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        if matched && filters.matches(entry) { matches.append(entry) }
        if filters.scope == .descendants && entry.isDirectory && !entry.isSymbolicLink && !entry.isPackage { queue.append(entry.url) }
        if visited >= 30_000 || matches.count >= 1_000 { break }
      }
    }
    return FileSearchResult(entries: matches, truncated: visited >= 30_000 || matches.count >= 1_000, skipped: skipped)
  }

  /// Iterative O(N+M) ASCII case-insensitive wildcard (* and ?) matcher.
  @inline(__always)
  private static func matchASCIIWildcard(_ name: String, patternLower: [UInt8]) -> Bool {
    let matcher: (UnsafeBufferPointer<UInt8>) -> Bool = { sBuf in
      let sLen = sBuf.count
      let pLen = patternLower.count
      var si = 0, pi = 0, starIdx = -1, matchIdx = 0
      while si < sLen {
        var sc = sBuf[si]
        if sc >= 65 && sc <= 90 { sc &+= 32 }
        if pi < pLen && patternLower[pi] == 42 { // '*' is a wildcard even when the filename contains '*'.
          starIdx = pi; matchIdx = si; pi &+= 1
        } else if pi < pLen && (patternLower[pi] == 63 || patternLower[pi] == sc) {
          si &+= 1; pi &+= 1
        } else if starIdx != -1 {
          pi = starIdx &+ 1; matchIdx &+= 1; si = matchIdx
        } else {
          return false
        }
      }
      while pi < pLen && patternLower[pi] == 42 { pi &+= 1 }
      return pi == pLen
    }
    if let res = name.utf8.withContiguousStorageIfAvailable(matcher) { return res }
    let bytes = Array(name.utf8)
    return bytes.withUnsafeBufferPointer(matcher)
  }

  @inline(__always)
  private static func isPureASCII(_ s: String) -> Bool {
    for b in s.utf8 { if b >= 0x80 { return false } }
    return true
  }

  /// Stage 2: Load full FileEntry metadata only for Stage-1 matched candidates.
  private static func loadMatchedEntry(parentURL: URL, resolvedParent: URL, name: String, isLink: Bool) -> FileEntry? {
    let resolvedItem = resolvedParent.appendingPathComponent(name)
    guard let values = try? resolvedItem.resourceValues(forKeys: stage2Keys),
          let actualLink = values.isSymbolicLink,
          var isDirectory = values.isDirectory else { return nil }
    var isPackage = values.isPackage ?? false
    if actualLink {
      var targetIsDir: ObjCBool = false
      isDirectory = FileManager.default.fileExists(atPath: resolvedItem.path, isDirectory: &targetIsDir) && targetIsDir.boolValue
      isPackage = false
      if isDirectory {
        isPackage = (try? resolvedItem.resolvingSymlinksInPath().resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
      }
    }
    return FileEntry(
      url: parentURL.appendingPathComponent(name, isDirectory: isDirectory),
      name: values.name ?? name,
      isDirectory: isDirectory,
      isSymbolicLink: actualLink,
      isPackage: isDirectory && isPackage,
      size: isDirectory ? 0 : Int64(values.fileSize ?? 0),
      modified: values.contentModificationDate,
      isHidden: (values.isHidden ?? false) || name.hasPrefix("."),
      created: values.creationDate,
      resourceIdentifier: values.fileResourceIdentifier as? Data,
      added: values.addedToDirectoryDate
    )
  }

  private static func searchTwoStageParallel(
    in directory: URL,
    query: String,
    showHidden: Bool,
    mode: FileSearchMode,
    expression: NSRegularExpression?,
    filters: FileSearchFilters
  ) throws -> FileSearchResult {
    try Task.checkCancellation()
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
          directory.fragment == nil else {
      _ = try DirectoryReader.read(directory)
      return FileSearchResult(entries: [], truncated: false, skipped: 0)
    }
    let resolvedRoot = directory.resolvingSymlinksInPath()
    let rootFD = open(resolvedRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    if rootFD < 0 {
      // Delegate error formatting to DirectoryReader for exact parity
      _ = try DirectoryReader.read(directory)
      return FileSearchResult(entries: [], truncated: false, skipped: 0)
    }
    Darwin.close(rootFD)

    // Precompute filter constants once
    let now = Date()
    let cal = Calendar.current
    let todayStart = cal.startOfDay(for: now).timeIntervalSinceReferenceDate
    let todayEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!.timeIntervalSinceReferenceDate
    let weekCutoff = cal.date(byAdding: .day, value: -7, to: now)!.timeIntervalSinceReferenceDate
    let monthCutoff = cal.date(byAdding: .day, value: -30, to: now)!.timeIntervalSinceReferenceDate

    let queryASCII = !query.isEmpty && isPureASCII(query)
    let queryLowerBytes: [UInt8] = queryASCII ? query.utf8.map { ($0 >= 65 && $0 <= 90) ? ($0 &+ 32) : $0 } : []
    let useFastWildcard = mode == .wildcard && queryASCII

    func matchName(_ name: String) throws -> Bool {
      if query.isEmpty { return true }
      if mode == .text {
        if queryASCII && isPureASCII(name) {
          return EntryQuery.asciiContainsCaseInsensitive(name, needleLower: queryLowerBytes)
        }
        return name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
      }
      if useFastWildcard && isPureASCII(name) {
        return matchASCIIWildcard(name, patternLower: queryLowerBytes)
      }
      guard let expression else { return true }
      var found = false, timedOut = false
      let started = ProcessInfo.processInfo.systemUptime
      expression.enumerateMatches(in: name, options: .reportProgress, range: NSRange(name.startIndex..., in: name)) { result, _, stop in
        if Task.isCancelled || ProcessInfo.processInfo.systemUptime - started > 0.05 {
          timedOut = true; stop.pointee = true
        } else if result != nil { found = true; stop.pointee = true }
      }
      if timedOut {
        throw NSError(domain: "FileSearch", code: 2, userInfo: [NSLocalizedDescriptionKey: NL("搜索表达式过于复杂")])
      }
      return found
    }

    // Shared work-stealing queue for bounded parallel subtree traversal
    final class SharedState {
      let cond = NSCondition()
      var queue: [(display: URL, resolved: URL)] = []
      var cursor = 0
      var activeWorkers = 0
      var visited = 0
      var reserved = 0
      var skipped = 0
      var matches: [FileEntry] = []
      var error: Error? = nil
      var stop = false
    }

    let state = SharedState()
    state.queue.append((directory, resolvedRoot))

    let workerCount = filters.scope == .descendants ? min(6, max(2, ProcessInfo.processInfo.activeProcessorCount / 2)) : 1
    let cancelled = { Task.isCancelled }

    func scanDirectory(displayURL: URL, resolvedURL: URL, buffer: UnsafeMutableRawPointer, bufferSize: Int) {
      let fd = open(resolvedURL.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
      if fd < 0 {
        state.cond.lock()
        state.skipped += 1
        state.cond.unlock()
        return
      }
      defer { Darwin.close(fd) }

      var attrList = attrlist()
      attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
      var commonMask: attrgroup_t = 0
      commonMask |= attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
      commonMask |= attrgroup_t(ATTR_CMN_NAME)
      commonMask |= attrgroup_t(ATTR_CMN_OBJTYPE)
      commonMask |= attrgroup_t(ATTR_CMN_FNDRINFO)
      commonMask |= attrgroup_t(ATTR_CMN_FLAGS)
      attrList.commonattr = commonMask

      let maskName = attrgroup_t(ATTR_CMN_NAME)
      let maskObjType = attrgroup_t(ATTR_CMN_OBJTYPE)
      let maskFndrInfo = attrgroup_t(ATTR_CMN_FNDRINFO)
      let maskFlags = attrgroup_t(ATTR_CMN_FLAGS)
      let vdirRaw = UInt32(VDIR.rawValue)
      let vlnkRaw = UInt32(VLNK.rawValue)

      var localSubdirs: [(URL, URL)] = []
      var localSkipped = 0
      // Reserve visits in small blocks so the common path takes no lock
      // per filename. Unused slots return when a directory ends.
      var reserved = 0
      var remaining = 0
      func settleVisits() {
        state.visited += reserved - remaining
        state.reserved -= reserved
        reserved = 0
        remaining = 0
      }
      func visit() -> Bool {
        if remaining == 0 {
          state.cond.lock()
          defer { state.cond.unlock() }
          settleVisits()
          while !state.stop && state.visited < 30_000 && state.visited + state.reserved == 30_000 {
            state.cond.wait()
          }
          guard !state.stop, state.visited < 30_000 else { return false }
          reserved = min(128, 30_000 - state.visited - state.reserved)
          state.reserved += reserved
          remaining = reserved
        }
        remaining -= 1
        return true
      }
      func addMatch(_ entry: FileEntry) -> Bool {
        state.cond.lock()
        defer { state.cond.unlock() }
        guard !state.stop else { return false }
        state.matches.append(entry)
        if state.matches.count == 1_000 {
          state.stop = true
          state.cond.broadcast()
          return false
        }
        return true
      }
      defer {
        state.cond.lock()
        settleVisits()
        state.skipped += localSkipped
        if state.visited >= 30_000 { state.stop = true }
        if !state.stop { state.queue.append(contentsOf: localSubdirs) }
        state.cond.broadcast()
        state.cond.unlock()
      }

      while true {
        if cancelled() {
          state.cond.lock()
          if state.error == nil { state.error = CancellationError() }
          state.stop = true
          state.cond.broadcast()
          state.cond.unlock()
          return
        }
        let count = getattrlistbulk(fd, &attrList, buffer, bufferSize, 0)
        if count == 0 { break }
        if count < 0 {
          let err = errno
          if err == EINTR { continue }
          // Fallback to DirectoryReader for synthetic/non-bulk FS
          if err == ENOTSUP || err == EINVAL || err == ENOSYS {
            if let snap = try? DirectoryReader.read(displayURL) {
              localSkipped += snap.skippedCount
              for entry in snap.entries where showHidden || !entry.isHidden {
                guard visit() else { return }
                do {
                  if try matchName(entry.name), filters.matches(entry, now: now) {
                    guard addMatch(entry) else { return }
                  }
                } catch {
                  state.cond.lock()
                  if state.error == nil { state.error = error }
                  state.stop = true
                  state.cond.broadcast()
                  state.cond.unlock()
                  return
                }
                if filters.scope == .descendants && entry.isDirectory && !entry.isSymbolicLink && !entry.isPackage {
                  localSubdirs.append((entry.url, entry.url.resolvingSymlinksInPath()))
                }
              }
            } else {
              localSkipped += 1
            }
            break
          }
          localSkipped += 1
          break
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

          guard (common & maskName) != 0 else { localSkipped += 1; continue }
          let nameRef = field.loadUnaligned(as: attrreference_t.self)
          let namePtr = field.advanced(by: Int(nameRef.attr_dataoffset))
          let nameLen = Int(nameRef.attr_length)
          field = field.advanced(by: MemoryLayout<attrreference_t>.size)
          guard nameLen > 0 else { localSkipped += 1; continue }
          let rawBytes = UnsafeBufferPointer(start: namePtr.assumingMemoryBound(to: UInt8.self), count: nameLen)
          let utf8Len = rawBytes.last == 0 ? nameLen - 1 : nameLen
          guard utf8Len > 0 else { localSkipped += 1; continue }
          let name = String(decoding: UnsafeBufferPointer(start: rawBytes.baseAddress, count: utf8Len), as: UTF8.self)
          if name == "." || name == ".." { continue }

          guard (common & maskObjType) != 0 else { localSkipped += 1; continue }
          let objType = field.loadUnaligned(as: UInt32.self)
          field = field.advanced(by: MemoryLayout<UInt32>.size)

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

          var bsdFlags: UInt32 = 0
          if (common & maskFlags) != 0 {
            bsdFlags = field.loadUnaligned(as: UInt32.self)
          }

          let isHidden = (bsdFlags & UInt32(UF_HIDDEN)) != 0 || finderInvisible || rawBytes[0] == 46
          if !showHidden && isHidden { continue }

          guard visit() else { return }

          let isLink = objType == vlnkRaw
          let isDir = objType == vdirRaw
          let isPkg = isDir && DirectoryReader.isPackageDirectory(name, in: resolvedURL, hasBundleFlag: finderHasBundle)

          if filters.scope == .descendants && isDir && !isLink && !isPkg {
            localSubdirs.append((displayURL.appendingPathComponent(name, isDirectory: true),
                                 resolvedURL.appendingPathComponent(name, isDirectory: true)))
          }

          // Stage 1: cheap kind & name filter before touching Stage 2 full metadata
          if !isLink && !filters.matchesKindRaw(name: name, isDirectory: isDir, isPackage: isPkg) {
            continue
          }

          let nameMatched: Bool
          do {
            nameMatched = try matchName(name)
          } catch {
            state.cond.lock()
            if state.error == nil { state.error = error }
            state.stop = true
            state.cond.broadcast()
            state.cond.unlock()
            return
          }
          guard nameMatched else { continue }

          // Stage 2: hydrate full FileEntry ONLY for matches
          guard let full = loadMatchedEntry(parentURL: displayURL, resolvedParent: resolvedURL, name: name, isLink: isLink) else {
            localSkipped += 1
            continue
          }
          if isLink && !filters.matchesKindRaw(name: full.name, isDirectory: full.isDirectory, isPackage: full.isPackage) {
            continue
          }
          if filters.matchesDateFast(full, todayStart: todayStart, todayEnd: todayEnd, weekCutoff: weekCutoff, monthCutoff: monthCutoff)
              && filters.matchesSize(full)
              && (filters.tag.isEmpty || FinderTags.matches(full.url, query: filters.tag)) {
            guard addMatch(full) else { return }
          }
        }
      }
    }

    if workerCount == 1 {
      let bufSize = 64 * 1024
      let buf = UnsafeMutableRawPointer.allocate(byteCount: bufSize, alignment: 8)
      defer { buf.deallocate() }
      while true {
        state.cond.lock()
        let next: (display: URL, resolved: URL)?
        if !state.stop && state.cursor < state.queue.count {
          next = state.queue[state.cursor]; state.cursor += 1
        } else {
          next = nil
        }
        state.cond.unlock()
        guard let item = next else { break }
        scanDirectory(displayURL: item.display, resolvedURL: item.resolved, buffer: buf, bufferSize: bufSize)
      }
    } else {
      DispatchQueue.concurrentPerform(iterations: workerCount) { _ in
        let bufSize = 64 * 1024
        let buf = UnsafeMutableRawPointer.allocate(byteCount: bufSize, alignment: 8)
        defer { buf.deallocate() }
        while true {
          state.cond.lock()
          while !state.stop && state.cursor >= state.queue.count && state.activeWorkers > 0 {
            state.cond.wait()
          }
          if state.stop || state.cursor >= state.queue.count {
            state.cond.broadcast()
            state.cond.unlock()
            return
          }
          let item = state.queue[state.cursor]
          state.cursor += 1
          state.activeWorkers += 1
          state.cond.unlock()

          scanDirectory(displayURL: item.display, resolvedURL: item.resolved, buffer: buf, bufferSize: bufSize)

          state.cond.lock()
          state.activeWorkers -= 1
          if state.cursor >= state.queue.count && state.activeWorkers == 0 {
            state.cond.broadcast()
          }
          state.cond.unlock()
        }
      }
    }

    if let error = state.error { throw error }
    try Task.checkCancellation()
    return FileSearchResult(
      entries: state.matches,
      truncated: state.visited >= 30_000 || state.matches.count >= 1_000,
      skipped: state.skipped
    )
  }
}

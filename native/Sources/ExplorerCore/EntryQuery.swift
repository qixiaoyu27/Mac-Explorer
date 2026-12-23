import Foundation

public enum EntrySort: String, CaseIterable, Sendable {
  case name
  case modified
  case created
  case added
  case size
  case kind
}

public enum EntryQuery {
  /// ICU zh-CN / en / zh-TW ASCII rank table for [.numeric, .caseInsensitive, .diacriticInsensitive].
  /// Indices 0..<128 map each ASCII byte (with A-Z folded to a-z) to its exact ICU collation rank.
  private static let asciiRank: [UInt8] = {
    var table = [UInt8](repeating: 255, count: 128)
    let ordered: [UInt8] = [
      32, 95, 45, 44, 59, 58, 33, 63, 46, 39, 34, 40, 41, 91, 93, 123, 125,
      64, 42, 47, 92, 38, 35, 37, 96, 94, 43, 60, 61, 62, 124, 126, 36,
      48, 49, 50, 51, 52, 53, 54, 55, 56, 57, // 0-9
      97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109,
      110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, // a-z
    ]
    for (rank, byte) in ordered.enumerated() {
      table[Int(byte)] = UInt8(rank + 1)
    }
    for upper in 65...90 {
      table[upper] = table[upper + 32]
    }
    return table
  }()

  @inline(__always)
  private static func isFastASCII(_ s: String) -> Bool {
    for b in s.utf8 {
      if b < 32 || b >= 127 { return false }
    }
    return true
  }

  /// Zero-allocation natural comparison of two printable ASCII strings matching
  /// Foundation's [.numeric, .caseInsensitive, .diacriticInsensitive] semantics.
  /// Returns nil only on rare leading-zero numeric ties (e.g. "02" vs "2") to defer to ICU.
  @inline(__always)
  private static func compareFastASCII(_ a: String, _ b: String) -> ComparisonResult? {
    let aUTF8 = a.utf8
    let bUTF8 = b.utf8
    var ia = aUTF8.startIndex
    var ib = bUTF8.startIndex
    let ea = aUTF8.endIndex
    let eb = bUTF8.endIndex

    while ia < ea && ib < eb {
      let ca = aUTF8[ia]
      let cb = bUTF8[ib]
      let da = ca >= 48 && ca <= 57
      let db = cb >= 48 && cb <= 57
      if da && db {
        // Skip leading zeros for numeric value comparison, tracking lengths
        let startA = ia
        let startB = ib
        while ia < ea && aUTF8[ia] == 48 { ia = aUTF8.index(after: ia) }
        while ib < eb && bUTF8[ib] == 48 { ib = bUTF8.index(after: ib) }
        let nzStartA = ia
        let nzStartB = ib
        while ia < ea && aUTF8[ia] >= 48 && aUTF8[ia] <= 57 { ia = aUTF8.index(after: ia) }
        while ib < eb && bUTF8[ib] >= 48 && bUTF8[ib] <= 57 { ib = bUTF8.index(after: ib) }
        let lenA = aUTF8.distance(from: nzStartA, to: ia)
        let lenB = bUTF8.distance(from: nzStartB, to: ib)
        if lenA != lenB {
          return lenA < lenB ? .orderedAscending : .orderedDescending
        }
        var pa = nzStartA
        var pb = nzStartB
        while pa < ia {
          let va = aUTF8[pa]
          let vb = bUTF8[pb]
          if va != vb { return va < vb ? .orderedAscending : .orderedDescending }
          pa = aUTF8.index(after: pa)
          pb = bUTF8.index(after: pb)
        }
        let totalLenA = aUTF8.distance(from: startA, to: ia)
        let totalLenB = bUTF8.distance(from: startB, to: ib)
        if totalLenA != totalLenB {
          // Rare leading-zero tie ("02" vs "2"): defer to ICU for exact match
          return nil
        }
        continue
      }
      if ca != cb {
        let ra = asciiRank[Int(ca)]
        let rb = asciiRank[Int(cb)]
        if ra != rb {
          return ra < rb ? .orderedAscending : .orderedDescending
        }
      }
      ia = aUTF8.index(after: ia)
      ib = bUTF8.index(after: ib)
    }
    if ia == ea && ib == eb { return .orderedSame }
    return ia == ea ? .orderedAscending : .orderedDescending
  }

  @inline(__always)
  static func asciiContainsCaseInsensitive(_ haystack: String, needleLower: [UInt8]) -> Bool {
    let nLen = needleLower.count
    if nLen == 0 { return true }
    if let result = haystack.utf8.withContiguousStorageIfAvailable({ hBuf -> Bool in
      let hLen = hBuf.count
      if hLen < nLen { return false }
      let first = needleLower[0]
      let limit = hLen - nLen
      var i = 0
      while i <= limit {
        var b = hBuf[i]
        if b >= 65 && b <= 90 { b &+= 32 }
        if b == first {
          var j = 1
          while j < nLen {
            var hb = hBuf[i &+ j]
            if hb >= 65 && hb <= 90 { hb &+= 32 }
            if hb != needleLower[j] { break }
            j &+= 1
          }
          if j == nLen { return true }
        }
        i &+= 1
      }
      return false
    }) { return result }
    let bytes = Array(haystack.utf8)
    guard bytes.count >= nLen else { return false }
    let first = needleLower[0]
    let limit = bytes.count - nLen
    for i in 0...limit {
      var b = bytes[i]
      if b >= 65 && b <= 90 { b &+= 32 }
      if b == first {
        var j = 1
        while j < nLen {
          var hb = bytes[i &+ j]
          if hb >= 65 && hb <= 90 { hb &+= 32 }
          if hb != needleLower[j] { break }
          j &+= 1
        }
        if j == nLen { return true }
      }
    }
    return false
  }

  private struct SortRecord {
    let index: Int
    let isDirectory: Bool
    let isASCII: Bool
    let hasDate: Bool
    let dateValue: Double
    let size: Int64
    let kindRank: Int
  }

  public static func apply(
    _ entries: [FileEntry],
    showHidden: Bool,
    query: String,
    sort: EntrySort,
    ascending: Bool,
    foldersFirst: Bool = true
  ) -> [FileEntry] {
    if !PerfConfig.o3PrecomputedSortAndFilter {
      return applyBaseline(entries, showHidden: showHidden, query: query, sort: sort, ascending: ascending, foldersFirst: foldersFirst)
    }

    let locale = NativeLanguage.formatLocale
    let textOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    let nameOptions: String.CompareOptions = [.numeric, .caseInsensitive, .diacriticInsensitive]

    let hasQuery = !query.isEmpty
    let queryIsASCII = hasQuery && isFastASCII(query)
    let queryLowerBytes: [UInt8] = queryIsASCII ? query.utf8.map { ($0 >= 65 && $0 <= 90) ? ($0 &+ 32) : $0 } : []

    // Phase 1: Filter & build compact value-type records (zero ARC swaps during sort!)
    var records: [SortRecord] = []
    records.reserveCapacity(entries.count)

    // For .kind sort, deduplicate distinct kind strings (typically ~10-30 unique values) and sort them once!
    var kindIDByString: [String: Int] = [:]
    var distinctKinds: [String] = []

    for (idx, entry) in entries.enumerated() {
      if !showHidden && entry.isHidden { continue }
      let ascii = isFastASCII(entry.name)
      if hasQuery {
        if queryIsASCII && ascii {
          if !asciiContainsCaseInsensitive(entry.name, needleLower: queryLowerBytes) { continue }
        } else {
          if entry.name.range(of: query, options: textOptions, locale: locale) == nil { continue }
        }
      }

      var hasDate = false
      var dateVal = 0.0
      switch sort {
      case .modified:
        if let d = entry.modified { hasDate = true; dateVal = d.timeIntervalSinceReferenceDate }
      case .created:
        if let d = entry.created { hasDate = true; dateVal = d.timeIntervalSinceReferenceDate }
      case .added:
        if let d = entry.added { hasDate = true; dateVal = d.timeIntervalSinceReferenceDate }
      default:
        break
      }

      var kID = 0
      if sort == .kind {
        let k = entry.kind
        if let existing = kindIDByString[k] {
          kID = existing
        } else {
          kID = distinctKinds.count
          distinctKinds.append(k)
          kindIDByString[k] = kID
        }
      }

      records.append(SortRecord(
        index: idx,
        isDirectory: entry.isDirectory,
        isASCII: ascii,
        hasDate: hasDate,
        dateValue: dateVal,
        size: entry.size,
        kindRank: kID
      ))
    }

    if sort == .kind && distinctKinds.count > 1 {
      let sortedKindIndices = (0..<distinctKinds.count).sorted {
        distinctKinds[$0].compare(distinctKinds[$1], options: nameOptions, locale: locale) == .orderedAscending
      }
      var rankByID = [Int](repeating: 0, count: distinctKinds.count)
      // Distinct spellings can collate equally (e.g. 01 and 1). Give
      // them one rank so name and literal path still resolve those ties.
      var rank = 0
      for (position, id) in sortedKindIndices.enumerated() {
        if position > 0 {
          let previous = sortedKindIndices[position - 1]
          if distinctKinds[previous].compare(distinctKinds[id], options: nameOptions, locale: locale) != .orderedSame {
            rank += 1
          }
        }
        rankByID[id] = rank
      }
      for i in records.indices {
        let r = records[i]
        records[i] = SortRecord(
          index: r.index,
          isDirectory: r.isDirectory,
          isASCII: r.isASCII,
          hasDate: r.hasDate,
          dateValue: r.dateValue,
          size: r.size,
          kindRank: rankByID[r.kindRank]
        )
      }
    }

    @inline(__always)
    func compareNames(_ left: SortRecord, _ right: SortRecord) -> ComparisonResult {
      let ln = entries[left.index].name
      let rn = entries[right.index].name
      if left.isASCII && right.isASCII, let fast = compareFastASCII(ln, rn) {
        return fast
      }
      return ln.compare(rn, options: nameOptions, locale: locale)
    }

    // Phase 2: Sort compact value-type SortRecords
    records.sort { left, right in
      if foldersFirst && left.isDirectory != right.isDirectory { return left.isDirectory }
      var order: ComparisonResult
      switch sort {
      case .name:
        order = compareNames(left, right)
      case .modified, .created, .added:
        if left.hasDate != right.hasDate {
          order = left.hasDate ? .orderedDescending : .orderedAscending
        } else if !left.hasDate {
          order = .orderedSame
        } else if left.dateValue < right.dateValue {
          order = .orderedAscending
        } else if left.dateValue > right.dateValue {
          order = .orderedDescending
        } else {
          order = .orderedSame
        }
      case .size:
        if left.size < right.size { order = .orderedAscending }
        else if left.size > right.size { order = .orderedDescending }
        else { order = .orderedSame }
      case .kind:
        if left.kindRank < right.kindRank { order = .orderedAscending }
        else if left.kindRank > right.kindRank { order = .orderedDescending }
        else { order = .orderedSame }
      }
      if order == .orderedSame {
        order = compareNames(left, right)
      }
      if order == .orderedSame {
        order = entries[left.index].url.path.compare(entries[right.index].url.path, options: .literal)
      }
      return ascending ? order == .orderedAscending : order == .orderedDescending
    }

    // Phase 3: Materialize final [FileEntry] in a single linear pass
    var result: [FileEntry] = []
    result.reserveCapacity(records.count)
    for r in records {
      result.append(entries[r.index])
    }
    return result
  }

  private static func applyBaseline(
    _ entries: [FileEntry],
    showHidden: Bool,
    query: String,
    sort: EntrySort,
    ascending: Bool,
    foldersFirst: Bool
  ) -> [FileEntry] {
    let locale = NativeLanguage.formatLocale
    let textOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    let nameOptions: String.CompareOptions = [.numeric, .caseInsensitive, .diacriticInsensitive]
    let kinds: [String: String] = sort == .kind ? Dictionary(entries.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first }) : [:]
    return entries.filter { entry in
      (showHidden || !entry.isHidden)
        && (query.isEmpty || entry.name.range(of: query, options: textOptions, locale: locale) != nil)
    }.sorted { left, right in
      if foldersFirst && left.isDirectory != right.isDirectory { return left.isDirectory }

      var order: ComparisonResult
      switch sort {
      case .name:
        order = left.name.compare(right.name, options: nameOptions, locale: locale)
      case .modified, .created, .added:
        let leftDate = sort == .added ? left.added : sort == .created ? left.created : left.modified
        let rightDate = sort == .added ? right.added : sort == .created ? right.created : right.modified
        switch (leftDate, rightDate) {
        case let (leftDate?, rightDate?): order = compare(leftDate, rightDate)
        case (nil, .some): order = .orderedAscending
        case (.some, nil): order = .orderedDescending
        case (nil, nil): order = .orderedSame
        }
      case .size:
        order = compare(left.size, right.size)
      case .kind:
        order = (kinds[left.id] ?? left.kind).compare(kinds[right.id] ?? right.kind, options: nameOptions, locale: locale)
      }
      if order == .orderedSame {
        order = left.name.compare(right.name, options: nameOptions, locale: locale)
      }
      if order == .orderedSame {
        order = left.url.path.compare(right.url.path, options: .literal)
      }
      return ascending ? order == .orderedAscending : order == .orderedDescending
    }
  }

  private static func compare<Value: Comparable>(_ left: Value, _ right: Value) -> ComparisonResult {
    if left < right { return .orderedAscending }
    if left > right { return .orderedDescending }
    return .orderedSame
  }
}

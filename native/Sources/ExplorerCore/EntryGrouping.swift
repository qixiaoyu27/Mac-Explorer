import Foundation

public enum EntryGroupMode: String, Sendable { case none, modified, created, kind }
public struct EntryGroup: Sendable {
  public let id: String
  public let title: String
  public let entries: [FileEntry]
}
public enum EntryGrouping {
  /// Calendar intervals respect locale, time zone, daylight saving, and week boundaries.
  public static func apply(_ entries: [FileEntry], mode: EntryGroupMode, newestFirst: Bool = true,
                           foldersFirst: Bool = true, now: Date = Date(), calendar: Calendar = .current) -> [EntryGroup] {
    guard mode != .none else { return [] }
    if !PerfConfig.o6UIAndTransferTightening {
      return applyBaseline(entries, mode: mode, newestFirst: newestFirst, foldersFirst: foldersFirst, now: now, calendar: calendar)
    }

    let foldersTitle = NL("文件夹")

    if mode == .kind {
      var folderBucket: [FileEntry] = []
      var kindOrder: [String] = []
      var kindBuckets: [String: [FileEntry]] = [:]
      for entry in entries {
        if foldersFirst && entry.isDirectory {
          folderBucket.append(entry)
          continue
        }
        let k = entry.kind
        if kindBuckets[k] == nil {
          kindOrder.append(k)
          kindBuckets[k] = [entry]
        } else {
          kindBuckets[k]!.append(entry)
        }
      }
      kindOrder.sort { a, b in
        let comparison = a.localizedStandardCompare(b)
        return newestFirst ? comparison == .orderedDescending : comparison == .orderedAscending
      }
      var result: [EntryGroup] = []
      result.reserveCapacity(kindOrder.count + (folderBucket.isEmpty ? 0 : 1))
      if !folderBucket.isEmpty {
        result.append(EntryGroup(id: "folders", title: foldersTitle, entries: folderBucket))
      }
      for k in kindOrder {
        result.append(EntryGroup(id: "kind:" + k, title: k, entries: kindBuckets[k]!))
      }
      return result
    }

    // Fixed-index buckets for date grouping (zero per-entry Dictionary hashing & zero per-entry NL calls)
    // 0: folders, 1: future, 2: today, 3: yesterday, 4: week, 5: last-week, 6: month, 7: last-month, 8: older, 9: unknown
    let today = calendar.startOfDay(for: now)
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
    let week = calendar.dateInterval(of: .weekOfYear, for: now)!.start
    let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: week)!
    let month = calendar.dateInterval(of: .month, for: now)!.start
    let lastMonth = calendar.date(byAdding: .month, value: -1, to: month)!

    let tTomorrow = tomorrow.timeIntervalSinceReferenceDate
    let tToday = today.timeIntervalSinceReferenceDate
    let tYesterday = yesterday.timeIntervalSinceReferenceDate
    let tWeek = week.timeIntervalSinceReferenceDate
    let tLastWeek = lastWeek.timeIntervalSinceReferenceDate
    let tMonth = month.timeIntervalSinceReferenceDate
    let tLastMonth = lastMonth.timeIntervalSinceReferenceDate

    let ids = ["folders", "future", "today", "yesterday", "week", "last-week", "month", "last-month", "older", "unknown"]
    let titles = [
      foldersTitle,
      NL("将来"),
      NL("今天"),
      NL("昨天"),
      NL("本周早些时候"),
      NL("上周"),
      NL("本月早些时候"),
      NL("上个月"),
      NL("更早"),
      NL("日期未知"),
    ]
    var buckets = [[FileEntry]](repeating: [], count: 10)
    let useCreated = mode == .created
    for entry in entries {
      if foldersFirst && entry.isDirectory {
        buckets[0].append(entry)
        continue
      }
      guard let date = useCreated ? entry.created : entry.modified else {
        buckets[9].append(entry)
        continue
      }
      let t = date.timeIntervalSinceReferenceDate
      let idx: Int
      if t >= tTomorrow { idx = 1 }
      else if t >= tToday { idx = 2 }
      else if t >= tYesterday { idx = 3 }
      else if t >= tWeek { idx = 4 }
      else if t >= tLastWeek { idx = 5 }
      else if t >= tMonth { idx = 6 }
      else if t >= tLastMonth { idx = 7 }
      else { idx = 8 }
      buckets[idx].append(entry)
    }

    var result: [EntryGroup] = []
    result.reserveCapacity(10)
    if !buckets[0].isEmpty {
      result.append(EntryGroup(id: ids[0], title: titles[0], entries: buckets[0]))
    }
    let dateRange: [Int] = newestFirst ? [1, 2, 3, 4, 5, 6, 7, 8] : [8, 7, 6, 5, 4, 3, 2, 1]
    for idx in dateRange where !buckets[idx].isEmpty {
      result.append(EntryGroup(id: ids[idx], title: titles[idx], entries: buckets[idx]))
    }
    if !buckets[9].isEmpty {
      result.append(EntryGroup(id: ids[9], title: titles[9], entries: buckets[9]))
    }
    return result
  }

  private static func applyBaseline(_ entries: [FileEntry], mode: EntryGroupMode, newestFirst: Bool,
                                    foldersFirst: Bool, now: Date, calendar: Calendar) -> [EntryGroup] {
    let today = calendar.startOfDay(for: now)
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
    let week = calendar.dateInterval(of: .weekOfYear, for: now)!.start
    let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: week)!
    let month = calendar.dateInterval(of: .month, for: now)!.start
    let lastMonth = calendar.date(byAdding: .month, value: -1, to: month)!
    func bucket(_ entry: FileEntry) -> (String, String, Int) {
      if foldersFirst && entry.isDirectory { return ("folders", NL("文件夹"), -1) }
      if mode == .kind { return ("kind:" + entry.kind, entry.kind, 0) }
      guard let date = mode == .created ? entry.created : entry.modified else { return ("unknown", NL("日期未知"), 8) }
      if date >= tomorrow { return ("future", NL("将来"), 0) }
      if date >= today { return ("today", NL("今天"), 1) }
      if date >= yesterday { return ("yesterday", NL("昨天"), 2) }
      if date >= week { return ("week", NL("本周早些时候"), 3) }
      if date >= lastWeek { return ("last-week", NL("上周"), 4) }
      if date >= month { return ("month", NL("本月早些时候"), 5) }
      if date >= lastMonth { return ("last-month", NL("上个月"), 6) }
      return ("older", NL("更早"), 7)
    }
    var buckets: [String: [FileEntry]] = [:], titles: [String: String] = [:], ranks: [String: Int] = [:]
    for entry in entries {
      let (key, title, rank) = bucket(entry)
      buckets[key, default: []].append(entry); titles[key] = title; ranks[key] = rank
    }
    let keys = buckets.keys.sorted { a, b in
      if a == "folders" || b == "folders" { return a == "folders" }
      if a == "unknown" || b == "unknown" { return b == "unknown" }
      if mode == .kind {
        let comparison = titles[a]!.localizedStandardCompare(titles[b]!)
        return newestFirst ? comparison == .orderedDescending : comparison == .orderedAscending
      }
      return newestFirst ? ranks[a]! < ranks[b]! : ranks[a]! > ranks[b]!
    }
    return keys.map { EntryGroup(id: $0, title: titles[$0]!, entries: buckets[$0]!) }
  }
}

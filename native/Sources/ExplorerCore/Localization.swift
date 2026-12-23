import Foundation

public enum PerfConfig {
  /// O1: Cached localization + static FileEntry.kind table (zero per-call regex/dict allocation)
  public static var o1LocalizationAndKind = true
  /// O2: Bulk directory enumeration via macOS getattrlistbulk(2)
  public static var o2BulkDirectoryRead = true
  /// O3: Precomputed sort keys, index-permutation sort & ICU-calibrated ASCII collation fast-path
  public static var o3PrecomputedSortAndFilter = true
  /// O4: Native in-process icon/thumbnail pipeline, type-level cache, fast binding & byte-budget LRU
  public static var o4NativeIconPipeline = true
  /// O5: Two-stage parallel lightweight directory search with static filter sets
  public static var o5TwoStageParallelSearch = true
  /// O6: UI render/grouping tightening + VerifiedTransfer fstatfs cache & bounded concurrent small-file copy
  public static var o6UIAndTransferTightening = true
  /// O7: Batch loose-file transfer/trash, local APFS getattrlistbulk capture/restore, and parallel FD TrashStore
  public static var o7BatchTransferAndTrash = true

  public static func applyEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) {
    func flag(_ key: String, default fallback: Bool) -> Bool {
      guard let v = env[key] else { return fallback }
      return v != "0" && v.lowercased() != "false"
    }
    o1LocalizationAndKind = flag("PERF_O1", default: true)
    o2BulkDirectoryRead = flag("PERF_O2", default: true)
    o3PrecomputedSortAndFilter = flag("PERF_O3", default: true)
    o4NativeIconPipeline = flag("PERF_O4", default: true)
    o5TwoStageParallelSearch = flag("PERF_O5", default: true)
    o6UIAndTransferTightening = flag("PERF_O6", default: true)
    o7BatchTransferAndTrash = flag("PERF_O7", default: true)
    NativeLanguage.invalidateCache()
  }
}

public enum NativeLanguage {
  private static let lock = NSLock()
  private static var savedMode = "system"
  private static var cachedSystemLocale: String?
  private static var cachedResolvedLocale: String?
  private static var cachedFormatLocale: Locale?
  private static var cacheGeneration: UInt64 = 1
  private static var dictionaries: [String: [String: String]] = [:]

  public static var generation: UInt64 {
    lock.lock(); defer { lock.unlock() }; return cacheGeneration
  }

  public static func invalidateCache() {
    lock.lock()
    cachedSystemLocale = nil
    cachedResolvedLocale = nil
    cachedFormatLocale = nil
    cacheGeneration &+= 1
    lock.unlock()
  }

  public static var mode: String {
    get { lock.lock(); defer { lock.unlock() }; return savedMode }
    set {
      lock.lock()
      savedMode = ["system", "zh-CN", "zh-TW", "en"].contains(newValue) ? newValue : "system"
      cachedResolvedLocale = nil
      cachedFormatLocale = nil
      cacheGeneration &+= 1
      lock.unlock()
    }
  }

  private static func resolveSystemLocale() -> String {
    let preferred = Locale.preferredLanguages.first?.replacingOccurrences(of: "_", with: "-").lowercased() ?? "en"
    guard preferred.hasPrefix("zh") else { return "en" }
    return preferred.contains("hant") || preferred.split(separator: "-").contains(where: { ["tw", "hk", "mo"].contains(String($0)) }) ? "zh-TW" : "zh-CN"
  }

  public static var locale: String {
    if !PerfConfig.o1LocalizationAndKind {
      let mode = Self.mode
      if mode != "system" { return mode }
      return resolveSystemLocale()
    }
    lock.lock()
    if let resolved = cachedResolvedLocale {
      lock.unlock()
      return resolved
    }
    let currentMode = savedMode
    let resolved: String
    if currentMode != "system" {
      resolved = currentMode
    } else if let sys = cachedSystemLocale {
      resolved = sys
    } else {
      lock.unlock()
      let computed = resolveSystemLocale()
      lock.lock()
      cachedSystemLocale = computed
      if savedMode == "system" { cachedResolvedLocale = computed }
      lock.unlock()
      return computed
    }
    cachedResolvedLocale = resolved
    lock.unlock()
    return resolved
  }

  public static var formatLocale: Locale {
    if !PerfConfig.o1LocalizationAndKind {
      return Locale(identifier: locale)
    }
    lock.lock()
    if let cached = cachedFormatLocale {
      lock.unlock()
      return cached
    }
    lock.unlock()
    let loc = Locale(identifier: locale)
    lock.lock()
    cachedFormatLocale = loc
    lock.unlock()
    return loc
  }

  public static func load(from directory: URL) {
    for locale in ["en", "zh-TW"] {
      if let data = try? Data(contentsOf: directory.appendingPathComponent(locale + ".json")),
         let dictionary = try? JSONDecoder().decode([String: String].self, from: data) {
        lock.lock()
        dictionaries[locale] = dictionary
        lock.unlock()
      }
    }
    lock.lock()
    cacheGeneration &+= 1
    lock.unlock()
  }

  private static func formatPlaceholders(_ template: String, _ values: [String]) -> String {
    guard template.contains("{") else { return template }
    var out = ""
    out.reserveCapacity(template.count + values.reduce(0) { $0 + $1.count })
    var i = template.startIndex
    let end = template.endIndex
    while i < end {
      let ch = template[i]
      if ch == "{" {
        var j = template.index(after: i)
        var num = 0
        var hasDigits = false
        while j < end, let ascii = template[j].asciiValue, ascii >= 48 && ascii <= 57 {
          hasDigits = true
          num = num &* 10 &+ Int(ascii - 48)
          j = template.index(after: j)
        }
        if hasDigits && j < end && template[j] == "}" {
          if values.indices.contains(num) {
            out.append(values[num])
          } else {
            out.append(contentsOf: template[i...j])
          }
          i = template.index(after: j)
          continue
        }
      }
      out.append(ch)
      i = template.index(after: i)
    }
    return out
  }

  public static func translate(_ key: String, _ values: [String]) -> String {
    if !PerfConfig.o1LocalizationAndKind {
      let locale = Self.locale
      lock.lock(); let template = dictionaries[locale]?[key] ?? key; lock.unlock()
      let expression = try! NSRegularExpression(pattern: #"\{(\d+)\}"#)
      let value = NSMutableString(string: template)
      for match in expression.matches(in: template, range: NSRange(location: 0, length: (template as NSString).length)).reversed() {
        if let index = Int((template as NSString).substring(with: match.range(at: 1))), values.indices.contains(index) {
          value.replaceCharacters(in: match.range, with: values[index])
        }
      }
      return value as String
    }

    let currentLocale = Self.locale
    let template: String
    if currentLocale == "zh-CN" {
      template = key
    } else {
      lock.lock()
      template = dictionaries[currentLocale]?[key] ?? key
      lock.unlock()
    }
    if values.isEmpty { return template }
    return formatPlaceholders(template, values)
  }

  public static func translateStatic(_ key: String) -> String {
    if !PerfConfig.o1LocalizationAndKind {
      return translate(key, [])
    }
    let currentLocale = Self.locale
    if currentLocale == "zh-CN" { return key }
    lock.lock()
    let template = dictionaries[currentLocale]?[key] ?? key
    lock.unlock()
    return template
  }
}

public func NL(_ key: String) -> String { NativeLanguage.translateStatic(key) }
public func NL(_ key: String, _ values: Any...) -> String { NativeLanguage.translate(key, values.map { String(describing: $0) }) }

import AppKit
import ExplorerCore
import Darwin

private func uptimeMs() -> Double {
  Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000.0
}

private func currentPhysFootprintBytes() -> UInt64 {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
  let kr = withUnsafeMutablePointer(to: &info) { ptr in
    ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return kr == KERN_SUCCESS ? info.phys_footprint : 0
}

private func peakRSSBytes() -> UInt64 {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  return UInt64(usage.ru_maxrss)
}

@main
enum PerfBenchUI {
  struct Failure: Error, CustomStringConvertible { let description: String }

  @MainActor
  static func main() async {
    do { try await run() }
    catch {
      fputs("PerfBenchUI FAILED: \(error)\n", stderr)
      exit(1)
    }
  }

  @MainActor
  static func until(_ label: String = "", timeout: TimeInterval = 60, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
      guard Date() < deadline else { throw Failure(description: "Timed out waiting for condition: \(label)") }
      try await Task.sleep(nanoseconds: 2_000_000)
    }
  }

  @MainActor
  static func run() async throws {
    let args = CommandLine.arguments
    guard args.count >= 4 else {
      fputs("Usage: PerfBenchUI <locales-dir> <fixtures-dir> <output-json> [trials]\n", stderr)
      exit(2)
    }
    let localesDir = URL(fileURLWithPath: args[1])
    let fixturesDir = URL(fileURLWithPath: args[2])
    let outputPath = URL(fileURLWithPath: args[3])
    let trials = args.count >= 5 ? (Int(args[4]) ?? 7) : 7

    NSApplication.shared.setActivationPolicy(.prohibited)
    NativeLanguage.load(from: localesDir)
    NativeLanguage.mode = "zh-CN"

    #if PERF_CONFIG_ENABLED
    PerfConfig.applyEnvironment()
    #endif

    // Verify file-icon helper is actually present in Bundle.main for authentic baseline!
    let hasFileIconHelper = Bundle.main.url(forResource: "file-icon", withExtension: nil) != nil

    var results: [String: Any] = [:]
    var checks: [String: String] = [:]
    var memory: [String: Any] = [:]
    memory["has_file_icon_helper"] = hasFileIconHelper
    memory["start_phys_bytes"] = currentPhysFootprintBytes()

    // W4: IconLoader benchmarks
    let sameTypeDir = fixturesDir.appendingPathComponent("icons_sametype_200")
    let sameTypeEntries = try DirectoryReader.read(sameTypeDir).entries.sorted { $0.name < $1.name }

    let mixedMediaDir = fixturesDir.appendingPathComponent("icons_media_90")
    let mixedMediaEntries = try DirectoryReader.read(mixedMediaDir).entries.sorted { $0.name < $1.name }

    // W4a: 200 same-type documents (.md/.swift/.txt), cold cache
    do {
      let loader = IconLoader()
      var samples: [Double] = []
      var lastCheck = ""
      let iconTrials = min(trials, 5)
      for i in 0..<(1 + iconTrials) {
        loader.clear()
        var done = 0
        var validImages = 0
        let t0 = uptimeMs()
        for entry in sameTypeEntries {
          _ = loader.request(entry, pixels: 128) { img in
            done += 1
            if img.size.width > 0 { validImages += 1 }
          }
        }
        try await until("W4a same-type icons", timeout: 60) { done == sameTypeEntries.count && loader.isIdle }
        let dt = uptimeMs() - t0
        lastCheck = "done=\(done),valid=\(validImages),loads=\(loader.loads)"
        if i >= 1 { samples.append(dt) }
      }
      results["W4a_IconsSameType_200"] = samples
      checks["W4a_IconsSameType_200"] = lastCheck
    }

    // W4b: 90 mixed media (50 PNG/JPG + 20 PDF + 20 docs), cold cache
    do {
      let loader = IconLoader()
      var samples: [Double] = []
      var lastCheck = ""
      let iconTrials = min(trials, 5)
      for i in 0..<(1 + iconTrials) {
        loader.clear()
        var done = 0
        var validImages = 0
        let t0 = uptimeMs()
        for entry in mixedMediaEntries {
          _ = loader.request(entry, pixels: 128) { img in
            done += 1
            if img.size.width > 0 { validImages += 1 }
          }
        }
        try await until("W4b mixed media icons", timeout: 90) { done == mixedMediaEntries.count && loader.isIdle }
        let dt = uptimeMs() - t0
        lastCheck = "done=\(done),valid=\(validImages),loads=\(loader.loads)"
        if i >= 1 { samples.append(dt) }
      }
      results["W4b_IconsMixedMedia_90"] = samples
      checks["W4b_IconsMixedMedia_90"] = lastCheck
    }

    // W4c: Synchronous main-thread time of 500 IconLoader.request cache-hit calls
    do {
      let loader = IconLoader()
      var preDone = 0
      for entry in sameTypeEntries {
        _ = loader.request(entry, pixels: 128) { _ in preDone += 1 }
      }
      try await until("W4c prewarm", timeout: 60) { preDone == sameTypeEntries.count && loader.isIdle }
      var samples: [Double] = []
      var lastCheck = ""
      for i in 0..<(2 + trials) {
        var syncHits = 0
        let t0 = uptimeMs()
        for k in 0..<500 {
          let entry = sameTypeEntries[k % sameTypeEntries.count]
          _ = loader.request(entry, pixels: 128) { _ in syncHits += 1 }
        }
        let dt = uptimeMs() - t0
        lastCheck = "hits=\(syncHits)"
        if i >= 2 { samples.append(dt) }
      }
      results["W4c_IconCacheHitMainThread_500"] = samples
      checks["W4c_IconCacheHitMainThread_500"] = lastCheck
    }

    memory["after_icons_phys_bytes"] = currentPhysFootprintBytes()

    // W7: Headless BrowserController End-to-End benchmarks over 5,000-file folder
    let flat5k = fixturesDir.appendingPathComponent("flat_5000")
    let suite = "local.macexplorer.perf." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defaults.set(false, forKey: "versionControl")
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1200, height: 760),
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let browser = BrowserController(initial: flat5k, defaults: defaults)
    browser.home = fixturesDir
    browser.filePasteboard = NSPasteboard(name: .init(suite))
    window.contentViewController = browser
    defer {
      browser.stopObserving()
      window.close()
      browser.filePasteboard.releaseGlobally()
      defaults.removePersistentDomain(forName: suite)
    }

    // W7a: Cold open 5,000-file folder -> ready + layout + first 25 details rows materialized + icons idle
    do {
      var samples: [Double] = []
      var lastCheck = ""
      let uiTrials = min(trials, 7)
      for i in 0..<(1 + uiTrials) {
        IconLoader.shared.clear()
        browser.mode = .details
        browser.groupMode = .none
        browser.sort = .name
        browser.ascending = true
        let t0 = uptimeMs()
        browser.reload()
        try await until("W7a cold open 5k (entries=\(browser.entries.count))", timeout: 30) { !browser.loading && (browser.snapshot?.entries.count ?? 0) == 5000 }
        window.contentView?.layoutSubtreeIfNeeded()
        browser.table.layoutSubtreeIfNeeded()
        let colCount = browser.table.numberOfColumns
        let rowsToBuild = min(25, browser.table.numberOfRows)
        for r in 0..<rowsToBuild {
          for c in 0..<colCount {
            _ = browser.table.view(atColumn: c, row: r, makeIfNecessary: true)
          }
        }
        try await until("W7a icons idle", timeout: 30) { IconLoader.shared.isIdle }
        let dt = uptimeMs() - t0
        lastCheck = "entries=\(browser.entries.count),rows=\(rowsToBuild),cols=\(colCount)"
        if i >= 1 { samples.append(dt) }
      }
      results["W7a_E2E_ColdOpen5k"] = samples
      checks["W7a_E2E_ColdOpen5k"] = lastCheck
    }

    // W7b: Main-thread Details cell materialization simulating 250-row scroll (Name + Modified + Created + Kind + Size)
    do {
      browser.mode = .details
      browser.groupMode = .none
      browser.updateMode(persist: false)
      window.contentView?.layoutSubtreeIfNeeded()
      let colCount = browser.table.numberOfColumns
      var samples: [Double] = []
      var lastCheck = ""
      for i in 0..<(2 + trials) {
        let startRow = (i * 250) % 4500
        let t0 = uptimeMs()
        var built = 0
        for r in startRow..<(startRow + 250) {
          for c in 0..<colCount {
            if browser.table.view(atColumn: c, row: r, makeIfNecessary: true) != nil { built += 1 }
          }
        }
        let dt = uptimeMs() - t0
        try await until("W7b icons idle", timeout: 30) { IconLoader.shared.isIdle }
        lastCheck = "cells=\(built),cols=\(colCount)"
        if i >= 2 { samples.append(dt) }
      }
      results["W7b_DetailsCellScroll250"] = samples
      checks["W7b_DetailsCellScroll250"] = lastCheck
    }

    // W7c: Mode switching + Group-by-Kind cycle over 5,000 files
    do {
      var samples: [Double] = []
      var lastCheck = ""
      for i in 0..<(2 + trials) {
        let t0 = uptimeMs()
        browser.mode = .icons; browser.updateMode(persist: false)
        window.contentView?.layoutSubtreeIfNeeded()
        browser.mode = .list; browser.updateMode(persist: false)
        window.contentView?.layoutSubtreeIfNeeded()
        browser.mode = .details; browser.updateMode(persist: false)
        browser.setGrouping(.kind)
        window.contentView?.layoutSubtreeIfNeeded()
        browser.setGrouping(.none)
        window.contentView?.layoutSubtreeIfNeeded()
        let dt = uptimeMs() - t0
        try await until("W7c icons idle", timeout: 30) { IconLoader.shared.isIdle }
        lastCheck = "entries=\(browser.entries.count),displayRows=\(browser.displayRows.count)"
        if i >= 2 { samples.append(dt) }
      }
      results["W7c_ModeSwitchAndGroup5k"] = samples
      checks["W7c_ModeSwitchAndGroup5k"] = lastCheck
    }

    guard !NSApp.windows.contains(where: { $0.isVisible }) else {
      throw Failure(description: "Background policy violated: a window became visible!")
    }

    memory["end_phys_bytes"] = currentPhysFootprintBytes()
    memory["peak_rss_bytes"] = peakRSSBytes()

    let payload: [String: Any] = [
      "results": results,
      "checks": checks,
      "memory": memory,
    ]
    let json = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    try json.write(to: outputPath)
  }
}

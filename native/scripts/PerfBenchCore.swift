import Foundation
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

private func fnv1a64(_ strings: [String]) -> UInt64 {
  var hash: UInt64 = 14695981039346656037
  for s in strings {
    for b in s.utf8 {
      hash ^= UInt64(b)
      hash &*= 1099511628211
    }
    hash ^= 0xFF
    hash &*= 1099511628211
  }
  return hash
}

private func measure(warmups: Int, trials: Int, body: () throws -> String) throws -> ([Double], String) {
  var lastCheck = ""
  for _ in 0..<warmups {
    lastCheck = try autoreleasepool { try body() }
  }
  var samples: [Double] = []
  samples.reserveCapacity(trials)
  for _ in 0..<trials {
    let t0 = uptimeMs()
    lastCheck = try autoreleasepool { try body() }
    let dt = uptimeMs() - t0
    samples.append(dt)
  }
  return (samples, lastCheck)
}

@main
enum PerfBenchCore {
  static func main() {
    do { try run() }
    catch {
      fputs("PerfBenchCore FAILED: \(error)\n", stderr)
      exit(1)
    }
  }

  static func run() throws {
    let args = CommandLine.arguments
    guard args.count >= 4 else {
      fputs("Usage: PerfBenchCore <locales-dir> <fixtures-dir> <output-json> [trials]\n", stderr)
      exit(2)
    }
    let localesDir = URL(fileURLWithPath: args[1])
    let fixturesDir = URL(fileURLWithPath: args[2])
    let outputPath = URL(fileURLWithPath: args[3])
    let trials = args.count >= 5 ? (Int(args[4]) ?? 9) : 9
    let warmups = 2

    NativeLanguage.load(from: localesDir)
    NativeLanguage.mode = "zh-CN"

    #if PERF_CONFIG_ENABLED
    PerfConfig.applyEnvironment()
    #endif

    var results: [String: Any] = [:]
    var checks: [String: String] = [:]
    var memory: [String: Any] = [:]

    memory["start_phys_bytes"] = currentPhysFootprintBytes()

    // W1: DirectoryReader across scales
    for scale in [500, 2000, 10000, 30000] {
      let dir = fixturesDir.appendingPathComponent("flat_\(scale)")
      let (samples, check) = try measure(warmups: warmups, trials: trials) {
        let snap = try DirectoryReader.read(dir)
        return "count=\(snap.entries.count),skipped=\(snap.skippedCount)"
      }
      results["W1_DirRead_\(scale)"] = samples
      checks["W1_DirRead_\(scale)"] = check
    }

    // Pre-read 2k, 10k, 30k snapshots for CPU workloads W2 & W3
    let snap2k = try DirectoryReader.read(fixturesDir.appendingPathComponent("flat_2000"))
    let snap10k = try DirectoryReader.read(fixturesDir.appendingPathComponent("flat_10000"))
    let snap30k = try DirectoryReader.read(fixturesDir.appendingPathComponent("flat_30000"))

    memory["after_read_phys_bytes"] = currentPhysFootprintBytes()

    // W2: EntryQuery sort & filter
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap2k.entries, showHidden: false, query: "", sort: .name, ascending: true)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2a_NameSort_2k"] = s; checks["W2a_NameSort_2k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap10k.entries, showHidden: false, query: "", sort: .name, ascending: true)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2a_NameSort_10k"] = s; checks["W2a_NameSort_10k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap30k.entries, showHidden: false, query: "", sort: .name, ascending: true)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2a_NameSort_30k"] = s; checks["W2a_NameSort_30k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap10k.entries, showHidden: false, query: "", sort: .kind, ascending: true)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2b_KindSort_10k"] = s; checks["W2b_KindSort_10k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap10k.entries, showHidden: false, query: "", sort: .modified, ascending: false)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2c_ModSort_10k"] = s; checks["W2c_ModSort_10k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryQuery.apply(snap10k.entries, showHidden: false, query: "report", sort: .name, ascending: true)
        return "n=\(out.count),h=\(fnv1a64(out.map(\.name)))"
      }
      results["W2d_Filter_10k"] = s; checks["W2d_Filter_10k"] = c
    }

    // W3: EntryGrouping
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryGrouping.apply(snap10k.entries, mode: .kind, newestFirst: false, foldersFirst: true)
        return "g=\(out.count),total=\(out.reduce(0) { $0 + $1.entries.count }),h=\(fnv1a64(out.map(\.id)))"
      }
      results["W3a_GroupKind_10k"] = s; checks["W3a_GroupKind_10k"] = c
    }
    do {
      let (s, c) = try measure(warmups: warmups, trials: trials) {
        let out = EntryGrouping.apply(snap10k.entries, mode: .modified, newestFirst: true, foldersFirst: true)
        return "g=\(out.count),total=\(out.reduce(0) { $0 + $1.entries.count }),h=\(fnv1a64(out.map(\.id)))"
      }
      results["W3b_GroupMod_10k"] = s; checks["W3b_GroupMod_10k"] = c
    }

    // W5: FileSearch across 20k nested tree
    let treeDir = fixturesDir.appendingPathComponent("tree_20k")
    do {
      let (s, c) = try measure(warmups: 1, trials: trials) {
        let out = try FileSearch.search(in: treeDir, query: "needle_target", showHidden: false, mode: .text)
        let paths = out.entries.map(\.id).sorted()
        return "n=\(out.entries.count),trunc=\(out.truncated),h=\(fnv1a64(paths))"
      }
      results["W5a_SearchRare_20k"] = s; checks["W5a_SearchRare_20k"] = c
    }
    do {
      let filters = FileSearchFilters(scope: .descendants, kind: .document, size: .small)
      let (s, c) = try measure(warmups: 1, trials: trials) {
        let out = try FileSearch.search(in: treeDir, query: "report_*.pdf", showHidden: false, mode: .wildcard, filters: filters)
        let paths = out.entries.map(\.id).sorted()
        return "n=\(out.entries.count),trunc=\(out.truncated),h=\(fnv1a64(paths))"
      }
      results["W5b_SearchWildcard_20k"] = s; checks["W5b_SearchWildcard_20k"] = c
    }
    do {
      let (s, c) = try measure(warmups: 1, trials: trials) {
        let out = try FileSearch.search(in: treeDir, query: "module_0", showHidden: false, mode: .text)
        let paths = out.entries.map(\.id).sorted()
        return "n=\(out.entries.count),trunc=\(out.truncated),h=\(fnv1a64(paths))"
      }
      results["W5c_SearchCommon_20k"] = s; checks["W5c_SearchCommon_20k"] = c
    }

    // W6: VerifiedTransfer small-file batch (500 files across 10 folders)
    let transferSrc = fixturesDir.appendingPathComponent("transfer_500")
    let scratchRoot = fixturesDir.appendingPathComponent("transfer_scratch_" + UUID().uuidString)
    let fm = FileManager.default
    try fm.createDirectory(at: scratchRoot, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: scratchRoot) }

    do {
      var samples: [Double] = []
      var lastCheck = ""
      let totalRuns = 1 + min(trials, 7)
      for i in 0..<totalRuns {
        let dst = scratchRoot.appendingPathComponent("desc_\(i)")
        var hooks = TransferHooks()
        hooks.descriptorCopy = true
        let t0 = uptimeMs()
        let item = try VerifiedTransfer.perform(transferSrc, to: dst, move: false, hooks: hooks)
        let dt = uptimeMs() - t0
        lastCheck = "outcome=\(item.outcome.rawValue),dates=\(item.datesVerified)"
        try? fm.removeItem(at: dst)
        if i >= 1 { samples.append(dt) }
      }
      results["W6a_TransferDescriptor_500"] = samples
      checks["W6a_TransferDescriptor_500"] = lastCheck
    }

    do {
      var samples: [Double] = []
      var lastCheck = ""
      let totalRuns = 1 + min(trials, 7)
      for i in 0..<totalRuns {
        let dst = scratchRoot.appendingPathComponent("sys_\(i)")
        let t0 = uptimeMs()
        let item = try VerifiedTransfer.perform(transferSrc, to: dst, move: false, hooks: TransferHooks())
        let dt = uptimeMs() - t0
        lastCheck = "outcome=\(item.outcome.rawValue),dates=\(item.datesVerified)"
        try? fm.removeItem(at: dst)
        if i >= 1 { samples.append(dt) }
      }
      results["W6b_TransferSystem_500"] = samples
      checks["W6b_TransferSystem_500"] = lastCheck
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

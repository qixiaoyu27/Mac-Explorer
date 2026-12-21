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

/// Non-clone full-data recursive copy via Darwin copyfile(3) (simulates cross-volume / non-CoW copy).
private func darwinCopyNoClone(_ src: URL, to dst: URL) throws {
  let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
  let rc = copyfile(src.path, dst.path, nil, flags)
  guard rc == 0 else {
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: dst.path])
  }
}

/// APFS clone recursive copy via Darwin copyfile(3) with COPYFILE_CLONE (Finder's underlying APFS primitive).
private func darwinCopyClone(_ src: URL, to dst: URL) throws {
  let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_EXCL | COPYFILE_NOFOLLOW | COPYFILE_CLONE)
  let rc = copyfile(src.path, dst.path, nil, flags)
  guard rc == 0 else {
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: dst.path])
  }
}

/// Fast 4-thread parallel recursive removal (used both as reference comparison and fast out-of-timer cleanup).
private func parallelRemoveTree(_ root: URL) throws {
  let fm = FileManager.default
  let top = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [])
  let lock = NSLock()
  var firstError: Error? = nil
  var idx = 0
  let workers = min(4, max(1, top.count))
  DispatchQueue.concurrentPerform(iterations: workers) { _ in
    let threadFM = FileManager()
    while true {
      lock.lock()
      if firstError != nil || idx >= top.count { lock.unlock(); return }
      let item = top[idx]; idx += 1
      lock.unlock()
      do { try threadFM.removeItem(at: item) }
      catch {
        lock.lock(); if firstError == nil { firstError = error }; lock.unlock(); return
      }
    }
  }
  if let firstError { throw firstError }
  try fm.removeItem(at: root)
}

/// Fast 4-thread parallel loose-file unlink (reference comparison).
private func parallelUnlinkFiles(_ urls: [URL]) throws {
  let lock = NSLock()
  var firstError: Error? = nil
  var idx = 0
  let workers = 4
  DispatchQueue.concurrentPerform(iterations: workers) { _ in
    while true {
      lock.lock()
      if firstError != nil || idx >= urls.count { lock.unlock(); return }
      let start = idx
      let end = min(idx + 256, urls.count)
      idx = end
      lock.unlock()
      for i in start..<end {
        if unlink(urls[i].path) != 0 {
          let err = errno
          lock.lock(); if firstError == nil { firstError = NSError(domain: NSPOSIXErrorDomain, code: Int(err)) }; lock.unlock(); return
        }
      }
    }
  }
  if let firstError { throw firstError }
}

private final class StageRecorder {
  private let lock = NSLock()
  private var totals: [String: Double] = [:]
  func record(_ timing: FileTransferTiming) {
    lock.lock()
    totals[timing.stage, default: 0] += timing.seconds * 1_000.0
    lock.unlock()
  }
  var snapshot: [String: Double] {
    lock.lock(); defer { lock.unlock() }; return totals
  }
}

@main
enum PerfBench20k {
  static func main() {
    do { try run() }
    catch {
      fputs("PerfBench20k FAILED: \(error)\n", stderr)
      exit(1)
    }
  }

  static func run() throws {
    let args = CommandLine.arguments
    guard args.count >= 5 else {
      fputs("Usage: PerfBench20k <mode: macos|b0|c6|c7> <locales-dir> <fixtures-dir> <output-json> [trials]\n", stderr)
      exit(2)
    }
    let mode = args[1]
    let localesDir = URL(fileURLWithPath: args[2])
    let fixturesDir = URL(fileURLWithPath: args[3])
    let outputPath = URL(fileURLWithPath: args[4])
    let trials = args.count >= 6 ? (Int(args[5]) ?? 3) : 3

    NativeLanguage.load(from: localesDir)
    NativeLanguage.mode = "zh-CN"

    if mode == "b0" {
      PerfConfig.o1LocalizationAndKind = false
      PerfConfig.o2BulkDirectoryRead = false
      PerfConfig.o3PrecomputedSortAndFilter = false
      PerfConfig.o4NativeIconPipeline = false
      PerfConfig.o5TwoStageParallelSearch = false
      PerfConfig.o6UIAndTransferTightening = false
      PerfConfig.o7BatchTransferAndTrash = false
    } else if mode == "c6" {
      PerfConfig.o1LocalizationAndKind = true
      PerfConfig.o2BulkDirectoryRead = true
      PerfConfig.o3PrecomputedSortAndFilter = true
      PerfConfig.o4NativeIconPipeline = true
      PerfConfig.o5TwoStageParallelSearch = true
      PerfConfig.o6UIAndTransferTightening = true
      PerfConfig.o7BatchTransferAndTrash = false
    } else {
      PerfConfig.o1LocalizationAndKind = true
      PerfConfig.o2BulkDirectoryRead = true
      PerfConfig.o3PrecomputedSortAndFilter = true
      PerfConfig.o4NativeIconPipeline = true
      PerfConfig.o5TwoStageParallelSearch = true
      PerfConfig.o6UIAndTransferTightening = true
      PerfConfig.o7BatchTransferAndTrash = true
    }

    let fm = FileManager.default
    let folder20kSrc = fixturesDir.appendingPathComponent("folder_20k")
    let loose20kSrc = fixturesDir.appendingPathComponent("loose_20k")
    let scratch = fm.temporaryDirectory.appendingPathComponent("mac-explorer-20k-scratch-\(mode)-\(UUID().uuidString)")
    try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? parallelRemoveTree(scratch) }

    var results: [String: [Double]] = [:]
    var breakdowns: [String: [String: Double]] = [:]
    var checks: [String: String] = [:]

    func runTimed(
      _ name: String,
      count: Int = trials,
      prepare: (Int) throws -> URL? = { _ in nil },
      cleanup: (Int, URL?) -> Void = { _, _ in },
      action: (Int, URL?) throws -> String
    ) throws {
      var samples: [Double] = []
      var lastCheck = ""
      for i in 0..<count {
        let ctx = try prepare(i)
        let t0 = uptimeMs()
        lastCheck = try autoreleasepool { try action(i, ctx) }
        let dt = uptimeMs() - t0
        cleanup(i, ctx)
        samples.append(dt)
        fputs("  [\(mode)] \(name) trial \(i+1)/\(count): \(String(format: "%.2f", dt)) ms (\(lastCheck))\n", stderr)
      }
      results[name] = samples
      checks[name] = lastCheck
    }

    // -------------------------------------------------------------------------
    // S1: Copy + Paste 1 Folder containing 20,000 files (APFS same volume)
    // -------------------------------------------------------------------------
    if mode == "macos" {
      try runTimed(
        "S1a_CopyFolder20k_APFSClone_FileManager",
        prepare: { i in scratch.appendingPathComponent("s1_fm_\(i)") },
        cleanup: { _, dst in if let dst { try? parallelRemoveTree(dst) } }
      ) { _, dst in
        try fm.copyItem(at: folder20kSrc, to: dst!)
        return "ok"
      }
      try runTimed(
        "S1b_CopyFolder20k_APFSClone_copyfile",
        prepare: { i in scratch.appendingPathComponent("s1_cf_\(i)") },
        cleanup: { _, dst in if let dst { try? parallelRemoveTree(dst) } }
      ) { _, dst in
        try darwinCopyClone(folder20kSrc, to: dst!)
        return "ok"
      }
      try runTimed(
        "S1c_CopyFolder20k_NoClone_FullWrite",
        prepare: { i in scratch.appendingPathComponent("s1_nc_\(i)") },
        cleanup: { _, dst in if let dst { try? parallelRemoveTree(dst) } }
      ) { _, dst in
        try darwinCopyNoClone(folder20kSrc, to: dst!)
        return "ok"
      }
    } else {
      var lastStages: [String: Double] = [:]
      try runTimed(
        "S1_CopyFolder20k_APFS",
        prepare: { i in
          let dstDir = scratch.appendingPathComponent("s1_dst_\(i)")
          try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
          return dstDir
        },
        cleanup: { _, dstDir in if let dstDir { try? parallelRemoveTree(dstDir) } }
      ) { _, dstDir in
        let recorder = StageRecorder()
        let control = FileTransferControl(onTiming: { recorder.record($0) })
        let res = FileActions.transfer([folder20kSrc], to: dstDir!, move: false, control: control)
        guard res.errors.isEmpty, res.succeeded.count == 1 else {
          throw NSError(domain: "Bench", code: 1, userInfo: [NSLocalizedDescriptionKey: "S1 errors: \(res.errors)"])
        }
        lastStages = recorder.snapshot
        return "ok,dates=\(res.transfers.first?.datesVerified ?? false)"
      }
      breakdowns["S1_CopyFolder20k_APFS"] = lastStages
    }

    // -------------------------------------------------------------------------
    // S2: Copy 1 Folder containing 20,000 files via Descriptor-Copy path (SMB/direct code path)
    // -------------------------------------------------------------------------
    if mode != "macos" {
      var lastStages: [String: Double] = [:]
      try runTimed(
        "S2_CopyFolder20k_DescriptorPath",
        prepare: { i in scratch.appendingPathComponent("s2_dst_\(i)") },
        cleanup: { _, dst in if let dst { try? parallelRemoveTree(dst) } }
      ) { _, dst in
        let recorder = StageRecorder()
        let control = FileTransferControl(onTiming: { recorder.record($0) })
        var hooks = TransferHooks()
        hooks.descriptorCopy = true
        hooks.control = control
        let item = try VerifiedTransfer.perform(folder20kSrc, to: dst!, move: false, hooks: hooks)
        guard item.outcome == .copied else {
          throw NSError(domain: "Bench", code: 2, userInfo: [NSLocalizedDescriptionKey: "S2 failed: \(item.message ?? "")"])
        }
        lastStages = recorder.snapshot
        return "ok,dates=\(item.datesVerified)"
      }
      breakdowns["S2_CopyFolder20k_DescriptorPath"] = lastStages
    }

    // -------------------------------------------------------------------------
    // S3: Copy + Paste 20,000 individually selected loose files (Ctrl+A -> Copy -> Paste)
    // -------------------------------------------------------------------------
    let looseURLs = try fm.contentsOfDirectory(at: loose20kSrc, includingPropertiesForKeys: nil, options: []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard looseURLs.count == 20_000 else {
      throw NSError(domain: "Bench", code: 3, userInfo: [NSLocalizedDescriptionKey: "Expected 20000 loose files, got \(looseURLs.count)"])
    }

    if mode == "macos" {
      try runTimed(
        "S3a_CopyLoose20k_FileManager",
        prepare: { i in
          let d = scratch.appendingPathComponent("s3_fm_\(i)")
          try fm.createDirectory(at: d, withIntermediateDirectories: true)
          return d
        },
        cleanup: { _, d in if let d { try? parallelRemoveTree(d) } }
      ) { _, d in
        for u in looseURLs {
          try fm.copyItem(at: u, to: d!.appendingPathComponent(u.lastPathComponent))
        }
        return "count=\(looseURLs.count)"
      }
      try runTimed(
        "S3b_CopyLoose20k_copyfileClone",
        prepare: { i in
          let d = scratch.appendingPathComponent("s3_cf_\(i)")
          try fm.createDirectory(at: d, withIntermediateDirectories: true)
          return d
        },
        cleanup: { _, d in if let d { try? parallelRemoveTree(d) } }
      ) { _, d in
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW | COPYFILE_CLONE)
        for u in looseURLs {
          let dst = d!.appendingPathComponent(u.lastPathComponent)
          guard copyfile(u.path, dst.path, nil, flags) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        }
        return "count=\(looseURLs.count)"
      }
    } else {
      let looseTrials = min(trials, 2)
      var lastStages: [String: Double] = [:]
      try runTimed(
        "S3_CopyLoose20k",
        count: looseTrials,
        prepare: { i in
          let d = scratch.appendingPathComponent("s3_dst_\(i)")
          try fm.createDirectory(at: d, withIntermediateDirectories: true)
          return d
        },
        cleanup: { _, d in if let d { try? parallelRemoveTree(d) } }
      ) { _, d in
        let recorder = StageRecorder()
        let control = FileTransferControl(onTiming: { recorder.record($0) })
        let res = FileActions.transfer(looseURLs, to: d!, move: false, control: control)
        guard res.errors.isEmpty, res.succeeded.count == 20_000 else {
          throw NSError(domain: "Bench", code: 3, userInfo: [NSLocalizedDescriptionKey: "S3 count=\(res.succeeded.count) errs=\(res.errors.prefix(3))"])
        }
        lastStages = recorder.snapshot
        return "count=\(res.succeeded.count)"
      }
      breakdowns["S3_CopyLoose20k"] = lastStages
    }

    // -------------------------------------------------------------------------
    // S4a: Same-volume Cut + Paste (Move) 1 Folder containing 20,000 files
    // -------------------------------------------------------------------------
    do {
      let workA = scratch.appendingPathComponent("s4a_dirA")
      let workB = scratch.appendingPathComponent("s4a_dirB")
      try fm.createDirectory(at: workA, withIntermediateDirectories: true)
      try fm.createDirectory(at: workB, withIntermediateDirectories: true)
      let movable = workA.appendingPathComponent("folder_20k")
      try darwinCopyClone(folder20kSrc, to: movable)
      defer { try? parallelRemoveTree(workA); try? parallelRemoveTree(workB) }
      var inA = true
      try runTimed("S4a_MoveFolder20k_SameVol") { _, _ in
        let src = (inA ? workA : workB).appendingPathComponent("folder_20k")
        let dstDir = inA ? workB : workA
        inA.toggle()
        if mode == "macos" {
          try fm.moveItem(at: src, to: dstDir.appendingPathComponent("folder_20k"))
          return "ok"
        } else {
          let res = FileActions.transfer([src], to: dstDir, move: true)
          guard res.errors.isEmpty, res.succeeded.count == 1 else {
            throw NSError(domain: "Bench", code: 4, userInfo: [NSLocalizedDescriptionKey: "S4a failed: \(res.errors)"])
          }
          return "ok,method=\(res.transfers.first?.method.rawValue ?? "")"
        }
      }
    }

    // -------------------------------------------------------------------------
    // S4b: Same-volume Cut + Paste (Move) 20,000 individually selected loose files
    // -------------------------------------------------------------------------
    do {
      let workA = scratch.appendingPathComponent("s4b_dirA")
      let workB = scratch.appendingPathComponent("s4b_dirB")
      try darwinCopyClone(loose20kSrc, to: workA)
      try fm.createDirectory(at: workB, withIntermediateDirectories: true)
      defer { try? parallelRemoveTree(workA); try? parallelRemoveTree(workB) }
      var inA = true
      var currentItems: [URL] = []
      var currentDst = workB
      try runTimed(
        "S4b_MoveLoose20k_SameVol",
        prepare: { _ in
          let srcDir = inA ? workA : workB
          currentDst = inA ? workB : workA
          inA.toggle()
          currentItems = try fm.contentsOfDirectory(at: srcDir, includingPropertiesForKeys: nil, options: [])
          return nil
        }
      ) { _, _ in
        if mode == "macos" {
          for u in currentItems {
            try fm.moveItem(at: u, to: currentDst.appendingPathComponent(u.lastPathComponent))
          }
          return "count=\(currentItems.count)"
        } else {
          let res = FileActions.transfer(currentItems, to: currentDst, move: true)
          guard res.errors.isEmpty, res.succeeded.count == 20_000 else {
            throw NSError(domain: "Bench", code: 4, userInfo: [NSLocalizedDescriptionKey: "S4b count=\(res.succeeded.count) errs=\(res.errors.prefix(3))"])
          }
          return "count=\(res.succeeded.count)"
        }
      }
    }

    // -------------------------------------------------------------------------
    // S5a: Trash (Move to isolated testTrash) 1 Folder containing 20,000 files
    // -------------------------------------------------------------------------
    do {
      let trashRoot = scratch.appendingPathComponent("s5a_trash")
      let trashRecs = scratch.appendingPathComponent("s5a_records")
      try fm.createDirectory(at: trashRoot, withIntermediateDirectories: true)
      try fm.createDirectory(at: trashRecs, withIntermediateDirectories: true)
      let store = TrashStore(roots: [trashRoot], records: trashRecs)
      defer { try? parallelRemoveTree(trashRoot); try? parallelRemoveTree(trashRecs) }

      try runTimed(
        "S5a_TrashFolder20k",
        prepare: { i in
          let work = scratch.appendingPathComponent("s5a_work_\(i)")
          try fm.createDirectory(at: work, withIntermediateDirectories: true)
          let target = work.appendingPathComponent("folder_20k")
          try darwinCopyClone(folder20kSrc, to: target)
          return target
        },
        cleanup: { _, target in
          if let work = target?.deletingLastPathComponent() { try? parallelRemoveTree(work) }
        }
      ) { i, target in
        if mode == "macos" {
          try fm.moveItem(at: target!, to: trashRoot.appendingPathComponent("folder_20k_\(i)"))
          return "ok"
        } else {
          let res = FileActions.trash([target!], testTrash: trashRoot)
          guard res.errors.isEmpty, let trashed = res.succeeded.first else {
            throw NSError(domain: "Bench", code: 5, userInfo: [NSLocalizedDescriptionKey: "S5a err: \(res.errors)"])
          }
          try store.remember(trashed, original: target!)
          return "ok,remembered=true"
        }
      }
    }

    // -------------------------------------------------------------------------
    // S5b: Trash (Move to isolated testTrash) 20,000 individually selected loose files
    // -------------------------------------------------------------------------
    do {
      let trashRoot = scratch.appendingPathComponent("s5b_trash")
      try fm.createDirectory(at: trashRoot, withIntermediateDirectories: true)
      defer { try? parallelRemoveTree(trashRoot) }

      let s5bTrials = min(trials, 2)
      var currentItems: [URL] = []
      var currentSubTrash = trashRoot
      try runTimed(
        "S5b_TrashLoose20k",
        count: s5bTrials,
        prepare: { i in
          let work = scratch.appendingPathComponent("s5b_work_\(i)")
          try darwinCopyClone(loose20kSrc, to: work)
          currentItems = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil, options: [])
          currentSubTrash = trashRoot.appendingPathComponent("run_\(i)")
          try fm.createDirectory(at: currentSubTrash, withIntermediateDirectories: true)
          return work
        },
        cleanup: { _, work in
          if let work { try? parallelRemoveTree(work) }
          try? parallelRemoveTree(currentSubTrash)
        }
      ) { _, _ in
        if mode == "macos" {
          for u in currentItems {
            try fm.moveItem(at: u, to: currentSubTrash.appendingPathComponent(u.lastPathComponent))
          }
          return "count=\(currentItems.count)"
        } else {
          let res = FileActions.trash(currentItems, testTrash: currentSubTrash)
          guard res.errors.isEmpty, res.succeeded.count == 20_000 else {
            throw NSError(domain: "Bench", code: 5, userInfo: [NSLocalizedDescriptionKey: "S5b count=\(res.succeeded.count) errs=\(res.errors.prefix(3))"])
          }
          return "count=\(res.succeeded.count)"
        }
      }
    }

    // -------------------------------------------------------------------------
    // S6a: Permanent Delete / Empty Trash — 1 Folder containing 20,000 files
    // -------------------------------------------------------------------------
    do {
      var curRecs = scratch
      var curTarget = scratch
      try runTimed(
        "S6a_PermDeleteFolder20k",
        prepare: { i in
          let trashRoot = scratch.appendingPathComponent("s6a_trash_\(i)")
          curRecs = scratch.appendingPathComponent("s6a_recs_\(i)")
          try fm.createDirectory(at: trashRoot, withIntermediateDirectories: true)
          try fm.createDirectory(at: curRecs, withIntermediateDirectories: true)
          curTarget = trashRoot.appendingPathComponent("folder_20k")
          try darwinCopyClone(folder20kSrc, to: curTarget)
          return trashRoot
        },
        cleanup: { _, trashRoot in
          if let trashRoot { try? fm.removeItem(at: trashRoot) }
          try? fm.removeItem(at: curRecs)
        }
      ) { _, trashRoot in
        if mode == "macos" {
          try fm.removeItem(at: curTarget)
          return "ok"
        } else {
          let store = TrashStore(roots: [trashRoot!], records: curRecs)
          let snap = try store.snapshot()
          let res = store.empty(snap)
          guard res.errors.isEmpty, res.succeeded.count == 1 else {
            throw NSError(domain: "Bench", code: 6, userInfo: [NSLocalizedDescriptionKey: "S6a errs=\(res.errors)"])
          }
          return "emptied=\(res.succeeded.count)"
        }
      }

      if mode == "macos" {
        try runTimed(
          "S6a_PermDeleteFolder20k_4Thread",
          prepare: { i in
            let pTarget = scratch.appendingPathComponent("s6a_par_\(i)")
            try darwinCopyClone(folder20kSrc, to: pTarget)
            return pTarget
          }
        ) { _, pTarget in
          try parallelRemoveTree(pTarget!)
          return "ok"
        }
      }
    }

    // -------------------------------------------------------------------------
    // S6b: Permanent Delete / Empty Trash — 20,000 loose files at top level of Trash
    // -------------------------------------------------------------------------
    do {
      let s6bTrials = min(trials, 2)
      var curRecs = scratch
      var curItems: [URL] = []
      try runTimed(
        "S6b_PermDeleteLoose20k",
        count: s6bTrials,
        prepare: { i in
          let trashRoot = scratch.appendingPathComponent("s6b_trash_\(i)")
          curRecs = scratch.appendingPathComponent("s6b_recs_\(i)")
          try darwinCopyClone(loose20kSrc, to: trashRoot)
          try fm.createDirectory(at: curRecs, withIntermediateDirectories: true)
          curItems = try fm.contentsOfDirectory(at: trashRoot, includingPropertiesForKeys: nil, options: [])
          return trashRoot
        },
        cleanup: { _, trashRoot in
          if let trashRoot { try? fm.removeItem(at: trashRoot) }
          try? fm.removeItem(at: curRecs)
        }
      ) { _, trashRoot in
        if mode == "macos" {
          for u in curItems { try fm.removeItem(at: u) }
          return "count=\(curItems.count)"
        } else {
          let store = TrashStore(roots: [trashRoot!], records: curRecs)
          let snap = try store.snapshot()
          let res = store.empty(snap)
          guard res.errors.isEmpty, res.succeeded.count == 20_000 else {
            throw NSError(domain: "Bench", code: 6, userInfo: [NSLocalizedDescriptionKey: "S6b count=\(res.succeeded.count) errs=\(res.errors.prefix(3))"])
          }
          return "emptied=\(res.succeeded.count)"
        }
      }

      if mode == "macos" {
        var parItems: [URL] = []
        try runTimed(
          "S6b_PermDeleteLoose20k_4Thread",
          count: s6bTrials,
          prepare: { i in
            let pRoot = scratch.appendingPathComponent("s6b_par_\(i)")
            try darwinCopyClone(loose20kSrc, to: pRoot)
            parItems = try fm.contentsOfDirectory(at: pRoot, includingPropertiesForKeys: nil, options: [])
            return pRoot
          },
          cleanup: { _, pRoot in if let pRoot { try? fm.removeItem(at: pRoot) } }
        ) { _, _ in
          try parallelUnlinkFiles(parItems)
          return "count=20000"
        }
      }
    }

    let payload: [String: Any] = [
      "mode": mode,
      "results": results,
      "breakdowns": breakdowns,
      "checks": checks,
      "memory": [
        "end_phys_bytes": currentPhysFootprintBytes(),
        "peak_rss_bytes": peakRSSBytes(),
      ],
    ]
    let json = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    try json.write(to: outputPath)
  }
}

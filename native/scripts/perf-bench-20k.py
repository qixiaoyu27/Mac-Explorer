#!/usr/bin/env python3
"""20,000-file Copy, Paste, Move, Trash, and Permanent-Delete benchmark suite.

Compares:
  1. macOS / Finder-underlying native APFS & Foundation primitives (FileManager.copyItem,
     copyfile CLONE & NO_CLONE, FileManager.moveItem, FileManager.removeItem, 4-thread unlink)
  2. Mac Explorer v1.15.0 Baseline (B0_AllOff)
  3. Mac Explorer Optimized (C6_Full on exp/perf-ablation)

Safety: Strictly isolated inside a temporary fixture directory. Never touches ~/.Trash
and never launches or activates visible Finder or Mac Explorer windows.
"""
import argparse
import json
import os
import pathlib
import platform
import statistics
import subprocess
import tempfile


def generate_20k_fixtures(base: pathlib.Path) -> None:
    marker = base / ".ready_20k_v1"
    if marker.exists():
        return
    base.mkdir(parents=True, exist_ok=True)
    payload_4k = b"MacExplorer20kBenchmarkPayload01" * 128  # 4096 bytes (78.125 MiB for 20k files)

    # 1. Nested folder of 20,000 files (200 subdirs x 100 files = 20,000 files, ~78.1 MiB)
    folder = base / "folder_20k"
    folder.mkdir(exist_ok=True)
    for d in range(200):
        sub = folder / f"dir_{d:03d}"
        sub.mkdir(exist_ok=True)
        for f in range(100):
            p = sub / f"file_{d:03d}_{f:03d}.dat"
            fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
            os.write(fd, payload_4k)
            os.close(fd)

    # 2. Flat folder of 20,000 loose files (20,000 files x 4 KiB = ~78.1 MiB)
    loose = base / "loose_20k"
    loose.mkdir(exist_ok=True)
    for i in range(20_000):
        p = loose / f"loose_{i:05d}.dat"
        fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
        os.write(fd, payload_4k)
        os.close(fd)

    marker.write_text("ok\n")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--trials", type=int, default=3)
    parser.add_argument("--rerun-all", action="store_true")
    args = parser.parse_args()

    root = pathlib.Path(__file__).resolve().parents[1]
    fixtures = pathlib.Path(args.fixtures).resolve()
    out_dir = pathlib.Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    locales = root / "Resources" / "locales"

    print("Generating 20,000-file fixtures (folder_20k + loose_20k, 4 KiB each = ~78.1 MiB)...", flush=True)
    generate_20k_fixtures(fixtures)

    with tempfile.TemporaryDirectory(prefix="perf20k-bin-") as tmp:
        exe = pathlib.Path(tmp) / "PerfBench20k"
        sources = sorted((root / "Sources" / "ExplorerCore").glob("*.swift"))
        print("Compiling release (-O) PerfBench20k...", flush=True)
        subprocess.run([
            "xcrun", "swiftc", "-parse-as-library", "-swift-version", "5", "-O",
            "-target", f"{platform.machine()}-apple-macos13.0",
            *map(str, sources), str(root / "scripts" / "PerfBench20k.swift"), "-o", str(exe),
        ], check=True)

        merged = {}
        modes = ["macos", "b0", "c6", "c7"]
        for mode in modes:
            out_json = out_dir / f"bench20k_{mode}.json"
            if mode in ("macos", "b0", "c6") and out_json.exists() and not args.rerun_all:
                print(f"=== Reusing existing 20k results: mode={mode} ===", flush=True)
                merged[mode] = json.loads(out_json.read_text())
                continue
            print(f"=== Running 20k suite: mode={mode} ===", flush=True)
            subprocess.run([str(exe), mode, str(locales), str(fixtures), str(out_json), str(args.trials)], check=True, timeout=900)
            merged[mode] = json.loads(out_json.read_text())

        (out_dir / "bench20k_all.json").write_text(json.dumps(merged, indent=2, sort_keys=True))

        print("\n=== SUMMARY (Median ms) ===", flush=True)
        for mode in modes:
            print(f"\n[{mode}]", flush=True)
            for k, vals in sorted(merged[mode]["results"].items()):
                med = statistics.median(vals)
                print(f"  {k:40s}: median={med:9.2f} ms  trials={[round(v, 1) for v in vals]}", flush=True)
            if merged[mode]["breakdowns"]:
                print(f"  Breakdowns ({mode}):", flush=True)
                for k, bd in sorted(merged[mode]["breakdowns"].items()):
                    print(f"    {k}:", {sk: round(sv, 1) for sk, sv in sorted(bd.items(), key=lambda kv: -kv[1])}, flush=True)


if __name__ == "__main__":
    main()

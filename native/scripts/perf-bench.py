#!/usr/bin/env python3
"""Deterministic, headless performance & ablation benchmark runner for Mac Explorer.

Runs completely offscreen/background (NSApplicationActivationPolicy.prohibited),
compiles both Core and AppKit harnesses with Swift -O release optimizations,
and packages the UI harness inside a minimal temporary .app bundle with the real
file-icon helper so baseline icon measurements reflect production behavior.
"""
import argparse
import json
import os
import pathlib
import platform
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib


# Source baseline of the published O1–O6 experiment. Disabling the harness
# switch alone would leave every optimization enabled in the current sources.
BASELINE = "cdae4edfc9b6e1b1dfc3fdabdb558a59b92efdf0"


def baseline_sources(root: pathlib.Path, temporary: pathlib.Path) -> pathlib.Path:
    archive = temporary / "baseline.tar"
    subprocess.run([
        "git", "archive", "--format=tar", "--output", str(archive), BASELINE,
        "native/Package.swift", "native/Sources", "native/Resources", "native/Vendor",
        "native/Tests", "electron/native/FileIcon.swift",
    ], cwd=root.parent, check=True)
    subprocess.run(["tar", "-xf", str(archive), "-C", str(temporary)], check=True)
    baseline = temporary / "native"
    (baseline / "scripts").mkdir()
    for name in ("PerfBenchCore.swift", "PerfBenchUI.swift"):
        shutil.copy2(root / "scripts" / name, baseline / "scripts" / name)
    return baseline


def make_png(width: int, height: int, seed: int) -> bytes:
    """Create a valid RGB PNG image deterministically without external deps."""
    rng = random.Random(seed)
    r0, g0, b0 = rng.randrange(256), rng.randrange(256), rng.randrange(256)
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type 0
        row_r = (r0 + y) & 0xFF
        row_g = (g0 + (y >> 1)) & 0xFF
        row_b = (b0 + (y >> 2)) & 0xFF
        raw.extend(bytes([row_r, row_g, row_b]) * width)

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), level=1))
        + chunk(b"IEND", b"")
    )


def make_pdf(title: str) -> bytes:
    """Create a valid single-page PDF document deterministically."""
    stream = f"BT /F1 18 Tf 40 720 Td ({title}) Tj ET\n".encode("ascii")
    objects = [
        b"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n",
        b"2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n",
        b"3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >> endobj\n",
        b"4 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n",
        f"5 0 obj << /Length {len(stream)} >> stream\n".encode("ascii") + stream + b"endstream endobj\n",
    ]
    out = bytearray(b"%PDF-1.4\n")
    offsets = []
    for obj in objects:
        offsets.append(len(out))
        out.extend(obj)
    xref = len(out)
    out.extend(f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode("ascii"))
    for off in offsets:
        out.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    out.extend(f"trailer << /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode("ascii"))
    return bytes(out)


def generate_fixtures(base: pathlib.Path) -> None:
    """Generate deterministic multi-scale benchmark fixtures with fixed seed 42."""
    marker = base / ".ready_v1"
    if marker.exists():
        return
    base.mkdir(parents=True, exist_ok=True)
    rng = random.Random(42)

    exts = [".txt", ".md", ".swift", ".pdf", ".png", ".jpg", ".docx", ".xlsx", ".zip", ".mp4", ".json", ".py", ".log"]
    cjk_prefixes = ["项目文档", "年度报告", "设计方案", "会议纪要", "财务明细", "照片备份"]
    ascii_prefixes = ["report", "module", "invoice", "snapshot", "archive", "notes", "build", "asset", "readme", "config"]
    base_ts = 1_700_000_000

    # 1. Flat directories: 500, 2000, 5000, 10000, 30000
    for scale in [500, 2000, 5000, 10000, 30000]:
        d = base / f"flat_{scale}"
        d.mkdir(parents=True, exist_ok=True)
        # 5% subdirectories, 0.5% .app packages, 1% hidden dotfiles, 0.5% symlinks, rest mixed files
        n_dirs = max(5, scale // 20)
        n_pkgs = max(1, scale // 200)
        n_links = max(2, scale // 200)
        n_hidden = max(2, scale // 100)
        n_files = scale - n_dirs - n_pkgs - n_links - n_hidden
        first_file = None
        for i in range(n_dirs):
            p = d / f"folder_{i:04d}"
            p.mkdir(exist_ok=True)
        for i in range(n_pkgs):
            p = d / f"Bundle_{i:03d}.app"
            p.mkdir(exist_ok=True)
        for i in range(n_hidden):
            p = d / f".hidden_{i:04d}.conf"
            p.write_bytes(b"hidden=1\n")
        for i in range(n_files):
            ext = exts[i % len(exts)]
            if i % 7 == 0:
                prefix = cjk_prefixes[i % len(cjk_prefixes)]
                name = f"{prefix}_{i:05d}{ext}"
            elif i % 19 == 0:
                name = f"Résumé_{i:05d}{ext}"
            else:
                prefix = ascii_prefixes[i % len(ascii_prefixes)]
                name = f"{prefix}_{i:05d}{ext}"
            p = d / name
            # Empty or tiny payload to create quickly while varying mtime
            fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
            if i < 200:
                os.write(fd, b"x" * ((i % 32 + 1) * 64))
            os.close(fd)
            ts = base_ts + rng.randrange(0, 60 * 60 * 24 * 120)
            os.utime(p, (ts, ts))
            if first_file is None:
                first_file = p
        for i in range(n_links):
            target = first_file if i % 2 == 0 else (d / "folder_0000")
            os.symlink(str(target), d / f"link_{i:04d}")

    # 2. Nested 20,000-file tree across 200 directories (depth 4)
    tree = base / "tree_20k"
    tree.mkdir(parents=True, exist_ok=True)
    dirs = []
    for a in range(10):
        da = tree / f"area_{a:02d}"
        da.mkdir(exist_ok=True)
        for b in range(5):
            db = da / f"group_{b:02d}"
            db.mkdir(exist_ok=True)
            for c in range(4):
                dc = db / f"leaf_{c:02d}"
                dc.mkdir(exist_ok=True)
                dirs.append(dc)
    # Add a package and a directory symlink that search MUST NOT descend into
    pkg = tree / "IgnoredApp.app"
    pkg.mkdir(exist_ok=True)
    (pkg / "needle_target_inside_pkg.txt").write_bytes(b"pkg\n")
    os.symlink(str(dirs[0]), tree / "symlink_to_area00")
    assert len(dirs) == 200
    for idx in range(20_000):
        parent = dirs[idx % len(dirs)]
        if idx % 1333 == 0:
            name = f"needle_target_{idx:05d}.txt"
            data = b"target payload\n"
        elif idx % 400 == 0:
            name = f"report_{idx:05d}.pdf"
            data = b"%PDF-1.4\n" + b"0" * 512
        elif idx % 50 == 0:
            name = f"module_0_{idx:05d}.swift"
            data = b"let x = 1\n"
        else:
            ext = exts[idx % len(exts)]
            name = f"item_{idx:05d}{ext}"
            data = b""
        p = parent / name
        fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
        if data:
            os.write(fd, data)
        os.close(fd)

    # 3. Transfer fixture: 500 small 4 KB files across 10 nested subdirectories + 5 symlinks
    xfer = base / "transfer_500"
    xfer.mkdir(parents=True, exist_ok=True)
    payload_4k = b"MacExplorerPerfPayload0123456789" * 128  # 4096 bytes
    for s in range(10):
        sub = xfer / f"batch_{s:02d}"
        sub.mkdir(exist_ok=True)
        for f in range(50):
            p = sub / f"file_{s:02d}_{f:03d}.dat"
            p.write_bytes(payload_4k)
    for l in range(5):
        os.symlink(f"batch_00/file_00_00{l}.dat", xfer / f"rel_link_{l}")

    # 4. Icon fixtures: 200 same-type documents
    icon_same = base / "icons_sametype_200"
    icon_same.mkdir(parents=True, exist_ok=True)
    same_exts = [".md", ".swift", ".txt"]
    for i in range(200):
        (icon_same / f"doc_{i:03d}{same_exts[i % 3]}").write_bytes(f"# Document {i}\n".encode())

    # 5. Icon fixtures: 90 mixed media (50 real 640x480 PNGs, 20 real PDFs, 20 docs)
    icon_media = base / "icons_media_90"
    icon_media.mkdir(parents=True, exist_ok=True)
    for i in range(50):
        (icon_media / f"photo_{i:03d}.png").write_bytes(make_png(640, 480, seed=1000 + i))
    for i in range(20):
        (icon_media / f"slide_{i:03d}.pdf").write_bytes(make_pdf(f"Mac Explorer Slide {i}"))
    for i in range(20):
        (icon_media / f"note_{i:03d}.md").write_bytes(f"# Note {i}\n".encode())

    marker.write_text("ok\n")


def compile_core_bench(root: pathlib.Path, out_bin: pathlib.Path, perf_config: bool) -> None:
    sources = sorted((root / "Sources" / "ExplorerCore").glob("*.swift"))
    cmd = [
        "xcrun", "swiftc", "-parse-as-library", "-swift-version", "5", "-O",
        "-target", f"{platform.machine()}-apple-macos13.0",
    ]
    if perf_config:
        cmd += ["-D", "PERF_CONFIG_ENABLED"]
    cmd += [*map(str, sources), str(root / "scripts" / "PerfBenchCore.swift"), "-o", str(out_bin)]
    subprocess.run(cmd, check=True)


def compile_ui_bench_app(root: pathlib.Path, app_dir: pathlib.Path, perf_config: bool) -> pathlib.Path:
    build_cmd = ["swift", "build", "--package-path", str(root), "-c", "release"]
    build_help = subprocess.check_output(["swift", "build", "--help"], text=True)
    if "--build-system" in build_help:
        build_cmd += ["--build-system", "native"]
    subprocess.run(build_cmd, check=True)
    build = pathlib.Path(
        subprocess.check_output(build_cmd + ["--show-bin-path"], text=True).strip()
    )
    contents = app_dir / "Contents"
    macos_dir = contents / "MacOS"
    res_dir = contents / "Resources"
    macos_dir.mkdir(parents=True, exist_ok=True)
    res_dir.mkdir(parents=True, exist_ok=True)

    # Copy locales & compiled file-icon helper from validation build or compile file-icon directly
    shutil.copytree(root / "Resources" / "locales", res_dir / "locales", dirs_exist_ok=True)
    icon_src = root.parent / "electron" / "native" / "FileIcon.swift"
    icon_bin = res_dir / "file-icon"
    subprocess.run(
        ["xcrun", "swiftc", "-O", "-target", f"{platform.machine()}-apple-macos13.0", str(icon_src), "-o", str(icon_bin)],
        check=True,
    )
    subprocess.run(["codesign", "--force", "--sign", "-", str(icon_bin)], check=True)

    with tempfile.TemporaryDirectory(prefix="perf-ui-src-") as tmp:
        tmp_path = pathlib.Path(tmp)
        sources = sorted((root / "Sources" / "MacExplorerNative").glob("*.swift"))
        app_swift = root / "Sources" / "MacExplorerNative" / "Application.swift"
        src_text = app_swift.read_text()
        assert src_text.count("@main\n") == 1
        stripped = tmp_path / "Application.swift"
        stripped.write_text(src_text.replace("@main\n", "", 1))
        sources[sources.index(app_swift)] = stripped
        objects = [
            item
            for target in ["ExplorerCore", "SMBTransport", "CSMB2"]
            for item in sorted((build / (target + ".build")).rglob("*.o"))
        ]
        exe = macos_dir / "PerfBenchUI"
        cmd = [
            "xcrun", "swiftc", "-parse-as-library", "-swift-version", "5", "-O",
            "-I", str(build / "Modules"),
            "-Xcc", "-fmodule-map-file=" + str(build / "SMBTransport.build/module.modulemap"),
            "-Xcc", "-I" + str(root / "Sources/SMBTransport/include"),
            "-Xcc", "-fmodule-map-file=" + str(root / "Vendor/libsmb2/include/module.modulemap"),
            "-Xcc", "-I" + str(root / "Vendor/libsmb2/include"),
        ]
        if perf_config:
            cmd += ["-D", "PERF_CONFIG_ENABLED"]
        cmd += [*map(str, sources), str(root / "scripts" / "PerfBenchUI.swift"), *map(str, objects), "-o", str(exe)]
        subprocess.run(cmd, check=True)

    (contents / "Info.plist").write_text(
        """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>PerfBenchUI</string>
  <key>CFBundleIdentifier</key><string>local.macexplorer.perf-bench-ui</string>
  <key>CFBundleName</key><string>PerfBenchUI</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
</dict></plist>
"""
    )
    subprocess.run(["codesign", "--force", "--sign", "-", str(app_dir)], check=True)
    return macos_dir / "PerfBenchUI"


def run_config(
    name: str,
    env_overrides: dict,
    core_bin: pathlib.Path,
    ui_bin: pathlib.Path,
    locales_dir: pathlib.Path,
    fixtures_dir: pathlib.Path,
    out_dir: pathlib.Path,
    trials: int,
) -> dict:
    env = os.environ.copy()
    env.update(env_overrides)
    core_out = out_dir / f"{name}.core.json"
    ui_out = out_dir / f"{name}.ui.json"
    print(f"=== Running {name} (env={env_overrides}) ===", flush=True)
    subprocess.run([str(core_bin), str(locales_dir), str(fixtures_dir), str(core_out), str(trials)], env=env, check=True, timeout=600)
    subprocess.run([str(ui_bin), str(locales_dir), str(fixtures_dir), str(ui_out), str(trials)], env=env, check=True, timeout=600)
    core_data = json.loads(core_out.read_text())
    ui_data = json.loads(ui_out.read_text())
    merged = {
        "config": name,
        "baseline_commit": BASELINE,
        "env": env_overrides,
        "results": {**core_data["results"], **ui_data["results"]},
        "checks": {**core_data["checks"], **ui_data["checks"]},
        "memory": {"core": core_data["memory"], "ui": ui_data["memory"]},
    }
    (out_dir / f"{name}.json").write_text(json.dumps(merged, indent=2, sort_keys=True))
    return merged


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["unmodified", "ablation", "single"], required=True)
    parser.add_argument("--fixtures", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--trials", type=int, default=9)
    parser.add_argument("--config-name", default="Full")
    args = parser.parse_args()

    root = pathlib.Path(__file__).resolve().parents[1]
    fixtures_dir = pathlib.Path(args.fixtures).resolve()
    out_dir = pathlib.Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    print("Generating/verifying deterministic fixtures...", flush=True)
    generate_fixtures(fixtures_dir)

    perf_config = args.mode != "unmodified"
    with tempfile.TemporaryDirectory(prefix="perf-bins-") as bin_tmp:
        bin_dir = pathlib.Path(bin_tmp)
        if not perf_config:
            print(f"Using unmodified sources at {BASELINE}", flush=True)
            root = baseline_sources(root, bin_dir)
        locales_dir = root / "Resources" / "locales"
        core_bin = bin_dir / "PerfBenchCore"
        ui_app = bin_dir / "PerfBenchUI.app"
        print("Compiling release (-O) PerfBenchCore...", flush=True)
        compile_core_bench(root, core_bin, perf_config=perf_config)
        print("Compiling release (-O) PerfBenchUI.app...", flush=True)
        ui_bin = compile_ui_bench_app(root, ui_app, perf_config=perf_config)

        if args.mode == "unmodified":
            run_config("Unmodified_HEAD", {}, core_bin, ui_bin, locales_dir, fixtures_dir, out_dir, args.trials)
        elif args.mode == "single":
            run_config(args.config_name, {}, core_bin, ui_bin, locales_dir, fixtures_dir, out_dir, args.trials)
        else:
            # Full ablation matrix:
            # 1. Stepwise cumulative: B0 -> C1 -> C2 -> C3 -> C4 -> C5 -> C6 (Full)
            # 2. Leave-One-Out from Full: LOO_O1 .. LOO_O6
            configs = [
                ("B0_AllOff", {"PERF_O1": "0", "PERF_O2": "0", "PERF_O3": "0", "PERF_O4": "0", "PERF_O5": "0", "PERF_O6": "0"}),
                ("C1_O1",     {"PERF_O1": "1", "PERF_O2": "0", "PERF_O3": "0", "PERF_O4": "0", "PERF_O5": "0", "PERF_O6": "0"}),
                ("C2_O12",    {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "0", "PERF_O4": "0", "PERF_O5": "0", "PERF_O6": "0"}),
                ("C3_O123",   {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "0", "PERF_O5": "0", "PERF_O6": "0"}),
                ("C4_O1234",  {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "0", "PERF_O6": "0"}),
                ("C5_O12345", {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "0"}),
                ("C6_Full",   {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "1"}),
                ("LOO_noO1",  {"PERF_O1": "0", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "1"}),
                ("LOO_noO2",  {"PERF_O1": "1", "PERF_O2": "0", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "1"}),
                ("LOO_noO3",  {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "0", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "1"}),
                ("LOO_noO4",  {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "0", "PERF_O5": "1", "PERF_O6": "1"}),
                ("LOO_noO5",  {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "0", "PERF_O6": "1"}),
                ("LOO_noO6",  {"PERF_O1": "1", "PERF_O2": "1", "PERF_O3": "1", "PERF_O4": "1", "PERF_O5": "1", "PERF_O6": "0"}),
            ]
            summary = []
            for name, env_overrides in configs:
                # O7 belongs to the separate 20k suite and defaults to on.
                env_overrides["PERF_O7"] = "0"
                summary.append(run_config(name, env_overrides, core_bin, ui_bin, locales_dir, fixtures_dir, out_dir, args.trials))
            (out_dir / "ablation_all.json").write_text(json.dumps(summary, indent=2))
            print("All ablation runs complete!", flush=True)


if __name__ == "__main__":
    main()

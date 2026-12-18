#!/usr/bin/env python3
"""Exercise navigation, grouping, rename and preferences without displaying windows."""
import argparse
import json
import os
import pathlib
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--skip-build", action="store_true", help="Reuse existing Swift build products")
args = parser.parse_args()
root = pathlib.Path(__file__).resolve().parents[1]
build_command = ["swift", "build", "--package-path", str(root), "-c", "release"]
# The harness links individual SwiftPM objects and uses the native engine's module layout.
build_help = subprocess.check_output(["swift", "build", "--help"], text=True)
if "--build-system" in build_help:
    build_command += ["--build-system", "native"]
if not args.skip_build:
    subprocess.run(build_command, check=True)
build = pathlib.Path(subprocess.check_output(build_command + ["--show-bin-path"], text=True).strip())
output = root / "output" / "navigation-ui-checks"
output.mkdir(parents=True, exist_ok=True)
report = output / "report.json"
report.unlink(missing_ok=True)
with tempfile.TemporaryDirectory(prefix="native-navigation-ui-") as temporary:
    temporary = pathlib.Path(temporary)
    sources = sorted((root / "Sources/MacExplorerNative").glob("*.swift"))
    application = root / "Sources/MacExplorerNative/Application.swift"
    source = application.read_text()
    assert source.count("@main\n") == 1
    entry = temporary / "Application.swift"
    entry.write_text(source.replace("@main\n", "", 1))
    sources[sources.index(application)] = entry
    objects = [item for target in ["ExplorerCore", "SMBTransport", "CSMB2"] for item in sorted((build / (target + ".build")).rglob("*.o"))]
    executable = temporary / "navigation-ui-checks"
    helper = temporary / "archive-reader"
    subprocess.run(["xcrun", "clang", "-O2", "-Wall", "-Wextra", str(root / "Helpers" / "ArchiveReader.c"),
                    "-larchive.2", "-liconv", "-o", str(helper)], check=True)
    subprocess.run([
        "xcrun", "swiftc", "-parse-as-library", "-swift-version", "5", "-I", str(build / "Modules"),
        "-Xcc", "-fmodule-map-file=" + str(build / "SMBTransport.build/module.modulemap"),
        "-Xcc", "-I" + str(root / "Sources/SMBTransport/include"),
        "-Xcc", "-fmodule-map-file=" + str(root / "Vendor/libsmb2/include/module.modulemap"),
        "-Xcc", "-I" + str(root / "Vendor/libsmb2/include"),
        *map(str, sources), str(root / "scripts/WorkflowUIChecks.swift"), str(root / "scripts/SearchTagUIChecks.swift"), str(root / "scripts/MemoryUIChecks.swift"), str(root / "scripts/SidebarEjectUIChecks.swift"), str(root / "scripts/RefreshUIChecks.swift"), str(root / "scripts/ExternalOpenUIChecks.swift"), str(root / "scripts/NavigationUIChecks.swift"), *map(str, objects), "-o", str(executable),
    ], check=True)
    subprocess.run([str(executable), str(root / "Resources/locales"), str(output)], check=True, timeout=60,
                   env={**os.environ, "MAC_EXPLORER_ARCHIVE_READER": str(helper)})
data = json.loads(report.read_text())
assert data["passed"]
print(f"Navigation AppKit: {len(data['checks'])} checks passed; no windows displayed.")

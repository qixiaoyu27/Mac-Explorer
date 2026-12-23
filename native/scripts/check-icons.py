#!/usr/bin/env python3
"""Check default-application icon changes using temporary files and hidden views."""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[1]
# Like check-navigation-ui.py, link the individual SwiftPM target objects.
build_command = ["swift", "build", "--package-path", str(root), "-c", "release"]
if "--build-system" in subprocess.check_output(["swift", "build", "--help"], text=True):
    build_command += ["--build-system", "native"]
subprocess.run(build_command, check=True)
build = pathlib.Path(subprocess.check_output(build_command + ["--show-bin-path"], text=True).strip())
with tempfile.TemporaryDirectory(prefix="native-icon-checks-") as temporary:
    temporary = pathlib.Path(temporary)
    sources = sorted((root / "Sources/MacExplorerNative").glob("*.swift"))
    application = root / "Sources/MacExplorerNative/Application.swift"
    source = application.read_text()
    assert source.count("@main\n") == 1
    entry = temporary / "Application.swift"
    entry.write_text(source.replace("@main\n", "", 1))
    sources[sources.index(application)] = entry
    objects = [item for target in ["ExplorerCore", "SMBTransport", "CSMB2"] for item in sorted((build / (target + ".build")).rglob("*.o"))]
    executable = temporary / "icon-checks"
    subprocess.run([
        "xcrun", "swiftc", "-parse-as-library", "-swift-version", "5", "-I", str(build / "Modules"),
        "-Xcc", "-fmodule-map-file=" + str(build / "SMBTransport.build/module.modulemap"),
        "-Xcc", "-I" + str(root / "Sources/SMBTransport/include"),
        "-Xcc", "-fmodule-map-file=" + str(root / "Vendor/libsmb2/include/module.modulemap"),
        "-Xcc", "-I" + str(root / "Vendor/libsmb2/include"),
        *map(str, sources), str(root / "scripts/IconChecks.swift"), *map(str, objects), "-o", str(executable),
    ], check=True)
    subprocess.run([str(executable), str(root / "Resources/locales")], check=True, timeout=60)

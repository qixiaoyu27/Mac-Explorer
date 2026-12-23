#!/usr/bin/env python3
"""Check undo identity and simulated multi-volume Trash; never use the real Trash."""
import pathlib
import subprocess
import sys

# Use the same ExplorerCore sources and compiler flags as the full regression suite.
subprocess.run([
    sys.executable, "-I", str(pathlib.Path(__file__).with_name("check-core.py")),
    "FileActionChecks", "TrashChecks",
], check=True)

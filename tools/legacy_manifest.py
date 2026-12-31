"""Reproduce checksums of the pre-lockfile CNC starters from git history."""
import hashlib
import json
from pathlib import Path
import re
import subprocess

hashes = {}
for commit in ("a1fed12", "41ed578", "dfdf7cc", "2287f28", "6dd0d5d"):
    cli = subprocess.check_output(["git", "show", commit + ":apps/cli/main.odin"]).decode()
    for path, source in re.findall(r'\{"(packages/[^"]+)",\s*#load\("../../([^"]+)"', cli):
        data = subprocess.check_output(["git", "show", commit + ":" + source])
        hashes.setdefault(path, set()).add(hashlib.sha256(data).hexdigest())
Path("apps/cli/legacy.json").write_text(json.dumps(
    {path: sorted(values) for path, values in hashes.items()}, sort_keys=True, indent=2) + "\n")

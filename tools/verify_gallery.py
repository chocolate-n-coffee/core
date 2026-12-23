"""Render each live example in both themes, compare PNGs and exercise input."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument("--binary", type=Path, default=Path("build/gallery"))
parser.add_argument("--record", type=Path, help="write a baseline manifest for this renderer")
parser.add_argument("--compare", type=Path, help="compare to a previously recorded manifest")
args = parser.parse_args()
binary = args.binary.resolve()
source = Path("apps/workbench/examples.odin").read_text()
names = re.findall(r'^\s*\{"([^"]+)", "', source, re.M)
assert len(names) == 80 and len(set(names)) == len(names)
hashes = {}


def capture(name, *actions):
    steps = ["click=Components", "click=Find component", "type=" + name, "click=" + name]
    with tempfile.TemporaryDirectory() as temp:
        image = Path(temp) / "build/preview.png"
        image.parent.mkdir()
        raw = subprocess.check_output([binary, "--preview", *steps, *actions, "screenshot"], cwd=temp, timeout=15)
        nodes = json.loads(raw)["nodes"]
        labels = [node["label"] for node in nodes if node["clip"]["h"] > 0]
        pixels = image.read_bytes()
        assert pixels.startswith(b"\x89PNG")
        return labels, hashlib.sha256(pixels).hexdigest()


for name in names:
    for theme, steps in (("light", ()), ("dark", ("click=Dark theme",))):
        labels, digest = capture(name, *steps)
        assert "apps/workbench/examples.odin" in labels, (name, labels)
        assert any("return " in label for label in labels), name
        hashes[name + "/" + theme] = digest
    assert hashes[name + "/light"] != hashes[name + "/dark"], name

assert capture("Button")[1] == hashes["Button/light"]
assert "Saved" in capture("Button", "click=Save changes")[0]
assert "Archive" not in capture("Data Table", "click=Type here", "type=Notes")[0]
assert "Notes" in capture("Data Table", "click=Type here", "type=Notes")[0]
for name in ("Sheet", "Drawer", "Dialog"):
    assert "Done" in capture(name, "click=Open")[0]
    assert "Done" not in capture(name, "click=Open", "escape")[0]
assert capture("Input OTP", "click=Verification code", "type=a123456789")[1] == capture(
    "Input OTP", "click=Verification code", "type=123456")[1]
if args.compare:
    baseline = json.loads(args.compare.read_text())
    differences = [k for k in hashes.keys() | baseline.keys() if hashes.get(k) != baseline.get(k)]
    assert not differences, differences
if args.record:
    args.record.write_text(json.dumps(hashes, indent=2, sort_keys=True) + "\n")
print(f"{len(hashes)} gallery previews and interaction checks passed")

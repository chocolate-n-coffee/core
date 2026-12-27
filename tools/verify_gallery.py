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
assert len(names) == 81 and len(set(names)) == len(names)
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
sent, _ = capture("Glass", "click=Write a message", "type=Hello", "click=Send")
assert "Hello" in sent and "Write a message" in sent and "Now" in sent
assert "ROOMS" not in capture("Glass", "click=Hide rooms")[0]
assert capture("Glass", "click=Room")[0].count("Team") == 2
if args.compare:
    baseline = json.loads(args.compare.read_text())
    differences = [k for k in hashes.keys() | baseline.keys() if hashes.get(k) != baseline.get(k)]
    assert not differences, differences
if args.record:
    args.record.write_text(json.dumps(hashes, indent=2, sort_keys=True) + "\n")
print(f"{len(hashes)} gallery previews and interaction checks passed")

# The gallery itself is a real scaffold sidebar. Keep the selected example
# active while the navigation switches between a rail and a hidden panel.
compact = ["click=Collapse sidebar", "advance=180"]
rail, compact_png = capture("Sidebar", *compact)
hidden, hidden_png = capture("Sidebar", *compact, "click=Hide sidebar", "advance=180")
restored, _ = capture("Sidebar", *compact, "click=Hide sidebar", "advance=180",
                      "click=Show sidebar", "advance=180", "click=Expand sidebar", "advance=180")
assert "Expand sidebar" in rail and "Find component" not in rail
assert "Show sidebar" in hidden and "Expand sidebar" not in hidden
assert "Find component" in restored and "Collapse sidebar" in restored
assert all("Projects" in nodes for nodes in (rail, hidden, restored))
assert len({hashes["Sidebar/light"], compact_png, hidden_png}) == 3
assert "Design" in capture("Sidebar", "click=Projects")[0]
print("Sidebar collapse, hide, restore and nested selection checks passed")

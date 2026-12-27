"""End-to-end tests for the project CLI and the development-only preview."""
import json
from pathlib import Path
import subprocess as sp
import tempfile

cli = Path("build/cnc").resolve()
image = Path("build/preview.png")


def execute(*args, **kwargs):
    return sp.check_output([cli, *args], **kwargs)


def capture(*steps):
    report = json.loads(execute("screenshot", *steps))
    pixels = image.read_bytes()
    assert pixels.startswith(b"\x89PNG")
    return report, pixels


def labels(report):
    return [n["label"] for n in report["nodes"] if n["actionable"]]


initial, first = capture("advance=500")
assert len(labels(initial)) < 30
last, end = capture("end", "advance=500")
assert "Record 1000000" in labels(last) and first != end
assert capture("advance=500")[1] == first
assert capture("advance=100")[1] != first
filtered, _ = capture("click=Commands", "click=Search commands", "type=Reset")
redo, _ = capture("click=Commands","click=Search commands","type=Reset","undo","redo")
assert labels(redo) == labels(filtered)
assert any(n["source"] for n in redo["nodes"])
assert labels(filtered) == ["Search commands", "Reset workspace"]
restored, _ = capture("click=Commands", "escape", "advance=500")
assert labels(restored) == labels(initial)
assert [n["label"] for n in restored["nodes"] if n["focused"]] == ["Commands"]
assert json.loads(execute("bench", "end"))["nodes"] < 60
requests = [
    {"method": "initialize", "params": {"protocolVersion": "2025-06-18"}},
    {"method": "tools/list"},
    {"method": "tools/call", "params": {"name": "preview", "arguments": {"steps": ["click=Toggle inspector"]}}},
]
for component in ("button", "icons", "typography", "textarea"):
    requests.append({"method": "tools/call", "params": {"name": "get_example", "arguments": {"component": component}}})
stories = ("feed", "focus", "surfaces", "rows", "motion", "commands", "split")
for story in stories:
    requests.append({"method": "tools/call", "params": {"name": "get_workspace_story", "arguments": {"story": story}}})
lines = "".join(json.dumps(dict(obj, id=i, jsonrpc="2.0")) + "\n" for i, obj in enumerate(requests))
answers = [json.loads(line)["result"] for line in execute("mcp", input=lines, text=True).splitlines()]
assert answers[0]["serverInfo"]["version"] == json.loads(Path("apps/web/package.json").read_text())["version"]
for answer, token in zip(answers[3:], ("icon_only", "Icon_Asset", "styles", "min_rows")):
    example = json.loads(answer["content"][0]["text"])
    assert token in example["code"] and example["guidance"]
for answer, story in zip(answers[-len(stories):], stories):
    example = json.loads(answer["content"][0]["text"])
    assert example["story"] == story and "return " in example["code"] and example["guidance"]
assert answers[1]["tools"][0]["name"] == "preview"
report = json.loads(answers[2]["content"][0]["text"])
assert "Reset workspace" not in labels(report)
with tempfile.TemporaryDirectory() as folder:
    execute("create", "Example", cwd=folder, stdin=sp.DEVNULL)
    generated = json.loads(execute("inspect", "click=Notes", cwd=Path(folder)/"Example"))
    assert any(n["selected"] and n["label"] == "Notes" for n in generated["nodes"])
print("Preview, visual replay, commands, benchmark, MCP and starter passed")

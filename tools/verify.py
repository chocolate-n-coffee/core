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
    {"method": "tools/call", "params": {"name": "search_docs", "arguments": {"query": "cnc upgrade"}}},
]
for component in ("button", "icons", "typography", "textarea"):
    requests.append({"method": "tools/call", "params": {"name": "get_example", "arguments": {"component": component}}})
requests.extend([
    {"method": "tools/call", "params": {"name": "get_router_example", "arguments": {}}},
    {"method": "tools/call", "params": {"name": "search_docs", "arguments": {"query": "cnc_router"}}},
])
stories = ("feed", "focus", "surfaces", "rows", "motion", "commands", "split")
for story in stories:
    requests.append({"method": "tools/call", "params": {"name": "get_workspace_story", "arguments": {"story": story}}})
lines = "".join(json.dumps(dict(obj, id=i, jsonrpc="2.0")) + "\n" for i, obj in enumerate(requests))
answers = [json.loads(line)["result"] for line in execute("mcp", input=lines, text=True).splitlines()]
assert answers[0]["serverInfo"]["version"] == json.loads(Path("apps/web/package.json").read_text())["version"]
for answer, token in zip(answers[4:], ("icon_only", "Icon_Asset", "styles", "min_rows")):
    example = json.loads(answer["content"][0]["text"])
    assert token in example["code"] and example["guidance"]
assert any(tool["name"] == "get_router_example" for tool in answers[1]["tools"])
router, hits = [json.loads(answer["content"][0]["text"]) for answer in answers[8:10]]
assert router["install"] == "cnc add router"
assert router["package"] == "cnc:cnc_router" and router["guidance"]
assert any(hit["source"] == "docs/ROUTER.md" for hit in hits)
for file in ("main.odin", "workspace/navigation.odin"):
    assert router["files"]["apps/app/" + file] == (Path("apps/cli/router_example") / file).read_text()
for answer, story in zip(answers[-len(stories):], stories):
    example = json.loads(answer["content"][0]["text"])
    assert example["story"] == story and "return " in example["code"] and example["guidance"]
assert answers[1]["tools"][0]["name"] == "preview"
hits = json.loads(answers[3]["content"][0]["text"])
assert any(h["source"] == "getting-started/upgrading.mdx" and "--dry-run" in h["excerpt"] for h in hits)
report = json.loads(answers[2]["content"][0]["text"])
assert "Reset workspace" not in labels(report)
with tempfile.TemporaryDirectory() as folder:
    execute("create", "Example", cwd=folder, stdin=sp.DEVNULL)
    assert (Path(folder)/"Example/packages/LICENSE").read_bytes() == Path("LICENSE").read_bytes()
    calls = [
        ("list_components", {}),
        ("list_components", {"query": "button"}),
        ("get_component_api", {"component": "Button"}),
        ("get_example", {"component": "button"}),
        ("search_docs", {"query": "renderer selection"}),
        ("check_layout", {"steps": ["click=Notes"]}),
        ("check_accessibility", {}),
        ("compare_screenshot", {"before": [], "after": []}),
        ("compare_screenshot", {"before": [], "after": ["click=Notes"]}),
        ("live", {}),
        ("get_example", {"component": "nonexistent"}),
        ("compare_screenshot", {"before": []}),
        ("preview", {"steps": [3]}),
    ]
    batch = "".join(json.dumps(dict(jsonrpc="2.0", id=i, method="tools/call",
                    params=dict(name=name, arguments=args))) + "\n"
                    for i, (name, args) in enumerate(calls))
    output = execute("mcp", input=batch, text=True, cwd=Path(folder)/"Example")
    replies = [json.loads(line) for line in output.splitlines()]
    assert len(replies) == len(calls)
    results = [json.loads(r["result"]["content"][0]["text"]) for r in replies[:9]]
    assert len(results[0]) == 81 and any(c["slug"] == "button" for c in results[1])
    assert "button :: proc" in results[2]["signature"] and "app.button(" in results[3]["code"]
    assert results[4][0]["source"] == "docs/DESKTOP.md"
    assert all(isinstance(r["issues"], list) for r in results[5:7])
    assert results[7]["identical"] and not results[8]["identical"]
    assert all("error" in r for r in replies[9:])
    generated = json.loads(execute("inspect", "click=Notes", cwd=Path(folder)/"Example"))
    assert any(n["selected"] and n["label"] == "Notes" for n in generated["nodes"])
print("Preview, visual replay, commands, benchmark, MCP and starter passed")

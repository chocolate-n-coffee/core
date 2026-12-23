"""Run on a desktop Mac after building the CLI. Only uses a disposable Workbench."""
from pathlib import Path
import json, os, subprocess as sp, tempfile, time

cli = Path("build/cnc").resolve()
binary = Path("build/workbench-live-test").resolve()
sp.run(["odin","build","apps/workbench","-collection:cnc=packages","-define:CNC_DEV=true","-out:"+str(binary)],check=True)

def call(*args):
    return json.loads(sp.check_output([cli,*args,"--app","workbench"],text=True,timeout=15))

def start(folder):
    p = sp.Popen([binary,"--cnc-live",folder])
    time.sleep(.75)
    return p

def stop(p):
    p.terminate()
    try:
        p.wait(timeout=4)
    except sp.TimeoutExpired:
        p.kill()
        p.wait()

folder = Path("build/live-workbench").resolve()
folder.mkdir(mode=0o700)
try:
    process = start(folder)
    initial = call("profile")
    assert initial["health"]["samples"] > 0 and initial["actors"] >= 1
    with tempfile.TemporaryDirectory() as tmp:
        trace = Path(tmp)/"steps.json"
        result = call("record",trace,"click=Commands","click=Search commands","type=Reset")
        assert [n["label"] for n in result["nodes"] if n["actionable"]] == ["Search commands","Reset workspace"]
        call("live","undo","redo","checkpoint")
        assert (folder/"checkpoint").is_file()
        stop(process)
        process = start(folder)
        restored = call("inspect","--native")
        assert [n["label"] for n in restored["nodes"] if n["actionable"]] == ["Search commands","Reset workspace"]
        call("live","escape")
        call("replay",trace)
        req = {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"live","arguments":{"steps":["escape"]}}}
        response = json.loads(sp.check_output([cli,"mcp","--native","--app","workbench"],input=json.dumps(req)+"\n",text=True))
        assert json.loads(response["result"]["content"][0]["text"])["actors"] >= 1
    print("Live profile, input, checkpoint, undo/redo, replay and MCP live control passed")
finally:
    if "process" in globals():
        stop(process)
    for item in folder.iterdir():
        item.unlink()
    folder.rmdir()

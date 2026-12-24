"""Exercise bundled adapters from a clean checkout-independent starter."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

cli = Path("build/cnc").resolve()
if sys.platform == "darwin":
    replay = subprocess.check_output([cli, "inspect", "--app", "counter", "click=Counter label",
                                      "type=Coffee", "click=Increment", "click=Show preview", "click=Add one"])
    assert any(n["label"] == "Coffee: 2" for n in json.loads(replay)["nodes"])
with tempfile.TemporaryDirectory() as temp:
    subprocess.run([cli,"create","Example"],cwd=temp,check=True)
    project = Path(temp)/"Example"

    def command(*args, error=None):
        result = subprocess.run([cli,*args],cwd=project,capture_output=True,text=True)
        if error:
            assert result.returncode and error in result.stderr, result
        elif result.returncode:
            raise RuntimeError(result.stderr)

    command("build","--target","web",error="Missing web platform")
    if sys.platform == "darwin":
        command("build","--target","macos")
    (project/"packages/platform/macos").rename(project/"saved-macos")
    command("add","charts")
    assert (project/"packages/charts/meter.odin").exists()
    plugin=Path(temp)/"example_meter"
    plugin.mkdir()
    spec=plugin/"component.json"
    document={"id":"example_meter","contract":1,"files":["../out.odin"]}
    spec.write_text(json.dumps(document))
    command("add","--path",plugin,error="Expected an Odin filename")
    document["files"]=["widget.odin"]
    spec.write_text(json.dumps(document))
    (plugin/"widget.odin").write_text('package example_meter\nimport app "cnc:application"\nlabel :: app.text\n')
    command("add","--path",plugin)
    command("add","--path",plugin,error="already exists")
    view=project/"apps/app/main.odin"
    view.write_text(view.read_text().replace('import model', 'import meter "cnc:example_meter"\nimport model')
                   .replace("app.text(ctx, title,", "meter.label(ctx, title,"))
    if sys.platform == "darwin":
        command("platform","add","macos")
        command("build","--target","macos")
        (project/"packages/platform/macos").rename(project/"reinstalled-macos")
    command("platform","add","web")
    command("build","--target","web")
    assert (project/"build/web/app/cnc.wasm").stat().st_size>0
    if os.getenv("CNC_BROWSER_TEST"):
        subprocess.run(["node", "tools/verify_platform.cjs", project/"build/web/app"],
                       env=dict(os.environ, CNC_STARTER_TEST="1"), check=True)
    manifest=project/"packages/platform/web/platform.json"
    data=json.loads(manifest.read_text())
    data["contract"]=99
    manifest.write_text(json.dumps(data))
    command("build","--target","web",error="Incompatible")
    command("platform","add","macos")
    assert (project/"packages/platform/macos/build.py").exists()
    print("Target isolation, starter and incompatible version checks passed")

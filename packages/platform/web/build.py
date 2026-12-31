"""Compile a standalone app or refresh the Workbench gallery assets."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
PACKAGES = ROOT / "packages"
WEB = Path(__file__).resolve().parent


def build(project, out, gallery=False, library=False):
    env = os.environ.copy()
    if not shutil.which("wasm-ld"):
        linkers = Path.home().glob(".rustup/toolchains/*/lib/rustlib/*/bin/gcc-ld/wasm-ld")
        linker = next((p for p in linkers if os.access(p, os.X_OK)), None)
        if not linker:
            raise SystemExit("Install wasm-ld to build CNC web apps")
        env["PATH"] = str(linker.parent) + os.pathsep + env["PATH"]
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        collection = Path(temp)
        if gallery:
            collection = PACKAGES
        else:
            # Keep all native imports out of the JS target, including cnc_ui.
            for name in ("application", "components", "blocks", "domain", "cnc_core", "cnc_state", "cnc_router", "cnc_theme"):
                if name in ("blocks", "cnc_router") and not (PACKAGES / name).exists():
                    continue
                shutil.copytree(PACKAGES / name, collection / name)
            for manifest in PACKAGES.glob("*/component.json"):
                info = json.loads(manifest.read_text())
                folder = manifest.parent
                if info.get("id") != folder.name or info.get("contract") != 1:
                    raise SystemExit(f"Incompatible component manifest: {manifest}")
                dest = collection / folder.name
                dest.mkdir()
                for source in info["files"]:
                    if Path(source).name != source or not source.endswith(".odin"):
                        raise SystemExit(f"Expected an Odin filename in {manifest}")
                    shutil.copy2(folder / source, dest / source)
            host = collection / "cnc_app"
            shutil.copytree(WEB / "host", host)
            shutil.copy2(PACKAGES / "cnc_app/widgets.odin", host)
            adapter = collection / "platform/web"
            adapter.mkdir(parents=True)
            shutil.copy2(WEB / "canvas.odin", adapter)
        wasm = out / "cnc.wasm"
        subprocess.run(["odin", "build", project, "-target:js_wasm32",
                        f"-collection:cnc={collection}", "-o:size",
                        "-source-code-locations:filename", f"-out:{wasm}"], env=env, check=True)
        wasm.chmod(0o644)
    assets = PACKAGES / "cnc_ui/assets"
    shutil.copyfile(assets / "AtkinsonHyperlegible-Regular.ttf", out / "cnc-font.ttf")
    license_lines = (assets / "OFL.txt").read_text().splitlines()
    (out / "cnc-font-license.txt").write_text("".join(line.rstrip()+"\n" for line in license_lines))
    if not gallery:
        for name in ("index.html", "runtime.css", "runtime.js", "canvas.js", "gpu.js"):
            if not library or name != "index.html":
                shutil.copyfile(WEB / name, out / name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("project", type=Path)
    parser.add_argument("out", type=Path)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--gallery", action="store_true")
    modes.add_argument("--library", action="store_true")
    args = parser.parse_args()
    build(args.project, args.out, args.gallery, args.library)

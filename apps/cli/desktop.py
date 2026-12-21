"""macOS project commands embedded into the CNC executable."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import statistics
import subprocess as sp
import sys
import tempfile
import time

VERSION = sys.argv.pop(1)
BUILD = Path("build")
COLLECTION = "-collection:cnc=packages"


def run(*args, **kwargs):
    return sp.run(args, check=True, **kwargs)


def compile_app(name, development=False):
    target = BUILD / (name + ("-dev" if development else "-release"))
    flags = ["-define:CNC_DEV=true"] if development else ["-o:speed"]
    run("odin", "build", "apps/" + name, COLLECTION, "-out:" + str(target), *flags,
        stdout=sys.stderr)
    return target


def bundle(name):
    binary = compile_app(name)
    dest = BUILD / (name + ".app")
    identity = os.getenv("CNC_SIGN_IDENTITY", "-")
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        root = Path(temp) / dest.name
        contents = root / "Contents"
        libs = contents / "Frameworks"
        exe = contents / "MacOS" / name
        for directory in (libs, exe.parent, contents / "Resources"):
            directory.mkdir(parents=True)
        shutil.copy2(binary, exe)
        info = dict(CFBundleExecutable=name, CFBundleName=name, CFBundlePackageType="APPL",
                    CFBundleIdentifier=os.getenv("CNC_BUNDLE_ID", "local.cnc." + name.replace("_", "-")),
                    CFBundleVersion=VERSION, CFBundleShortVersionString=VERSION,
                    NSHighResolutionCapable=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        for source in (Path("packages/cnc_ui/assets/OFL.txt"), Path("apps") / name / "assets/OFL.txt"):
            if source.exists():
                shutil.copy2(source, contents / "Resources" / (source.parents[1].name + "-OFL.txt"))
        sources = {}

        def relocate(path):
            args = []
            lines = sp.check_output(["otool", "-L", path], text=True).splitlines()[1:]
            if path != exe:
                args.extend(["-id", "@loader_path/" + path.name])
                lines = lines[1:]
            for line in lines:
                dep = line.strip().split(" (compatibility")[0]
                if dep.startswith(("/usr/lib/", "/System/Library/")):
                    continue
                source = dep
                if dep.startswith(("@rpath/", "@loader_path/")) and path in sources:
                    source = str(sources[path].parent / Path(dep).name)
                if not source.startswith(("/opt/homebrew/", "/usr/local/")):
                    raise ValueError("Unsupported library " + dep)
                src = Path(source)
                dst = libs / src.name
                if dst in sources and sources[dst] != src.resolve():
                    raise ValueError("Library name collision " + dep)
                if dst not in sources:
                    sources[dst] = src.resolve()
                    shutil.copy2(src, dst)
                    dst.chmod(0o755)
                    relocate(dst)
                relative = "@executable_path/../Frameworks/" if path == exe else "@loader_path/"
                args.extend(["-change", dep, relative + src.name])
            if args:
                run("install_name_tool", *args, path)

        (contents / "Resources/cnc-build").write_text(VERSION)
        relocate(exe)
        # Ad hoc signatures have no shared Team ID for library validation.
        options = [] if identity == "-" else ["--options", "runtime"]
        for path in [*sources, root]:
            run("codesign", "--force", *options, "--sign", identity, path)
        run("codesign", "--verify", "--deep", "--strict", root)
        if dest.exists():
            if dest.is_symlink() or not (dest / "Contents/Resources/cnc-build").is_file():
                raise ValueError("Preserving existing bundle " + str(dest))
            dest.rename(Path(temp) / "previous.app")
        try:
            root.rename(dest)
        except OSError:
            previous = Path(temp) / "previous.app"
            if previous.exists():
                previous.rename(dest)
            raise
    print(dest)


def preview(binary, steps):
    if len(steps) > 100 or any(not isinstance(s, str) or len(s) > 4096 for s in steps):
        raise ValueError("Invalid preview steps")
    result = run(binary, "--preview", *steps, capture_output=True, text=True, timeout=30)
    return json.loads(result.stdout)


def mcp(binary):
    tool = dict(name="preview", description="Replay CNC steps from initial state. Use click=LABEL, type=TEXT, advance=MS, end, escape or screenshot.",
                inputSchema={"type": "object", "properties": {"steps": {"type": "array", "items": {"type": "string"}}},
                             "additionalProperties": False})
    for line in sys.stdin:
        request = {}
        try:
            request = json.loads(line)
            if not isinstance(request, dict):
                request = {}
                raise ValueError("Expected an object")
            if "id" not in request:
                continue
            method = request.get("method")
            params = request.get("params", {})
            if method == "initialize":
                result = dict(protocolVersion="2025-06-18", capabilities={"tools": {}},
                              serverInfo=dict(name="cnc", version=VERSION))
            elif method == "ping":
                result = {}
            elif method == "tools/list":
                result = dict(tools=[tool])
            elif method == "tools/call" and params.get("name") == "preview":
                steps = params.get("arguments", {}).get("steps", [])
                if not isinstance(steps, list):
                    raise ValueError("Expected steps array")
                report = preview(binary, steps)
                result = dict(content=[dict(type="text", text=json.dumps(report))])
            else:
                raise ValueError("Unknown method or tool")
            response = dict(result=result)
        except (ValueError, AttributeError, OSError, sp.SubprocessError) as exc:
            response = dict(error=dict(code=-32602, message=getattr(exc, "stderr", None) or str(exc)))
        print(json.dumps(dict(jsonrpc="2.0", id=request.get("id"), **response)), flush=True)


def test(native):
    projects = sorted({p.parent for root in ("packages", "apps") for p in Path(root).rglob("*_test.odin")})
    if not projects:
        print("No test packages found. Checking generated app.")
        run("odin", "check", "apps/app", COLLECTION)
    for p in projects:
        if not native and p in (Path("apps/margin"), Path("apps/workbench")):
            continue
        flags = []
        smoke = {"margin": "MARGIN", "workbench": "WORKBENCH", "cnc_app": "APP", "cnc_ui": "GPU"}
        if native and p.name in smoke:
            flags = ["-define:ODIN_TEST_INLINE=true", "-define:CNC_" + smoke[p.name] + "_SMOKE=true"]
        run("odin", "test", p, COLLECTION, "-out:build/test-" + p.name, *flags)


def stop_child(process):
    if process and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except sp.TimeoutExpired:
            process.kill()
            process.wait()


def dev(name):
    process = None
    last = None
    try:
        while True:
            files = [f for d in (Path("apps") / name, Path("packages")) for f in d.rglob("*") if f.is_file()]
            stamp = {f: f.stat().st_mtime_ns for f in files if f.exists()}
            if last != stamp:
                last = stamp
                try:
                    binary = compile_app(name, True)
                except sp.CalledProcessError:
                    continue
                stop_child(process)
                process = sp.Popen([binary])
            time.sleep(.4)
    finally:
        stop_child(process)


def main():
    parser = argparse.ArgumentParser(prog="cnc")
    parser.add_argument("command", choices="doctor build dev test inspect screenshot mcp bundle bench".split())
    parser.add_argument("steps", nargs="*")
    parser.add_argument("--app", default="app" if Path("apps/app").exists() else "workbench")
    parser.add_argument("--native", action="store_true")
    opts = parser.parse_intermixed_args()
    name, command = opts.app, opts.command
    if not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9_-]*", name):
        parser.error("Invalid app name")
    if command == "doctor":
        for tool in ("odin", "codesign", "install_name_tool", "otool"):
            path = shutil.which(tool)
            if not path:
                raise ValueError("Missing " + tool)
            print(tool, path)
        run("odin", "version")
        for lib in ("SDL3", "SDL3_ttf"):
            candidates = [Path(prefix) / "lib" / ("lib" + lib + ".dylib")
                          for prefix in ("/opt/homebrew", "/usr/local")]
            found = next((f for f in candidates if f.is_file()), None)
            if not found:
                raise ValueError("Missing " + lib)
            print(lib, found.resolve())
        return
    BUILD.mkdir(exist_ok=True)
    if command == "test":
        return test(opts.native)
    if command == "bundle":
        return bundle(name)
    if command == "dev":
        return dev(name)
    if command == "build":
        print(compile_app(name))
        return
    binary = compile_app(name, True)
    if command == "mcp":
        return mcp(binary)
    if command == "bench":
        reports = [preview(binary, opts.steps + ["advance=0"])["profile"] for _ in range(21)]
        print(json.dumps({key: statistics.median(r[key] for r in reports) for key in reports[0]}))
        return
    steps = opts.steps + (["screenshot"] if command == "screenshot" else [])
    print(json.dumps(preview(binary, steps), indent=2))


try:
    main()
except (ValueError, OSError, sp.SubprocessError) as exc:
    sys.exit(getattr(exc, "stderr", None) or str(exc))
except KeyboardInterrupt:
    sys.exit(130)

"""Project and platform commands embedded into the CNC executable."""
import argparse
import functools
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
CLI = sys.argv.pop(1)
BUILD = Path("build")
DRIVER = Path("packages/platform/macos/build.py")
NATIVE_MAC = sys.platform == "darwin"


def odin(command, project, *flags, **kwargs):
    if NATIVE_MAC:
        if not DRIVER.is_file():
            raise ValueError("Missing macos platform. Run cnc platform add macos")
        return run(sys.executable, DRIVER, command, project, *flags, **kwargs)
    return run("odin", command, project, "-collection:cnc=packages", *flags, **kwargs)


def run(*args, **kwargs):
    return sp.run(args, check=True, **kwargs)


def compile_app(name, development=False, target=None):
    target = target or BUILD / (name + ("-dev" if development else "-release"))
    flags = ["-define:CNC_DEV=true"] if development else ["-o:speed"]
    odin("build", "apps/" + name, "-out:" + str(target), *flags,
        stdout=sys.stderr)
    return target


def app_settings(name, check_icon=True):
    # The root [app] describes the starter. Other targets own their identity.
    folder = Path("apps") / name
    config = folder / "cnc.toml"
    if name == "app" and not config.exists():
        config = Path("cnc.toml")
    values = {}
    if config.exists():
        active = False
        for number, line in enumerate(config.read_text().splitlines(), 1):
            line = line.strip()
            if line.startswith("["):
                active = line.split("#", 1)[0].strip() == "[app]"
            elif active and line and not line.startswith("#"):
                # Keep the generated string-only format usable on system Python 3.9.
                match = re.fullmatch(r'(name|identifier|version|icon)\s*=\s*("(?:[^"\\]|\\.)*")\s*(?:#.*)?', line)
                if not match or match[1] in values:
                    raise ValueError(f"{config}:{number}: invalid or duplicate [app] setting")
                values[match[1]] = json.loads(match[2])
    title = values.get("name", name)
    identifier = os.getenv("CNC_BUNDLE_ID", values.get("identifier", "local.cnc." + name.replace("_", "-")))
    version = values.get("version", VERSION)
    if not title.strip() or title != title.strip() or title.startswith(".") or re.search(r'[/\\:\x00-\x1f]', title):
        raise ValueError("Invalid app name in " + str(config))
    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*", identifier):
        raise ValueError("Invalid bundle identifier")
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", version):
        raise ValueError("Expected a numeric app version such as 1.0.0")
    icon = config.parent / values.get("icon", "assets/icon.png")
    if check_icon and "icon" in values and not icon.is_file():
        raise ValueError(f"Missing app icon: {icon}")
    return title, identifier, version, icon


@functools.lru_cache(maxsize=1)
def icon_bytes(source, stamp):
    # Keep the converted icon across dev rebuilds until its source changes.
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        temp = Path(folder)
        output = temp / "AppIcon.icns"
        make_icon(source, output, temp)
        return output.read_bytes()


def make_icon(source, output, temp):
    if not source.is_file():
        source = temp / "default.png"
        source.write_bytes(sp.check_output([CLI, "_icon"]))
    if source.suffix.lower() == ".icns":
        shutil.copyfile(source, output)
        return
    if source.suffix.lower() != ".png":
        raise ValueError("App icon must be a square PNG or ICNS file")
    with source.open("rb") as f:
        header = f.read(24)
    if len(header) != 24 or not header.startswith(b"\x89PNG\r\n\x1a\n") or header[16:20] != header[20:24]:
        raise ValueError(f"Expected a square PNG: {source}")
    iconset = temp / "AppIcon.iconset"
    iconset.mkdir()
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = str(size * scale)
            suffix = "@2x" if scale == 2 else ""
            path = iconset / f"icon_{size}x{size}{suffix}.png"
            run("sips", "-z", pixels, pixels, source, "--out", path, stdout=sp.DEVNULL)
    run("iconutil", "-c", "icns", iconset, "-o", output)


def bundle(name, development=False):
    title, identifier, version, icon = app_settings(name)
    parent = BUILD / "dev" if development else BUILD
    parent.mkdir(exist_ok=True)
    dest = parent / (title + ".app")
    identity = "-" if development else os.getenv("CNC_SIGN_IDENTITY", "-")
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        root = Path(temp) / dest.name
        contents = root / "Contents"
        libs = contents / "Frameworks"
        exe = contents / "MacOS" / name
        for directory in (libs, exe.parent, contents / "Resources"):
            directory.mkdir(parents=True)
        compile_app(name, development, exe)
        info = dict(CFBundleExecutable=name, CFBundleName=title, CFBundleDisplayName=title, CFBundlePackageType="APPL",
                    CFBundleIdentifier=identifier + (".dev" if development else ""),
                    CFBundleIconFile="AppIcon.icns",
                    CFBundleVersion=version, CFBundleShortVersionString=version,
                    NSHighResolutionCapable=True)
        stamp = icon.stat().st_mtime_ns if icon.is_file() else None
        (contents / "Resources/AppIcon.icns").write_bytes(icon_bytes(icon, stamp))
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
            dest.rename(Path(temp) / "previous-bundle")
        try:
            root.rename(dest)
        except OSError:
            previous = Path(temp) / "previous-bundle"
            if previous.exists():
                previous.rename(dest)
            raise
    print(dest)
    return dest


def release(name):
    import hashlib
    import platform
    root = bundle(name)
    exe = root / "Contents/MacOS" / name
    if b"--cnc-live" in exe.read_bytes() or b"--preview" in exe.read_bytes():
        raise ValueError("Development controls found in release")
    for item in [exe, *(root / "Contents/Frameworks").iterdir()]:
        for dep in sp.check_output(["otool","-L",item],text=True).splitlines()[1:]:
            path = dep.strip().split(" (compatibility")[0]
            if not path.startswith(("/usr/lib/","/System/Library/","@loader_path/","@executable_path/")):
                raise ValueError("Unresolved dependency " + path)
    version = plistlib.loads((root / "Contents/Info.plist").read_bytes())["CFBundleVersion"]
    archive = BUILD / f"{root.stem}-{version}-macOS-{platform.machine()}.zip"
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        candidate = Path(folder) / archive.name
        run("ditto","-c","-k","--keepParent",root,candidate)
        run("ditto","-x","-k",candidate,folder)
        run("codesign","--verify","--deep","--strict",Path(folder)/root.name)
        digest = hashlib.sha256(candidate.read_bytes()).hexdigest()
        candidate.replace(archive)
    archive.with_suffix(".zip.sha256").write_text(f"{digest}  {archive.name}\n")
    print(archive)


def preview(binary, steps):
    if len(steps) > 100 or any(not isinstance(s, str) or len(s) > 4096 for s in steps):
        raise ValueError("Invalid preview steps")
    result = run(binary, "--preview", *steps, capture_output=True, text=True, timeout=30)
    return json.loads(result.stdout)


def search_docs(gallery, guides, query):
    terms = query.casefold().split()
    if not terms:
        raise ValueError("Provide a search query")
    entries = [("gallery/" + c["slug"], c["name"], c["help"] + " " + c["signature"]) for c in gallery]
    for path, guide in guides.items():
        title = path
        for paragraph in guide.split("\n\n"):
            if paragraph.startswith("#"):
                title = paragraph.splitlines()[0].lstrip("# ")
            elif paragraph.strip():
                entries.append((path, title, paragraph.strip()))
    matches = []
    for source, title, body in entries:
        if all(t in (title + " " + body).casefold() for t in terms):
            matches.append(dict(source=source, title=title, excerpt=body[:1200]))
    matches.sort(key=lambda hit: -sum(t in hit["title"].casefold() for t in terms))
    return matches[:10]


def check_nodes(nodes, layout):
    issues = []
    for node in nodes:
        if not node["actionable"] or not node["enabled"]:
            continue
        b, clip = node["bounds"], node["clip"]
        reasons = []
        if layout:
            if min(b["w"], b["h"]) <= 0:
                reasons.append("empty bounds")
            elif any(b[p] < clip[p] - 0.5 or b[p] + b[s] > clip[p] + clip[s] + 0.5
                     for p, s in (("x", "w"), ("y", "h"))):
                reasons.append("outside clip (may be intentional scrolling)")
        else:
            if not node["label"].strip():
                reasons.append("missing semantic label")
            if min(b["w"], b["h"]) < 24:
                reasons.append("target smaller than 24 logical units")
        if reasons:
            issues.append(dict(id=str(node["id"]), label=node["label"], source=node["source"],
                               bounds=b, reasons=reasons))
    return dict(issues=issues, scope="Enabled actionable nodes in one preview frame")


def mcp(app_name, native, gallery, guides, stories, router_files):
    steps = dict(type="array", maxItems=100, items=dict(type="string", maxLength=4096))
    string = dict(type="string", minLength=1)
    tools = {}

    def register(name, description, properties, required=()):
        schema = dict(type="object", properties=properties, additionalProperties=False, required=list(required))
        tools[name] = dict(name=name, description=description, inputSchema=schema)

    register("preview", "Replay from initial state. Steps include click=LABEL, type=TEXT, advance=MS, end, escape and screenshot.", {"steps": steps})
    register("list_components", "Filter the CNC gallery by name, API or purpose.", {"query": string})
    register("search_docs", "Search bundled router, upgrade, desktop and component guides and APIs by keywords.", {"query": string}, ["query"])
    register("get_router_example", "Get the optional router example's typed Odin routes, actor transition, view and web history setup.", {})
    register("get_workspace_story", "Get an Odin Storybook example for feed, focus, surfaces, rows, motion, commands or split.", {"story": string}, ["story"])
    register("get_component_api", "Look up an Odin signature by component slug or name.", {"component": string}, ["component"])
    register("get_example", "Get an Odin Workbench snippet by component slug or name.", {"component": string}, ["component"])
    register("check_layout", "Flag empty or clipped controls after preview steps.", {"steps": steps})
    register("check_accessibility", "Flag missing labels and small targets. Heuristic only.", {"steps": steps})
    register("compare_screenshot", "Compare exact PNG bytes from two fresh previews. Leaves the second at build/preview.png.",
             {"before": dict(steps, maxItems=99), "after": dict(steps, maxItems=99)}, ["before", "after"])
    if native:
        register("live", "Operate the running development app. Steps can trigger real effects.", {"steps": steps})

    binary = None

    def call(name, args):
        nonlocal binary
        if not isinstance(name, str) or name not in tools or not isinstance(args, dict):
            raise ValueError("Unknown tool or invalid arguments")
        schema = tools[name]["inputSchema"]
        if args.keys() - schema["properties"].keys() or set(schema["required"]) - args.keys():
            raise ValueError("Unexpected or missing tool argument")
        for key, value in args.items():
            if schema["properties"][key]["type"] == "string":
                if not isinstance(value, str) or not value.strip():
                    raise ValueError("Expected nonempty " + key)
            elif not isinstance(value, list) or len(value) > schema["properties"][key]["maxItems"] or any(
                    not isinstance(s, str) or len(s) > 4096 for s in value):
                raise ValueError("Invalid steps")
        query = args.get("query", "").strip().casefold()
        if name == "get_router_example":
            return dict(package="cnc:cnc_router", install="cnc add router", files=router_files,
                        guidance=search_docs(gallery, guides, "cnc_router"))
        if name == "get_workspace_story":
            story = args["story"].strip().casefold()
            if story not in ("feed", "focus", "surfaces", "rows", "motion", "commands", "split"):
                raise ValueError("Unknown workspace story")
            body = stories.split("story :: proc(", 1)[1].split("case ." + story.title() + ":", 1)[1]
            code = body.split("\n\tcase .", 1)[0].split("\n\t}", 1)[0].strip()
            return dict(story=story, file="apps/storybook/workspace/main.odin", code=code,
                        guidance=search_docs(gallery, guides, "workspace " + story))
        if name == "search_docs":
            return search_docs(gallery, guides, query)
        if name == "list_components":
            return [{k: c[k] for k in ("name", "slug", "api", "help")} for c in gallery
                    if all(t in " ".join(c[k] for k in ("name", "slug", "api", "help")).casefold()
                           for t in query.split())]
        if name in ("get_component_api", "get_example"):
            key = args["component"].strip().casefold()
            for c in gallery:
                if key in (c["name"].casefold(), c["slug"].casefold()):
                    result = {k: c[k] for k in ("name", "slug", "api", "help", "signature", "file")}
                    if key in {"button", "icons", "typography", "textarea"}:
                        result["guidance"] = search_docs(gallery, guides, "compact " + key)
                    if name == "get_example":
                        result.update(code=c["code"], context="Workbench sample_view in apps/workbench/examples.odin, app imported from cnc:application")
                    return result
            raise ValueError("Unknown component. Use list_components for available slugs.")
        actions = args.get("steps", [])
        if name == "live":
            return live_steps(app_name, actions)
        if binary is None:
            BUILD.mkdir(exist_ok=True)
            binary = compile_app(app_name, True)
        if name == "compare_screenshot":
            def capture(sequence):
                preview(binary, sequence + ["screenshot"])
                return (BUILD / "preview.png").read_bytes()
            return dict(identical=capture(args["before"]) == capture(args["after"]))
        report = preview(binary, actions)
        if name == "preview":
            return report
        return check_nodes(report["nodes"], name == "check_layout")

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
                result = dict(tools=list(tools.values()))
            elif method == "tools/call" and isinstance(params, dict):
                report = call(params.get("name"), params.get("arguments", {}))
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
        odin("check", "apps/app")
    for p in projects:
        if p == Path("packages/platform/macos"):
            continue
        if not native and p in (Path("apps/margin"), Path("apps/workbench")):
            continue
        flags = []
        smoke = {"margin": "MARGIN", "workbench": "WORKBENCH", "cnc_app": "APP", "cnc_ui": "GPU"}
        if native and p.name in smoke:
            flags = ["-define:ODIN_TEST_INLINE=true", "-define:CNC_" + smoke[p.name] + "_SMOKE=true"]
        odin("test", p, "-out:build/test-" + p.name, *flags)


def stop_child(process):
    if process and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except sp.TimeoutExpired:
            process.kill()
            process.wait()


def live_steps(name, steps):
    import fcntl
    import secrets
    if len(steps) > 100 or any(not isinstance(s, str) or len(s.encode()) > 4096 for s in steps):
        raise ValueError("Invalid live steps")
    folder = BUILD / ("live-" + name)
    if not folder.is_dir() or folder.is_symlink() or folder.stat().st_uid != os.getuid() or folder.stat().st_mode & 0o077:
        raise ValueError("Start cnc dev --native in this project first")
    with (folder / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for step in steps or ["inspect"]:
            request = {"id": secrets.randbits(52) + 1, "step": step}
            temp = folder / "request.tmp"
            temp.write_text(json.dumps(request))
            temp.replace(folder / "request")
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                try:
                    result = json.loads((folder / "reply").read_text())
                    if result["id"] == request["id"]:
                        if result["error"]:
                            raise ValueError(result["error"])
                        break
                except FileNotFoundError:
                    pass
                time.sleep(.015)
            else:
                (folder / "request").unlink(missing_ok=True)
                raise ValueError("No live response. Check the development window")
    return result


def dev(name, native):
    process = last = None
    folder = BUILD / ("live-" + name)
    if native:
        folder.mkdir(mode=0o700)
    try:
        while True:
            files = [f for d in (Path("apps") / name, Path("packages")) for f in d.rglob("*") if f.is_file()]
            if NATIVE_MAC:
                files.append(Path("cnc.toml"))
                try:
                    files.append(app_settings(name, check_icon=False)[3])
                except ValueError:
                    pass
            stamp = {f: f.stat().st_mtime_ns for f in files if f.exists()}
            if last != stamp:
                last = stamp
                try:
                    if NATIVE_MAC:
                        binary = bundle(name, True) / "Contents/MacOS" / name
                    else:
                        binary = compile_app(name, True)
                except (ValueError, OSError, sp.CalledProcessError) as exc:
                    print(exc, file=sys.stderr)
                    continue
                if native and process and process.poll() is None:
                    try:
                        live_steps(name, ["checkpoint"])
                    except (ValueError, OSError) as exc:
                        print(exc, file=sys.stderr)
                stop_child(process)
                args = ["--cnc-live", folder.resolve()] if native else []
                process = sp.Popen([binary, *args])
            time.sleep(.4)
    finally:
        stop_child(process)
        if native:
            shutil.rmtree(folder)


def operate(name, opts):
    steps = opts.steps
    if opts.command in ("click","type"):
        if len(steps) != 1:
            raise ValueError("Expected one label or text argument")
        steps = [opts.command + "=" + steps[0]]
    if opts.command in ("record","replay"):
        if not steps:
            raise ValueError("Expected a recording file")
        path = Path(steps[0])
        if opts.command == "replay":
            steps = json.loads(path.read_text())
            if not isinstance(steps,list):
                raise ValueError("Expected a JSON array")
        else:
            steps = steps[1:]
    if opts.command == "record":
        with open(path, "x", opener=lambda p, f: os.open(p, f, 0o600)) as f:
            result = live_steps(name, steps)
            json.dump(steps, f)
    else:
        result = live_steps(name, steps)
    if opts.command == "profile":
        result.pop("nodes")
    print(json.dumps(result, indent=2))


def component_sources(folder):
    info = json.loads((folder / "component.json").read_text())
    if not isinstance(info, dict) or info.get("contract") != 1 or info.get("id") != folder.name:
        raise ValueError(f"Incompatible component manifest in {folder}")
    if not re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]*", folder.name):
        raise ValueError("Invalid component package name")
    sources = info.get("files")
    if not isinstance(sources, list) or not sources:
        raise ValueError("Expected a nonempty list of component files")
    for name in sources:
        if not isinstance(name, str) or not re.fullmatch(r"[a-zA-Z0-9_-]+[.]odin", name):
            raise ValueError("Expected an Odin filename in component manifest")
        if (folder/name).is_symlink() or not (folder/name).is_file():
            raise ValueError(f"Missing regular component file {name}")
    if len(sources) != len(set(sources)):
        raise ValueError("Duplicate component filename")
    return sources


def add_local(folder):
    packages = Path("packages")
    if not (packages / "application/surface.odin").is_file():
        raise ValueError("Expected a CNC project with platform contract v1")
    folder = folder.resolve()
    sources = component_sources(folder)
    dest = packages / folder.name
    if dest.exists():
        raise ValueError(f"Package already exists at {dest}")
    with tempfile.TemporaryDirectory(dir=packages) as tmp:
        staged = Path(tmp) / folder.name
        staged.mkdir()
        for name in ["component.json", *sources]:
            shutil.copyfile(folder / name, staged / name)
        component_sources(staged)
        staged.rename(dest)
    print("Installed", dest)


def check_platform(target):
    root = Path("packages/platform") / target
    path = root / "platform.json"
    if not path.exists():
        raise ValueError(f"Missing {target} platform. Run cnc platform add {target}")
    manifest = json.loads(path.read_text())
    if manifest.get("id") != target or manifest.get("contract") != 1:
        raise ValueError(f"Incompatible {target} platform. Expected contract v1")
    if not isinstance(manifest.get("files"),list) or not isinstance(manifest.get("tools"),list):
        raise ValueError(f"Invalid {target} platform manifest")
    for source in manifest["files"]:
        if not (root / source).is_file():
            raise ValueError(f"Incomplete {target} platform, missing {source}")
    for tool in manifest["tools"]:
        if not shutil.which(tool):
            raise ValueError("Missing " + tool)
    return root


def web_target(name, command, root):
    if name == "workbench" and Path("apps/workbench/browser_js.odin").is_file():
        raise ValueError("Build the Workbench gallery with moon run web:build")
    out = BUILD / "web" / name
    run(sys.executable, root / "build.py", Path("apps") / name, out)
    print(out, flush=True)
    if command == "dev":
        run(sys.executable, "-m", "http.server", "8080", "--bind", "127.0.0.1", "--directory", out)


def main():
    if sys.argv[1:2] == ["mcp"]:
        stories, gallery_json, desktop, components, upgrading, router, model, view = sys.argv[-8:]
        del sys.argv[-8:]
        router_files = {"apps/app/workspace/navigation.odin": model, "apps/app/main.odin": view}
        gallery = json.loads(gallery_json)
        guides = {"docs/ROUTER.md": router, "getting-started/upgrading.mdx": upgrading.split("---", 2)[-1],
                  "docs/DESKTOP.md": desktop, "docs/COMPONENTS.md": components}
    if sys.argv[1:3] == ["add", "--path"]:
        if len(sys.argv) != 4:
            raise ValueError("Usage: cnc add --path DIRECTORY")
        return add_local(Path(sys.argv[3]))
    parser = argparse.ArgumentParser(prog="cnc")
    parser.add_argument("command", choices="doctor build run dev test inspect screenshot mcp bundle release bench live profile record replay click type".split())
    parser.add_argument("steps", nargs="*")
    parser.add_argument("--app")
    parser.add_argument("--binary", action="store_true")
    parser.add_argument("--native", action="store_true")
    parser.add_argument("--target", choices=("macos", "web", "linux", "windows"))
    opts = parser.parse_intermixed_args()
    default = "counter" if opts.target == "web" else "workbench"
    opts.app = opts.app or ("app" if Path("apps/app").exists() else default)
    name, command = opts.app, opts.command
    if not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9_-]*", name):
        parser.error("Invalid app name")
    if opts.binary and (command != "build" or opts.target == "web"):
        parser.error("--binary requires a desktop build")
    if command in ("run", "bundle", "release") and not NATIVE_MAC:
        parser.error(f"{command} requires macOS")
    if command in ("build", "dev", "bundle", "release"):
        for manifest in Path("packages").glob("*/component.json"):
            component_sources(manifest.parent)
    if opts.target:
        if command not in ("build", "dev") or opts.native or opts.steps:
            parser.error("Use --target with build or dev and an optional --app")
        root = check_platform(opts.target)
        if opts.target == "web":
            return web_target(name, command, root)
        if opts.target in ("linux", "windows"):
            if sys.platform != {"linux":"linux", "windows":"win32"}[opts.target]:
                parser.error(f"Build {opts.target} on its native host with SDL3 and SDL3_ttf")
        elif not NATIVE_MAC:
            parser.error("The macos target requires macOS with the native backend enabled")
    if command == "doctor":
        tools = ["odin"]
        if NATIVE_MAC:
            tools.extend(["codesign", "install_name_tool", "otool", "clang"])
        for tool in tools:
            path = shutil.which(tool)
            if not path:
                raise ValueError("Missing " + tool)
            print(tool, path)
        run("odin", "version")
        if NATIVE_MAC:
            run("clang", "--version")
            print("macOS AppKit / Core Text / Metal")
            return
        print("Desktop builds require SDL3 and SDL3_ttf")
        return
    if command == "mcp":
        return mcp(name, opts.native, gallery, guides, stories, router_files)
    BUILD.mkdir(exist_ok=True)
    if command == "test":
        return test(opts.native)
    if command == "release":
        return release(name)
    if command == "run":
        dest = BUILD / (app_settings(name, check_icon=False)[0] + ".app")
        if not (dest / "Contents/Resources/cnc-build").is_file():
            raise ValueError(f"Missing {dest}. Run cnc build --app {name} first")
        return run("open", dest.resolve())
    if command == "bundle" or (command == "build" and NATIVE_MAC and not opts.binary):
        return bundle(name)
    if command == "dev":
        return dev(name, opts.native)
    if command in ("live","profile","record","replay","click","type") or (command=="inspect" and opts.native):
        return operate(name, opts)
    if command == "build":
        print(compile_app(name))
        return
    binary = compile_app(name, True)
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

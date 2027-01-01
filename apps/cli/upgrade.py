"""Embedded project updater. Only starter framework files belong to CNC."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

REPO = "chocolate-n-coffee/core"
CONFIG = Path("cnc.toml")
LOCK = Path("cnc.lock")
VERSION, executable, legacy = sys.argv[1:4]
CLI = Path(executable).resolve()
LEGACY = json.loads(legacy)


def version(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", value):
        raise ValueError(f"Invalid CNC version {value!r}")
    return tuple(map(int, value.split(".")))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def latest():
    try:
        with urllib.request.urlopen(f"https://api.github.com/repos/{REPO}/releases/latest", timeout=10) as response:
            tag = json.load(response)["tag_name"].removeprefix("v")
    except urllib.error.HTTPError as exc:
        if exc.code != 404:
            raise
        return VERSION
    return max(VERSION, tag, key=version)


def download(target, name):
    version(target)
    base = f"https://github.com/{REPO}/releases/download/v{target}/"
    with urllib.request.urlopen(base + "SHA256SUMS", timeout=15) as response:
        checksums = dict(line.split()[::-1] for line in response.read().decode().splitlines())
    with urllib.request.urlopen(base + name, timeout=60) as response:
        data = response.read()
    if digest(data) != checksums.get(name):
        raise ValueError("Checksum mismatch for " + name)
    return data


def self_update(target):
    if target == VERSION:
        print("CLI already at", VERSION)
        return
    if sys.platform != "darwin" or platform.machine() != "arm64":
        raise ValueError("CLI releases currently support macOS arm64 only")
    data = download(target, "cnc-macos-arm64")
    with tempfile.TemporaryDirectory(dir=CLI.parent) as directory:
        binary = Path(directory) / "cnc"
        binary.write_bytes(data)
        binary.chmod(0o755)
        if subprocess.check_output([binary, "--version"], text=True).strip() != target:
            raise ValueError("Unexpected CLI version")
        os.replace(binary, CLI)
    print("Updated CLI to", target)


def check_path(path):
    if any(part.is_symlink() for part in (path, *path.parents)):
        raise ValueError(f"Refusing symlink at {path}")
    if path.exists() and not path.is_file():
        raise ValueError(f"Expected a file at {path}")


def managed(name):
    path = Path(name)
    if (not name.startswith("packages/") or str(path) != name or ".." in path.parts
            or "\\" in name or ":" in name):
        raise ValueError(f"Invalid framework path {name}")
    check_path(path)
    return path


def sources(root):
    return {p.as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


def bundled(cli=CLI, legacy=False):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory) / "starter"
        subprocess.run([cli, "create" if legacy else "_starter", "starter"], cwd=directory,
                       check=True, stdout=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        subprocess.run([cli, "platform", "add", "web"], cwd=root, check=True, stdout=subprocess.DEVNULL)
        return {p.relative_to(root).as_posix(): p.read_bytes()
                for p in (root / "packages").rglob("*") if p.is_file()}


def framework(target):
    if target == VERSION:
        return bundled()
    data = download(target, "framework.zip")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        if archive.read("VERSION").decode() != target:
            raise ValueError("Unexpected archive version")
        return {name: archive.read(name) for name in archive.namelist() if name != "VERSION"}


def framework_header(target):
    return f'[framework]\nversion = "{target}"\n'


def metadata(target, hashes, packages=None, project=None):
    config = framework_header(target)
    if project:
        identifier = "local.cnc." + project.replace("_", "-")
        config += (f'\n[app]\nname = "{project}"\nidentifier = "{identifier}"\n'
                   'version = "1.0.0"\nicon = "assets/icon.png"\n')
    elif CONFIG.exists():
        # Only the generated framework header belongs to the updater.
        config += CONFIG.read_text().split("\n", 2)[-1]
    lock = json.dumps(dict(version=target, files=hashes, packages=packages or {}), indent=2, sort_keys=True) + "\n"
    return {CONFIG: config.encode(), LOCK: lock.encode()}


def installed():
    for path in (CONFIG, LOCK):
        check_path(path)
    if not CONFIG.exists() and not LOCK.exists():
        if not Path("packages/application/surface.odin").is_file() or not Path("apps").is_dir():
            raise ValueError("Run from the root of a CNC project")
        return None, {}, {}
    if not CONFIG.exists() or not LOCK.exists():
        raise ValueError("Restore both cnc.toml and cnc.lock from version control")
    lock = json.loads(LOCK.read_text())
    current, hashes = lock["version"], lock["files"]
    version(current)
    if not isinstance(hashes, dict) or "packages/application/surface.odin" not in hashes:
        raise ValueError("Invalid cnc.lock")
    if not CONFIG.read_text().startswith(framework_header(current)):
        raise ValueError("Restore the generated [framework] header in cnc.toml")
    return current, hashes, lock.get('packages', {})


def replace(path, data):
    if data is None:
        path.unlink()
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        pending = Path(temp.name)
        try:
            temp.write(data)
            temp.close()
            pending.chmod(path.stat().st_mode & 0o777 if path.exists() else 0o644)
            os.replace(pending, path)
        finally:
            pending.unlink(missing_ok=True)


def apply(changes, app=None):
    saved, created = {}, []
    try:
        for path, data in changes.items():
            check_path(path)
            for parent in reversed(path.parents):
                if not parent.exists():
                    parent.mkdir()
                    created.append(parent)
            before = path.read_bytes() if path.exists() else None
            if data != before:
                replace(path, data)
                saved[path] = before
        if app:
            subprocess.run([CLI, "build", "--binary", "--app", app], check=True)
    except BaseException:
        for path, before in reversed(list(saved.items())):
            replace(path, before)
        for path in reversed(created):
            if not any(path.iterdir()):
                path.rmdir()
        print("Restored project sources and version files", file=sys.stderr)
        raise


def plan(current, hashes, files, baseline):
    if "packages/application/surface.odin" not in files:
        raise ValueError("Incomplete framework")
    if not current:
        hashes = {name: None for name in baseline if managed(name).exists()}
    changes, conflicts, updated = {}, [], {}
    for name in sorted(set(files) | set(hashes)):
        path = managed(name)
        if name.startswith("packages/platform/") and not Path(*path.parts[:3]).is_dir():
            continue
        data = files.get(name)
        before = path.read_bytes() if path.exists() else None
        if data is not None:
            updated[name] = digest(data)
        if before == data:
            continue
        allowed = [hashes.get(name)] if current else baseline.get(name, [])
        if (before is None and name in hashes) or (before is not None and digest(before) not in allowed):
            conflicts.append(name)
            continue
        changes[path] = data
        print("remove" if data is None else "add" if before is None else "update", name)
    if conflicts:
        raise ValueError("Local changes or unknown files. Review before upgrading:\n" + "\n".join(conflicts))
    return changes, updated


# Version the optional source bundles separately from the framework.
PACKAGES = {"router": ("cnc_router", "0.0.37"), "blocks": ("blocks", "0.0.37"),
            "charts": ("charts", "0.0.37")}
IMPORT = re.compile(r'^\s*import\s+(?:\w+\s+)?["`]cnc:([^/"`]+)', re.M)


def package_changes(command, args):
    # The CLI appends trusted path/content pairs after the user arguments.
    count = int(args[-1])
    payload = args[-2*count-1:-1]
    args = args[:-2*count-1]
    files = {name: data.encode() for name, data in zip(payload[::2], payload[1::2])}
    current, hashes, locked = installed()
    if not current or version(current) < (0, 0, 38):
        raise ValueError("Run cnc upgrade --offline first to enable optional packages")
    modules = {folder: key for key, (folder, _) in PACKAGES.items()}
    if command == "packages" and not args:
        print("state", current, "(included)")
        for key, (folder, available) in PACKAGES.items():
            status = "unmanaged" if (Path("packages") / folder).exists() else "not installed"
            print(key, locked.get(key, {}).get("version", status), "(available " + available + ")")
        return
    if command == "install" and not args:
        requested = set()
        for root in (Path("apps"), Path("packages")):
            for source in root.rglob("*.odin"):
                requested.update(modules[m] for m in IMPORT.findall(source.read_text()) if m in modules)
        requested.update(locked)
    elif command in ("add", "update", "remove") and len(args) == 1:
        key = modules.get(args[0], args[0])
        if key in ("state", "cnc_state"):
            if command == "add":
                print("cnc_state is already included")
                return
            raise ValueError("cnc_state belongs to the framework. Use cnc upgrade to update it")
        if key not in PACKAGES:
            raise ValueError("Unknown package. Run cnc packages")
        requested = {key}
    else:
        raise ValueError("Usage: cnc packages | install | add|update|remove router|charts|blocks")

    changes, removed, done = {}, set(), set()

    def resolve(key, operation):
        if key in done:
            return
        done.add(key)
        folder, available = PACKAGES[key]
        root = Path("packages") / folder
        prefix = root.as_posix() + "/"
        bundle = {name: data for name, data in files.items() if name.startswith(prefix)}
        if not bundle:
            raise ValueError(f"Missing package payload for {key}")
        entry = locked.get(key)
        if operation != "add" and not entry:
            raise ValueError(f"{key} is not installed by CNC")
        old = entry["files"] if entry else {}
        if not isinstance(old, dict) or any(not name.startswith(prefix) or not name.endswith((".odin", "/component.json")) for name in old):
            raise ValueError(f"Invalid lock entry for {key}")
        if operation == "remove":
            for base in (Path("apps"), Path("packages")):
                for source in base.rglob("*.odin"):
                    if root not in source.parents and folder in IMPORT.findall(source.read_text()):
                        raise ValueError(f"{key} is still imported by {source}")
        else:
            for name, data in bundle.items():
                if not name.endswith(".odin"):
                    continue
                for module in IMPORT.findall(data.decode()):
                    if module in modules:
                        resolve(modules[module], "add")
                    elif not (Path("packages") / module).is_dir():
                        raise ValueError(f"Missing framework dependency {module}")
            if entry and version(entry["version"]) > version(available):
                raise ValueError(f"Use a newer CLI for {key}")
            if entry and operation == "add" and entry["version"] != available:
                print(key, entry["version"], "already installed. Use cnc update", key)
                return
        target = {} if operation == "remove" else bundle
        for name in sorted(set(old) | set(target)):
            path = managed(name)
            before = path.read_bytes() if path.exists() else None
            data = target.get(name)
            if name in hashes:
                raise ValueError(f"Framework still owns {name}")
            if before is not None and before != data and digest(before) != old.get(name):
                raise ValueError(f"Local changes or unmanaged file at {name}")
            if before != data:
                changes[path] = data
                if data is None:
                    removed.update(p for p in path.parents if p == root or root in p.parents)
        if operation == "remove":
            del locked[key]
        else:
            locked[key] = dict(version=available, files={name: digest(data) for name, data in bundle.items()})

    for key in sorted(requested):
        resolve(key, "add" if command == "install" else command)
    changes.update(metadata(current, hashes, locked))
    apply(changes)
    for folder in sorted(removed, key=lambda p: -len(p.parts)):
        if folder.is_dir() and not any(folder.iterdir()):
            folder.rmdir()
    for key in sorted(done):
        print(key, locked[key]["version"] if key in locked else "removed")


def separate_packages(current, hashes, locked):
    # Transfer ownership without rewriting a user's existing package sources.
    for key, (folder, _) in PACKAGES.items():
        prefix = "packages/" + folder + "/"
        previous = {name: hashes.pop(name) for name in list(hashes) if name.startswith(prefix)}
        if previous:
            if key in locked:
                raise ValueError(f"Conflicting ownership of {key}")
            locked[key] = dict(version=current, files=previous)


def main(command, args):
    if command in ("packages", "install", "add", "remove", "update"):
        return package_changes(command, args)
    if command == "init":
        os.chdir(args[0])
        apply(metadata(VERSION, {k: digest(v) for k, v in sources(Path("packages")).items()}, project=args[0]))
        return
    if command == "platform":
        current, hashes, packages = installed()
        if current != VERSION:
            raise ValueError("Use the CLI matching the project version")
        additions = {managed(k): v for k, v in bundled().items() if k.startswith(args[0] + "/")}
        if not additions or any(path.exists() for path in additions):
            raise ValueError("Missing platform template or existing files")
        hashes.update({path.as_posix(): digest(v) for path, v in additions.items()})
        additions.update(metadata(current, hashes, packages))
        apply(additions)
        print("Installed", Path(args[0]).name)
        return
    parser = argparse.ArgumentParser(prog="cnc " + command)
    if command == "version":
        parser.add_argument("--json", action="store_true")
        if not parser.parse_args(args).json:
            print(VERSION)
            return
        hashes = {name: digest(data) for name, data in bundled().items()}
        source = digest(json.dumps(hashes, sort_keys=True, separators=(",", ":")).encode())
        info = dict(version=VERSION, build_id=digest(CLI.read_bytes()), source_sha256=source,
                    capabilities=["focus_visible", "selection_color", "tiled_list", "on_key",
                                  "suggestion_parts", "divider_style", "integration_id",
                                  "dom_line_height", "sidebar_container"])
        if LOCK.is_file():
            _, expected, _ = installed()
            info["project_mismatches"] = sorted(
                name for name, value in expected.items()
                if hashes.get(name) != value or not managed(name).is_file()
                or digest(Path(name).read_bytes()) != value)
        elif Path("apps/cli/main.odin").is_file():
            info["checkout_mismatches"] = sorted(
                name for name, value in hashes.items()
                if not (path := Path("LICENSE" if name == "packages/LICENSE" else name)).is_file()
                or digest(path.read_bytes()) != value)
        print(json.dumps(info, sort_keys=True))
        return
    if command == "framework-archive":
        parser.add_argument("output")
        with zipfile.ZipFile(parser.parse_args(args).output, "x", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("VERSION", VERSION)
            for name, data in bundled().items():
                archive.writestr(name, data)
        return
    parser.add_argument("version", nargs="?", help="Exact version such as 0.0.34 (default: latest)")
    if command == "self-update":
        return self_update(parser.parse_args(args).version or latest())
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="Compare versions without downloading framework files")
    mode.add_argument("--dry-run", action="store_true", help="Show file changes and conflicts without writing")
    parser.add_argument("--offline", action="store_true", help="Use the framework embedded in this CLI")
    parser.add_argument("--from-cli", type=Path, help="Trusted original CLI for an unversioned starter")
    parser.add_argument("--app", default="app", help="Desktop app to build for verification (default: app)")
    opts = parser.parse_args(args)
    current, hashes, packages = installed()
    target = opts.version or (VERSION if opts.offline else latest())
    version(target)
    if opts.offline and target != VERSION:
        parser.error(f"Offline mode only provides {VERSION}")
    print(f"CNC {current or 'legacy'} -> {target}", flush=True)
    if current and version(target) < version(current):
        raise ValueError("Downgrades are unsupported")
    if opts.check:
        return
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", opts.app):
        parser.error("Invalid app name")
    baseline = LEGACY
    if opts.from_cli:
        if current:
            parser.error("--from-cli only applies to projects without version files")
        original = bundled(opts.from_cli.resolve(), legacy=True)
        baseline = {name: [digest(data)] for name, data in original.items()}
    if version(target) >= (0, 0, 38):
        if current:
            separate_packages(current, hashes, packages)
        else:
            baseline = {k: v for k, v in baseline.items() if not k.startswith(("packages/blocks/", "packages/cnc_router/"))}
    changes, updated = plan(current, hashes, framework(target), baseline)
    if not changes and current == target and hashes == updated:
        print("Already up to date")
        return
    if not current or version(current) < (0, 0, 34):
        print("Migration to 0.0.34: remove Application.render_mode from app code. Rendering is automatic.")
    if not opts.dry_run:
        changes.update(metadata(target, updated, packages))
        sys.stdout.flush()
        apply(changes, opts.app)
        print("Framework upgraded to", target)


if __name__ == "__main__":
    try:
        main(sys.argv[4], sys.argv[5:])
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, subprocess.SubprocessError) as exc:
        sys.exit(f"cnc: {exc}")

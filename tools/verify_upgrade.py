"""Exercise the compiled updater with isolated projects and no network."""
from hashlib import sha256
import io
import runpy
import sys
from unittest.mock import patch
import json
from pathlib import Path
import subprocess
import tempfile
import zipfile

CLI = Path("build/cnc").resolve()


def run(*args, fail=False):
    result = subprocess.run([CLI, *args], cwd=root, text=True, capture_output=True)
    assert (result.returncode != 0) == fail, (args, result.stdout, result.stderr)
    return result.stdout + result.stderr


def snapshot():
    return {p.relative_to(root): p.read_bytes() for p in root.rglob("*")
            if p.is_file() and "build" not in p.relative_to(root).parts}


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    version = run("--version").strip()
    run("framework-archive", "framework.zip")
    with zipfile.ZipFile(root / "framework.zip") as release:
        assert release.read("VERSION").decode() == version
        assert "packages/platform/web/platform.json" in release.namelist()
        assert not any(name.startswith("apps/") for name in release.namelist())
        # Check runtime sources independently of the CLI's explicit #load table.
        for path in Path("packages").rglob("*"):
            if not path.is_file() or path.name.startswith(".") or "__pycache__" in path.parts:
                continue
            if path.parts[1] in {"cnc_style", "astro", "blocks", "charts", "cnc_router"}:
                continue
            if path.name.endswith("_test.odin") or path.name in {"probes.odin", "probes.m", "sidebar_trace.m"}:
                continue
            assert release.read(path.as_posix()) == path.read_bytes(), path
        hashes = {name: sha256(release.read(name)).hexdigest()
                  for name in release.namelist() if name != "VERSION"}
    info = json.loads(run("version", "--json"))
    assert info["version"] == version and info["build_id"] == sha256(CLI.read_bytes()).hexdigest()
    assert info["source_sha256"] == sha256(json.dumps(hashes, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    assert "on_key" in info["capabilities"]
    run("create", "Example")
    root /= "Example"
    assert "Already up to date" in run("upgrade", "--offline")
    assert "router not installed" in run("packages")
    assert "already included" in run("add", "state")
    assert "belongs to the framework" in run("remove", "state", fail=True)
    run("add", "router")
    run("add", "blocks")
    router = root/"packages/cnc_router/router.odin"
    pristine = snapshot()
    run("add", "router")
    run("update", "router")
    assert snapshot() == pristine
    router.write_text("// changed locally")
    for action in ("remove", "update"):
        assert "Local changes" in run(action, "router", fail=True)
        assert router.read_text() == "// changed locally"
    router.unlink()
    run("install")
    assert snapshot() == pristine
    run("remove", "blocks")
    run("remove", "router")
    assert not router.parent.exists() and not (root/"packages/blocks").exists()
    run("platform", "add", "web")
    run("add", "charts")
    lock = root / "cnc.lock"
    config = root / "cnc.toml"
    metadata = json.loads(lock.read_text())
    assert "packages/platform/web/platform.json" in metadata["files"]
    assert "packages/charts/meter.odin" not in metadata["files"]
    assert json.loads(run("version", "--json"))["project_mismatches"] == []
    source = root / "packages/application/frame.odin"
    previous = source.read_bytes()
    source.write_bytes(previous + b"// local edit")
    assert json.loads(run("version", "--json"))["project_mismatches"] == ["packages/application/frame.odin"]
    source.write_bytes(previous)
    original = snapshot()
    old = "packages/cnc_ui/obsolete_fixture.odin"
    (root / old).write_bytes(b"old framework")
    metadata["files"][old] = sha256(b"old framework").hexdigest()
    metadata["version"] = "0.0.33"
    config.write_text(config.read_text().replace(version, "0.0.33", 1))
    lock.write_text(json.dumps(metadata))
    assert old in json.loads(run("version", "--json"))["project_mismatches"]
    before = snapshot()
    assert "0.0.33 -> " + version in run("upgrade", "--offline", "--check")
    assert "remove " + old in run("upgrade", version, "--dry-run")
    assert snapshot() == before
    (root / old).write_bytes(b"local edits")
    assert old in run("upgrade", "--offline", fail=True)
    assert (root / old).read_bytes() == b"local edits"
    (root / old).write_bytes(b"old framework")
    assert "Restored project" in run("upgrade", "--offline", "--app", "missing", fail=True)
    assert snapshot() == before
    run("upgrade", "--offline")
    assert snapshot() == original
    lock.unlink()
    config.unlink()
    assert "legacy" in run("upgrade", "--offline", "--dry-run")
    assert not lock.exists()
    print("Upgrade checks passed")

# Simulate a release without touching GitHub or replacing the real CLI.
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    copy = root / "cnc"
    copy.write_bytes(b"previous binary")
    run("framework-archive", "framework.zip")
    archive = (root / "framework.zip").read_bytes()
    binary = CLI.read_bytes()
    assets = {"framework.zip": archive, "cnc-macos-arm64": binary}
    assets["SHA256SUMS"] = "".join(f"{sha256(data).hexdigest()}  {name}\n"
                                   for name, data in assets.items()).encode()
    assets["latest"] = json.dumps({"tag_name": "v" + version}).encode()

    def fetch(url, timeout):
        return io.BytesIO(assets[url.rsplit("/", 1)[1]])

    with patch.object(sys, "argv", ["upgrade.py", "0.0.33", str(copy), "{}"]), \
            patch("urllib.request.urlopen", fetch):
        updater = runpy.run_path("apps/cli/upgrade.py")
        assert updater["latest"]() == version
        assert "packages/cnc_state/actor.odin" in updater["framework"](version)
        assets["framework.zip"] = b"bad archive"
        try:
            updater["framework"](version)
        except ValueError as exc:
            assert "Checksum mismatch" in str(exc)
        else:
            raise AssertionError("Accepted a corrupt download")
        if sys.platform == "darwin":
            with patch("platform.machine", return_value="arm64"):
                updater["self_update"](version)
                assert copy.read_bytes() == binary
    print("Release simulation passed")

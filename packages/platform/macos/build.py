"""Select a desktop adapter without changing framework imports or source files."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
MAC = Path(__file__).resolve().parent
SHARED = ("contracts", "ports", "layout", "workspace", "effects_queue", "effects_timer")


def compile_odin(args):
    packages = ROOT / "packages"
    if sys.platform != "darwin":
        return subprocess.call(["odin", *args, f"-collection:cnc={packages}"])
    testing = any(flag.startswith("-define:CNC_") and "_SMOKE=true" in flag for flag in args)
    (ROOT / "build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as tmp:
        root = Path(tmp)
        ui = root / "cnc_ui"
        ui.mkdir()
        for package in packages.iterdir():
            if package.is_dir() and package.name != "cnc_ui":
                (root / package.name).symlink_to(package)
        for name in SHARED:
            (ui / (name + ".odin")).symlink_to(packages / "cnc_ui" / (name + ".odin"))
        (ui / "assets").symlink_to(packages / "cnc_ui/assets")
        for source in MAC.glob("*.odin"):
            if source.name == "probes.odin" and not testing:
                continue
            (ui / source.name).symlink_to(source)
        if args[1] == "packages/cnc_ui":
            args[1] = str(ui)
        if args[0] == "check":
            return subprocess.call(["odin", *args, f"-collection:cnc={root}"])
        flags = ["-framework AppKit -framework CoreText -framework QuartzCore -framework Metal -framework UniformTypeIdentifiers"]
        defines = ["-DCNC_GPU_SMOKE"] if "-define:CNC_GPU_SMOKE=true" in args else []
        if "-define:CNC_SCROLL_BENCH=true" in args:
            defines.append("-DCNC_SCROLL_BENCH")
        if "-define:CNC_SIDEBAR_BENCH=true" in args:
            defines.append("-DCNC_SIDEBAR_BENCH")
        if "-define:CNC_BENCH_WINDOW=true" in args:
            defines.append("-DCNC_BENCH_WINDOW")
            args.remove("-define:CNC_BENCH_WINDOW=true")
        if "-define:CNC_FIRST_FRAME=true" in args:
            defines.append("-DCNC_FIRST_FRAME")
        for source in sorted(MAC.glob("*.m")):
            if source.name == "probes.m" and not testing:
                continue
            obj = root / (source.stem + ".o")
            subprocess.run(["clang", "-O2", "-fobjc-arc", *defines, "-c", source, "-o", obj], check=True)
            flags.append('"' + str(obj) + '"')
        return subprocess.call(["odin", *args, f"-collection:cnc={root}", "-extra-linker-flags:" + " ".join(flags)])


if __name__ == "__main__":
    sys.exit(compile_odin(sys.argv[1:]))

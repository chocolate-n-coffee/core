"""Check direct Odin imports, including platform-specific source files."""
from pathlib import Path
import re

packages = Path(__file__).resolve().parents[1] / "packages"
portable = {"domain", "application", "cnc_core", "cnc_theme", "cnc_state", "cnc_router"}
imports = re.compile(r'^\s*import\s+(?:\w+\s+)?["`]([^"`]+)["`]')
errors = []

for path in sorted(packages.rglob("*.odin")):
    layer = path.relative_to(packages).parts[0]
    adapter = path.relative_to(packages).parts[1] if layer == "platform" else None
    if layer not in portable and layer not in ("components", "blocks", "cnc_app", "charts", "platform", "cnc_ui"):
        continue
    for number, line in enumerate(path.read_text().splitlines(), 1):
        match = imports.match(line)
        if not match:
            continue
        name = match[1]
        if ":" not in name or name.startswith("cnc:"):
            target = (packages / name[4:] if name.startswith("cnc:") else path.parent / name).resolve()
            if target.is_relative_to(packages):
                name = "cnc:" + target.relative_to(packages).as_posix()
        if layer == "cnc_ui":
            forbidden = name.startswith("cnc:platform/") and name != "cnc:platform/sdl"
        elif layer == "cnc_app":
            forbidden = name.startswith(("vendor:sdl", "vendor:darwin", "core:sys/darwin", "cnc:platform/web"))
        elif adapter:
            forbidden = name.startswith("cnc:platform/") and not name.startswith(f"cnc:platform/{adapter}")
            if adapter == "macos":
                forbidden |= name.startswith("vendor:sdl")
            if adapter == "web":
                forbidden |= name.startswith(("vendor:", "core:sys/", "core:os", "cnc:cnc_ui", "cnc:cnc_app"))
        elif name.startswith(("base:", "core:")):
            forbidden = name.startswith("core:sys/") or (layer == "domain" and name == "core:os")
        elif not name.startswith("cnc:"):
            forbidden = True
        else:
            allowed = {"domain"} if layer in ("domain", "cnc_core") else portable
            if layer == "blocks":
                allowed = {"components", "cnc_core", "blocks"}
            forbidden = not any(target.is_relative_to(packages / root) for root in allowed)
        if forbidden:
            errors.append(f"{path.relative_to(packages)}:{number} imports {name} from {layer}")

if errors:
    raise SystemExit("\n".join(errors))
print("Odin package boundaries passed")

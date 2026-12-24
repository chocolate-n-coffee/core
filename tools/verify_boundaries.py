"""Check direct Odin imports, including platform-specific source files."""
from pathlib import Path
import re

packages = Path(__file__).resolve().parents[1] / "packages"
portable = {"domain", "application", "cnc_core", "cnc_theme", "cnc_state"}
imports = re.compile(r'^\s*import\s+(?:\w+\s+)?["`]([^"`]+)["`]')
errors = []

for path in sorted(packages.rglob("*.odin")):
    layer = path.relative_to(packages).parts[0]
    if layer not in portable and layer != "cnc_app":
        continue
    for number, line in enumerate(path.read_text().splitlines(), 1):
        match = imports.match(line)
        if not match:
            continue
        name = match[1]
        if layer == "cnc_app":
            forbidden = name.startswith("vendor:sdl")
        elif name.startswith(("base:", "core:")):
            forbidden = name.startswith("core:sys/")
        else:
            target = (packages / name[4:] if name.startswith("cnc:") else path.parent / name).resolve()
            allowed = {"domain"} if layer == "domain" else portable
            forbidden = not any(target.is_relative_to(packages / root) for root in allowed)
        if forbidden:
            errors.append(f"{path.relative_to(packages)}:{number} imports {name} from {layer}")

if errors:
    raise SystemExit("\n".join(errors))
print("Odin package boundaries passed")

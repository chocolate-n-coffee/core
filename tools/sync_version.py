"""Keep package metadata and current-version examples aligned with the CLI."""
import argparse
from pathlib import Path
import re

parser = argparse.ArgumentParser()
parser.add_argument("--check", action="store_true", help="Report stale files without writing")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
number = r"[0-9]+\.[0-9]+\.[0-9]+"
version = re.search(r'^VERSION :: "(' + number + ')"$', (root / "apps/cli/main.odin").read_text(), re.M)[1]
# Update only current-version labels. Historical milestones and migrations stay fixed.
labels = {
    "apps/web/package.json": '  "version": "',
    "packages/astro/package.json": '  "version": "',
    "packages/astro/README.md": "cnc-astro-",
    "apps/web/src/content/docs/guides/astro.mdx": "cnc-astro-",
    "apps/web/src/content/docs/getting-started/introduction.mdx": "## Explore CNC ",
    "docs/DESKTOP.md": "# Desktop APIs in CNC ",
    "docs/ROADMAP.md": "The CLI reports ",
    "README.md": "# CNC ",
}
stale = []
for name, label in labels.items():
    path = root / name
    text = path.read_text()
    updated, count = re.subn(re.escape(label) + number, label + version, text)
    if count != 1:
        raise SystemExit(f"Expected one version label in {name}, found {count}")
    if updated != text:
        stale.append(name)
        if not args.check:
            path.write_text(updated)
if stale and args.check:
    raise SystemExit("Run python3 tools/sync_version.py to update " + ", ".join(stale))
print("CNC", version, "versions aligned")

"""Prepare a separate static-window source copy for a Mac without CVDisplayLink."""
from pathlib import Path
import shutil, sys
source = Path(sys.argv[1]) / "host/apple-painted/src"
target = Path("build/hello-static").resolve()
shutil.copytree(source, target, dirs_exist_ok=True)
window = target / "window.rs"
text = window.read_text()
a = text.index("            let display = DisplayLink::new")
b = text.index("            self.layer = Some(layer);", a)
text = text[:a] + text[b:]
a = text.index("            self.display\n", a)
b = text.index("            self.draw()?;", a)
window.write_text(text[:a]+text[b:])
wrapper = Path("build/hello-wrapper")
wrapper.write_text("""#!/bin/bash
args=("$@")
for i in "${!args[@]}"; do
  if [[ "${args[$i]}" == host/apple-painted/src/lib.rs ]]; then
    args[$i]="$(dirname "$0")/hello-static/lib.rs"
  fi
done
exec "${args[@]}"
""")
wrapper.chmod(0o755)

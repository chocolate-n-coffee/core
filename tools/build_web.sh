#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! command -v wasm-ld >/dev/null; then
    for linker in "$HOME"/.rustup/toolchains/*/lib/rustlib/*/bin/gcc-ld/wasm-ld; do
        if [ -x "$linker" ]; then
            export PATH="$(dirname "$linker"):$PATH"
            break
        fi
    done
fi
tools/with-odin odin build apps/workbench -target:js_wasm32 -collection:cnc=packages -o:size -source-code-locations:filename -out:apps/web/public/cnc.wasm
chmod 644 apps/web/public/cnc.wasm
cp packages/cnc_ui/assets/AtkinsonHyperlegible-Regular.ttf apps/web/public/cnc-font.ttf
sed 's/[[:space:]]*$//' packages/cnc_ui/assets/OFL.txt >apps/web/public/cnc-font-license.txt

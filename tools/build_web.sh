#!/bin/sh
# Backward-compatible entry point. Moon owns the dependency graph.
set -eu
cd "$(dirname "$0")/.."
exec moon run web:wasm

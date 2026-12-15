#!/usr/bin/env bash
# All checks: the engine's tests, the scripts' syntax, the plugin manifest.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lua "$here/tests/engine.lua"
bash -n "$here/bin/taoswitcher-fix"
bash -n "$here/bin/taoswitcher-load"
python3 -m py_compile "$here/bin/taoswitcher-keymap" "$here/tools/build-models"
luac -p "$here/taoswitcher.lua" "$here/engine.lua" 2>/dev/null || lua -e "assert(loadfile('$here/taoswitcher.lua')) assert(loadfile('$here/engine.lua'))"
omarchy plugin validate "$here"
echo ok

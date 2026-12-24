#!/bin/sh
# The page that draws Neon on a Void canvas, in real Chrome with real keys. It builds with emscripten, which few hosts
# have, so it runs apart from tests/run.sh: run-remote.sh --linux-kernel emsdk -- sh tests/canvas.sh
cd "$(dirname "$0")/.."
root=$PWD
sdk=${EMSDK:-$HOME/projects/emsdk}
# dash tells a sourced script no path of its own, so emsdk_env.sh finds its files only from its own directory.
if ! command -v emcc >/dev/null && [ -f "$sdk/emsdk_env.sh" ]; then cd "$sdk" && . ./emsdk_env.sh >/dev/null 2>&1; cd "$root"; fi
command -v emcc >/dev/null || { echo "no emcc on PATH and none from $sdk: the canvas page cannot be built" >&2; exit 2; }
[ -d tests/browser/node_modules ] || npm install --prefix tests/browser || exit 2
exec node tests/browser/voidField.mjs "$PWD/tests/browser/node_modules/playwright-core/index.mjs"

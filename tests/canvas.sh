#!/bin/sh
# The pages built with emscripten, in real Chrome: Neon on a Void canvas with real keys, sounds asked for before the
# first tap, what a page keeps between two visits, and what an app says that throws as it mounts. Few hosts have emscripten, so they run apart from tests/run.sh: run-remote.sh --linux-kernel emsdk -- sh tests/canvas.sh
cd "$(dirname "$0")/.."
root=$PWD
sdk=${EMSDK:-$HOME/projects/emsdk}
# dash tells a sourced script no path of its own, so emsdk_env.sh finds its files only from its own directory.
if ! command -v emcc >/dev/null && [ -f "$sdk/emsdk_env.sh" ]; then cd "$sdk" && . ./emsdk_env.sh >/dev/null 2>&1; cd "$root"; fi
command -v emcc >/dev/null || { echo "no emcc on PATH and none from $sdk: the canvas page cannot be built" >&2; exit 2; }
[ -d tests/browser/node_modules ] || npm install --prefix tests/browser || exit 2
playwright="$PWD/tests/browser/node_modules/playwright-core/index.mjs"
fail=0
node tests/browser/voidField.mjs "$playwright" || fail=1
node tests/browser/soundTap.mjs "$playwright" wasm || fail=1
node tests/browser/pageStorage.mjs "$playwright" || fail=1
node tests/browser/voidThrow.mjs "$playwright" || fail=1
exit $fail

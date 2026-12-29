#!/bin/sh
# Makes site/visuals.wasm. It needs a clang and a wasm-ld that know WebAssembly, which Apple's do not:
#   BLOOD_CC=/opt/homebrew/opt/llvm/bin/clang BLOOD_WASM_LD=/opt/homebrew/opt/lld/bin/wasm-ld page/build.sh
# The folder site/ is then the whole page: put it on any web server, or run `vis web`.
set -e
cd "$(dirname "$0")/.."
./embed.sh
cd ..
. ./env.sh
blood build visuals.page --emit cdylib --target wasm32-unknown-unknown -o "$PWD/visuals/page/site/visuals.wasm"

#!/bin/sh
# Builds the core library of docs/core.md into apps/core/bin/<target>, with its C header.
#
#   scripts/core.sh ios     for iPhones, on a Mac with Xcode
#   scripts/core.sh sim     for the iPhone simulator, on a Mac with Xcode
#   scripts/core.sh mac     for Macs, on a Mac
#   scripts/core.sh linux   for tests
#   scripts/core.sh wasm    one WebAssembly module for the extension
#
# The workspace is staged in .blood, one for each target: a static library cannot carry what its packages link, so the copies there link
# nothing, and the program that uses the library links libinkan_native.a too.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
target=${1:-}
case "$target" in
  ios) rust=aarch64-apple-ios blood=ios-arm64 ;;
  sim) rust=aarch64-apple-ios-sim blood=ios-sim-arm64 ;;
  mac) rust=aarch64-apple-darwin blood= ;;
  linux) rust=x86_64-unknown-linux-gnu blood= ;;
  wasm) rust=wasm32-unknown-unknown ;;
  *) echo "usage: scripts/core.sh ios|sim|mac|linux|wasm" >&2; exit 1 ;;
esac
export IPHONEOS_DEPLOYMENT_TARGET=26.0 MACOSX_DEPLOYMENT_TARGET=26.0
scripts/setup.sh

stage=.blood/core-$target
rm -rf "$stage/packages" "$stage/apps"
mkdir -p "$stage/apps/core" "$stage/packages"
for package in approval cloudflare codes crypto db fetch health host imports keys logins logs native peers relay sync vault; do cp -r "packages/$package" "$stage/packages/"; done
cp -r apps/core/package.blood apps/core/src "$stage/apps/core/"
cp package.lock "$stage/"
echo 'Workspace { members: ["packages/*", "apps/*"] }' >"$stage/workspace.blood"
for package in native host; do
  sed '/^ *\(linux\|macos\): Link/d' "packages/$package/package.blood" >"$stage/packages/$package/package.blood"
done

if command -v mise >/dev/null; then with="mise x rust@1.98.1 --"; else with=; fi
out=apps/core/bin/$target
mkdir -p "$out"
compiler=$root/$(sed -n 's/^exec \(.*\) "\$@"$/\1/p' scripts/blood.sh)

if [ "$target" = wasm ]; then
  (cd native && RUSTFLAGS='--cfg getrandom_backend="custom"' $with cargo build --release --no-default-features --target "$rust")
  mkdir -p "$stage/apps/extension/lib"
  cp -r apps/extension/package.blood apps/extension/core "$stage/apps/extension/"
  cp "native/target/$rust/release/libinkan_native.a" "$stage/apps/extension/lib/"
  # The C entry, whose export would bring SQLite and files along.
  rm "$stage/apps/core/src/library.blood"
  # Rust's own linker knows WebAssembly.
  export BLOOD_WASM_LD="$(cd native && $with rustc --print sysroot)/lib/rustlib/$(cd native && $with rustc -vV | sed -n 's/^host: //p')/bin/gcc-ld/wasm-ld"
  (cd "$stage" && "$compiler" build extension --release --emit cdylib --wasm-stack-size 8388608 --target "$rust" -o "$root/$out/inkan_core.wasm")
  exit
fi

(cd native && $with cargo build --release --target "$rust")
(cd "$stage" && "$compiler" build core --release --emit staticlib ${blood:+--target "$blood"} -o "$root/$out/libinkan_core.a")
cp "native/target/$rust/release/libinkan_native.a" apps/core/include/* "$out/"

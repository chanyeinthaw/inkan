#!/bin/sh
# Builds the core library of docs/core.md into apps/core/bin/<target>, with its C header.
#
#   scripts/core.sh ios     for iPhones, on a Mac with Xcode
#   scripts/core.sh sim     for the iPhone simulator, on a Mac with Xcode
#   scripts/core.sh mac     for Macs, on a Mac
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
  *) echo "usage: scripts/core.sh ios|sim|mac" >&2; exit 1 ;;
esac
export IPHONEOS_DEPLOYMENT_TARGET=26.0 MACOSX_DEPLOYMENT_TARGET=26.0
scripts/setup.sh

stage=.blood/core-$target
rm -rf "$stage/packages" "$stage/apps"
mkdir -p "$stage/apps/core" "$stage/packages"
for package in approval crypto db fetch host logins native sync vault; do cp -r "packages/$package" "$stage/packages/"; done
cp -r apps/core/package.blood apps/core/src "$stage/apps/core/"
cp workspace.blood package.lock "$stage/"
for package in native host; do
  sed '/^ *\(linux\|macos\): Link/d' "packages/$package/package.blood" >"$stage/packages/$package/package.blood"
done

if command -v mise >/dev/null; then cargo="mise x rust@1.98.1 -- cargo"; else cargo=cargo; fi
(cd native && $cargo build --release --target "$rust")

out=apps/core/bin/$target
mkdir -p "$out"
compiler=$root/$(sed -n 's/^exec \(.*\) "\$@"$/\1/p' scripts/blood.sh)
(cd "$stage" && "$compiler" build core --release --emit staticlib ${blood:+--target "$blood"} -o "$root/$out/libinkan_core.a")
cp "native/target/$rust/release/libinkan_native.a" apps/core/include/* "$out/"

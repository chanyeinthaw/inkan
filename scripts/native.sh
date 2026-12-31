#!/bin/sh
# Builds the Rust library and copies it into the packages that link it, because Blood only links files inside a package.
set -eu
cd "$(dirname "$0")/.."
# mise's cargo shim ignores rust-toolchain.toml, so name the version.
if command -v mise >/dev/null; then cargo="mise x rust@1.98.1 -- cargo"; else cargo=cargo; fi
(cd native && $cargo build --release)
for package in native host; do
  lib=packages/$package/lib/libinkan_native.a
  mkdir -p "${lib%/*}"
  cmp -s native/target/release/libinkan_native.a "$lib" || cp native/target/release/libinkan_native.a "$lib"
done

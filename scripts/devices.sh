#!/bin/sh
# Builds the relay, the program, the core library and the extension's module, and runs real devices in one vault: tests/devices.ts.
# Needs Linux, Clang and Node 26.
set -eu
cd "$(dirname "$0")/.."
pnpm --filter @inkan/relay build
scripts/build.sh >/dev/null
scripts/core.sh wasm
scripts/core.sh linux
out=apps/core/bin/linux
clang -O1 -o "$out/driver" tests/core.c "$out/libinkan_core.a" "$out/libinkan_native.a" -lm -lpthread -ldl -lgcc_s
node tests/devices.ts

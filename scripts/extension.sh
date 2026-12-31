#!/bin/sh
# Builds the browser extension into apps/extension/dist, and zips it as
# apps/extension/bin/inkan-extension-$INKAN_VERSION.zip. INKAN_VERSION sets its version.
set -eu
cd "$(dirname "$0")/.."
scripts/core.sh wasm
pnpm install --frozen-lockfile
pnpm --filter @inkan/extension typecheck
pnpm --filter @inkan/extension build

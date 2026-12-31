#!/bin/sh
# Builds `apps/cli/bin/inkan` for this platform. INKAN_VERSION sets its version.
set -eu
cd "$(dirname "$0")/.."
version="${INKAN_VERSION:-0.0.0}"
scripts/setup.sh
scripts/blood.sh pkg fetch
scripts/native.sh
source=apps/cli/src/main.blood
cp "$source" "$source.saved"
trap 'mv "$source.saved" "$source"' EXIT
sed "s/^pub const VERSION: str = .*/pub const VERSION: str = \"$version\"/" "$source.saved" >"$source"
mkdir -p apps/cli/bin
scripts/blood.sh build --release cli.main -o apps/cli/bin/inkan
apps/cli/bin/inkan --version

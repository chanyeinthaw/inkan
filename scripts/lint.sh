#!/bin/sh
# Lints our Blood code, without the Mac app, which its own script lints. The files are named because the linter would otherwise check downloaded packages too.
set -eu
cd "$(dirname "$0")/.."
exec scripts/blood.sh lint $(git ls-files --cached --others --exclude-standard 'apps/*/src/*.blood' 'apps/extension/core/*.blood' 'packages/*/src/*.blood' | grep -v '^apps/mac/')

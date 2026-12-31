# AGENTS.md

`apps/cli` is the `inkan` program, written in [Blood](https://blood-lang.org). `packages/*` holds one package per domain. `native` is the one Rust library that links into the binary. The structure follows `~/Projects/blob-1`: look there first for how something is done.

## Commands

- `scripts/setup.sh` installs the pinned compiler into `.toolchain`.
- `scripts/native.sh` rebuilds the Rust library. Run it after changing `native`.
- `scripts/blood.sh check` checks all Blood code, and `scripts/blood.sh test --release packages/<name>` runs a package's tests.
- `scripts/lint.sh` lints Blood and has to stay clean.
- `scripts/build.sh` builds `apps/cli/bin/inkan`. `INKAN_VERSION` sets its version.

## Packages

- A contract package, such as `crypto`, declares services and types and has no implementation. A concrete one, such as `native`, provides layers for it. Domain code names the contracts it needs, and only an app's `main`, a test or a simulation chooses the layers.
- Cryptography, SQLite and TLS are in Rust. Everything else is Blood.
- `.agents/skills/blood` is Blood's own skill for the pinned compiler. Copy it again when the compiler changes.
- `icons` holds the icons that all apps share, taken from blob-1.
- `docs/mockups` holds the agreed designs of the iPhone app, Mac app and extension. `python3 docs/mockups/setup.py` draws them again.

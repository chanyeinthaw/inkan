# Inkan

A self-hosted password manager for one person and their agents. Agents can add secrets freely, but reading one needs approval on a Mac or iPhone.

It is written in [Blood](https://blood-lang.org), with one Rust library for crypto, SQLite and TLS. Nothing is usable yet.

## Develop

Requirements: Rust (see `native/rust-toolchain.toml`) and Clang 16+. The Blood compiler installs itself into `.toolchain`.

```sh
scripts/build.sh   # build apps/cli/bin/inkan for this platform
```

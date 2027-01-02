# Inkan

A password manager for one person and their agents. Agents can add secrets freely. You control reads and approve changes on a Mac or iPhone.

Your vault is only on your devices. They reach each other through a relay, which passes on encrypted messages and keeps none of them. A read approval releases keys for selected field versions to the requesting device. Names, websites, usernames and hints are not encrypted on your devices, so that agents can find what they need.

This is early software and nobody has audited it. Keep another copy of your passwords. [docs/format.md](docs/format.md) describes how to open a vault without Inkan.

## Set up

Install it from [inkan.satslab.xyz](https://inkan.satslab.xyz/#install), then follow the [guide](docs/guide.md). It has adding devices, commands, sessions for agents and backups.

```sh
inkan find cloudflare                                # look, without approval
inkan env cloudflare/api-token -- wrangler deploy    # asks you, then runs with CLOUDFLARE_API_TOKEN set
inkan insert stripe/key < key                        # saved at once
inkan help
```

## Develop

Requirements: Rust (see `native/rust-toolchain.toml`) and Clang 16+. The [Blood](https://blood-lang.org) compiler installs itself into `.toolchain`.

```sh
scripts/build.sh   # apps/cli/bin/inkan for this platform
scripts/sim.sh     # random moves against the real code, with faults
pnpm --filter @inkan/relay build    # the relay, which the apps need
```

## License

[MIT](LICENSE)

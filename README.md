# Inkan

A self-hosted password manager for one person and their agents. Agents can add secrets freely, but reading or changing one needs approval with Touch ID or Face ID on a Mac or iPhone.

The server stores and relays only encrypted values and cannot open them. An approval releases the key of that one value, to the machine that asked. Names, websites, usernames and hints are not encrypted, so that agents can find what they need.

This is early software and nobody has audited it. Keep another copy of your passwords. [docs/format.md](docs/format.md) describes how to open a vault without Inkan.

## Set up

1. On a computer that stays on, run `inkan serve`. It shows a setup code.
2. Make it reachable. `inkan tunnel` uses Cloudflare: it reads an API token, which it does not keep, and asks which of your domains to use. With a proxy of your own, forward to `127.0.0.1:7900`.
3. In Inkan on your Mac or iPhone, choose Create Vault and enter the address and the setup code. The app makes your recovery phrase, or takes yours. Only the apps ever see it.
4. `inkan service install` keeps the server running, also after a restart.

On every other computer, run `inkan join https://vault.example.com` and approve it in the app.

## Use

```sh
inkan find cloudflare                                # look, without approval
inkan env cloudflare/api-token -- wrangler deploy    # asks you, then runs with API_TOKEN set
inkan env aws/prod -- terraform apply                # a pair sets both its variables
inkan insert stripe/key --format "sk_live_ and 24 letters" < key
inkan help
```

An entry can ask every time, stay cached for the hours you choose, or be unattended for the computers you name. Unattended is for services that have to start without you: root on that computer can read it.

If the server is lost, promote a standby in the app, or run `inkan restore FILE` on a new computer and choose Recover in the app with your phrase.

## Develop

Requirements: Rust (see `native/rust-toolchain.toml`) and Clang 16+. The [Blood](https://blood-lang.org) compiler installs itself into `.toolchain`.

```sh
scripts/build.sh   # apps/cli/bin/inkan for this platform
scripts/sim.sh     # random moves against the real code, with faults
```

## License

[MIT](LICENSE)

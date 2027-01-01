# Inkan

A self-hosted password manager for one person and their agents. Agents can add secrets freely. You control reads and approve changes on a Mac or iPhone.

The server stores and relays only encrypted values and cannot open them. A read approval releases keys for selected field versions to the requesting device. Names, websites, usernames and hints are not encrypted, so that agents can find what they need.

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

## Agent access

**Once** asks for each read by default. **Session** lets an agent reuse approved fields for one task. Create a collection such as Deploy in the Mac or iPhone app, then run these commands in the agent’s shell.

```sh
INKAN_SESSION=$(inkan session start "Deploy Atlas" --collection Deploy) || exit 1
export INKAN_SESSION
inkan session status
inkan env aws/prod -- terraform plan
inkan session add cloudflare/api-token
inkan env cloudflare/api-token -- wrangler deploy
inkan session end
unset INKAN_SESSION
```

Start and add wait for approval. You can name individual entries instead of a collection. The owner can approve a subset, change membership or end the session in the app. Adding secrets keeps the original deadline. Collection changes and new field versions need a separate approval. Each session read checks with the primary. A command outside the selected scope fails.

Start prints only the path of a private file. Pass that path in `INKAN_SESSION` to chosen subagents on the same device. Any process that can read the file and use that device’s Inkan account can use the session. Keep it out of source control and chat.

An ephemeral session ends at expiry or when the local keeper stops. Use `--renewable` for work that spans restarts. The owner can renew it before expiry. To prepare a machine in advance, create a session for that computer in the app, run `inkan session list` there and use `inkan session claim ID` to get its file path.

**Unattended** lets a service read without asking. A live grant follows collection membership. A snapshot grants direct access to the current entries, which you can remove individually. Administrators on that computer can read unattended secrets. Ending access cannot retract values or keys already copied. Rotate secrets if needed.

If the server is lost, promote a standby in the app, or run `inkan restore FILE` on a new computer and choose Recover in the app with your phrase.

## Develop

Requirements: Rust (see `native/rust-toolchain.toml`) and Clang 16+. The [Blood](https://blood-lang.org) compiler installs itself into `.toolchain`.

```sh
scripts/build.sh   # apps/cli/bin/inkan for this platform
scripts/sim.sh     # random moves against the real code, with faults
```

## License

[MIT](LICENSE)

# Inkan

A password manager for one person and their agents. Agents can add secrets freely. You control reads and approve changes on a Mac or iPhone.

Your vault is only on your devices. They reach each other through a relay, which passes on encrypted messages and keeps none of them. A read approval releases keys for selected field versions to the requesting device. Names, websites, usernames and hints are not encrypted on your devices, so that agents can find what they need.

This is early software and nobody has audited it. Keep another copy of your passwords. [docs/format.md](docs/format.md) describes how to open a vault without Inkan.

## Set up

Open Inkan on a Mac or iPhone and choose New Vault. It makes your recovery phrase, or takes yours. Then choose how your devices reach each other, or do that later under Devices:

| | What you need | Devices |
| --- | --- | --- |
| Inkan Relay | Your email | 5 |
| My Cloudflare | A Cloudflare account and an API token, which Inkan does not keep | Any number |

To add another Mac or iPhone, choose Add Device and scan the code there with Inkan. For a computer, run `inkan join LINK` with the link. Compare the fingerprint and approve it.

Two devices sync while both are online. `inkan service install` keeps a computer online, also after a restart.

Your recovery phrase opens a backup, and alone it brings nothing back. If you lose all devices, choose Recover in Inkan with your phrase and a backup.

## Use

```sh
inkan find cloudflare                                # look, without approval
inkan env cloudflare/api-token -- wrangler deploy    # asks you, then runs with CLOUDFLARE_API_TOKEN set
inkan env aws/prod -- terraform apply                # a secret with several values sets all its variables
inkan env --collection Deploy STRIPE_SECRET=stripe/key -- ./deploy.sh    # all of a collection, with one renamed
inkan insert stripe/key --format "sk_live_ and 24 letters" < key
inkan insert atlas/postgres --env < .env             # each line is a value of one secret
inkan show atlas/postgres:PGUSER                     # one of its values
inkan edit stripe/key --title "Stripe"               # names, titles and hints, without the value
inkan edit --json < edits.json                       # many entries with one approval
inkan history stripe/key                             # older versions, and inkan rollback to one
inkan health                                         # weak, old and reused passwords
inkan help
```

However many secrets a command names, you approve them once. For suggestions with Tab, add `source <(inkan completion bash)` to `~/.bashrc`, or `source <(inkan completion zsh)` to `~/.zshrc` after `compinit`.

## Agent access

**Once** asks for each read by default. **Session** lets an agent reuse approved fields for one task. Create a collection such as Deploy in an app or with `inkan collection add Deploy aws/prod`, then run these commands in the agent’s shell.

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

`inkan env` hides the secrets that it gave in what the command writes, also in base64 and as parts of addresses. Use `--terminal` for programs that need a terminal, such as `psql`: then nothing is hidden.

Start and add wait for approval. You can name entries instead of a collection. If the command is stopped while it waits, run it again within an hour: it takes the answer that came meanwhile. The owner can approve a part of the request, change the secrets later or end the session in an app. Adding secrets keeps the deadline. When a value has changed since the approval, the next read asks for the new one. Ending a session reaches a computer when it is online. In a session, a command can read what is in it and what is unattended for that computer, and nothing else.

Start prints only the path of a private file. Pass that path in `INKAN_SESSION` to chosen subagents on the same device. Any process that can read the file and use that device's Inkan account can use the session. Keep it out of source control and chat.

A session is an hour long unless you ask for more with `--for`, such as `--for 8h` or `--for 7d`, up to 30 days. The owner decides, and can make it longer later. `inkan session extend --for 2h` asks for that. One of a day or more survives a restart: its key is in the file. That of a shorter one is only in memory. To prepare a computer in advance, start a session for it in the app, run `inkan session list` there and use `inkan session claim ID` to get its file.

The apps show under Activity which device opened what, and when. `inkan activity` shows it of one computer.

**Unattended** lets a service read without asking, either one entry or a whole collection. What you add to a collection later can be read too, and what you take out cannot. Administrators on that computer can read unattended secrets. Ending access cannot take back values or keys that were copied already. Change those secrets if needed.

Inkan also keeps passkeys. The browser extension makes them and signs in with them, and so does AutoFill on the iPhone, which needs a paid Apple account to build: `INKAN_AUTOFILL=1 scripts/ios-app.sh`. Health in the apps and `inkan health` find passwords that are weak, old or used twice.

You can change the recovery phrase in an app. All devices get the new one by themselves, and the app shows which did not yet.

## Develop

Requirements: Rust (see `native/rust-toolchain.toml`) and Clang 16+. The [Blood](https://blood-lang.org) compiler installs itself into `.toolchain`.

```sh
scripts/build.sh   # apps/cli/bin/inkan for this platform
scripts/sim.sh     # random moves against the real code, with faults
pnpm --filter @inkan/relay build    # the relay, which the apps need
```

## License

[MIT](LICENSE)

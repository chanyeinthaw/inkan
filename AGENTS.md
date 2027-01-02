# AGENTS.md

`apps/cli` is the `inkan` program, written in [Blood](https://blood-lang.org). `packages/*` holds one package per domain. `native` is the one Rust library that links into the binary. The structure follows `~/Projects/blob-1`: look there first for how something is done.

## Commands

- `scripts/setup.sh` installs the pinned compiler into `.toolchain`.
- `scripts/native.sh` rebuilds the Rust library. Run it after changing `native`.
- `scripts/blood.sh check` checks all Blood code, and `scripts/blood.sh test --release packages/<name>` runs a package's tests.
- `scripts/lint.sh` lints Blood and has to stay clean.
- `scripts/sim.sh` plays random moves against the real packages and checks rules after each. `SIM_NAME`, `SIM_RUNS` and `SIM_STEPS` choose what runs, and a failure prints the `SIM_SEED` command that replays it.
- `scripts/devices.sh` runs real devices in one vault: two computers with `inkan`, the library of the Mac and iPhone apps, and the extension's module. See `tests/devices.ts`.
- `scripts/build.sh` builds `apps/cli/bin/inkan`. `INKAN_VERSION` sets its version. Builds without one never update themselves.
- `scripts/core.sh` builds the vault as a library, `scripts/ios-app.sh` the iPhone app, `scripts/mac-app.sh` the Mac app and `scripts/extension.sh` the browser extension. Both apps need `pnpm --filter @inkan/relay build` first.
- `scripts/suffixes.py` writes the names that many people share, such as `co.uk`, from the Public Suffix List.
- `node tests/relay.ts` checks the built relay in Cloudflare's own runtime.
- A push to `main` that changes `apps/relay` tests it and puts it on `relay.inkan.satslab.xyz` (`.github/workflows/relay.yml`), which people's devices use. Their connections drop for a moment. `RELAY_SECRET` has to stay the same, or every room gets another key. It is also in gopass, as `services/inkan/relay-secret`.
- A `v*` tag releases through `.github/workflows/release.yml`. Wait at most five minutes for a runner. When a job still has none, build its files from the tag on the MacBook with the job's commands, take the others with `gh run download`, cancel the run, and publish all with the `gh release create` of its last step.
- Run programs for checks with `INKAN_HOME` set to a temporary folder and `INKAN_NO_UPDATE=1`, never with the real `~/.inkan`.

## Packages

- A contract package, such as `crypto` or `fetch`, declares services and types and has no implementation. A concrete one, such as `native`, `host` or `db`, provides layers. Domain code names the contracts it needs, and only an app's `main`, a test or a simulation chooses the layers.
- Cryptography, SQLite, TLS and QR codes are in Rust. Everything else is Blood. `native` is cryptography alone, because the browser's wasm links it. `host` is what only native programs have.
- `docs/guide.md` is for people who use Inkan. The site shows it as `/guide`, and `docs/format.md` as `/how/format`, so a change there is live with the next push to `main`.
- `docs/format.md` is the format and the rules, and `docs/core.md` the library's calls. Change them together with the code. A change to the format makes existing vaults unreadable.
- `vault` holds the log of signed items (`items`), what they add up to (`state`), and writing and reading. The state is always folded from the log, and nothing else is stored. `docs/later.md` says when that gets too slow, and what to do then. Devices that have the same items have the same state, in whichever order they came.
- `State.check` says who may write what. Agents may only `add`. What the owner does, an approver signs with its own key, and the phrase signs only to make or recover a vault. A change to it needs a rule in `packages/simulation/src/devices`.
- `peers` is a device while it is connected: `peer` takes what happens and answers what to send, without a network, so that programs and the simulation run the same. `pair` makes the key of two devices, `words` is what they say, `join` lets a device in, and `live` runs it on real connections (`relay.Lines`). No device trusts what another says: it checks everything, and forgets an item only for a reason that it can check itself.
- `relay` has the frames that a relay and a device say, and a room for programs and the simulation. `apps/relay` has the same rules for Cloudflare, with Alchemy and Effect: `worker.ts` is somebody's own relay, which the apps upload with `cloudflare`, and `inkan.ts` the one of Inkan, with accounts. Change `frames.blood`, `room.blood`, `frames.ts` and `room.ts` together.
- A relay stores no message and nothing of a vault, and never a device's name. Inkan's knows of a device that has a place its id, kind, fingerprint and when it was there last. Limits are stored in the room, never in an app.
- A device goes in two ways, and people have to see which: `free_place` only frees its place at the relay, also on the account's page (`account` in `apps/relay/src/browser.ts`), and `State.remove_device` takes it out of the vault for good.
- A computer has one log for its commands and its daemon (`daemon.blood`), which keeps the connection and holds approved keys in memory. Commands start it by themselves and call it through a socket.
- `sync` has what devices keep beside the log: requests and activity (`letters`), files and backups. `sync/activity` tells the owner which device opened what. Each signs its own, and nothing depends on it. `health` finds weak and reused passwords, and `logins/passkeys` makes passkeys and signs in with them.
- `keys` reads what a key file says without its secret: kind, public key, fingerprint and how long a certificate lasts. `vault` writes that beside the sealed file, so a list can show it without approval.
- Before you add an item type or a call, ask what an older device would do wrong. Nothing: just add it, because devices keep and pass on what they cannot read. Something: give it a name in `vault.CAN`, and have the feature wait until the devices that have to know it are not in `State.cannot`. Something unsafe: raise `PROTOCOL`, which keeps older versions out.
- `approval` makes and reads requests. A request is exactly what an app shows: it reads, or it writes, or it does one kind of other thing (`acts`, such as erasing, which the app says in its own words), or it asks for a one-time code, which the approver makes with `codes` so that its secret stays there, or for the vault's secret, which only an extension may. A session is a read that stays allowed: the owner's answer names what is in it and until when, and it goes on until it expires or the computer hears that it ended. A collection is written on its entries, and only the owner changes it.
- Connections are WebSockets: `native/src/relay.rs` with `packages/host/src/lines.blood` for native programs, and `apps/extension/src/core/lines.ts` for the browser. The extension has no relay of its own. It goes through the Mac app on the same computer.
- `logs` writes `.ndjson` files for debugging: `cli` and `daemon` in `~/.inkan/data/logs`, `app` in the apps' folders. Nothing secret goes in, see `logs.blood`.
- `commands` is the whole program, for `apps/cli` and the Mac app.
- What comes from outside must not trap: check sizes, indexes and numbers first, because Blood ends the program.
- `skills/inkan` teaches agents to use `inkan`. `SKILL.md` is a short list of what there is, and each topic has a file that an agent reads when it needs it. Change them together with the commands.
- `.agents/skills/blood` is Blood's own skill for the pinned compiler. Copy it again when the compiler changes.

## Interface

- `icons` holds the icons that all apps share, taken from blob-1. `icons/app` has the app's own icon and its one-colour glyph.
- `docs/mockups` holds the agreed designs of the iPhone app, Mac app and extension. `python3 docs/mockups/setup.py` and `approvals.py` beside it draw them again.
- Red is only for the seal, what waits for the owner, and what takes something away.

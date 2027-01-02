# Core

`apps/core` is the vault as a library, for the iPhone app and the browser extension. The CLI and the Mac app are written in Blood and use the packages directly.

## Calling it

```c
uint64_t inkan_call(const uint8_t *name, size_t name_len, const uint8_t *input, size_t input_len);
uint64_t inkan_buf_len(uint64_t handle);
uint64_t inkan_buf_take(uint64_t handle, uint8_t *out, size_t cap);
```

`input` is JSON. The handle gives a status byte and then the reply: with status 0 it is JSON, otherwise a message for people. Handle 0 means that the core itself broke. A call blocks, and those marked ⇅ also use the network, so call from a background thread.

`follow` connects the vault to the other devices. The app calls it once, on a thread of its own, and it ends only with the app. Every other call reads and writes on this device alone, and `follow` sends what is new.

Other calls keep nothing between them. Every input has `dir`, a folder for `inkan.db` and files, which the app creates. Calls on one folder may run at the same time, except `vault.create`, `vault.recover`, `join.start` and `forget`, which the app makes one after the other.

`keys` is what Touch ID or Face ID protects: the secrets of this device's own keys, in base64, which no change of the phrase changes. The app gets them from `vault.create`, `vault.recover` or `join.poll`, keeps them only in the Secure Enclave's file (`apple/Enclave.swift`), and passes them to calls that need them. Nothing else in a reply is worth protecting, except `values` and phrases.

## Building

`scripts/core.sh ios|sim|mac` builds on a Mac, with Rust and Clang from Xcode, into `apps/core/bin/<target>`:

- `libinkan_core.a` and `libinkan_native.a`, which are linked together
- `inkan_core.h`, and `module.modulemap` for `import InkanCore`

The iPhone app links them with `INKAN_CORE="apps/core/bin/sim/libinkan_core.a apps/core/bin/sim/libinkan_native.a" scripts/ios-app.sh sim`.

The extension has the same calls as WebAssembly, except `file.add`, `file.open` and `icon.fetch`. Instead of `file.open` it has `file.download` with `id`, `file` and `key`, the value of the field `file:<id>`. The content comes as bytes beside the reply.

## Calls

`?` marks what may be missing. Times are milliseconds since 1970.

### Setup

| Call | Input | Reply |
| --- | --- | --- |
| `status` | | `{ stage, device?, name?, fingerprint?, relay?, waiting, has_newer }`. `stage` is `new`, `joining`, `ready` or `removed`. `fingerprint` is there while it joins. `relay` is the address that the owner chose. `waiting` names the devices that did not get a changed phrase yet. `has_newer` says that the vault holds something that only a newer version can read |
| `forget` | | `{}`. Forgets a vault that this device was removed from, or stops joining one. `vault.create`, `vault.recover` and `join.start` do this too, unless the device is in a vault |
| `keys.renew` | `keys` | `{ keys }`, this device's own keys, for an app that still has those of a phrase, from before approvers had their own |
| `phrase.new` | | `{ words: [12] }` |
| `phrase.words` | | `{ words: [2048] }`, for suggestions |
| `phrase.check` | `phrase` | `{}`, or fails with what is wrong |
| `vault.create` | `phrase`, `name`, `kind` | `{ keys }`. The vault is on this device alone until `relay.use` |
| `vault.recover` | `path`, `phrase`, `name`, `kind` | `{ keys }`, from a backup. What is newer comes from the other devices |
| `join.start` | `link`, `name`, `kind` | `{ fingerprint }`. `link` is the one that an approver shows |
| `join.poll` | | `{ is_done, progress?, keys? }`. Call it again with the news, until `is_done`. `progress` is `{ done, total }` once an approver let the device in. `keys` are there when this device may approve. They come once, so the app makes sure that it can keep them before it joins |

### Connection

| Call | Input | Reply |
| --- | --- | --- |
| `follow` ⇅ | `port?` | Nothing, because it goes on. With a `port` others on this computer reach the vault through this app |
| `news` | `count` | `{ count, now? }`, once something changed after `count`, or after 10 minutes. `now` is `{ items, letters, standing, problem }`. `items` changes with the vault, and `letters` with requests, activity and who wants to join. `problem` says why there is no connection |
| `relay.sign_in` | | `{ page, state, secret }` for Inkan's relay. Open `page` in the browser and keep the rest |
| `relay.signed_in` | `begun`, `link` | `{ url, room, key, email }`, from the `inkan://connect/` link that the page opened. `begun` is what `relay.sign_in` answered |
| `relay.look` ⇅ | `token` | `{ is_ready, checks, accounts: [{ id, name, place, address }] }`: what a Cloudflare API token may do, and where |
| `relay.make` ⇅ | `token`, `account`, `path` | `{ url, room, key }`. Puts a relay on that account. `path` is `relay.js`, which the app has |
| `relay.is_there` ⇅ | `url` | `{ is_there }`. A new relay answers within a minute |
| `relay.use` | `url`, `room`, `key`, `keys` | `{}`. Has all devices use this relay |
| `relay.free` | `device` | `{}`. Frees the place of a device that is not online. It stays in the vault |
| `relay.wake` | | `{}`. Connects now, such as when the app is opened again |
| `relay.rest` | | `{}`. Ends the connection until `relay.wake`, such as when the system stops the app soon |

`standing` is `{ url, is_connected, why, there, places?, placed, moving? }`. `there` has the ids of the devices that are online, `places` is `{ taken, most }` and `placed` the ids of those that have one, and `moving` is `{ from, done, total }` while some devices are still at the relay from before.

### Vault

| Call | Input | Reply |
| --- | --- | --- |
| `entries` | | `{ entries: [Entry] }`, with trash. `is_unsent` marks those with changes that only this device has |
| `entry.save` | `id?`, `fields: [{ name, value }]` | `{ id }`. Without `id` it makes an entry, which needs `kind` and `title`. Only an approver may change one: the extension uses `ask.write` |
| `entry.read` | `id`, `names`, `version?`, `keys` | `{ values: [{ name, value }] }` |
| `entry.trash`, `entry.untrash`, `entry.erase` | `id` | `{}` |
| `collection.set` | `name`, `members`, `devices`, `keys` | `{}`. Replaces what is in a collection and which devices may read all of it by themselves. Devices that were removed are left out. Without `members` it is gone |
| `entry.agents` | `id`, `agents`, `keys` | `{}` |
| `entry.history` | `id` | `{ versions: [{ id, field, at, device, open?, is_current, is_conflict }] }`, the latest first |
| `entry.rollback` | `id`, `field`, `version` | `{}`. Also settles a conflict |
| `file.add` | `id`, `path`, `name` | `{ file }` |
| `file.open` | `id`, `file`, `keys` | `{ path }`, decrypted in the app's temporary folder. The app deletes it after showing it |
| `import.read` | `path` | What the export of another password manager would add: `{ app, logins, cards, secrets, notes, files, already, left }`. `already` counts those that the vault has. `left` lists `{ what, count, is_kept }`, kept as a note or left behind |
| `import.add` | `path` | `{ ids, tag }`. Adds them, tagged with the app's name |
| `import.undo` | `ids` | Puts them in the trash |
| `backup.save` | `path` | `{ entries, files, missing }`. Writes one encrypted file, which the recovery phrase opens |
| `import.programs` | | `[{ id, title, steps }]`: where exports can come from, and how to get one |
| `backup.weekly` | `path` | `{ at, has_saved }`. Saves a backup in the folder when the last is a week old. With an empty `path` it only says when that was |
| `backup.read` | `path`, `keys`, `phrase?` | `{ is_open, at, is_same, entries, gone, changed }`. `gone` come back with `backup.restore`, `changed` stay as they are now. Without `is_open`, ask for the phrase |
| `backup.restore` | `path`, `keys`, `phrase?` | `{ count }` |
| `file.remove` | `id`, `file` | `{}` |
| `icon.fetch` ⇅ | `host` | `{ path }`, the PNG of a website's icon in the vault's folder, or empty when it has none. This device asks the website itself |

```
Entry = {
  id, kind, title, key, username, hint, urls: [str], tags: [str], agents, collections: [{ name, devices: [str] }], is_trashed, changed_at,
  fields: [{ name, open?, is_sealed }],      a sealed field may have open text too, such as a card's last digits
  format of a field is in the open field `format:<name>`, and the values of a secret with names of their own are the fields `part:<name>`
  files: [{ id, name, size }], conflicts: [field], versions,
  added_by?  the device that added it, until one that may approve changes it: it may imitate another entry
}
```

### Tools

| Call | Input | Reply |
| --- | --- | --- |
| `generate` | `length`, `has_numbers`, `has_symbols`, `avoids_lookalikes`, `min_numbers`, `min_symbols` | `{ password }` |
| `passphrase` | `count`, `separator`, `is_capitalized`, `has_number` | `{ password }`, of the words that phrases use |
| `generator.keep` | `password` | `{}`. Adds it to this device's history, which holds 50, locked to the vault's key |
| `generator.history` | | `{ items: [{ id, at }] }`, the newest first |
| `generator.reveal` | `id`, `keys` | `{ password }` |
| `generator.clear` | | `{}` |
| `otp.code` | `address` | `{ code, seconds_left, period, issuer, account }` |
| `codes.read` | `keys` | `{ codes: [{ entry, address }] }`, what makes the codes of all entries. Does not count as opening them |
| `codes.copied` | `id` | `{}`. Counts as opening the code of this entry |
| `key.read` | `text` | What a key file says of itself: `{ about, public?, fingerprint?, until? }`, as in `docs/format.md` |
| `health` | `keys` | `{ findings: [{ entry, kind }] }`, `kind` is `reused`, `weak`, `expired`, `expiring`, `old` or `no_code`. Not in the extension |
| `match` | `page` | `{ entries: [id] }`, logins for a page's address |

### Passkeys

Bytes are in base64url, as WebAuthn has them in JSON.

| Call | Input | Reply |
| --- | --- | --- |
| `passkey.allowed` | `rp`, `origin` | `{ is_allowed }`, whether a page may use passkeys of a website |
| `passkey.make` | `rp`, `title`, `user`, `handle`, `entry?` | `{ entry, id, auth_data, attestation, public_key }`. Only an approver may put it into an `entry`. Without one it makes a login |
| `passkey.use` | `secret`, `rp`, `client_hash` | `{ auth_data, signature, handle }`. `secret` is the value of the field `passkey:<id>`, from `entry.read` or an approval |

### Activity

| Call | Input | Reply |
| --- | --- | --- |
| `activity` | `entry?`, `before?` | `{ items: [{ entry, title, device, device_kind?, at, how, fields, command }], has_more }`, the latest first. `how` is `owner`, `once`, `session` or `unattended`. An approver sees all devices, and another device itself |

`entry.read`, `file.open` and the first look at an approval note what they opened.

### Approvals

| Call | Input | Reply |
| --- | --- | --- |
| `requests` | | `{ waiting: [Request], sessions: [Request], past: [Request] }`. All that wait or go on, and the last 50 of the others |
| `request.values` | `id`, `keys` | `{ values: [{ entry, name, value }] }`, what a `write` request would write |
| `request.answer` | `id`, `is_approved`, `hours`, `members?`, `keys?` | `{}`. Approving needs `keys`. Supply selected entry IDs for a partial session approval |
| `request.revoke` | `id` | `{}` |
| `session.create` | `title`, `device`, `members`, `hours`, `keys` | `{ id }` for the target CLI to claim |
| `session.edit` | `id`, `revision`, `members`, `hours`, `keys` | `{}`. Pass the last `answered_at` as revision. Fields of `members` are taken as they are now. 0 hours keeps the deadline, and others count from now |
| `session.manage` | `end` | Signed extension request for the Mac bridge. Empty lists sessions, otherwise supply the ID to end |

```
Request = {
  id, device, device_kind, at, want, titles: [str], entry?, fields: [str], command, folder, site, hours,
  members: [str], reads: [{ change, entry, field }], usage: [{ session, entry, at, how, fields }],
  told?: { title, lines: [str], verb, is_grave },
  state, until?, answered_at?               state is waiting, approved, denied, revoked or expired
}
```

For `session`, `hours` is the suggested or approved duration. An `expand` request adds approved fields to an existing session. `want` is `read`, `code` when only a one-time code is given and not the secret that makes it, `write` when an agent wants to change `fields` of an entry, `act` when a command asks for something else, or `vault` when an extension asks for the vault secret to turn on its PIN. `told` is what an `act` does, in words for the owner: show all of it, with `verb` on the button. `is_grave` marks what cannot be undone or gives lasting access. The device is verified. `command`, `folder` and `site` are what that device says.

### Devices

| Call | Input | Reply |
| --- | --- | --- |
| `devices` | | `{ devices: [{ id, name, kind, fingerprint, is_approver, is_this, through?, seen_at }] }`. `through` is the device on the same computer that connects it. `seen_at` is when this device saw it last, or 0. Who is there now is in `news` |
| `join.link` | `is_here?` | `{ link }`, for one new device and 15 minutes. With `is_here` it is for one on this computer |
| `join.waiting` | | `{ devices: [{ device, name, kind, fingerprint }] }`, who came with a link |
| `join.approve` | `device`, `can_approve`, `keys` | `{}` |
| `join.refuse` | `device` | `{}` |
| `device.remove` | `id`, `keys` | `{}` |
| `phrase.change` | `phrase`, `keys` | `{ keys }` |

### Asking, for the extension

| Call | Input | Reply |
| --- | --- | --- |
| `ask` | `id`, `names`, `site` | `{ request }`. `request` is a text with the secret that opens the answer: keep it in memory only |
| `ask.poll` | `request` | `{ state, values? }`. Asking again after an approval tells whether it was revoked |
| `ask.write` | `id`, `fields: [{ name, value }]`, `site` | `{ request }`. `ask.poll` tells when it is done |
| `ask.vault` | | `{ request }`, for the PIN |
| `ask.vault.poll` | `request` | `{ state, keys? }`, the vault secret only. Calls that read take it as `keys` |
| `pin.lock` | `pin`, `keys` | `{ locked }`, the keys encrypted under the PIN |
| `pin.open` | `pin`, `locked` | `{ is_right, keys? }` |

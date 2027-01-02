# Format

How Inkan stores, encrypts and syncs a vault. It is enough to open a vault without Inkan.

`||` joins bytes. Bytes in JSON are standard base64 with padding. Ids are 16 random bytes in lowercase hex. Times are milliseconds since 1970.

## Keys

```
seed   = BIP39 seed(phrase, "")                     # 12 to 24 English words
vault  = HKDF-SHA256(seed, info "inkan-v1 x25519", 32) || HKDF-SHA256(seed, info "inkan-v1 ml-kem-768", 64)
owner  = HKDF-SHA256(seed, info "inkan-v1 ed25519", 32) || HKDF-SHA256(seed, info "inkan-v1 ml-dsa-65", 32)
```

HKDF has no salt. The ML-KEM part is the FIPS 203 seed `d || z`, and the ML-DSA part is the FIPS 204 seed `ξ`.

There are two kinds of key pair. A **box** pair locks things, and a **sign** pair signs them. The vault pair is a box pair and the owner pair a sign pair, and both come from the recovery phrase. Each device has one of each, from random bytes. An approver has one more of each, its **own keys**, whose secrets only Touch ID or Face ID opens. No change of the phrase changes them.

| | Secret | Public |
| --- | --- | --- |
| Box | 96 bytes, as `vault` above | X25519 (32) \|\| ML-KEM-768 (1184) |
| Sign | 64 bytes, as `owner` above | Ed25519 (32) \|\| ML-DSA-65 (1952) |

A public key's fingerprint is the first 4 bytes of its SHA-256, shown as `7F2A 91C4`.

## Operations

**Seal** encrypts with a 32-byte key: `nonce (24, random) || XChaCha20-Poly1305(key, nonce, data, header)`.

A field's text is padded before it is sealed: `text || 0xFF || zeros`, so that the sealed form does not tell how long it is. The size is at least 256 bytes, and above that the next of eight steps to the double. Text without the `0xFF`, which is never in UTF-8, is from before there was padding.

**Lock** encrypts to a box public key:

```
epk, ct = ephemeral X25519 public key, ML-KEM-768 ciphertext
key     = HKDF-SHA256(mlkem_secret || x25519_secret, info "inkan-v1 lock" || epk || ct || recipient X25519 key, 32)
lock    = 0x01 || epk (32) || ct (1088) || XChaCha20-Poly1305(key, 24 zero bytes, data, context)
```

**Sign** signs `"inkan-v1 " || domain || 0x00 || text` with both algorithms: `Ed25519 (64) || ML-DSA-65 (3309)`. The ML-DSA context is empty. Both signatures must be valid.

## Log

A vault is a log of items. An item is `{ "text": <JSON as a string>, "sig": <base64> }`, signed over exactly that text with domain `item`. Every text has:

| Field | |
| --- | --- |
| `id` | The item's id. The first item's is the vault's id |
| `vault` | The vault's id |
| `by` | The device that signed it, or `owner` |
| `phrase`, `epoch` | For `owner` only: the item that made the phrase which counted then, and that phrase's number. Without `phrase`, the number alone says which |
| `own` | For `owner` only: the approver whose own key signed it. Without it the phrase itself did |
| `body` | An object with `type`, one of those below, and its fields |

Items by `owner`. An approver signs them with its own key. The phrase signs only where there is no such key yet: the `genesis`, and the `device` item of the approver that makes or recovers the vault:

| Type | Fields | |
| --- | --- | --- |
| `genesis` | `owner`, `box` | The first item. Holds the public keys of phrase 0 and is signed by it |
| `epoch` | `next`, `owner`, `box`, `previous`, `approvers`, `kept`, `at` | A changed phrase with the number `next`. `previous` has the secrets of the phrase before it, locked to the new `box` with context `epoch\|<next>`. `approvers` lists `{ to, box }`: for `own:<device>` the new secrets as in `hold`. `kept` lists the items that the phrase before it had signed by then |
| `device` | `device`, `name`, `kind`, `sign`, `box`, `approver`, `through?` | Adds or changes a device. `kind` is `mac`, `iphone`, `cli` or `extension`. `through` is the device on the same computer that connects it to the others |
| `remove` | `device` | Removes a device |
| `hold` | `device`, `name`, `lock` | The secrets of the phrase that `name` names, for the own `box` of an approver, with context `phrase\|<name>\|<device>` |
| `merge` | `loser`, `lock`, `kept` | Of two phrases that were made apart, `loser` is the one that does not count. `lock` has its secrets for the one that counts, with context `merge\|<loser>`. `kept` is as in `epoch` |
| `relay` | `at`, `url`, `room`, `ways` | The relay that devices reach each other through. `ways` lists `{ to, box }` for each device: `{ "pass" }` in JSON, and for an approver also the room's `key`, locked to its `box` with context `way\|<room>\|<device>`. The one for `owner` is locked to the phrase's `box`. The latest `at` counts |
| `point`, `primary` | | Where devices met before there was a relay. Vaults from then still hold them, and they do nothing |

Items by a device. Any device may write `add`, `ack` and `can`, and only an approver those marked ◆:

| Type | Fields | |
| --- | --- | --- |
| `add` | `at`, `fields` | A new entry. Its id is the item's id. `fields` lists `{ field, value }`, the first versions. Only an approver may add `agents`, `collections` or `trashed` |
| `set` ◆ | `entry`, `field`, `at`, `base`, `value` | A new version of a field |
| `restore` ◆ | `entry`, `field`, `at`, `base`, `version` | Makes an older `version` of the field current again |
| `grant` ◆ | `change`, `field`, `device`, `lock` | Lets a device read one version by itself |
| `erase` ◆ | `entry` | Removes an entry and its history for good |
| `own` ◆ | `at`, `sign`, `box`, `proof` | The approver's own public keys. `proof` is the signature of any of the vault's phrases over `<device>\|<sign>\|<box>` with domain `own`. Of several the latest gets secrets, and all go on signing |
| `ack` | `phrase` | The device has the phrase that this item made |
| `can` | `count`, `names` | What the device's version of Inkan can do. The highest `count` counts for each device |

### Versions of Inkan

A device keeps an item that it cannot read, and passes it on, when an approver signed it with its own key. Any other is refused. Its app asks for an update, after which it reads the item from its own log.

| Name in `can` | |
| --- | --- |
| `carry` | Keeps items that it cannot read |
| `keys` | Shows entries of the kind `key`. Nobody adds one before all iPhones have it, because an older iPhone app then shows no entry at all |
| `codes` | Answers a request that wants a `code`. A device asks for one once an approver has it |
| `adds` | Answers an `act` that asks to `add`. A device asks for one once an approver has it |

A new name is for what an older version would do wrong, and is not used before the devices that have to know it have said it. What concerns encryption, signatures, the phrase, removals or who may write what has no name. It raises the protocol number, which keeps older versions out.

### Changing the phrase

A phrase opens every value: its own, through `previous` those from before it, and through `merge` those of phrases that were made apart. So the items that change a phrase are kept for good.

The phrase with the highest number counts, of those the highest `at`, and of those the highest item `id`. An approver that has the secrets of both writes the `merge`, and a `hold` for each approver that does not have the one that counts. Nobody types anything.

Once a phrase was replaced, an item that it signed counts only when an `epoch` or a `merge` lists it in `kept`. So whoever finds old words cannot use them where the new ones are not known yet.

Every device writes an `ack` when it has the phrase that counts. The apps show the devices whose `ack` is missing.

### Values

`value` has `open`, `sealed` or both. `open` is public text. `sealed` is encrypted:

```
{ "open": "•••• 4242", "sealed": <seal(field key, text, context)>, "locks": [{ "to": "key:<name>", "box": <lock(field key, context)> }] }
context = "<vault>|<item id>|<entry>|<field>"
```

Each version of each field has its own random field key. `to` is a device id, or the name of a phrase: `key:` and the first 16 bytes of the SHA-256 of its `box`, in hex. Older values have `vault:<number>`. A version cannot be copied into another item, because its context holds the item's id. A restored version keeps the context of the item it came from.

### Fields

| Field | Value | |
| --- | --- | --- |
| `kind` | open | `login`, `secret`, `key`, `card` or `note`. A `secret` has a `value`, or any number of `part:<name>` |
| `title`, `key`, `username`, `hint` | open | `key` is the path that commands use, such as `cloudflare/api-token` |
| `urls`, `tags` | open | One per line. A line of `urls` may start with `host:`, `exact:` or `never:`: how to match it. The default is the host and its subdomains |
| `brand` | open | A card's brand, such as `Visa` |
| `x:<name>` | see right | A custom field of one's own. Its `open` text says what it is: `text` and `hidden` keep their value encrypted in `sealed`; `boolean:true` or `boolean:false` and `linked:username` or `linked:password` have no `sealed`, because there is nothing to hide. `name` is what people call it, and is public like the type |
| `agents` | open | `ask` (the default) or `unattended:<device>,<device>` |
| `collections` | open | JSON array of `{ name, devices }`. Each listed device has live unattended access in addition to those in `agents` |
| `trashed` | open | `1` or empty |
| `format:<field>` | open | What an encrypted field looks like, for agents, such as `sk_live_ and 24 letters` |
| `part:<name>` | sealed | One value of a secret. `name` is also its environment variable, such as `AWS_ACCESS_KEY_ID`. A `value` has no name of its own and takes the secret's `key`: `stripe/key` is `STRIPE_KEY` |
| `passkey:<id>` | both | `id` is the credential's id in base64url. `open` is `{ "rp", "user" }`, and `sealed` is `{ "key", "handle" }` in base64: the secret of a P-256 key, and what the website calls the user. No command gets it, and a collection does not give it |
| `keyfile` | both | A `key` entry's file as text. `open` is `{ "about", "public"?, "fingerprint"?, "until"? }`, which the writer reads from it: what it is, such as `SSH, Ed25519`, the public key as SSH writes it, and when a certificate ends. Its `passphrase` is a sealed field |
| `file:<id>` | both | `open` is `{ "name", "size", "blob" }`, and `sealed` is the file's 32-byte key in base64 |
| `password`, `otp`, `note`, `value`, `number`, `expiry`, `cvv`, `holder`, and any other | sealed | `otp` is an `otpauth://` address |

### Versions

`base` lists the versions that the writer saw as current. A version is a head until another names it in `base`. The head with the highest `(at, id)` is the field's value. More than one head means that devices changed it at the same time, and a new version that names all heads settles it.

`at` is the writer's clock, or one more than the field's highest `at` when that is later.

The `base` of `trashed` lists the heads of all the entry's fields. An entry is in the trash while `trashed` is `1` and every other head is in that `base`, so an edit made elsewhere at the same time brings it back.

### Files

A file is `seal(file key, content, "blob")`. Its blob id is the SHA-256 of that, in hex. Files are up to 25 MB.

## Relay

Devices reach each other through a relay. It passes on bytes that it cannot read, to devices that are connected at that moment, and keeps none of them. What a device does while nobody else is there waits in its own log.

A relay has rooms, and a vault uses one. The relay has one secret, from which everything follows:

```
room key = HMAC-SHA256(relay secret, "room|<room>")
pass     = HMAC-SHA256(room key, "pass|<device>")
proof    = HMAC-SHA256(room key, "out|<device>")       # to shut a device out
           HMAC-SHA256(room key, "free|<device>")      # to free its place
```

Approvers have the room's key, and every other device only its own pass. A device opens a WebSocket to `<relay>/v1/<room>/<device>` and asks for the protocols `inkan` and its pass in base64url. The relay checks the pass before it wakes the room.

Every frame is a binary message of up to 1 MiB: a byte that says what it is, then ids of 16 bytes, and then what belongs to it. Numbers have 4 bytes, little endian.

| From a device | |
| --- | --- |
| `1` device, bytes | Passes the bytes to that device, or to nobody when it is not there |
| `2` device, proof | Shuts that device out for good, and frees its place |
| `3` itself, kind, mark | Once it heard `7`: a byte for its kind, which is 1 for `mac`, 2 `iphone`, 3 `cli` and 4 `extension`, and the 4 bytes of its fingerprint |
| `4` device, proof | Frees the place of a device that is not there. It may take one again |

| From the relay | |
| --- | --- |
| `1` device, bytes | These came from that device |
| `2` devices | The first frame: who else is there |
| `3` device | That device came |
| `4` device | That device left |
| `5` milliseconds | Too fast: wait that long |
| `6` taken, most | How many devices have a place, where there are only so many |
| `7` devices | Those that have one. Follows `6` |

A device may send 500 frames at full speed and then one a second. The relay ends a connection with 4000 when the same device connected again, 4001 for a wrong pass or a closed room, 4003 when the device was shut out, 4005 when all places are taken, 4008 when it sent too fast 4009 for a frame that no device sends, and 4010 when nothing came for 75 seconds. So a device says `ping` as text every 30 seconds, and the relay answers `pong`. It looks for silent ones when a device comes or gets something.

A relay stores for each room the ids of the devices that were shut out. Where places are limited, it also stores of each device that has one its id, kind, fingerprint and when it was there last. Inkan's relay also stores for each account its room, the SHA-256 of the vault's id, the plan and when it was made. An account has one room for one vault.

### Inkan's relay

The app opens `<relay>/connect#<state>/<SHA-256 of the vault's id, hex>/<secret>`, where `state` is 16 random bytes in hex and `secret` 32 in base64url. The browser does not send what follows the `#`. After the sign-in the page opens `inkan://connect/<state>/<room>/<room key XOR secret, hex>/<email>`. The key is covered because another app may listen to `inkan://` too.

At `<relay>/account` the owner signs in the same way, sees the devices that have a place, and frees the place of one that is not there. So a new device gets in when all places are taken by lost ones. Whoever can sign in can also give the account to another vault, which closes the room of the one before. That needs nothing from the old vault, because its devices may all be lost. Nothing in a vault is lost or seen by it: its devices only stop reaching each other, until the owner connects them again.

### Another relay

An approver writes a new `relay` item and is then in both rooms. A device that gets the item goes to the new room, and looks into the old one until all others were seen in the new one. A device that was let in after the item gets its way from an approver.

## Two devices

Two devices that are in a room agree on a key for this connection. Each sends a share of 32 random bytes, locked to the other's `box` with context `share|<from>|<to>` and followed by the SHA-256 of the share that it answers. The one with the lower id begins.

```
key = HMAC-SHA256(share of the lower id || share of the higher id, "inkan pair|<lower id>|<higher id>")
```

The first byte of what goes through the relay says what it is:

| | |
| --- | --- |
| `1` | A share |
| `2` | `seal(key, words, "<from>\|<to>\|<number>")`. Each side numbers what it seals from 0, so nothing can be left out or repeated |
| `8` | The same with `\|more` at the end of the header: a piece of words that are too long for one frame. The next frame goes on, and the words end with a `2` |
| `3` | Begin again, which anyone can say |
| `4`, `5` | Joining, see below |
| `6`, `7` | Asks a device that is not known here who it is, and its answer: the items that let it in |

Words are `length of the JSON (4) || JSON || bytes`. `say` names them:

| `say` | Fields | |
| --- | --- | --- |
| `hi` | `protocol`, `log`, `last`, `sum`, `have`, `refused` | The first of each side. `log` is the random id of its log and `last` the place of the last item. Two with the same `sum` have the same items. `have` is how far it is in the other's log. Devices with another `protocol` do not talk |
| `give` | `log`, `from`, `after`, `items`, `rev_from`, `rev`, `letters`, `told` | Items after the place `from` up to `after`, and letters: requests, answers and what was opened. `told` are the devices that get the same from the sender |
| `have` | `have`, `refused` | How far it is now. Until it comes, there is no other `give` |
| `ask`, `part` | `blob`, `at`, `size` | A part of a file, whose bytes follow the JSON |
| `enter` | `way`, `key` | A way into the relay that counts, from an approver |

Each log numbers the items in its own way, and a device remembers how far it is with each other one. It adds up its log in the order in which items came and were checked, so numbers say only what is still to get. When the `log` of another one changes, it starts again from the first. Having an item twice does nothing.

A device checks every item, and refuses those that:

- come from a removed device, unless an approver passes them on. What an approver signed with its own key counts from anyone
- are signed by a phrase that was replaced, with the same exception
- belong to an erased entry

What it refuses waits for up to 30 days, because what it builds on may come later. Removing a device does not invalidate its previously accepted edits: devices take them also after they know of the removal. Nobody can tell when an edit was signed, so a hacked approver could still pass on new ones of a removed one. A device that does not approve forgets an edit that approvers refuse.

A value is up to 1 MiB of text.

## Messages

These are signed like items, with another domain, and are not in the log.

| Domain | Fields | |
| --- | --- | --- |
| `request` | `id`, `vault`, `device`, `at`, `want`, `reads`, `writes`, `acts?`, `box`, `command`, `folder`, `site`, `parent?`, `issuer?`, `delivery?`, `hours` | Asks for something. `want` is `read`, `write`, `session`, `expand`, `act`, `code` for one code of one `otp`, or `vault` for the extension's PIN. `hours` is how long a session would like to be. `reads` lists `{ change, entry, field }`. `writes` lists `{ id, entry, field, value }`, versions that are encrypted already: the approver writes each as a `set` with that id. `box` is a one-time public key |
| `answer` | `request`, `device`, `at`, `approved`, `hours`, `locks`, `scope?`, `previous`, `deadline`, `edits` | `locks` lists `{ change, field, box }`: field keys locked to the one-time key with context `<vault>\|<change>\|<field>\|<request id>`. For `vault`, `change` is `vault`, `field` is empty and the content is the vault secret. For `code` the content is `{ code, from }`, which the approver made, and not the field key. `from` is when it starts to count: the next code is given when the one now has less than 10 seconds left |
| `revoke` | `request`, `device` | Ends access. The requester may also end its own session |
| `seen` | `entry`, `at`, `how`, `fields`, `session?`, `command?` | A device opened an entry. `how` is `owner`, `once`, `session` or `unattended`. Approvers keep it for 90 days, one for each entry, device, `how` and 10 minutes. Nothing depends on it |
| `sessions` | `device`, `vault`, `at`, `end` | Enrolled extension asks its local Mac bridge to list or end sessions |

A session answer binds `scope` to the approved field versions. Its expiry is `at + hours × 3600000` unless a nonzero `deadline` preserves the earlier expiry. An edit counts only when `previous` matches the current answer time, and `edits` is one more than in that answer. Of two answers that were made apart, that with more `edits` counts, then the one with fewer in `scope`, then the later. An `expand` request names its `parent` and uses the same device and session public key. Approval updates that session and returns a receipt without keys. A field that it names replaces an older version of the same field.

For an invitation the owner signs as `issuer`. The owner locks the session private key to the target device in `delivery` with context `session|<vault>|<request id>|<device>`. The file of a session under 24 hours holds a token for the keeper, which has the session private key in memory. That of a longer one holds the key. Ending a session reaches a device when it is connected. Until then, or until it expires, the session goes on there.

An `act` request, which only a `cli` may send, lists in `acts` what an approver should do. All are of one kind, which `do` names, and `is_in` or `is_allowed` is the same in all. Of the last three there is only one. The approver does it from what the vault is then, and after that answers.

| `do` | Fields | |
| --- | --- | --- |
| `restore` | `entry`, `field`, `version` | Writes a `restore`. Not for `agents`, `collections`, `trashed` and `kind` |
| `erase` | `entry` | Writes an `erase`, if the entry is in the trash |
| `collect` | `collection`, `entry`, `is_in` | Puts an entry into a collection or takes it out |
| `allow` | `device`, `entry`, `collection`, `is_allowed` | Unattended access to one entry, or to a collection when `entry` is empty |
| `remove` | `device` | Removes a device, but never the approver's own |
| `extend` | `session`, `title`, `hours` | Makes a session of the same device end `hours` from now |
| `add` | `count` | Nothing itself: the device then adds `count` entries. `inkan` asks for more than 100 in a day. Nothing checks it elsewhere, so it stops a program that got stuck and not an attacker |

A link to join is `<relay>/i/<room>/<device>#<pass>.<32 random bytes, base64>`, good for 15 minutes. An approver shows it, and it gives the new device its id. That device says `4 || seal(secret, { device, name, kind, sign, box }, "join|<device>")` in the room. The approver shows its fingerprint, which the owner compares with the one on the new device, and answers `5 || seal(secret, { item, host, secrets, room? }, "welcome|<device>")`. `item` is the `genesis` and `host` the approver. One that may approve gets in `secrets` those of the phrase, locked to its `box` with context `secrets|<device>`, and the room's key in `room`. With them it makes its own keys. Everything else comes like to any device.

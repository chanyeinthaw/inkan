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
| `device` | `device`, `name`, `kind`, `sign`, `box`, `approver` | Adds or changes a device. `kind` is `mac`, `iphone`, `cli` or `extension` |
| `remove` | `device` | Removes a device |
| `hold` | `device`, `name`, `lock` | The secrets of the phrase that `name` names, for the own `box` of an approver, with context `phrase\|<name>\|<device>` |
| `merge` | `loser`, `lock`, `kept` | Of two phrases that were made apart, `loser` is the one that does not count. `lock` has its secrets for the one that counts, with context `merge\|<loser>`. `kept` is as in `epoch` |
| `point` | `at`, `device`, `url`, `rank`, `is_on`, `was?` | Makes a computer a meeting point that answers at `url`, or ends that. `was` is the address from before, while it answers there too. The latest `at` counts for each device. Devices try the lowest `rank` first |
| `primary` | `term`, `device`, `url`, `standbys` | From before there were meeting points. Its computers are some until a `point` says otherwise |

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
| `moves` | Tries both addresses of a `point` with `was`. No address changes before all devices have it, because an older one would be left with the address that it cannot reach yet |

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

## Sync

The owner chooses which computers are meeting points, up to five. Each has all of the vault and numbers the items in its own way. A device uses the first of them that it can reach, and now and then all. The meeting points sync with each other like any device does, and pass on what is not in the log: requests, answers, joins, activity and files. After the owner ends a meeting point, devices tell it once.

The address of a meeting point changes in two steps. First a `point` says the new `url`, and the old one in `was`. Devices try `url` and then `was`, so that none is left out. The meeting point notes at which address each device signed in last, and tells approvers. Once all devices that are not removed signed in at the new address, a `point` without `was` ends the old one. One with the old address as `url` ends the change instead.

A meeting point checks every item as a device does, and also refuses items that:

- come from a removed device, unless an approver or another meeting point passes them on. What an approver signed with its own key counts from anyone
- are signed by a phrase that was replaced, with the same exception
- belong to an erased entry

A device sends its items and gets those after the last number it knows. Sending an item twice does nothing. What either side refuses is offered again the next time, because what it builds on may have come meanwhile. Each log has a random id. When it changes, the device offers all its items again and reads the log from the start. Removing a device does not invalidate its previously accepted edits: devices take them also after they know of the removal. Nobody can tell when an edit was signed, so a dishonest meeting point together with a removed approver could still add some. An edit of a removed device that a meeting point refuses is dropped by a device that is neither a meeting point nor an approver.

The numbers only say what a device still has to get. A device adds up its log in the order in which items came and were checked, so a meeting point that changes the numbers changes nothing else. If the last number is below what a device knows, the device starts again from the first. A removed device stays removed, whatever comes after.

An exchange has up to 500 items each way, and ends earlier at 4 MiB to the meeting point or 1 MiB from it, but has at least one. `more` says that others follow. A value is up to 1 MiB of text.

A meeting point says its protocol number with each `nonce` and in `status`. A device with another number uses another meeting point, or stops and says which side to update. The device says its own number when it signs in, and a meeting point lets no older one in.

A device that was away while all meeting points it knew were removed has to join again.

## Messages

These are signed like items, with another domain, and are not in the log.

| Domain | Fields | |
| --- | --- | --- |
| `session` | `device`, `nonce`, `protocol`, `url?` | Signs in to a meeting point. `url` is the address at which the device reached it. `protocol` is missing from programs before it was there, which counts as 0. `device` is `owner` during recovery |
| `request` | `id`, `vault`, `device`, `at`, `want`, `reads`, `writes`, `acts?`, `box`, `command`, `folder`, `site`, `parent?`, `issuer?`, `delivery?`, `hours` | Asks for something. `want` is `read`, `write`, `session`, `expand`, `act`, `code` for one code of one `otp`, or `vault` for the extension's PIN. `hours` is how long a session would like to be. `reads` lists `{ change, entry, field }`. `writes` lists `{ id, entry, field, value }`, versions that are encrypted already: the approver writes each as a `set` with that id. `box` is a one-time public key |
| `answer` | `request`, `device`, `at`, `approved`, `hours`, `locks`, `scope?`, `previous`, `deadline` | `locks` lists `{ change, field, box }`: field keys locked to the one-time key with context `<vault>\|<change>\|<field>\|<request id>`. For `vault`, `change` is `vault`, `field` is empty and the content is the vault secret. For `code` the content is `{ code, from }`, which the approver made, and not the field key. `from` is when it starts to count: the next code is given when the one now has less than 10 seconds left |
| `revoke` | `request`, `device` | Ends access. The requester may also end its own session |
| `seen` | `entry`, `at`, `how`, `fields`, `session?`, `command?` | A device opened an entry. `how` is `owner`, `once`, `session` or `unattended`. Meeting points keep it for 90 days, one for each entry, device, `how` and 10 minutes, and shows it to approvers. Nothing depends on it |
| `sessions` | `device`, `vault`, `at`, `end` | Enrolled extension asks its local Mac bridge to list or end sessions |

A session answer binds `scope` to the approved field versions. Its expiry is `at + hours × 3600000` unless a nonzero `deadline` preserves the earlier expiry. A meeting point accepts an edit only when `previous` matches the current answer time. An `expand` request names its `parent` and uses the same device and session public key. Approval updates that session and returns a receipt without keys. A field that it names replaces an older version of the same field.

For an invitation the owner signs as `issuer`. The owner locks the session private key to the target device in `delivery` with context `session|<vault>|<request id>|<device>`. The file of a session under 24 hours holds a token for the keeper, which has the session private key in memory. That of a longer one holds the key. Both need a current grant from a meeting point. A dishonest one could withhold revocations or replay a previously signed grant until expiry.

An `act` request, which only a `cli` may send, lists in `acts` what an approver should do. All are of one kind, which `do` names. Of the last four there is only one. The approver does it from what the vault is then, and after that answers.

| `do` | Fields | |
| --- | --- | --- |
| `restore` | `entry`, `field`, `version` | Writes a `restore`. Not for `agents`, `collections`, `trashed` and `kind` |
| `erase` | `entry` | Writes an `erase`, if the entry is in the trash |
| `collect` | `collection`, `entry`, `is_in` | Puts an entry into a collection or takes it out |
| `allow` | `device`, `entry`, `collection`, `is_allowed` | Unattended access to one entry, or to a collection when `entry` is empty |
| `remove` | `device` | Removes a device, but never the approver's own |
| `point` | `device`, `is_on` | Makes a computer a meeting point, or ends that |
| `first` | `device` | Has all devices try this meeting point first |
| `extend` | `session`, `title`, `hours` | Makes a session of the same device end `hours` from now |

A request link is `<meeting point>/r/<id>#<first 8 bytes of SHA-256(request text), base64url>`.

A link to join is `<meeting point>/j/<id>#<32 random bytes, base64url>`. The new device seals `{ device, name, kind, sign, box }` with those bytes as key and context `join|<id>`. An approver answers `{ item, secrets }`, sealed with the same key and context `joined|<id>`. `item` is the signed `genesis`, and `secrets` those of the phrase, locked to the new device's `box` with context `secrets|<device>`, or empty if it cannot approve. With them the new approver makes its own keys.

An approver can show the link first, as `<meeting point>/i/<id>#<32 random bytes, base64url>`. Who scans it asks to join with that id and those bytes, and the approver looks for the request. It still compares the fingerprint and has to approve.

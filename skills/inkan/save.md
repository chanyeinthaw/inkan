# Save and change secrets


```sh
openssl rand -hex 32 | inkan insert atlas/signing-key --hint "Signs Atlas webhooks" --format "64 hex characters"
inkan generate atlas/admin 32                  # a new password, which is not shown
inkan insert atlas/postgres --env < .env       # several values of one secret, a NAME=value on each line
```

- Name it `service/what-it-is`, in lowercase with hyphens. Look with `inkan ls` first, because the same name changes what is there.
- Values that are used together are one secret, such as a host, user and password. Others are separate.
- Add `--hint` for what it is for and `--format` for what it looks like. Both are public, so never put a part of the value there.
- A new secret is saved at once, up to 100 a day on one computer. Above that the owner is asked, so save many with one `inkan insert --json`. A change waits for approval: `inkan insert atlas/postgres:PGPASSWORD` changes or adds one value.
- After you save a `.env` file, ask before you delete it.
- `inkan generate NAME --words 5` makes a password of words, for what a person has to type.

## Logins, keys, cards and notes

A new entry is a secret unless you say `--kind login`, `key`, `card` or `note`. `--username` or `--url` makes it a login.

```sh
inkan generate github --username mika --url github.com
inkan insert github:otp < totp-uri             # what makes one-time codes
inkan insert github:note < note.txt
inkan insert github/ssh --kind key < id_ed25519   # SSH, GPG and PEM keys, and certificates
inkan insert github:"Backup email" --visible   # a field of its own. Apps hide it without --visible
```

`inkan otp github` prints a one-time code. Ask for it when the site wants it, because it lasts only for seconds. Use it instead of `inkan show github:otp`, which gives you the secret that makes every code.

| Kind | Fields |
| --- | --- |
| login | `password`, `otp`, `note` |
| key | the file, `passphrase`, `note` |
| card | `number`, `holder`, `expiry`, `cvv`, `note` |
| note | `note` |

`inkan info github/ssh` prints a key's public key and fingerprint, and when a certificate ends. This needs no approval.

## Change what is public

Names, titles, usernames, websites, tags and hints change without the value. This asks the user.

```sh
inkan edit stripe/key --title "Stripe" --hint "Live key of the shop"
inkan edit stripe/key --rename stripe/live     # its variable is then STRIPE_LIVE
inkan edit atlas/postgres --remove PGHOST      # takes a field away
```

- An empty text clears: `--hint ""`. `--url` and `--tag` replace all that were there, and can be repeated.
- Look for a name in scripts before you rename it.

For more than one entry, use [JSON](json.md): it is one approval.

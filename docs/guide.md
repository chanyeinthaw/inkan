# Guide

## Set up

Start on a Mac or iPhone. Open Inkan there and choose New Vault. It makes your recovery phrase, or takes one you have. Write the words down on paper.

Then choose how your devices reach each other. You can also do that later, under Devices.

| | You need | Devices |
| --- | --- | --- |
| Inkan Relay | Your email | 5 |
| My Cloudflare | A Cloudflare account and an API token, which Inkan does not keep | Any number |

### Add an iPhone or Mac

Choose Add Device. On the new device, scan the code with Inkan or open the link. Both show a fingerprint. Compare the two, then approve.

### Add a computer

[Install the command line](https://inkan.satslab.xyz/#install) there. If the installer says that your shell does not look in `~/.local/bin` yet, add the line that it shows. Then choose Add Device in the app, and run the two commands with the link it shows:

```sh
inkan join LINK
inkan service install
```

The second one keeps the computer connected, also after a restart. Two devices sync while both are online.

### Add a browser

The extension needs the Mac app on the same computer. Open the extension, choose Use Inkan on This Mac and approve it.

### Bring your passwords

Export them from your old password manager, then import the file in an app or with a command:

```sh
inkan import export.csv
```

It reads exports of Bitwarden, 1Password, LastPass, Dashlane, Proton Pass, KeePass, Chrome and Safari. Delete the file afterwards, because anyone can read it.

## Use secrets

```sh
inkan find cloudflare                              # look, without approval
inkan env cloudflare/api-token -- wrangler deploy  # sets CLOUDFLARE_API_TOKEN
inkan env aws/prod -- terraform apply              # sets a variable for each value
inkan show atlas/postgres:PGUSER                   # one value of a secret
```

However many secrets a command names, you approve them once.

`inkan env` hides the secrets that it gave in what the command writes, also in base64 and as parts of addresses. For a program that needs a terminal, such as `psql`, add `--terminal`. Then nothing is hidden.

For suggestions with Tab, add `source <(inkan completion bash)` to `~/.bashrc`, or `source <(inkan completion zsh)` to `~/.zshrc` after `compinit`.

## Save and change secrets

```sh
inkan insert stripe/key --format "sk_live_ and 24 letters" < key
inkan insert atlas/postgres --env < .env  # each line is a value of one secret
inkan edit stripe/key --title "Stripe"    # titles and hints, not the value
inkan edit --json < edits.json            # many entries with one approval
inkan history stripe/key                  # older versions, for inkan rollback
inkan health                              # weak, old and reused passwords
```

Agents can add secrets without asking, up to 100 a day on one computer. Every change to one that exists asks you.

## Let an agent work

Teach your agent the commands first:

```sh
npx skills add chanyeinthaw/inkan --skill inkan
```

There are three ways to let it read.

### Once

Every read asks you. This is how it is unless you choose something else.

### Session

You approve a task once, and the agent reads what you chose until the session ends. Make a collection such as Deploy in an app or with `inkan collection add Deploy aws/prod`. Then the agent runs this in its shell:

```sh
INKAN_SESSION=$(inkan session start "Deploy Atlas" --collection Deploy) || exit 1
export INKAN_SESSION
inkan env aws/prod -- terraform plan
inkan session add cloudflare/api-token  # asks you for one more
inkan session end
```

A session is an hour long unless the agent asks for more with `--for`, such as `--for 8h` or `--for 7d`, up to 30 days. You decide, and you can approve a part, change the secrets or end the session in an app. Ending it reaches a computer when it is online.

`inkan session start` prints the path of a private file. Any process that can read the file and use Inkan on that computer can use the session. Keep it out of source control and chat.

One of a day or more survives a restart, because its key is in the file. That of a shorter one is only in memory. To prepare a computer in advance, start a session for it in the app. Then run `inkan session list` there, and `inkan session claim ID` to get its file.

### Unattended

A service reads without asking, such as a job at night. You allow it for one entry or a whole collection, on a device you name. What you add to the collection later can be read too.

Administrators of that computer can read unattended secrets. Ending access does not take back what was read, so change those secrets if you need to.

## See what was read

Activity in the apps shows which device opened what, and when. `inkan activity` shows it for one computer.

## Passkeys

The browser extension makes passkeys and signs in with them.

## Backups

```sh
inkan backup vault.backup
```

A backup is one encrypted file with everything in it. You can also save one in the apps. Keep it somewhere that is not one of your devices.

Your recovery phrase opens it. If you lose all devices, install Inkan on a new iPhone or Mac, choose Recover, and give it the backup and the phrase. The phrase alone brings nothing back, because nobody else has your vault.

You can change the phrase in an app. Your other devices get the new one by themselves, and the app shows which did not yet.

## Lose a device

Open Devices in an app and choose the one you lost. There are two ways:

- **Free its place** if the device is only gone, and you need its place at the relay. It stays in your vault and can come back.
- **Remove it from the vault** if somebody else may have it. It gets nothing anymore and cannot come back without a new link. Then change the recovery phrase, and the passwords that matter.

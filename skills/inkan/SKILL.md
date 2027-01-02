---
name: inkan
description: Use the `inkan` password manager from the command line. Use when a command needs an API key, token, password or other secret, when a secret has to be saved or changed, when a `.env` file or pasted key should be replaced, or when the user mentions Inkan.
---

# Inkan

Inkan keeps the user's secrets. Names and hints are public to you. Reading a value asks the user, who approves on their iPhone or Mac. Adding a new secret needs no approval. Changing anything does.

## Rules

- Pass secrets to commands with `inkan env`. Do not print them, and do not write them to files, chat, logs, commits or command arguments.
- Use `inkan show` only when the user asks to see a value.
- Ask for everything that a command needs at once. One `inkan env` is one approval, however many secrets it names.
- A command that waits for approval is not stuck. It waits for 10 minutes, so give it that long and tell the user what you asked for. If your tool stopped it earlier, run the same command again: a read goes on with the same request.
- If the user denies a request, stop and ask them. Do not ask again in another way.

## Find a secret

These need no approval.

```sh
inkan ls                 # every name, one on a line
inkan ls cloudflare      # those under cloudflare/
inkan find postgres      # searches names, websites, tags and hints
inkan info aws/prod      # its values, and what each looks like
```

Add `--json` to read the answer with a program. If `find` has nothing, ask the user what it is called instead of guessing.

## Run a command with a secret

```sh
inkan env cloudflare/api-token -- wrangler deploy    # sets CLOUDFLARE_API_TOKEN
```

## What else it can do

Read the file for what you need, and only that one.

| To do | Read |
| --- | --- |
| Choose variable names, pass a key as a file or on standard input, use `psql` or `ssh` | [run.md](run.md) |
| Read secrets several times in one task, with one approval | [sessions.md](sessions.md) |
| Save a secret, generate a password, change a value, rename, edit titles and hints | [save.md](save.md) |
| Save or change many entries at once | [json.md](json.md) |
| Use the trash, older versions, or settle a conflict | [history.md](history.md) |
| Keep files with an entry | [files.md](files.md) |
| Group entries, or let a computer read without asking | [access.md](access.md) |
| Look at devices, health, logs and backups, or find out who is online | [devices.md](devices.md) |
| Understand an error | [problems.md](problems.md) |

`inkan help` lists every command.

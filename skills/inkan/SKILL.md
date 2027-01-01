---
name: inkan
description: Use the `inkan` password manager from the command line. Use when a command needs an API key, token, password or other secret, when a secret has to be saved or changed, when a `.env` file or pasted key should be replaced, or when the user mentions Inkan.
---

# Inkan

Inkan keeps the user's secrets. Names and hints are public to you. Reading a value asks the user, who approves on their iPhone or Mac. Adding a new secret needs no approval.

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

## Run a command with secrets

```sh
inkan env cloudflare/api-token -- wrangler deploy
inkan env aws/prod stripe/key -- ./deploy.sh
inkan env --collection Deploy -- ./deploy.sh
```

A secret has one value or several. What the command gets:

| You write | Variables |
| --- | --- |
| `stripe/key` | `STRIPE_KEY`, from the whole name |
| `aws/prod`, which has named values | Each by its own name, such as `AWS_ACCESS_KEY_ID` |
| `aws/prod:AWS_ACCESS_KEY_ID` | Only that value |
| `TOKEN=stripe/key` | `TOKEN` |
| `--collection Deploy TOKEN=stripe/key` | All of the collection, with one renamed |

Let the command's own shell expand the variables. In `inkan env stripe/key -- curl -H "Bearer $STRIPE_KEY"`, your shell expands it first, to nothing:

```sh
inkan env stripe/key -- sh -c 'curl -H "Authorization: Bearer $STRIPE_KEY" https://api.stripe.com/v1/balance'
```

- Output shows `<hidden by inkan>` in place of a secret. The command itself got the real value.
- `--stdin` gives one value on standard input: `inkan env github/token --stdin -- gh auth login --with-token`
- An SSH key goes to the SSH agent the same way: `inkan env ssh/github --stdin -- ssh-add -t 8h -`
- `--file` sets each variable to the path of a private file that holds the value. The file is removed when the command ends. Use it for keys: `inkan env KEY=ssh/server --file -- sh -c 'ssh -i "$KEY" user@host'`
- `--terminal` is for programs that need a terminal, such as `psql`. It hides nothing, so do not use it otherwise.

## Work on a longer task

If a task reads secrets several times, ask once for a session.

```sh
INKAN_SESSION=$(inkan session start "Deploy Atlas" aws/prod cloudflare/api-token --for 2h) || exit 1
export INKAN_SESSION
inkan env aws/prod -- terraform plan
inkan env aws/prod cloudflare/api-token -- ./deploy.sh
inkan session end
```

- Name the session after the task, because the user sees the name when they approve. Ask only for what the task needs and for as long as it takes. It is one hour without `--for`, and 30 days at most.
- `--collection Deploy` adds all of a collection.
- `inkan session add NAME` asks for more in the same session. Without it, other secrets are refused while `INKAN_SESSION` is set.
- `inkan session status` shows what is in it and how long it lasts.
- Each new shell needs `INKAN_SESSION` again. It is the path of a private file, so you may pass it to subagents on this computer. Keep it out of chat and source control.
- End the session when the task is done.

## Save a secret

```sh
openssl rand -hex 32 | inkan insert atlas/signing-key --hint "Signs Atlas webhooks" --format "64 hex characters"
inkan generate atlas/admin 32                  # a new password, which is not shown
inkan insert atlas/postgres --env < .env       # several values of one secret, a NAME=value on each line
```

- Name it `service/what-it-is`, in lowercase with hyphens. Look with `inkan ls` first, because the same name changes what is there.
- Values that are used together are one secret, such as a host, user and password. Others are separate.
- Add `--hint` for what it is for and `--format` for what it looks like. Both are public, so never put a part of the value there.
- A new secret is saved at once. A change waits for approval: `inkan insert atlas/postgres:PGPASSWORD` changes or adds one value.
- After you save a `.env` file, ask before you delete it.

Names, titles, websites, tags and hints change without the value:

```sh
inkan edit stripe/key --title "Stripe" --hint "Live key of the shop"
inkan edit stripe/key --rename stripe/live     # its variable is then STRIPE_LIVE
echo '[{"name":"stripe/key","title":"Stripe"},{"name":"aws/prod","title":"AWS"}]' | inkan edit --json
```

- Change many entries with one `--json` list, because that is one approval. Each can have `name`, `rename`, `title`, `username`, `hint`, `urls` and `tags`. What you leave out stays.
- Look for a name in scripts before you rename it.

## When it does not work

| Message | What to do |
| --- | --- |
| `There is no NAME` | `inkan find` a part of the name |
| `NAME is not in this session` | `inkan session add NAME` |
| `The session is no longer in memory`, or it ended | Start a new session |
| `Two values are called X` | Rename one: `OTHER=NAME` |
| `NAME has 4 values` | Pick one, such as `NAME:PGUSER` |
| `This computer is not in a vault` | The user runs `inkan join URL` and approves it |

`inkan help` lists everything.

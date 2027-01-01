# Run a command with secrets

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

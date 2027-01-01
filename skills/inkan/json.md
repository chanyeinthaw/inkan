# Save or change many entries with JSON

Both read a list from standard input. The user approves all changes at once, and new entries need no approval.

```sh
inkan edit --json < edits.json
inkan insert --json < entries.json
```

| Key | Type | |
| --- | --- | --- |
| `name` | text | Needed. The name, title or id of the entry |
| `title`, `username`, `hint` | text | An empty text clears, but a title cannot be empty |
| `urls`, `tags` | list of texts | Replaces all that were there. An empty list clears |
| `rename` | text | The new name. Only `edit` |
| `remove` | list of texts | Names of fields to take away. Only `edit` |
| `kind` | text | `secret`, `login`, `key`, `card` or `note`. Only for a new entry with `insert` |
| `values` | object of texts | The secret values by field name. Only `insert`. A new entry needs one. `value` is the main one |

What you leave out stays as it is.

```json
[{ "name": "stripe/key", "rename": "stripe/live", "title": "Stripe", "tags": ["work"], "remove": ["OLD_KEY"] }]
```

```json
[{ "name": "aws/prod", "title": "AWS", "values": { "AWS_ACCESS_KEY_ID": "...", "AWS_SECRET_ACCESS_KEY": "..." } }]
```

- `inkan ls --json` prints the same shape without values, so you can change its output and give it to `inkan edit --json`.
- Wrong input changes nothing. The message lists every problem with its place, such as `[2].tags: expected a list of texts, found a text`. Correct them all and run it again.
- JSON for `insert` holds secrets. Pipe it from the program that makes it, and do not write it to a file or into a command line.

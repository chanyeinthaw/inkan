# Files of an entry

```sh
inkan file list server/tls
inkan file add server/tls ./cert.pem
inkan file get server/tls:cert.pem --out /run/user/1000/cert.pem
inkan file rm server/tls:cert.pem
```

- `list` needs no approval. The others ask the user.
- `get` writes a file that only this user can read, and never over one that exists. Without `--out` it goes into the current folder. Remove it when you are done, and keep it out of source control.
- A file can be up to 25 MB.
- For a key or certificate that a command reads once, a secret with `inkan env --file` is better, because nothing stays behind. See [run](run.md).

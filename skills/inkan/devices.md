# This computer, other devices and the server

```sh
inkan status                       # which vault this is, and whether it is in sync
inkan devices                      # all devices, with the primary and standbys
inkan activity [NAME]              # what this computer opened
inkan logs server --lines 50       # also cli and keeper. Without secrets
inkan health                       # weak, old and reused passwords, by name. Asks the user
inkan backup FILE                  # encrypted. The recovery phrase opens it
```

These ask the user, with a warning. Run them only when the user asked for exactly that:

```sh
inkan device remove "Old laptop"
inkan standby add silicon          # keeps a copy, and can become the primary
inkan standby remove silicon
inkan primary set silicon
```

These go through the primary. If it is lost, the user chooses a new one in the app.

The user does these in the iPhone or Mac app: approve, let a device in, see the recovery phrase, restore a backup into a vault, and see what other devices opened.

To add a computer, the user runs `inkan join URL` on it and approves it. `inkan help` has the commands for a server, its tunnel and its service.

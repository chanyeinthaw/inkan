# This computer, other devices and the server

```sh
inkan status                       # which vault this is, and whether it is in sync
inkan devices                      # all devices, with the meeting points
inkan activity [NAME]              # what this computer opened
inkan logs server --lines 50       # also cli and keeper. Without secrets
inkan health                       # weak, old and reused passwords, by name. Asks the user
inkan backup FILE                  # encrypted. The recovery phrase opens it
```

These ask the user, with a warning. Run them only when the user asked for exactly that:

```sh
inkan device remove "Old laptop"
inkan point add silicon            # devices sync and ask through it too
inkan point remove silicon
inkan point first silicon          # devices try it before the others
```

A meeting point is a computer that devices sync and ask through. One that can be reached is enough.

The user does these in the iPhone or Mac app: approve, let a device in, change the recovery phrase, restore a backup into a vault, and see what other devices opened.

To add a computer, the user runs `inkan join URL` on it and approves it. `inkan help` has the commands for a server, its tunnel (Tailscale or Cloudflare) and its service.

# This computer and other devices

```sh
inkan status                       # who is online, and what only this computer has
inkan sync                         # takes and sends changes now
inkan devices                      # all devices of the vault
inkan activity [NAME]              # what this computer opened
inkan logs daemon --lines 50       # also cli. Without secrets
inkan health                       # weak, old and reused passwords, by name. Asks the user
inkan backup FILE                  # encrypted. The recovery phrase opens it
```

This asks the user, with a warning. Run it only when the user asked for exactly that:

```sh
inkan device remove "Old laptop"
```

Devices sync and answer requests while both are online. `inkan status` says who is. `inkan service install` keeps this computer online all the time.

The user does these in the iPhone or Mac app: approve, let a device in, choose the relay, change the recovery phrase, and see what other devices opened.

To add a computer, the user chooses Devices, Add Device in the app and runs `inkan join LINK` on the computer.

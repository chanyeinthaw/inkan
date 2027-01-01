# Trash and older versions

```sh
inkan rm demo/old demo/older            # into the trash
inkan trash                             # what is in it
inkan trash restore demo/old
inkan trash erase demo/older            # for good, on every device
inkan history stripe/key                # versions of its fields, without the values
inkan history stripe/key:value
inkan rollback stripe/key:value 3f9a1c  # the start of a version's id is enough
```

- All but `trash` and `history` ask the user. One command is one approval, however many entries it names.
- Erase only when the user asked for exactly that. It cannot be undone.
- A field marked `conflict` was changed on two devices at once. Ask the user which version is right, then `inkan rollback` to it.
- If a name was taken since, rename the other entry before you restore.

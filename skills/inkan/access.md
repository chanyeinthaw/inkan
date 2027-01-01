# Collections and reading without approval

A collection is a group of entries. Unattended access lets a computer read an entry, or a whole collection, without asking.

```sh
inkan collection                              # all, and who reads them without asking
inkan collection show Deploy
inkan collection add Deploy aws/prod stripe/key
inkan collection remove Deploy stripe/key
inkan collection rm Deploy                    # its entries stay

inkan unattended                              # what computers read without asking
inkan unattended allow backup/key --device silicon
inkan unattended allow --collection Deploy
inkan unattended end backup/key --device silicon
```

- Every change asks the user, with a warning.
- Without `--device` it is this computer.
- Suggest unattended access only for jobs that run when nobody is there. For your own work, use a [session](sessions.md).
- What is added to a collection later can be read by its unattended computers too. Look with `inkan collection` before you add to one.
- Ending access does not take back values that were read. Suggest new values if that matters.

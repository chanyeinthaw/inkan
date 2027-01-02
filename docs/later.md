# Later

What is worth doing, but not yet, and when it is.

## Keep the state between actions

**When:** someone has a vault with thousands of entries.

Nothing but the log is stored. Every command and every call of an app reads all of it and folds it into the state again (`vault.load`). That takes longer with each item, also with changes to old entries. Measured on silicon in January 2027, each entry with a login's fields:

| Entries | One action | `inkan find` | Database |
| --- | --- | --- | --- |
| 100 | 1 to 3 ms | 22 ms | 1 MB |
| 1,000 | 13 ms | 146 ms | 8 MB |
| 4,000 | 80 to 100 ms | 558 ms | 33 MB |

An app's refresh is several actions: `status`, `entries` and `devices`. `inkan find` here includes a sync with a server on the same computer.

**How:** store the folded state beside the log with the place of the last item in it, and apply only the items after that. Apps could also keep it in memory between calls.

**Careful:**

- A wrong state shows wrong data, and nobody would notice. It has to be made again from the log when it does not fit, such as after a new version of Inkan, a changed `log id`, or items that were removed.
- The state is the same in whichever order items came, and the simulation checks that. It should then also compare the stored state with a fold of the whole log after every move.
- It holds what the log holds, so it is encrypted to the same degree and needs no other protection.

## One device that keeps what a removed approver signed

**When:** it happens to someone, or the simulation finds it with more than the "Update Inkan" hint at stake.

`SIM_NAME=devices SIM_SEED=7410237128 SIM_STEPS=40 scripts/sim.sh` at `597c13f` ends with "all devices show the same". It is rare: about one in some thousand runs.

1. An approver makes its own key (`own`) and syncs only with a meeting point that the owner has just removed.
2. A device that does not approve gets the key there, and what the approver signed with it.
3. The approver is removed too, and the other meeting points never saw the key.

They refuse it, because an approver that was removed could make a new key at any time. What it signed fails with it. The device that has both keeps them (`State.drop_strays` leaves out `own`), so it alone goes by them.

**Careful:** neither rule can simply go. To take the key would let a stolen approver that was removed act as the owner. To have the device drop it because a meeting point says so would let a hacked one make devices forget what the owner signed, such as a removal. Until then, removing that device and adding it again solves it.

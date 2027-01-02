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

An app's refresh is several actions: `status`, `entries` and `devices`. `inkan find` here includes a sync with a program on the same computer.

**How:** keep the state in memory in the programs that go on running, the apps and the daemon, with the log's id and the place of the last item in it. `vault.load` then applies only the items after that, and folds all of the log again when the id changed or an item went. Peers keep a state already, but fold all of it again after each change. A command starts anew each time, and could ask the daemon.

**Careful:**

- A wrong state shows wrong data, and nobody would notice. `State.settles` puts another item in place of one with the same id, and `Restore` can come before what it brings back: both need the whole log.
- The state is the same in whichever order items came, and the simulation checks that. It should then also compare the kept state with a fold of the whole log after every move.
- A state on disk would hold all but the signatures, and has to be written again after each change. So it gains less, and it gets old with a new version of Inkan.

## One device that keeps what a removed approver signed

**When:** it happens to someone, or the simulation finds it with more than the "Update Inkan" hint at stake.

It is rare: about one in some thousand runs of `SIM_NAME=peers scripts/sim.sh`.

1. An approver makes its own key (`own`) and reaches only one device, which does not approve.
2. That device gets the key, and what the approver signed with it.
3. The approver is removed, and the others never saw the key.

They refuse it, because an approver that was removed could make a new key at any time. What it signed fails with it. The device that has both keeps them (`State.drop_strays` leaves out `own`), so it alone goes by them.

**Careful:** neither rule can simply go. To take the key would let a stolen approver that was removed act as the owner. To have the device drop it because another one says so would let a hacked one make devices forget what the owner signed, such as a removal. Until then, removing that device and adding it again solves it.

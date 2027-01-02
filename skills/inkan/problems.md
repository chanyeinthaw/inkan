# When it does not work

| Message | What to do |
| --- | --- |
| `There is no NAME` | `inkan find` a part of the name |
| `NAME is not in this session` | `inkan session add NAME` |
| `The session is no longer in memory`, or it ended | Start a new session |
| `Two values are called X` | Rename one: `OTHER=NAME` |
| `NAME has 4 values` | Pick one, such as `NAME:PGUSER` |
| `N entries are called NAME` | Use the id that the message shows |
| `The JSON has N problems` | Correct all that it lists. Nothing was changed. See [json](json.md) |
| `NAME is taken` | Choose another name |
| `Denied by …` | Stop and ask the user |
| `Nobody answered in 10 minutes` | Ask the user whether to try again |
| `None of them is online` | Ask the user to open Inkan on the Mac or iPhone. The request waits for it |
| `This computer is not in a vault` | The user chooses Devices, Add Device in the app and runs `inkan join LINK` here |

# Ask once for a longer task

If a task reads secrets several times, ask once for a session.

```sh
INKAN_SESSION=$(inkan session start "Deploy Atlas" aws/prod cloudflare/api-token --for 2h) || exit 1
export INKAN_SESSION
inkan env aws/prod -- terraform plan
inkan env aws/prod cloudflare/api-token -- ./deploy.sh
inkan session end
```

- Name the session after the task, because the user sees the name when they approve. Ask only for what the task needs and for as long as it takes. It is one hour without `--for`, and 30 days at most.
- `--collection Deploy` adds all of a collection.
- `inkan session add NAME` asks for more in the same session. Without it, other secrets are refused while `INKAN_SESSION` is set.
- `inkan session extend --for 2h` asks to make it end 2 hours from now.
- `inkan session status` shows what is in it and how long it lasts.
- Each new shell needs `INKAN_SESSION` again. It is the path of a private file, so you may pass it to subagents on this computer. Keep it out of chat and source control.
- End the session when the task is done.

The user can also start a session for this computer in the app. `inkan session list` shows its id, and `inkan session claim ID` prints the path for `INKAN_SESSION`.

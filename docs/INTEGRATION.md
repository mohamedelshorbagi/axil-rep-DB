# Integration — axil-rep-DB

## How this repo connects to the others
Consumed only by axil-rep-BE. A BE task that needs a schema change depends on the matching DB task being merged to dev first. No client app connects to the database. Each company deployment runs the same migrations against its own database.

Related repositories: axil-rep-BE (only consumer).

## Rules
- Contracts are owned by the producing repo (DB owns schema, BE owns the API). A consumer task starts only after the producing task is merged to `dev`.
- Cross-repo work is split into one Plane task per repo (each with its own branch and PR). Never edit another repository as part of an ordinary task.
- Breaking a contract requires coordinated tasks in every affected repo before merge; note the order in the task descriptions.
- Per-company deployment: connection addresses, credentials and branding come from environment/configuration, never from source.

## Typical task dependency direction
DB schema task, then BE service task, then FE / Mobile / Mobile-ph screens.

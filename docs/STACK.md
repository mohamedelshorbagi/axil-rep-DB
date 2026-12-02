# Stack — axil-rep-DB

Status date: 2026-12-02. The repository is empty: nothing is installed or verified yet. No version below may be assumed.

## Approved baseline
PostgreSQL. The PostgreSQL version, migration tool, naming of the migration folder and seed tooling are NOT yet approved.

## Technology table
| Item | Choice | Version / status |
|---|---|---|
| Database engine | PostgreSQL | version TBD (Phase 2) |
| Migration tool | not selected | needs approval |
| Seed tooling | not selected | needs approval |
| Schema test tooling | not selected | needs approval |

## Rules
- "TBD" or "needs approval" means NOT approved: do not install, import or reference it.
- Versions are recorded here only after being verified from the actual project files (lock files, SDK/tool output). Never copy a version from memory.
- Every new dependency needs a Plane task or an explicit approval, an entry in this file, and a stated reason.
- Approved dependencies: none yet (the repository has no commits beyond the initial setup).

## Decisions still open (Phase 2 technology selection)
Versions, libraries, test tooling, CI, hosting and auth approach. Hosting on GCP was mentioned in earlier discussion but has not been approved.

## Verification commands
Commands depend on the migration tool, which is not yet approved. Record the real migrate/rollback/test commands here when it is chosen; never claim a migration ran without running it against a real PostgreSQL instance.

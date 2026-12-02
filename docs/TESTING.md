# Testing — axil-rep-DB

## Required for this repository
apply all migrations to an empty database, apply them on top of the previous release, run constraint tests (negative stock rejected, duplicate client id rejected, invalid status rejected), and verify seed scripts are idempotent.

## Commands
Commands depend on the migration tool, which is not yet approved. Record the real migrate/rollback/test commands here when it is chosen; never claim a migration ran without running it against a real PostgreSQL instance.

## Rules
- Run the relevant checks before every commit; record real results in the PR and in PROGRESS.md.
- Never write "passed" for a check that was not executed; say "not run" and why. While the project is not scaffolded, there is nothing to run and that must be stated.
- Tests accompany behaviour: every acceptance criterion in the Plane task needs at least one test or an explicit manual verification note.
- Business rules from CLAUDE.md (price order, special discount, points, stock, GPS thresholds) must have tests where this repo implements them.
- Re-run tests after resolving merge conflicts.
- Bugs get a regression test.

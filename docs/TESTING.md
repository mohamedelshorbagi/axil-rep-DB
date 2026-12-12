# Testing — axil-rep-DB

## Required for this repository
apply all migrations to an empty database, apply them on top of the previous release, run constraint tests (negative stock rejected, duplicate client id rejected, invalid status rejected), and verify seed scripts are idempotent.

## Commands
- Full local run (throwaway PostgreSQL, applies every `migrations/V*.sql` to an empty database, runs every `seed/R__*.sql` twice and checks nothing changed, then runs the SQL constraint tests in `tests/`): `PGBIN=/usr/lib/postgresql/<major>/bin tests/run_tests.sh`. It must run as a non-root user because `initdb` refuses root. The throwaway server listens on 127.0.0.1 only and is created as UTF-8, so the same script runs on Linux and on Windows (Git Bash, for example `PGBIN="/c/Program Files/PostgreSQL/18/bin" bash tests/run_tests.sh`).
- Developer's local database: `PGPASSWORD=<local postgres password> provision/local_db.sh` drops and rebuilds `axilrep` on localhost and gives the backend's development login read and write rights only.
- Flyway itself (settings in `flyway.conf`, connection from `FLYWAY_URL`, `FLYWAY_USER`, `FLYWAY_PASSWORD`): `flyway migrate` (Flyway 13.14.0, pinned in `provision/Dockerfile`; the runner image is the usual way, see docs/UPGRADE.md). Migrations are forward-only; there is no undo.
- Each `tests/*_test.sql` file uses a helper that accepts only constraint violations and our own raised errors as a pass, so a typo cannot pass as a rule.

## Rules
- Run the relevant checks before every commit; record real results in the PR and in PROGRESS.md.
- Never write "passed" for a check that was not executed; say "not run" and why. While the project is not scaffolded, there is nothing to run and that must be stated.
- Tests accompany behaviour: every acceptance criterion in the Plane task needs at least one test or an explicit manual verification note.
- Business rules from CLAUDE.md (price order, special discount, points, stock, GPS thresholds) must have tests where this repo implements them.
- Re-run tests after resolving merge conflicts.
- Bugs get a regression test.

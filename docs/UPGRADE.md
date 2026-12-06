# Setting up and upgrading a company database

One database per company; every database is built from the same migrations.

## New company (empty database to ready)
1. Create an empty PostgreSQL database and a user that owns it.
2. Make the first administrator's password hash with the BE's password hasher (never pass a plain password).
3. Run the runner (container or `provision/run.sh`) with `FLYWAY_URL`, `FLYWAY_USER`, `FLYWAY_PASSWORD`, `ADMIN_EMAIL`, `ADMIN_NAME`, `ADMIN_PASSWORD_HASH` and, if wanted, `COMPANY_NAME` and `DEFAULT_LOCALE`.
   It applies every migration, applies the seed (roles, permissions, default settings and modules) and creates the administrator while the database has no user.
4. A company that brings existing pharmacy or doctor codes sets the sequences past its highest code before the first record is created:
   `SELECT setval('pharmacy_code_seq', <highest number>);` and `SELECT setval('doctor_code_seq', <highest number>);`.

## Upgrade
Run the same runner of the newer version. Flyway applies only the migrations the database has not seen, and the repeatable seed files again (they never overwrite values an administrator edited). Migrations are forward-only: take a backup first; there is no downgrade.

## Rules
- Never edit a migration that has been applied anywhere; add a new one.
- Run `tests/run_tests.sh` (PostgreSQL 18 is the target) before releasing a new migration.

## Not yet verified
The runner image has not been built and `flyway migrate` has not been run against PostgreSQL 18 (no container runtime, Flyway or PostgreSQL 18 on the machine that wrote it).

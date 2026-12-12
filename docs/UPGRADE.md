# Setting up and upgrading a company database

One database per company; every database is built from the same migrations.

## New company (empty database to ready)
1. Create an empty PostgreSQL database and a user that owns it.
2. Make the first administrator's password hash with the BE's password hasher (never pass a plain password).
3. Build the runner image once per release: `docker build -f provision/Dockerfile -t axil-rep-db:<release> .` (Flyway 13.14.0 is pinned in the Dockerfile).
   Run it (or `provision/run.sh` where flyway and psql are installed), for example
   `docker run --rm -e FLYWAY_URL=jdbc:postgresql://<host>:5432/<db> -e FLYWAY_USER=... -e FLYWAY_PASSWORD=... -e ADMIN_EMAIL=... -e ADMIN_NAME=... -e ADMIN_PASSWORD_HASH=... axil-rep-db:<release>`, with `FLYWAY_URL`, `FLYWAY_USER`, `FLYWAY_PASSWORD`, `ADMIN_EMAIL`, `ADMIN_NAME`, `ADMIN_PASSWORD_HASH` and, if wanted, `COMPANY_NAME` and `DEFAULT_LOCALE`.
   It applies every migration, applies the seed (roles, permissions, default settings and modules) and creates the administrator while the database has no user.
4. A company that brings existing pharmacy or doctor codes sets the sequences past its highest code before the first record is created:
   `SELECT setval('pharmacy_code_seq', <highest number>);` and `SELECT setval('doctor_code_seq', <highest number>);`.

## Upgrade
Run the same runner of the newer version. Flyway applies only the migrations the database has not seen, and the repeatable seed files again (they never overwrite values an administrator edited). Migrations are forward-only: take a backup first; there is no downgrade.

## Rules
- Never edit a migration that has been applied anywhere; add a new one.
- Run `tests/run_tests.sh` (PostgreSQL 18 is the target) before releasing a new migration.

## Verified
On 2026-12-12 the runner image (Flyway OSS 13.14.0) took an empty PostgreSQL 18.7 database (official `postgres:18.7` container) to ready in one command: 27 migrations and 9 seed files applied, the administrator created, company name and language set; the counts match `tests/run_tests.sh` (11 roles, 49 permissions, 142 grants, 13 settings). Running it again applied nothing and created no second administrator. The backend then signed the administrator in and `/me` returned the admin role with all 49 permissions. The image's psql client is 16.16; it is only used for the provisioning SQL, which ran without problems against 18.7.

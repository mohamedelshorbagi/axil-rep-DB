# Stack — axil-rep-DB

Status date: 2026-12-02. The repository has no code yet, so nothing below has been installed or run.

## Technology table
| Item | Choice | Version / status |
|---|---|---|
| Database engine | PostgreSQL | 18 (18.7 was the newest 18.x on 12 Nov 2026, verified). 19 was released 19 Nov 2026 and is deliberately not used yet |
| Migration tool | Flyway (plain SQL, forward-only) | decided (D1); Flyway 13.14.0 (official image `flyway/flyway:13.14.0`, released 2026-12-10), approved by the owner 2026-12-12; pinned in `provision/Dockerfile` |
| Naming | lower_snake_case tables and columns | decided (defaults accepted 2026-12-03) |
| Schema tests | SQL tests run in CI against a throwaway PostgreSQL 18 | decided (defaults accepted 2026-12-03) |
| CI | GitHub Actions: apply migrations to an empty database, then on top of the previous release | deferred by the owner; GitHub CI comes later |

Upgrading to PostgreSQL 19 is a separate decision to take after the hosting environments of the first customers are known.

## Decisions approved by the project owner (2026-12-02)
| # | Decision | Applies to |
|---|---|---|
| D1 | The SQL in axil-rep-DB is the single source of truth for the schema; migrations are plain SQL run by Flyway. The BE uses EF Core only to map and query tables and has NO EF migrations. | DB, BE |
| D2 | Each company deploys into its own cloud or on-premises. We ship container images and a deployment guide; nothing is tied to one cloud vendor. | all |
| D3 | Auth is ASP.NET Core Identity with JWT access tokens and rotating refresh tokens. Roles and scopes travel as claims. Pharmacies sign in by phone number; the first password is set through an SMS link. | BE, FE, Mobile, Mobile-ph |
| D4 | SMS goes through an ISmsSender interface; provider and credentials are per-company configuration. One real adapter plus a log-only development stub. The first provider is NOT chosen yet. | BE |
| D5 | Maps use Google Maps with an API key supplied per company in configuration. | FE, Mobile, Mobile-ph |
| D6 | Flutter apps use Bloc for state, Drift (SQLite) for local storage and FCM for push. | Mobile, Mobile-ph |
| D7 | The Angular apps use PrimeNG. English and Arabic with RTL are required. | FE |

## Defaults accepted
On 2026-12-03 the project owner accepted every item Claude had proposed. GitHub CI is deferred: no workflow files are added until the owner asks. Still open: the first SMS provider, the background job library (BE), and exact package versions, which the scaffold task pins.

## Version policy
- "Verified" means checked against the package registry or the vendor's support page on 2026-12-02.
- NuGet and pub.dev could not be reached from the session that wrote this file, so those package versions are NOT recorded here. The scaffold task must read the exact versions from the package manager, record them in this file, and have them confirmed in its PR.
- Never copy a version from memory.

## Verification commands
`PGBIN=/usr/lib/postgresql/<major>/bin tests/run_tests.sh` (see docs/TESTING.md). First run on 2026-12-03 used PostgreSQL 16.15 because it was the only server installed on the machine; the target is PostgreSQL 18, so the suite must still be run once against 18. Flyway was not installed on that machine, so `flyway migrate` has not been run yet either. Never claim a check passed unless it was run.

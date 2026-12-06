#!/usr/bin/env bash
# One command from an empty database to a ready company: migrate, seed, then create the first administrator.
# Used as the entrypoint of the migration runner image (see provision/Dockerfile) and works on its own where flyway and psql are installed.
#
# Required environment:
#   FLYWAY_URL            jdbc:postgresql://host:5432/dbname
#   FLYWAY_USER, FLYWAY_PASSWORD
#   ADMIN_EMAIL, ADMIN_NAME, ADMIN_PASSWORD_HASH   the first administrator (the hash comes from the BE's password hasher; a plain password is never accepted)
# Optional: COMPANY_NAME, DEFAULT_LOCALE (en or ar), PSQL_URL (default: derived from FLYWAY_URL)
set -euo pipefail

: "${FLYWAY_URL:?FLYWAY_URL is required}"
: "${FLYWAY_USER:?FLYWAY_USER is required}"
: "${FLYWAY_PASSWORD:?FLYWAY_PASSWORD is required}"
: "${ADMIN_EMAIL:?ADMIN_EMAIL is required}"
: "${ADMIN_NAME:?ADMIN_NAME is required}"
: "${ADMIN_PASSWORD_HASH:?ADMIN_PASSWORD_HASH is required (hash, not a password)}"

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${AXIL_DB_ROOT:-$(cd "$HERE/.." && pwd)}"

# jdbc:postgresql://host:port/db  ->  postgresql://user:password@host:port/db for psql
PSQL_URL="${PSQL_URL:-postgresql://${FLYWAY_USER}:${FLYWAY_PASSWORD}@${FLYWAY_URL#jdbc:postgresql://}}"

echo "== migrate and seed"
flyway -configFiles="$ROOT/flyway.conf" -locations="filesystem:$ROOT/migrations,filesystem:$ROOT/seed" migrate

echo "== first administrator and company settings"
psql "$PSQL_URL" -v ON_ERROR_STOP=1 -q \
  -v admin_email="$ADMIN_EMAIL" -v admin_name="$ADMIN_NAME" -v admin_password_hash="$ADMIN_PASSWORD_HASH" \
  -v company_name="${COMPANY_NAME:-}" -v default_locale="${DEFAULT_LOCALE:-}" \
  -f "$ROOT/provision/provision_company.sql"

echo "== ready"

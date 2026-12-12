#!/usr/bin/env bash
# DEVELOPERS ONLY: drops and rebuilds the local database `axilrep` from the migrations and the seed. Everything in it is lost.
# The login `axilrep` and its password are the ones in axil-rep-BE src/Api/appsettings.Development.json; never use them on a server.
# The tables belong to postgres; the app login may only read and write data (no schema changes), as on a server.
# Usage: PGPASSWORD=<the local postgres password> provision/local_db.sh
set -euo pipefail
cd "$(dirname "$0")/.."
PGBIN="${PGBIN:-/c/Program Files/PostgreSQL/18/bin}"
export PGCLIENTENCODING=UTF8 PGOPTIONS='-c client_min_messages=warning'
unset PGHOST PGHOSTADDR PGPORT PGSERVICE PGDATABASE PGUSER # always this machine, whatever the environment says
PSQL=("$PGBIN/psql" -X -q -h localhost -p 5432 -U postgres -v ON_ERROR_STOP=1)

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS axilrep WITH (FORCE)" \
  -c "DO \$\$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'axilrep') THEN CREATE ROLE axilrep LOGIN PASSWORD 'axilrep-dev-only'; END IF; END \$\$" \
  -c "CREATE DATABASE axilrep ENCODING 'UTF8' TEMPLATE template0"
for f in migrations/V*.sql seed/R__*.sql; do "${PSQL[@]}" -d axilrep -1 -f "$f" >/dev/null; done
"${PSQL[@]}" -d axilrep \
  -c "REVOKE CREATE ON SCHEMA public FROM PUBLIC" \
  -c "GRANT CONNECT ON DATABASE axilrep TO axilrep" \
  -c "GRANT USAGE ON SCHEMA public TO axilrep" \
  -c "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO axilrep" \
  -c "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO axilrep" \
  -c "GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO axilrep"
echo "local database axilrep is ready: $("${PSQL[@]}" -d axilrep -At -c "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE'") tables"

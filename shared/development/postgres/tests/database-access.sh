#!/usr/bin/env bash
set -euo pipefail
[[ "$PGHOST" == "127.0.0.1" && "$PGUSER" == "postgres" && "$PGDATABASE" == "postgres" ]]

psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE marketplace_app LOGIN PASSWORD 'synthetic-acl-only';
CREATE ROLE openfga LOGIN PASSWORD 'synthetic-acl-only';
CREATE ROLE future_product LOGIN PASSWORD 'synthetic-acl-only';
CREATE ROLE audit_reader LOGIN PASSWORD 'synthetic-acl-only';
CREATE DATABASE mark8ly_marketplace_api OWNER postgres;
CREATE DATABASE openfga OWNER openfga;
REVOKE ALL ON DATABASE openfga FROM PUBLIC;
GRANT CONNECT ON DATABASE mark8ly_marketplace_api TO audit_reader;
SQL

script="$(dirname "$0")/../business-database-access.sql"
psql -X -v ON_ERROR_STOP=1 -f "$script"
psql -X -v ON_ERROR_STOP=1 -f "$script"

psql -X -v ON_ERROR_STOP=1 <<'SQL'
DO $$ BEGIN
  IF has_database_privilege('openfga','mark8ly_marketplace_api','CONNECT') OR
     has_database_privilege('future_product','mark8ly_marketplace_api','CONNECT') THEN
    RAISE EXCEPTION 'Cross-product database connections must be denied';
  END IF;
  IF NOT has_database_privilege('marketplace_app','mark8ly_marketplace_api','CONNECT') OR
     NOT has_database_privilege('marketplace_app','mark8ly_marketplace_api','TEMPORARY') OR
     NOT has_database_privilege('audit_reader','mark8ly_marketplace_api','CONNECT') OR
     NOT has_database_privilege('openfga','openfga','CONNECT') THEN
    RAISE EXCEPTION 'Legitimate product and explicit operator grants must be retained';
  END IF;
END $$;
SQL

PGPASSWORD=synthetic-acl-only psql -X -v ON_ERROR_STOP=1 -U marketplace_app -d mark8ly_marketplace_api -c 'CREATE TEMP TABLE connection_receipt(id integer)'
PGPASSWORD=synthetic-acl-only psql -X -v ON_ERROR_STOP=1 -U openfga -d openfga -c 'SELECT 1'
for role in openfga future_product; do
  if error=$(PGPASSWORD=synthetic-acl-only psql -X -U "$role" -d mark8ly_marketplace_api -c 'SELECT 1' 2>&1); then
    printf '%s\n' 'Unexpected cross-product connection success' >&2
    exit 1
  fi
  [[ "$error" == *"permission denied for database"* ]]
done
printf '%s\n' 'Database access isolation, replay, explicit grants and actual connection denials passed.'

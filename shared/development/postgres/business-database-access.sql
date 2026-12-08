BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='15s';

DO $$ BEGIN
  IF current_database()<>'postgres' OR current_user<>'postgres' OR
     NOT EXISTS (SELECT 1 FROM pg_database WHERE datname='mark8ly_marketplace_api' AND pg_get_userbyid(datdba)='postgres') OR
     NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='marketplace_app' AND rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolbypassrls) OR
     NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='openfga' AND rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolbypassrls) THEN
    RAISE EXCEPTION 'Shared development database ownership or role preconditions changed';
  END IF;
END $$;

GRANT CONNECT,TEMPORARY ON DATABASE mark8ly_marketplace_api TO marketplace_app;
REVOKE CONNECT,TEMPORARY ON DATABASE mark8ly_marketplace_api FROM PUBLIC;
REVOKE CONNECT,TEMPORARY ON DATABASE mark8ly_marketplace_api FROM openfga;

DO $$ BEGIN
  IF NOT has_database_privilege('marketplace_app','mark8ly_marketplace_api','CONNECT') OR
     NOT has_database_privilege('marketplace_app','mark8ly_marketplace_api','TEMPORARY') OR
     has_database_privilege('openfga','mark8ly_marketplace_api','CONNECT') OR
     has_database_privilege('marketplace_app','openfga','CONNECT') OR
     NOT has_database_privilege('openfga','openfga','CONNECT') THEN
    RAISE EXCEPTION 'Shared development product isolation could not be verified';
  END IF;
END $$;
COMMIT;

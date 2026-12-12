\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;

DO $$ BEGIN
  IF (SELECT count(*) FROM company_setting) <> 13 THEN RAISE EXCEPTION 'FAIL expected 13 default settings'; END IF;
  IF (SELECT count(*) FROM app_module) <> 14 THEN RAISE EXCEPTION 'FAIL expected 14 modules'; END IF;
  RAISE NOTICE 'PASS defaults seeded (11 settings, 14 modules)';
END $$;
-- editing must survive a re-seed
UPDATE company_setting SET value = '"Acme Pharma"' WHERE key = 'branding.company_name';
UPDATE app_module SET enabled = false WHERE code = 'marketing';
\i seed/R__company_defaults.sql
DO $$ BEGIN
  IF (SELECT value FROM company_setting WHERE key = 'branding.company_name') <> '"Acme Pharma"' THEN RAISE EXCEPTION 'FAIL re-seed overwrote an edited setting'; END IF;
  IF (SELECT enabled FROM app_module WHERE code = 'marketing') THEN RAISE EXCEPTION 'FAIL re-seed re-enabled a disabled module'; END IF;
  RAISE NOTICE 'PASS re-seed keeps edits';
END $$;
SELECT pg_temp.expect_fail($$INSERT INTO company_setting (key, value) VALUES ('BadKey', '1')$$, 'setting key format enforced');
SELECT pg_temp.expect_fail($$INSERT INTO company_setting (key, value) VALUES ('nodot', '1')$$, 'setting key needs a group');
SELECT pg_temp.expect_fail($$INSERT INTO company_setting (key, value) VALUES ('branding.company_name', '1')$$, 'duplicate setting rejected');
SELECT pg_temp.expect_fail($$INSERT INTO app_module (code, name_en, name_ar) VALUES ('Bad Code', 'x', 'x')$$, 'module code format enforced');
DO $$ DECLARE t1 timestamptz; t2 timestamptz; BEGIN
  SELECT updated_at INTO t1 FROM company_setting WHERE key = 'locale.default';
  PERFORM pg_sleep(0.01);
  UPDATE company_setting SET value = '"ar"' WHERE key = 'locale.default';
  SELECT updated_at INTO t2 FROM company_setting WHERE key = 'locale.default';
  IF t2 <= t1 THEN RAISE EXCEPTION 'FAIL updated_at did not move'; END IF;
  RAISE NOTICE 'PASS setting updated_at moves';
END $$;

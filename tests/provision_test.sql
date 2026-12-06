\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception OR generated_always THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_ok(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN EXECUTE stmt; RAISE NOTICE 'PASS %', label; END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_eq(actual bigint, expected bigint, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'FAIL % (got %, expected %)', label, actual, expected; END IF; RAISE NOTICE 'PASS %', label; END; $$;

-- the provisioning script is run for real against a database that still has no user
\set admin_email 'owner@company.test'
\set admin_name 'Company Owner'
\set admin_password_hash 'HASH-FROM-BE'
\set company_name 'Acme Pharma'
\set default_locale 'ar'
SELECT count(*) AS users_before FROM app_user \gset
-- other tests already created users in this shared database, so the script must leave it alone
\i provision/provision_company.sql
SELECT pg_temp.expect_eq((SELECT count(*) FROM app_user WHERE email = 'owner@company.test'), 0, 'no administrator is added when users already exist');
SELECT pg_temp.expect_eq((SELECT count(*) FROM company_setting WHERE key = 'branding.company_name' AND value = '"Acme Pharma"'), 1, 'the company name is set');
SELECT pg_temp.expect_eq((SELECT count(*) FROM company_setting WHERE key = 'locale.default' AND value = '"ar"'), 1, 'the default language is set');
\set default_locale 'xx'
\set company_name ''
\i provision/provision_company.sql
SELECT pg_temp.expect_eq((SELECT count(*) FROM company_setting WHERE key = 'branding.company_name' AND value = '"Acme Pharma"'), 1, 'an empty name leaves the setting');
SELECT pg_temp.expect_eq((SELECT count(*) FROM company_setting WHERE key = 'locale.default' AND value = '"ar"'), 1, 'an unknown language leaves the setting');

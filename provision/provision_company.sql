-- Per-company provisioning, run once by provision/run.sh after the migrations and the seed: the first administrator and the company's own settings.
-- It is safe to run again: it creates the administrator only while no user exists, and company settings are updated only when a value is given.
-- psql variables (all passed with -v): admin_email, admin_name, admin_password_hash (made by the BE's password hasher, never a plain password),
-- company_name (may be empty), default_locale (en or ar; may be empty).

\set ON_ERROR_STOP on

BEGIN;

-- the first administrator, only when the database has no user yet
WITH first_admin AS (
    INSERT INTO app_user (full_name, email, password_hash, must_set_password)
    SELECT :'admin_name', :'admin_email', :'admin_password_hash', false
    WHERE NOT EXISTS (SELECT 1 FROM app_user)
    RETURNING id
)
INSERT INTO user_role (user_id, role_id)
SELECT f.id, r.id FROM first_admin f CROSS JOIN role r WHERE r.code = 'admin';

-- company name and default language, when given
UPDATE company_setting SET value = to_jsonb(:'company_name'::text) WHERE key = 'branding.company_name' AND :'company_name' <> '';
UPDATE company_setting SET value = to_jsonb(:'default_locale'::text) WHERE key = 'locale.default' AND :'default_locale' IN ('en', 'ar');

COMMIT;

SELECT 'users: ' || count(*) AS provisioned FROM app_user;

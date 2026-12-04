-- AXILR-101 per-company settings and module flags. One database per company, so no company id column.
-- Forward-only. Values are edited by admins; defaults come from seed/R__company_defaults.sql (never overwrites edits).

CREATE TABLE company_setting (
    key          text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
    value        jsonb NOT NULL,
    description  text NOT NULL DEFAULT '',
    updated_by   uuid REFERENCES app_user (id) ON DELETE SET NULL,
    updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER company_setting_updated_at BEFORE UPDATE ON company_setting
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE app_module (
    code        text PRIMARY KEY CHECK (code ~ '^[a-z][a-z_]*$'),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    enabled     boolean NOT NULL DEFAULT true,
    sort_order  integer NOT NULL DEFAULT 0,
    updated_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER app_module_updated_at BEFORE UPDATE ON app_module
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

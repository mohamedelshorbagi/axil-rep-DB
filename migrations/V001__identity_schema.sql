-- AXILR-41 identity schema: users, roles, permissions, scopes, sessions, audit log.
-- Forward-only. Naming: lower_snake_case. No company-specific data.

CREATE FUNCTION set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

-- Roles ----------------------------------------------------------------------
CREATE TABLE role (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (code ~ '^[a-z][a-z_]*$'),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    -- medical and sales hierarchies are separate; admin sees everything
    hierarchy   text NOT NULL CHECK (hierarchy IN ('medical', 'sales', 'warehouse', 'pharmacy', 'admin')),
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE permission (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code         text NOT NULL UNIQUE CHECK (code ~ '^[a-z][a-z_]*(\.[a-z][a-z_]*)+$'),
    description  text NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE role_permission (
    role_id        uuid NOT NULL REFERENCES role (id) ON DELETE CASCADE,
    permission_id  uuid NOT NULL REFERENCES permission (id) ON DELETE CASCADE,
    PRIMARY KEY (role_id, permission_id)
);

-- Users ----------------------------------------------------------------------
CREATE TABLE app_user (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name          text NOT NULL,
    email              text,
    phone              text,
    -- hash only; the algorithm is owned by the BE (ASP.NET Core Identity)
    password_hash      text,
    must_set_password  boolean NOT NULL DEFAULT true,
    is_active          boolean NOT NULL DEFAULT true,
    locale             text NOT NULL DEFAULT 'en' CHECK (locale IN ('en', 'ar')),
    manager_id         uuid REFERENCES app_user (id),
    last_login_at      timestamptz,
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now(),
    -- staff sign in by email, pharmacies by phone; at least one is required
    CONSTRAINT app_user_contact_required CHECK (email IS NOT NULL OR phone IS NOT NULL),
    CONSTRAINT app_user_not_own_manager CHECK (manager_id IS DISTINCT FROM id)
);
CREATE UNIQUE INDEX app_user_email_key ON app_user (lower(email)) WHERE email IS NOT NULL;
CREATE UNIQUE INDEX app_user_phone_key ON app_user (phone) WHERE phone IS NOT NULL;
CREATE INDEX app_user_manager_idx ON app_user (manager_id);
CREATE TRIGGER app_user_set_updated_at BEFORE UPDATE ON app_user
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- A user may hold several roles (for example the field app switches medical / sales).
CREATE TABLE user_role (
    user_id  uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    role_id  uuid NOT NULL REFERENCES role (id),
    PRIMARY KEY (user_id, role_id)
);
CREATE INDEX user_role_role_idx ON user_role (role_id);

-- Data scope: which territory, area, district, warehouse or business unit a user may see.
-- scope_ref points at a row in a table created by a later task, so it has no foreign key yet.
CREATE TABLE user_scope (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    scope_type  text NOT NULL CHECK (scope_type IN
                    ('global', 'business_unit', 'area', 'district', 'territory', 'warehouse', 'pharmacy')),
    scope_ref   uuid,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT user_scope_ref_matches_type CHECK ((scope_type = 'global') = (scope_ref IS NULL))
);
CREATE UNIQUE INDEX user_scope_global_key ON user_scope (user_id) WHERE scope_type = 'global';
CREATE UNIQUE INDEX user_scope_ref_key ON user_scope (user_id, scope_type, scope_ref) WHERE scope_ref IS NOT NULL;

-- Sessions -------------------------------------------------------------------
-- Rotating refresh tokens: only the hash is stored. A family groups the tokens of one sign-in
-- so that reuse of an old token can revoke the whole family.
CREATE TABLE refresh_session (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    family_id     uuid NOT NULL,
    token_hash    text NOT NULL UNIQUE,
    issued_at     timestamptz NOT NULL DEFAULT now(),
    expires_at    timestamptz NOT NULL,
    revoked_at    timestamptz,
    replaced_by   uuid REFERENCES refresh_session (id),
    device_info   text,
    CONSTRAINT refresh_session_expiry_after_issue CHECK (expires_at > issued_at)
);
CREATE INDEX refresh_session_user_idx ON refresh_session (user_id);
CREATE INDEX refresh_session_family_idx ON refresh_session (family_id);

-- Single-use links for setting or resetting a password (SMS or email). Validity is set by the BE
-- from per-company configuration (default 24 hours).
CREATE TABLE password_token (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    purpose     text NOT NULL CHECK (purpose IN ('set_password', 'reset_password')),
    token_hash  text NOT NULL UNIQUE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    expires_at  timestamptz NOT NULL,
    used_at     timestamptz,
    CONSTRAINT password_token_expiry_after_create CHECK (expires_at > created_at)
);
CREATE INDEX password_token_user_idx ON password_token (user_id);

-- Audit log: append only ------------------------------------------------------
CREATE TABLE audit_log (
    id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    occurred_at           timestamptz NOT NULL DEFAULT now(),
    actor_user_id         uuid REFERENCES app_user (id),
    -- set when a manager acts for a lower role ("done by manager for rep")
    on_behalf_of_user_id  uuid REFERENCES app_user (id),
    action                text NOT NULL,
    entity_type           text NOT NULL,
    entity_id             text,
    before_data           jsonb,
    after_data            jsonb,
    ip_address            text,
    correlation_id        text
);
CREATE INDEX audit_log_entity_idx ON audit_log (entity_type, entity_id);
CREATE INDEX audit_log_actor_idx ON audit_log (actor_user_id, occurred_at DESC);
CREATE INDEX audit_log_time_idx ON audit_log (occurred_at DESC);

CREATE FUNCTION audit_log_reject_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'audit_log is append only';
END;
$$;
CREATE TRIGGER audit_log_no_update_delete BEFORE UPDATE OR DELETE ON audit_log
    FOR EACH ROW EXECUTE FUNCTION audit_log_reject_change();
CREATE TRIGGER audit_log_no_truncate BEFORE TRUNCATE ON audit_log
    FOR EACH STATEMENT EXECUTE FUNCTION audit_log_reject_change();

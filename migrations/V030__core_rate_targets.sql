-- AXILR-200 Core Rate targets: how many visits a day an employee should complete. Forward-only.
-- A default applies from a date onward, so changing it leaves earlier days as they were; an override sets one date. Zero is valid (leave,
-- office day, training). The backend resolves a day's target: the override; else 0 on a day planned as other than field work; else the
-- latest default that has started; else 0.

CREATE TABLE core_rate_target_default (
    user_id        uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    effective_from date NOT NULL,
    visits_per_day integer NOT NULL CHECK (visits_per_day >= 0),
    set_by         uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, effective_from)
);
CREATE TRIGGER core_rate_target_default_updated_at BEFORE UPDATE ON core_rate_target_default FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE core_rate_target_day (
    user_id    uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    day        date NOT NULL,
    visits     integer NOT NULL CHECK (visits >= 0),
    set_by     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, day)
);
CREATE TRIGGER core_rate_target_day_updated_at BEFORE UPDATE ON core_rate_target_day FOR EACH ROW EXECUTE FUNCTION set_updated_at();

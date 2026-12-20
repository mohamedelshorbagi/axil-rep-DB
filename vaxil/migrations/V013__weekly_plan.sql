-- AXILR-108 weekly visit plan: a plan per rep and week, its days (with a day type), the planned visits, and the approval history.
-- The manager's approve / edit / reject flow and the reason length (prototype: at least 10 characters, configurable) are decided by the BE;
-- the database keeps the states, locks an approved plan and keeps the history.

-- what a planned day is: field work, or a day without visits
CREATE TABLE plan_day_type (
    code          text PRIMARY KEY CHECK (code ~ '^[a-z][a-z_]*$'),
    name_en       text NOT NULL,
    name_ar       text NOT NULL,
    allows_visits boolean NOT NULL,
    sort_order    smallint NOT NULL DEFAULT 0
);
INSERT INTO plan_day_type (code, name_en, name_ar, allows_visits, sort_order) VALUES
    ('field',    'Field work', 'عمل ميداني',  true,  1),
    ('office',   'Office',     'مكتب',        false, 2),
    ('meeting',  'Meeting',    'اجتماع',      false, 3),
    ('training', 'Training',   'تدريب',       false, 4),
    ('leave',    'Leave',      'إجازة',       false, 5),
    ('holiday',  'Holiday',    'عطلة رسمية',  false, 6);

CREATE TABLE weekly_plan (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id        uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    -- first day of the plan's week (the company's week start, set by the BE)
    week_start    date NOT NULL,
    status        text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'submitted', 'approved', 'rejected')),
    submitted_at  timestamptz,
    decided_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at    timestamptz,
    reject_reason text,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE (rep_id, week_start),
    CHECK (status = 'draft' OR submitted_at IS NOT NULL),
    CHECK (status NOT IN ('approved', 'rejected') OR decided_at IS NOT NULL),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0)
);
CREATE INDEX weekly_plan_status_idx ON weekly_plan (status, week_start);
CREATE TRIGGER weekly_plan_updated_at BEFORE UPDATE ON weekly_plan FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- draft -> submitted; submitted -> approved or rejected; rejected -> draft or submitted (the rep edits and sends again). Approved is final.
CREATE FUNCTION weekly_plan_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'draft' OR EXISTS (SELECT 1 FROM plan_event WHERE plan_id = OLD.id) THEN
            RAISE EXCEPTION 'only a draft plan with no history can be deleted' USING ERRCODE = 'check_violation';
        END IF;
        RETURN OLD;
    END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.week_start <> OLD.week_start THEN
        RAISE EXCEPTION 'a plan cannot move to another rep or week' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status <> OLD.status AND NOT (
        (OLD.status = 'draft' AND NEW.status = 'submitted') OR (OLD.status = 'submitted' AND NEW.status IN ('approved', 'rejected'))
        OR (OLD.status = 'rejected' AND NEW.status IN ('draft', 'submitted'))) THEN
        RAISE EXCEPTION 'a % plan cannot become %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status = 'approved' THEN
        RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER weekly_plan_guard BEFORE UPDATE OR DELETE ON weekly_plan FOR EACH ROW EXECUTE FUNCTION weekly_plan_guard();

-- the days of a plan and what each is
CREATE TABLE plan_day (
    plan_id   uuid NOT NULL REFERENCES weekly_plan (id) ON DELETE CASCADE,
    day       date NOT NULL,
    day_type  text NOT NULL DEFAULT 'field' REFERENCES plan_day_type (code) ON DELETE RESTRICT,
    note      text,
    PRIMARY KEY (plan_id, day)
);

-- a day lies inside the plan's week, and nothing changes once the plan is approved
CREATE FUNCTION plan_child_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p weekly_plan%ROWTYPE;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT * INTO p FROM weekly_plan WHERE id = OLD.plan_id;
    ELSE
        SELECT * INTO p FROM weekly_plan WHERE id = NEW.plan_id;
    END IF;
    IF NOT FOUND THEN RETURN OLD; END IF;        -- only on delete: the plan itself is being deleted
    IF p.status = 'approved' THEN
        RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    IF NEW.day < p.week_start OR NEW.day > p.week_start + 6 THEN
        RAISE EXCEPTION 'the day is outside the plan''s week' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER plan_day_guard BEFORE INSERT OR UPDATE OR DELETE ON plan_day FOR EACH ROW EXECUTE FUNCTION plan_child_guard();

-- a planned visit: a doctor or a linked pharmacy, on a day, at a time
CREATE TABLE plan_item (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id       uuid NOT NULL,
    day           date NOT NULL,
    visit_time    time NOT NULL,
    doctor_id     uuid REFERENCES doctor (id) ON DELETE RESTRICT,
    pharmacy_id   uuid REFERENCES pharmacy (id) ON DELETE RESTRICT,
    -- the visit falls outside the doctor's usual window: a reason is kept
    outside_hours boolean NOT NULL DEFAULT false,
    outside_reason text,
    added_by      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (plan_id, day) REFERENCES plan_day (plan_id, day) ON DELETE CASCADE,
    CHECK (num_nonnulls(doctor_id, pharmacy_id) = 1),
    CHECK (NOT outside_hours OR length(btrim(coalesce(outside_reason, ''))) > 0)
);
CREATE UNIQUE INDEX plan_item_doctor_once_idx ON plan_item (plan_id, day, doctor_id) WHERE doctor_id IS NOT NULL;
CREATE UNIQUE INDEX plan_item_pharmacy_once_idx ON plan_item (plan_id, day, pharmacy_id) WHERE pharmacy_id IS NOT NULL;
CREATE INDEX plan_item_day_idx ON plan_item (plan_id, day, visit_time);
CREATE INDEX plan_item_doctor_idx ON plan_item (doctor_id) WHERE doctor_id IS NOT NULL;
CREATE TRIGGER plan_item_updated_at BEFORE UPDATE ON plan_item FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- visits only on a day that allows them; a doctor must be the rep's own (open assignment) and a pharmacy linked to the rep's doctors
CREATE FUNCTION plan_item_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p weekly_plan%ROWTYPE;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT * INTO p FROM weekly_plan WHERE id = OLD.plan_id;
        IF NOT FOUND THEN RETURN OLD; END IF;
    ELSE
        SELECT * INTO p FROM weekly_plan WHERE id = NEW.plan_id;
    END IF;
    IF p.status = 'approved' THEN
        RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    IF NOT (SELECT t.allows_visits FROM plan_day d JOIN plan_day_type t ON t.code = d.day_type WHERE d.plan_id = NEW.plan_id AND d.day = NEW.day) THEN
        RAISE EXCEPTION 'this day type does not take visits' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.doctor_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id)
       AND NOT EXISTS (SELECT 1 FROM doctor_assignment WHERE doctor_id = NEW.doctor_id AND rep_id = p.rep_id AND ended_at IS NULL) THEN
        RAISE EXCEPTION 'the doctor is not assigned to this rep' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.pharmacy_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.pharmacy_id IS DISTINCT FROM OLD.pharmacy_id)
       AND NOT EXISTS (SELECT 1 FROM rep_linked_pharmacy WHERE rep_id = p.rep_id AND pharmacy_id = NEW.pharmacy_id) THEN
        RAISE EXCEPTION 'the pharmacy is not linked to this rep''s doctors' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER plan_item_guard BEFORE INSERT OR UPDATE OR DELETE ON plan_item FOR EACH ROW EXECUTE FUNCTION plan_item_guard();

-- what happened to a plan, in order. Rows are never changed or deleted. The changes a manager made while approving are kept in `details`.
CREATE TABLE plan_event (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id    uuid NOT NULL REFERENCES weekly_plan (id) ON DELETE RESTRICT,
    event      text NOT NULL CHECK (event IN ('submitted', 'edited', 'approved', 'rejected', 'reopened')),
    actor_id   uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reason     text,
    details    jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (event <> 'rejected' OR length(btrim(coalesce(reason, ''))) > 0)
);
CREATE INDEX plan_event_plan_idx ON plan_event (plan_id, created_at);

CREATE FUNCTION plan_event_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'plan history cannot be changed or deleted' USING ERRCODE = 'raise_exception';
END $$;
CREATE TRIGGER plan_event_guard BEFORE UPDATE OR DELETE ON plan_event FOR EACH ROW EXECUTE FUNCTION plan_event_guard();

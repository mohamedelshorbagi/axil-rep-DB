-- AXILR-199 Joined (double and triple) visits, moving and cancelling a planned visit, and a manager's own visit. Forward-only.
--   1. Participants: joint_visit is the participant list. The owner of a visit is the plan's (or visit's) rep_id and is not listed; everybody listed
--      with status 'accepted' or 'done' took part. Visit type = 1 + participants: Single, Double, Triple.
--   2. A planned visit can be moved or cancelled with a reason, also in an approved plan.
--   3. A District or Area Manager plans own visits to doctors of the reps below them and marks them done without GPS.

-- ---- helpers ---------------------------------------------------------------------------------------------------------------------------------
-- true when p_manager is above p_user in the manager tree
CREATE FUNCTION is_below(p_user uuid, p_manager uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
    WITH RECURSIVE up (id, depth) AS (
        SELECT u.manager_id, 1 FROM app_user u WHERE u.id = p_user
        UNION ALL
        SELECT u.manager_id, up.depth + 1 FROM app_user u JOIN up ON u.id = up.id WHERE up.id IS NOT NULL AND up.depth < 100
    )
    SELECT EXISTS (SELECT 1 FROM up WHERE id = p_manager)
$$;

CREATE FUNCTION is_field_manager(p_user uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM user_role ur JOIN role r ON r.id = ur.role_id WHERE ur.user_id = p_user AND r.code IN ('district_manager', 'area_manager'))
$$;

-- ---- 1. plan items: move and cancel ----------------------------------------------------------------------------------------------------------
ALTER TABLE plan_item ADD COLUMN cancelled_at timestamptz;
ALTER TABLE plan_item ADD COLUMN cancelled_by uuid REFERENCES app_user (id) ON DELETE SET NULL;
ALTER TABLE plan_item ADD COLUMN cancel_reason text CHECK (cancel_reason IS NULL OR length(cancel_reason) <= 500);
-- why the visit was last moved
ALTER TABLE plan_item ADD COLUMN change_reason text CHECK (change_reason IS NULL OR length(change_reason) <= 500);
ALTER TABLE plan_item ADD CONSTRAINT plan_item_cancel_has_reason CHECK (cancelled_at IS NULL OR length(btrim(coalesce(cancel_reason, ''))) > 0);

-- a cancelled visit does not stop the same doctor or pharmacy being planned again that day
DROP INDEX plan_item_doctor_once_idx;
DROP INDEX plan_item_pharmacy_once_idx;
CREATE UNIQUE INDEX plan_item_doctor_once_idx ON plan_item (plan_id, day, doctor_id) WHERE doctor_id IS NOT NULL AND cancelled_at IS NULL;
CREATE UNIQUE INDEX plan_item_pharmacy_once_idx ON plan_item (plan_id, day, pharmacy_id) WHERE pharmacy_id IS NOT NULL AND cancelled_at IS NULL;

ALTER TABLE plan_event DROP CONSTRAINT plan_event_event_check;
ALTER TABLE plan_event ADD CONSTRAINT plan_event_event_check
    CHECK (event IN ('submitted', 'edited', 'approved', 'rejected', 'reopened', 'visit_moved', 'visit_cancelled'));

-- true when the manager already has a visit at that day and time: their own planned one, or one they joined
CREATE FUNCTION manager_busy(p_manager uuid, p_day date, p_time time, p_except_item uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM plan_item i JOIN weekly_plan p ON p.id = i.plan_id
        WHERE p.rep_id = p_manager AND i.day = p_day AND i.visit_time = p_time AND i.cancelled_at IS NULL AND i.id IS DISTINCT FROM p_except_item)
    OR EXISTS (
        SELECT 1 FROM joint_visit j JOIN plan_item i ON i.id = j.plan_item_id
        WHERE j.manager_id = p_manager AND j.status IN ('accepted', 'done') AND i.day = p_day AND i.visit_time = p_time
          AND i.cancelled_at IS NULL AND i.id IS DISTINCT FROM p_except_item)
$$;

-- An approved plan stays locked except for moving (day and time, with a reason) and cancelling (with a reason) one of its visits.
CREATE OR REPLACE FUNCTION plan_item_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    p weekly_plan%ROWTYPE;
    moved boolean := false;
    cancelled boolean := false;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT * INTO p FROM weekly_plan WHERE id = OLD.plan_id;
        IF NOT FOUND THEN RETURN OLD; END IF;
        IF p.status = 'approved' THEN RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    SELECT * INTO p FROM weekly_plan WHERE id = NEW.plan_id;

    IF TG_OP = 'UPDATE' THEN
        moved := NEW.day <> OLD.day OR NEW.visit_time <> OLD.visit_time;
        cancelled := NEW.cancelled_at IS NOT NULL AND OLD.cancelled_at IS NULL;
        IF OLD.cancelled_at IS NOT NULL AND (moved OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at OR NEW.cancel_reason IS DISTINCT FROM OLD.cancel_reason) THEN
            RAISE EXCEPTION 'a cancelled visit cannot change' USING ERRCODE = 'check_violation';
        END IF;
        IF (moved OR cancelled) AND (EXISTS (SELECT 1 FROM visit WHERE plan_item_id = OLD.id)
                                     OR EXISTS (SELECT 1 FROM plan_item_missed WHERE plan_item_id = OLD.id)) THEN
            RAISE EXCEPTION 'a visit that was made or missed cannot be moved or cancelled' USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF p.status = 'approved' THEN
        IF TG_OP = 'INSERT' THEN RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation'; END IF;
        IF NEW.plan_id <> OLD.plan_id OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id OR NEW.pharmacy_id IS DISTINCT FROM OLD.pharmacy_id
           OR (NOT moved AND (NEW.outside_hours <> OLD.outside_hours OR NEW.outside_reason IS DISTINCT FROM OLD.outside_reason
                              OR NEW.change_reason IS DISTINCT FROM OLD.change_reason))
           OR (NOT cancelled AND (NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at OR NEW.cancel_reason IS DISTINCT FROM OLD.cancel_reason)) THEN
            RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation';
        END IF;
        IF moved AND length(btrim(coalesce(NEW.change_reason, ''))) = 0 THEN
            RAISE EXCEPTION 'moving a visit of an approved plan needs a reason' USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF NOT (SELECT t.allows_visits FROM plan_day d JOIN plan_day_type t ON t.code = d.day_type WHERE d.plan_id = NEW.plan_id AND d.day = NEW.day) THEN
        RAISE EXCEPTION 'this day type does not take visits' USING ERRCODE = 'check_violation';
    END IF;
    -- the doctor is the plan owner's own, or (for a manager) assigned to somebody below them
    IF NEW.doctor_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id)
       AND NOT EXISTS (SELECT 1 FROM doctor_assignment a WHERE a.doctor_id = NEW.doctor_id AND a.ended_at IS NULL
                       AND (a.rep_id = p.rep_id OR (is_field_manager(p.rep_id) AND is_below(a.rep_id, p.rep_id)))) THEN
        RAISE EXCEPTION 'the doctor is not assigned to this rep' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.pharmacy_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.pharmacy_id IS DISTINCT FROM OLD.pharmacy_id)
       AND NOT EXISTS (SELECT 1 FROM rep_linked_pharmacy WHERE rep_id = p.rep_id AND pharmacy_id = NEW.pharmacy_id) THEN
        RAISE EXCEPTION 'the pharmacy is not linked to this rep''s doctors' USING ERRCODE = 'check_violation';
    END IF;
    IF (TG_OP = 'INSERT' OR moved) AND is_field_manager(p.rep_id) THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(p.rep_id::text, 29));
        IF manager_busy(p.rep_id, NEW.day, NEW.visit_time, NEW.id) THEN
            RAISE EXCEPTION 'the manager already has a visit at that time' USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN NEW;
END $$;

-- a day of an approved plan can be added (a visit moved to a day that had no row), never changed or removed
CREATE OR REPLACE FUNCTION plan_child_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p weekly_plan%ROWTYPE;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT * INTO p FROM weekly_plan WHERE id = OLD.plan_id;
    ELSE
        SELECT * INTO p FROM weekly_plan WHERE id = NEW.plan_id;
    END IF;
    IF NOT FOUND THEN RETURN OLD; END IF;        -- only on delete: the plan itself is being deleted
    IF p.status = 'approved' AND NOT (TG_OP = 'INSERT' AND NEW.day_type = 'field') THEN
        RAISE EXCEPTION 'an approved plan is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    IF NEW.day < p.week_start OR NEW.day > p.week_start + 6 THEN
        RAISE EXCEPTION 'the day is outside the plan''s week' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

-- a cancelled planned visit is never marked missed
CREATE OR REPLACE FUNCTION mark_missed_visits(p_day date) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE n integer;
BEGIN
    INSERT INTO plan_item_missed (plan_item_id, rep_id, day)
    SELECT i.id, p.rep_id, i.day
    FROM plan_item i JOIN weekly_plan p ON p.id = i.plan_id
    WHERE p.status = 'approved' AND i.day = p_day AND i.cancelled_at IS NULL
      AND NOT EXISTS (SELECT 1 FROM visit v WHERE v.plan_item_id = i.id)
    ON CONFLICT (plan_item_id) DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
    RETURN n;
END $$;

-- ---- 2. participants -------------------------------------------------------------------------------------------------------------------------
-- requested_by stays the visit's owner; source says who started it
ALTER TABLE joint_visit ADD COLUMN source text NOT NULL DEFAULT 'rep_request' CHECK (source IN ('rep_request', 'manager_join'));
ALTER TABLE joint_visit DROP CONSTRAINT joint_visit_status_check;
ALTER TABLE joint_visit ADD CONSTRAINT joint_visit_status_check CHECK (status IN ('requested', 'accepted', 'declined', 'done', 'left'));

-- a finished row (declined, left, done) may outlive the planned visit it pointed at
DO $$
DECLARE c text;
BEGIN
    SELECT conname INTO c FROM pg_constraint
    WHERE conrelid = 'joint_visit'::regclass AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%plan_item_id IS NOT NULL%';
    EXECUTE format('ALTER TABLE joint_visit DROP CONSTRAINT %I', c);
END $$;
ALTER TABLE joint_visit ADD CONSTRAINT joint_visit_names_a_visit
    CHECK (plan_item_id IS NOT NULL OR visit_id IS NOT NULL OR status IN ('declined', 'done', 'left'));

-- backfill: link existing rows to the actual visit and to its planned visit, so accepted ones show as Double. Done before the new guard exists.
UPDATE joint_visit j SET visit_id = v.id
FROM visit v
WHERE j.visit_id IS NULL AND j.plan_item_id = v.plan_item_id
  AND NOT EXISTS (SELECT 1 FROM joint_visit o WHERE o.manager_id = j.manager_id AND o.visit_id = v.id);
UPDATE joint_visit j SET plan_item_id = v.plan_item_id
FROM visit v
WHERE j.plan_item_id IS NULL AND j.visit_id = v.id AND v.plan_item_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM joint_visit o WHERE o.manager_id = j.manager_id AND o.plan_item_id = v.plan_item_id);

-- The rules of taking part, checked whenever somebody becomes a participant or leaves. Existing rows are not re-checked.
CREATE FUNCTION joint_visit_participant_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_owner  uuid;
    v_item   plan_item%ROWTYPE;
    v_plan   text;
    joining  boolean;
    leaving  boolean;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.plan_item_id IS NULL AND NEW.visit_id IS NOT NULL THEN
            SELECT plan_item_id INTO NEW.plan_item_id FROM visit WHERE id = NEW.visit_id;
        ELSIF NEW.visit_id IS NULL AND NEW.plan_item_id IS NOT NULL THEN
            SELECT id INTO NEW.visit_id FROM visit WHERE plan_item_id = NEW.plan_item_id;
        END IF;
        joining := NEW.status IN ('accepted', 'done');
        leaving := false;
    ELSE
        joining := NEW.status = 'accepted' AND OLD.status = 'requested';
        leaving := NEW.status = 'left' AND OLD.status <> 'left';
        IF NEW.source <> OLD.source THEN RAISE EXCEPTION 'the source of a joint visit cannot change' USING ERRCODE = 'check_violation'; END IF;
    END IF;

    IF (joining OR leaving) AND EXISTS (SELECT 1 FROM visit WHERE id = NEW.visit_id AND status = 'completed') THEN
        RAISE EXCEPTION 'the participants of a completed visit cannot change' USING ERRCODE = 'check_violation';
    END IF;
    IF NOT joining THEN RETURN NEW; END IF;

    IF NEW.plan_item_id IS NOT NULL THEN
        SELECT * INTO v_item FROM plan_item WHERE id = NEW.plan_item_id FOR UPDATE;
        IF v_item.cancelled_at IS NOT NULL THEN RAISE EXCEPTION 'the planned visit is cancelled' USING ERRCODE = 'check_violation'; END IF;
        SELECT rep_id, status INTO v_owner, v_plan FROM weekly_plan WHERE id = v_item.plan_id;
    ELSE
        SELECT rep_id INTO v_owner FROM visit WHERE id = NEW.visit_id FOR UPDATE;
    END IF;

    IF NEW.manager_id = v_owner THEN RAISE EXCEPTION 'nobody joins their own visit' USING ERRCODE = 'check_violation'; END IF;
    IF NEW.requested_by <> v_owner THEN RAISE EXCEPTION 'requested_by is the owner of the visit' USING ERRCODE = 'check_violation'; END IF;
    IF NOT is_below(v_owner, NEW.manager_id) THEN
        RAISE EXCEPTION 'a manager joins only the visits of people under them' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.source = 'manager_join' AND v_plan IS NOT NULL AND v_plan NOT IN ('submitted', 'approved') THEN
        RAISE EXCEPTION 'only a sent or approved plan can be joined' USING ERRCODE = 'check_violation';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(NEW.manager_id::text, 29));
    IF EXISTS (SELECT 1 FROM joint_visit o WHERE o.id <> NEW.id AND o.manager_id = NEW.manager_id AND o.status IN ('accepted', 'done')
               AND (o.plan_item_id = NEW.plan_item_id OR o.visit_id = NEW.visit_id)) THEN
        RAISE EXCEPTION 'this person already takes part in the visit' USING ERRCODE = 'check_violation';
    END IF;
    IF (SELECT count(*) FROM joint_visit o WHERE o.id <> NEW.id AND o.status IN ('accepted', 'done')
        AND (o.plan_item_id = NEW.plan_item_id OR o.visit_id = NEW.visit_id)) >= 2 THEN
        RAISE EXCEPTION 'a visit has at most three participants' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.plan_item_id IS NOT NULL AND manager_busy(NEW.manager_id, v_item.day, v_item.visit_time, v_item.id) THEN
        RAISE EXCEPTION 'the manager already has a visit at that time' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER joint_visit_participant_guard BEFORE INSERT OR UPDATE ON joint_visit FOR EACH ROW EXECUTE FUNCTION joint_visit_participant_guard();

CREATE OR REPLACE FUNCTION joint_visit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'a joint visit is a record and cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
    IF NEW.manager_id <> OLD.manager_id OR NEW.requested_by <> OLD.requested_by THEN
        RAISE EXCEPTION 'a joint visit cannot change its manager or requester' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status <> OLD.status AND NOT ((OLD.status = 'requested' AND NEW.status IN ('accepted', 'declined'))
                                         OR (OLD.status = 'accepted' AND NEW.status IN ('done', 'left'))) THEN
        RAISE EXCEPTION 'a % joint visit cannot become %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.proposed_for IS DISTINCT FROM OLD.proposed_for AND OLD.status <> 'requested' THEN
        RAISE EXCEPTION 'another time can be proposed only while the request is open' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.requested_for IS DISTINCT FROM OLD.requested_for AND OLD.status <> 'requested' THEN
        RAISE EXCEPTION 'the requested time is fixed once the request is answered' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

-- removing a planned visit (a draft or sent plan is rewritten) releases the people on it
CREATE FUNCTION plan_item_release_participants() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE joint_visit SET status = CASE status WHEN 'accepted' THEN 'left' WHEN 'requested' THEN 'declined' END,
                           decided_at = coalesce(decided_at, now())
    WHERE plan_item_id = OLD.id AND visit_id IS NULL AND status IN ('requested', 'accepted');
    RETURN OLD;
END $$;
CREATE TRIGGER plan_item_release_participants BEFORE DELETE ON plan_item FOR EACH ROW EXECUTE FUNCTION plan_item_release_participants();

-- who took part besides the owner
CREATE VIEW visit_participant AS
SELECT j.id, j.plan_item_id, j.visit_id, j.manager_id AS user_id, j.source
FROM joint_visit j
LEFT JOIN plan_item i ON i.id = j.plan_item_id
WHERE j.status IN ('accepted', 'done') AND (j.visit_id IS NOT NULL OR i.cancelled_at IS NULL);

-- ---- 3. a manager's own visit ----------------------------------------------------------------------------------------------------------------
ALTER TABLE visit ADD COLUMN check_in_method text NOT NULL DEFAULT 'gps' CHECK (check_in_method IN ('gps', 'manual'));
ALTER TABLE visit ALTER COLUMN latitude DROP NOT NULL;
ALTER TABLE visit ALTER COLUMN longitude DROP NOT NULL;
ALTER TABLE visit ALTER COLUMN within_zone DROP NOT NULL;
ALTER TABLE visit ADD CONSTRAINT visit_position_matches_method CHECK (
    (check_in_method = 'gps' AND latitude IS NOT NULL AND longitude IS NOT NULL AND within_zone IS NOT NULL)
    OR (check_in_method = 'manual' AND latitude IS NULL AND longitude IS NULL AND accuracy_m IS NULL AND distance_m IS NULL
        AND within_zone IS NULL AND NOT mock_location));

CREATE FUNCTION visit_manual_check() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.check_in_method = 'manual' THEN
        IF NOT is_field_manager(NEW.rep_id) THEN
            RAISE EXCEPTION 'only a District or Area Manager records a visit without GPS' USING ERRCODE = 'check_violation';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM plan_item i JOIN weekly_plan p ON p.id = i.plan_id
                       WHERE i.id = NEW.plan_item_id AND p.rep_id = NEW.rep_id AND i.doctor_id = NEW.doctor_id AND i.cancelled_at IS NULL) THEN
            RAISE EXCEPTION 'a visit without GPS is one of the manager''s own planned doctor visits' USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER visit_manual_check BEFORE INSERT ON visit FOR EACH ROW EXECUTE FUNCTION visit_manual_check();

-- the actual visit takes over the participants of the planned one
CREATE FUNCTION visit_takes_participants() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.plan_item_id IS NOT NULL THEN
        UPDATE joint_visit SET visit_id = NEW.id WHERE plan_item_id = NEW.plan_item_id AND visit_id IS NULL AND status IN ('requested', 'accepted', 'done');
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER visit_takes_participants AFTER INSERT ON visit FOR EACH ROW EXECUTE FUNCTION visit_takes_participants();

-- the check-in facts stay fixed, with empty positions compared correctly
CREATE OR REPLACE FUNCTION visit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'a visit is a record and cannot be deleted' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status = 'completed' THEN
        RAISE EXCEPTION 'a completed visit is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id OR NEW.pharmacy_id IS DISTINCT FROM OLD.pharmacy_id
       OR NEW.client_visit_id <> OLD.client_visit_id OR NEW.latitude IS DISTINCT FROM OLD.latitude OR NEW.longitude IS DISTINCT FROM OLD.longitude
       OR NEW.accuracy_m IS DISTINCT FROM OLD.accuracy_m OR NEW.distance_m IS DISTINCT FROM OLD.distance_m
       OR NEW.within_zone IS DISTINCT FROM OLD.within_zone OR NEW.reason IS DISTINCT FROM OLD.reason OR NEW.mock_location <> OLD.mock_location
       OR NEW.device_time IS DISTINCT FROM OLD.device_time OR NEW.plan_item_id IS DISTINCT FROM OLD.plan_item_id
       OR NEW.check_in_method <> OLD.check_in_method THEN
        RAISE EXCEPTION 'the check-in facts of a visit cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

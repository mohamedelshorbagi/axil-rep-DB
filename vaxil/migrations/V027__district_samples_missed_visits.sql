-- AXILR-195 What the district manager screens and the owner's field rules need on top of V001-V026. Forward-only.
--   1. Manager tree: nobody can end up managing someone above them (approvals are routed up this tree).
--   2. Each rep's last sync time (district dashboard).
--   3. Monthly sample allocation per rep and product, and rep requests for extra samples.
--   4. Joint visits: the time the rep asked for and a time the manager proposes instead.
--   5. Sales targets per product line.
--   6. Missed planned visits: marked the next morning, explained by the rep, cleared by a late visit.

-- ---- 1. manager tree -------------------------------------------------------------------------------------------------------------------------
CREATE FUNCTION app_user_manager_loop() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.manager_id IS NULL THEN RETURN NEW; END IF;
    IF EXISTS (
        WITH RECURSIVE up (id, depth) AS (
            SELECT u.manager_id, 1 FROM app_user u WHERE u.id = NEW.manager_id
            UNION ALL
            SELECT u.manager_id, up.depth + 1 FROM app_user u JOIN up ON u.id = up.id WHERE up.id IS NOT NULL AND up.depth < 100
        )
        SELECT 1 FROM up WHERE id = NEW.id
    ) THEN
        RAISE EXCEPTION 'a user cannot be managed by someone who reports to them' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER app_user_manager_loop BEFORE INSERT OR UPDATE OF manager_id ON app_user FOR EACH ROW EXECUTE FUNCTION app_user_manager_loop();

-- ---- 2. last sync ----------------------------------------------------------------------------------------------------------------------------
ALTER TABLE app_user ADD COLUMN last_sync_at timestamptz;

-- ---- 3. samples ------------------------------------------------------------------------------------------------------------------------------
-- The plan for a month: how many units of each product a rep should receive. Handing the units over is still a sample_movement.
CREATE TABLE sample_allocation (
    month       date NOT NULL CHECK (month = date_trunc('month', month)::date),
    rep_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    units       integer NOT NULL CHECK (units BETWEEN 0 AND 100000),
    set_by      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (month, rep_id, product_id)
);
CREATE INDEX sample_allocation_rep_idx ON sample_allocation (rep_id, month);
CREATE TRIGGER sample_allocation_updated_at BEFORE UPDATE ON sample_allocation FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- A rep running low asks for more. Approving adds the units to the rep's bag through one sample_movement linked to the request.
CREATE TABLE sample_request (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id             uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    product_id         uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    units              integer NOT NULL CHECK (units BETWEEN 1 AND 100000),
    reason             text CHECK (reason IS NULL OR length(reason) <= 500),
    status             text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    decided_by         uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at         timestamptz,
    reject_reason      text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    client_request_id  uuid UNIQUE,
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now(),
    CHECK ((status = 'pending') = (decided_at IS NULL)),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0)
);
CREATE INDEX sample_request_pending_idx ON sample_request (created_at) WHERE status = 'pending';
CREATE INDEX sample_request_rep_idx ON sample_request (rep_id, created_at DESC);
CREATE TRIGGER sample_request_updated_at BEFORE UPDATE ON sample_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION sample_request_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'pending' THEN RAISE EXCEPTION 'a decided sample request is kept' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'pending' THEN RAISE EXCEPTION 'a % sample request is final', OLD.status USING ERRCODE = 'check_violation'; END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.product_id <> OLD.product_id THEN
        RAISE EXCEPTION 'a sample request cannot move to another rep or product' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER sample_request_guard BEFORE UPDATE OR DELETE ON sample_request FOR EACH ROW EXECUTE FUNCTION sample_request_guard();

-- the movement that fills an approved request: one per request, same rep, product and units
ALTER TABLE sample_movement ADD COLUMN sample_request_id uuid UNIQUE REFERENCES sample_request (id) ON DELETE RESTRICT;
ALTER TABLE sample_movement ADD CONSTRAINT sample_movement_request_is_allocation CHECK (sample_request_id IS NULL OR type = 'allocation');

CREATE FUNCTION sample_movement_request_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r sample_request%ROWTYPE;
BEGIN
    IF NEW.sample_request_id IS NULL THEN RETURN NEW; END IF;
    SELECT * INTO r FROM sample_request WHERE id = NEW.sample_request_id;
    IF r.status IS DISTINCT FROM 'approved' THEN
        RAISE EXCEPTION 'only an approved sample request fills the bag' USING ERRCODE = 'check_violation';
    END IF;
    IF r.rep_id <> NEW.rep_id OR r.product_id <> NEW.product_id OR r.units <> NEW.units THEN
        RAISE EXCEPTION 'the movement must match the request''s rep, product and units' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER sample_movement_request_check BEFORE INSERT ON sample_movement FOR EACH ROW EXECUTE FUNCTION sample_movement_request_check();

-- the log stays append-only with the new column (only the database clearing a deleted user is allowed)
CREATE OR REPLACE FUNCTION sample_movement_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.user_id IS NOT NULL AND NEW.user_id IS NULL
       AND NEW.rep_id = OLD.rep_id AND NEW.product_id = OLD.product_id AND NEW.type = OLD.type AND NEW.units = OLD.units
       AND NEW.visit_sample_id IS NOT DISTINCT FROM OLD.visit_sample_id AND NEW.note IS NOT DISTINCT FROM OLD.note AND NEW.created_at = OLD.created_at
       AND NEW.sample_request_id IS NOT DISTINCT FROM OLD.sample_request_id THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'the sample movement log is append-only' USING ERRCODE = 'check_violation';
END $$;

-- ---- 4. joint visits -------------------------------------------------------------------------------------------------------------------------
-- requested_for: when the rep wants the manager there (the backend copies it from the plan item when there is one).
-- proposed_for: another time the manager offers; it can be set or changed only while the request is still open.
ALTER TABLE joint_visit ADD COLUMN requested_for timestamptz;
ALTER TABLE joint_visit ADD COLUMN proposed_for timestamptz;

CREATE OR REPLACE FUNCTION joint_visit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'a joint visit is a record and cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
    IF NEW.manager_id <> OLD.manager_id OR NEW.requested_by <> OLD.requested_by THEN
        RAISE EXCEPTION 'a joint visit cannot change its manager or requester' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status <> OLD.status AND NOT ((OLD.status = 'requested' AND NEW.status IN ('accepted', 'declined')) OR (OLD.status = 'accepted' AND NEW.status = 'done')) THEN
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

-- ---- 5. targets per product line -------------------------------------------------------------------------------------------------------------
-- Sales value a rep should reach for one product line in a target period. Kept apart from target so its key (period, rep, metric) is unchanged.
CREATE TABLE product_line_target (
    period_id        uuid NOT NULL REFERENCES target_period (id) ON DELETE RESTRICT,
    rep_id           uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    product_line_id  uuid NOT NULL REFERENCES product_line (id) ON DELETE RESTRICT,
    amount           numeric(14,2) NOT NULL CHECK (amount >= 0),
    set_by           uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (period_id, rep_id, product_line_id)
);
CREATE INDEX product_line_target_rep_idx ON product_line_target (rep_id, period_id);
CREATE TRIGGER product_line_target_updated_at BEFORE UPDATE ON product_line_target FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ---- 6. missed planned visits ----------------------------------------------------------------------------------------------------------------
-- One row per planned visit of an approved plan that was not made on its day. The rep gives the reason; a visit made later on the same plan item
-- (for example one that was recorded offline and synced late) clears the mark. Rows are never deleted.
CREATE TABLE plan_item_missed (
    plan_item_id         uuid PRIMARY KEY REFERENCES plan_item (id) ON DELETE RESTRICT,
    rep_id               uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    day                  date NOT NULL,
    marked_at            timestamptz NOT NULL DEFAULT now(),
    reason               text CHECK (reason IS NULL OR (length(btrim(reason)) > 0 AND length(reason) <= 500)),
    reason_at            timestamptz,
    cleared_at           timestamptz,
    cleared_by_visit_id  uuid UNIQUE REFERENCES visit (id) ON DELETE RESTRICT,
    CHECK ((reason IS NULL) = (reason_at IS NULL)),
    CHECK ((cleared_at IS NULL) = (cleared_by_visit_id IS NULL))
);
CREATE INDEX plan_item_missed_open_idx ON plan_item_missed (rep_id, day) WHERE cleared_at IS NULL;

CREATE FUNCTION plan_item_missed_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'a missed visit is a record and cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
    IF NEW.plan_item_id <> OLD.plan_item_id OR NEW.rep_id <> OLD.rep_id OR NEW.day <> OLD.day OR NEW.marked_at <> OLD.marked_at THEN
        RAISE EXCEPTION 'the facts of a missed visit cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.cleared_at IS NOT NULL AND (NEW.cleared_at IS DISTINCT FROM OLD.cleared_at OR NEW.cleared_by_visit_id IS DISTINCT FROM OLD.cleared_by_visit_id
                                       OR NEW.reason IS DISTINCT FROM OLD.reason) THEN
        RAISE EXCEPTION 'a cleared missed visit is final' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.cleared_by_visit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM visit WHERE id = NEW.cleared_by_visit_id AND plan_item_id = NEW.plan_item_id) THEN
        RAISE EXCEPTION 'only a visit on the same planned visit clears it' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER plan_item_missed_guard BEFORE UPDATE OR DELETE ON plan_item_missed FOR EACH ROW EXECUTE FUNCTION plan_item_missed_guard();

-- Marks every planned visit of an approved plan on p_day that has no visit. Safe to run again (an item is marked once); returns how many were new.
-- The backend's morning job calls it for the previous day, in the company's time zone (setting locale.time_zone).
CREATE FUNCTION mark_missed_visits(p_day date) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE n integer;
BEGIN
    INSERT INTO plan_item_missed (plan_item_id, rep_id, day)
    SELECT i.id, p.rep_id, i.day
    FROM plan_item i JOIN weekly_plan p ON p.id = i.plan_id
    WHERE p.status = 'approved' AND i.day = p_day
      AND NOT EXISTS (SELECT 1 FROM visit v WHERE v.plan_item_id = i.id)
    ON CONFLICT (plan_item_id) DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
    RETURN n;
END $$;

-- a visit on a planned visit that was marked missed clears the mark
CREATE FUNCTION visit_clears_missed() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.plan_item_id IS NOT NULL THEN
        UPDATE plan_item_missed SET cleared_at = now(), cleared_by_visit_id = NEW.id WHERE plan_item_id = NEW.plan_item_id AND cleared_at IS NULL;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER visit_clears_missed AFTER INSERT ON visit FOR EACH ROW EXECUTE FUNCTION visit_clears_missed();

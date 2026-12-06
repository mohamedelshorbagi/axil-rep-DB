-- AXILR-104 special discount requests. The pharmacy only asks (an optional note, no percentage); the sales manager approves with a percent or an
-- EGP value (no upper limit) or rejects with a reason. The order waits in 'awaiting' until the request is decided. One request per order.
-- The BE copies an approved decision onto customer_order (special_discount_*) and recalculates the totals; this table keeps the request itself.

CREATE TABLE special_discount_request (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- one request per order, ever: asking again is not possible, whatever the outcome
    order_id        uuid NOT NULL UNIQUE REFERENCES customer_order (id) ON DELETE CASCADE,
    requested_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    note            text CHECK (note IS NULL OR length(note) <= 500),
    status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    decided_by      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decision_kind   text CHECK (decision_kind IN ('percent', 'egp')),
    decision_value  numeric(12,2) CHECK (decision_value >= 0),
    reject_reason   text,
    decided_at      timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),

    CHECK ((decision_kind IS NULL) = (decision_value IS NULL)),
    CHECK (decision_kind IS DISTINCT FROM 'percent' OR decision_value <= 100),
    -- waiting: nothing decided yet
    CHECK (status <> 'pending' OR (decided_by IS NULL AND decided_at IS NULL AND decision_kind IS NULL AND reject_reason IS NULL)),
    -- approved: a positive percent or EGP value and the time of the decision
    CHECK (status <> 'approved' OR (decided_at IS NOT NULL AND decision_kind IS NOT NULL AND decision_value > 0 AND reject_reason IS NULL)),
    -- rejected: a written reason, no value
    CHECK (status <> 'rejected' OR (decided_at IS NOT NULL AND length(btrim(coalesce(reject_reason, ''))) > 0 AND decision_kind IS NULL))
);
-- the sales manager's queue
CREATE INDEX special_discount_request_pending_idx ON special_discount_request (created_at) WHERE status = 'pending';
CREATE TRIGGER special_discount_request_updated_at BEFORE UPDATE ON special_discount_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- a request is decided once: it can go from pending to approved or rejected and never again, and what was asked never changes
CREATE FUNCTION special_discount_request_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'pending' THEN
            RAISE EXCEPTION 'a special discount request starts as pending, not %', NEW.status USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.order_id <> OLD.order_id THEN
        RAISE EXCEPTION 'a special discount request cannot move to another order' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status <> 'pending' AND (NEW.status <> OLD.status OR NEW.decision_kind IS DISTINCT FROM OLD.decision_kind
        OR NEW.decision_value IS DISTINCT FROM OLD.decision_value OR NEW.reject_reason IS DISTINCT FROM OLD.reject_reason) THEN
        RAISE EXCEPTION 'a decided special discount request cannot change' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER special_discount_request_guard BEFORE INSERT OR UPDATE ON special_discount_request FOR EACH ROW EXECUTE FUNCTION special_discount_request_guard();

-- AXILR-106 delivery and check-in. A sales rep is assigned an accepted order, checks in at the pharmacy (the BE measures the distance from the
-- pharmacy's saved position and compares it with `gps.sales_checkin_radius_m`, 50 m by default), attaches proof-of-delivery photos and marks the
-- order delivered. There is no cash collected table: cash is not tracked here (decision 2026-12-03). Forward-only.

CREATE TABLE delivery_assignment (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id            uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    -- the sales rep who delivers
    assigned_to         uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    assigned_by         uuid REFERENCES app_user (id) ON DELETE SET NULL,
    status              text NOT NULL DEFAULT 'assigned' CHECK (status IN ('assigned', 'checked_in', 'delivered', 'cancelled')),
    assigned_at         timestamptz NOT NULL DEFAULT now(),
    delivered_at        timestamptz,
    cancelled_at        timestamptz,
    cancel_reason       text CHECK (cancel_reason IS NULL OR length(cancel_reason) <= 500),
    -- generated on the phone so marking delivered twice (offline retry) changes nothing
    client_delivery_id  uuid UNIQUE,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now(),

    CHECK ((status = 'delivered') = (delivered_at IS NOT NULL)),
    CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL)),
    CHECK (status = 'cancelled' OR cancel_reason IS NULL)
);
-- one active assignment per order: a cancelled one can be replaced, a delivered one stays
CREATE UNIQUE INDEX delivery_assignment_one_active_idx ON delivery_assignment (order_id) WHERE status <> 'cancelled';
-- the rep's list of deliveries still to do
CREATE INDEX delivery_assignment_rep_idx ON delivery_assignment (assigned_to, assigned_at DESC) WHERE status IN ('assigned', 'checked_in');
CREATE INDEX delivery_assignment_order_idx ON delivery_assignment (order_id);
CREATE TRIGGER delivery_assignment_updated_at BEFORE UPDATE ON delivery_assignment FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION delivery_assignment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    order_status text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT status INTO order_status FROM customer_order WHERE id = NEW.order_id;
        IF order_status NOT IN ('accepted', 'preparing', 'ontheway') THEN
            RAISE EXCEPTION 'an order that is % cannot be assigned for delivery', order_status USING ERRCODE = 'check_violation';
        END IF;
        IF NEW.status <> 'assigned' THEN
            RAISE EXCEPTION 'an assignment starts as assigned, not %', NEW.status USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.order_id <> OLD.order_id OR NEW.assigned_to <> OLD.assigned_to THEN
        RAISE EXCEPTION 'an assignment cannot move to another order or rep (cancel it and assign again)' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status IN ('delivered', 'cancelled') AND (NEW.status <> OLD.status OR NEW.delivered_at IS DISTINCT FROM OLD.delivered_at
        OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at) THEN
        RAISE EXCEPTION 'a % assignment cannot change', OLD.status USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status = 'checked_in' AND NEW.status = 'assigned' THEN
        RAISE EXCEPTION 'a check-in cannot be taken back' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER delivery_assignment_guard BEFORE INSERT OR UPDATE ON delivery_assignment FOR EACH ROW EXECUTE FUNCTION delivery_assignment_guard();

-- Every check-in is kept, whether or not it was inside the zone. The distance is measured by the server from the phone's position; a check-in
-- outside the zone must carry the rep's reason, and a position the phone reported as mocked is flagged for the supervisor's report.
CREATE TABLE checkin (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    assignment_id      uuid NOT NULL REFERENCES delivery_assignment (id) ON DELETE CASCADE,
    user_id            uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    latitude           numeric(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude          numeric(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    -- GPS accuracy the phone reported, metres
    accuracy_m         numeric(8,2) CHECK (accuracy_m >= 0),
    -- metres from the pharmacy, measured by the server
    distance_m         numeric(10,2) NOT NULL CHECK (distance_m >= 0),
    within_zone        boolean NOT NULL,
    reason             text CHECK (reason IS NULL OR length(reason) <= 500),
    mock_location      boolean NOT NULL DEFAULT false,
    -- the phone's clock when it checked in (may be earlier than created_at when it was offline)
    device_time        timestamptz,
    -- generated on the phone so a retry after a lost answer is not stored twice
    client_checkin_id  uuid UNIQUE,
    created_at         timestamptz NOT NULL DEFAULT now(),

    CHECK (within_zone OR length(btrim(coalesce(reason, ''))) > 0)
);
CREATE INDEX checkin_assignment_idx ON checkin (assignment_id, created_at);
-- the supervisor's report: check-ins outside the zone or flagged as mocked
CREATE INDEX checkin_flagged_idx ON checkin (created_at DESC) WHERE NOT within_zone OR mock_location;

CREATE FUNCTION checkin_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    a_status text;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        RAISE EXCEPTION 'a check-in is a record and cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    SELECT status INTO a_status FROM delivery_assignment WHERE id = NEW.assignment_id;
    IF a_status NOT IN ('assigned', 'checked_in') THEN
        RAISE EXCEPTION 'cannot check in on a % assignment', a_status USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER checkin_guard BEFORE INSERT OR UPDATE ON checkin FOR EACH ROW EXECUTE FUNCTION checkin_guard();

-- Proof of delivery: photos in file storage (stored_file, owner_type 'delivery_pod'). The BE requires at least one photo before an
-- assignment is marked delivered.
CREATE TABLE pod_photo (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    assignment_id  uuid NOT NULL REFERENCES delivery_assignment (id) ON DELETE CASCADE,
    file_id        uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    taken_at       timestamptz,
    latitude       numeric(9,6) CHECK (latitude BETWEEN -90 AND 90),
    longitude      numeric(9,6) CHECK (longitude BETWEEN -180 AND 180),
    created_by     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    CHECK ((latitude IS NULL) = (longitude IS NULL))
);
CREATE INDEX pod_photo_assignment_idx ON pod_photo (assignment_id);

CREATE FUNCTION pod_photo_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    a_status text;
BEGIN
    SELECT status INTO a_status FROM delivery_assignment WHERE id = NEW.assignment_id;
    IF a_status = 'cancelled' THEN
        RAISE EXCEPTION 'a cancelled assignment takes no photos' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER pod_photo_guard BEFORE INSERT ON pod_photo FOR EACH ROW EXECUTE FUNCTION pod_photo_guard();

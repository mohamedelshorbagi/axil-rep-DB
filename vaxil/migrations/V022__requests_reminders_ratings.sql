-- AXILR-134 requests a rep raises about a doctor, reminders, joint visits with a manager, and the rating of each product presented in a visit.
-- Forward-only. The BE decides who may raise, answer and see these; the database keeps the states and the 1 to 5 rating.

-- a rep asks the company for something for a doctor (samples, material, a call from a manager ...)
CREATE TABLE doctor_request (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id    uuid NOT NULL REFERENCES doctor (id) ON DELETE RESTRICT,
    rep_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    visit_id     uuid REFERENCES visit (id) ON DELETE SET NULL,
    kind         text NOT NULL CHECK (length(btrim(kind)) > 0 AND length(kind) <= 100),
    details      text CHECK (details IS NULL OR length(details) <= 1000),
    status       text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'declined')),
    resolved_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    resolved_at  timestamptz,
    response     text CHECK (response IS NULL OR length(response) <= 1000),
    client_request_id uuid UNIQUE,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    CHECK ((status = 'open') = (resolved_at IS NULL)),
    CHECK (status <> 'declined' OR length(btrim(coalesce(response, ''))) > 0)
);
CREATE INDEX doctor_request_open_idx ON doctor_request (created_at) WHERE status = 'open';
CREATE INDEX doctor_request_rep_idx ON doctor_request (rep_id, created_at DESC);
CREATE INDEX doctor_request_doctor_idx ON doctor_request (doctor_id);
CREATE TRIGGER doctor_request_updated_at BEFORE UPDATE ON doctor_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION doctor_request_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'open' THEN RAISE EXCEPTION 'an answered request cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'open' THEN RAISE EXCEPTION 'a % request is final', OLD.status USING ERRCODE = 'check_violation'; END IF;
    IF NEW.doctor_id <> OLD.doctor_id OR NEW.rep_id <> OLD.rep_id THEN
        RAISE EXCEPTION 'a request cannot move to another doctor or rep' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER doctor_request_guard BEFORE UPDATE OR DELETE ON doctor_request FOR EACH ROW EXECUTE FUNCTION doctor_request_guard();

-- a note to self (or a nudge) at a time; shown on the phone and sent as a notification by the BE
CREATE TABLE reminder (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    doctor_id    uuid REFERENCES doctor (id) ON DELETE CASCADE,
    visit_id     uuid REFERENCES visit (id) ON DELETE SET NULL,
    remind_at    timestamptz NOT NULL,
    text         text NOT NULL CHECK (length(btrim(text)) > 0 AND length(text) <= 500),
    done_at      timestamptz,
    notified_at  timestamptz,
    client_reminder_id uuid UNIQUE,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);
-- the job that notifies: due reminders not yet notified or done
CREATE INDEX reminder_due_idx ON reminder (remind_at) WHERE done_at IS NULL AND notified_at IS NULL;
CREATE INDEX reminder_user_idx ON reminder (user_id, remind_at);
CREATE TRIGGER reminder_updated_at BEFORE UPDATE ON reminder FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- a manager joins a visit: the rep asks (for a planned or an ongoing visit) and the manager accepts or declines, then the visit happens
CREATE TABLE joint_visit (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    manager_id    uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    requested_by  uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    plan_item_id  uuid REFERENCES plan_item (id) ON DELETE SET NULL,
    visit_id      uuid REFERENCES visit (id) ON DELETE SET NULL,
    status        text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'accepted', 'declined', 'done')),
    note          text CHECK (note IS NULL OR length(note) <= 500),
    decided_at    timestamptz,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CHECK (plan_item_id IS NOT NULL OR visit_id IS NOT NULL),
    CHECK ((status = 'requested') = (decided_at IS NULL)),
    CHECK (manager_id <> requested_by)
);
CREATE INDEX joint_visit_manager_idx ON joint_visit (manager_id, status);
CREATE UNIQUE INDEX joint_visit_plan_item_uq ON joint_visit (manager_id, plan_item_id) WHERE plan_item_id IS NOT NULL AND status IN ('requested', 'accepted');
CREATE UNIQUE INDEX joint_visit_visit_uq ON joint_visit (manager_id, visit_id) WHERE visit_id IS NOT NULL AND status IN ('requested', 'accepted');
CREATE TRIGGER joint_visit_updated_at BEFORE UPDATE ON joint_visit FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION joint_visit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'a joint visit is a record and cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
    IF NEW.manager_id <> OLD.manager_id OR NEW.requested_by <> OLD.requested_by THEN
        RAISE EXCEPTION 'a joint visit cannot change its manager or requester' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status <> OLD.status AND NOT ((OLD.status = 'requested' AND NEW.status IN ('accepted', 'declined')) OR (OLD.status = 'accepted' AND NEW.status = 'done')) THEN
        RAISE EXCEPTION 'a % joint visit cannot become %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER joint_visit_guard BEFORE UPDATE OR DELETE ON joint_visit FOR EACH ROW EXECUTE FUNCTION joint_visit_guard();

-- the rep rates each product presented in a visit from 1 to 5; the BE requires a rating for every product presented before completing the visit
CREATE TABLE visit_product_rating (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id    uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    rating      smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment     text CHECK (comment IS NULL OR length(comment) <= 500),
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (visit_id, product_id)
);
CREATE INDEX visit_product_rating_product_idx ON visit_product_rating (product_id);
-- locked with the completed visit, like its report and samples
CREATE TRIGGER visit_product_rating_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_product_rating FOR EACH ROW EXECUTE FUNCTION visit_child_guard();

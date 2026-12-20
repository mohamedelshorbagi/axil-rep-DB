-- AXILR-110 field visits: a visit to a doctor or pharmacy with its GPS check-in, the call report, samples handed over and voice notes. Forward-only.
-- The BE measures the distance, decides the zone radius (company setting, default 200 m: an owner-accepted assumption) and writes these rows;
-- the database keeps them consistent: one visit per client-generated id (a retry after a lost answer is not stored twice), a check-in outside
-- the zone carries a reason, the check-in facts never change, and a completed visit is locked.

CREATE TABLE visit (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id           uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    -- exactly one of the two is visited
    doctor_id        uuid REFERENCES doctor (id) ON DELETE RESTRICT,
    pharmacy_id      uuid REFERENCES pharmacy (id) ON DELETE RESTRICT,
    -- the planned visit this fulfils; empty for an unplanned visit
    plan_item_id     uuid REFERENCES plan_item (id) ON DELETE SET NULL,
    status           text NOT NULL DEFAULT 'checked_in' CHECK (status IN ('checked_in', 'completed')),
    -- generated on the phone so a retry or an offline sync does not store the visit twice
    client_visit_id  uuid NOT NULL UNIQUE,
    latitude         numeric(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude        numeric(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    -- GPS accuracy the phone reported, metres
    accuracy_m       numeric(8,2) CHECK (accuracy_m >= 0),
    -- metres from the doctor's clinic or the pharmacy, measured by the server; empty when that place has no saved position
    distance_m       numeric(10,2) CHECK (distance_m >= 0),
    within_zone      boolean NOT NULL,
    reason           text CHECK (reason IS NULL OR length(reason) <= 500),
    mock_location    boolean NOT NULL DEFAULT false,
    -- the phone's clock at check-in (earlier than created_at when it was offline)
    device_time      timestamptz,
    completed_at     timestamptz,
    -- signature of the doctor or pharmacist receiving samples: a stored_file with owner_type 'visit_signature'
    signature_file_id uuid UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),

    CHECK ((doctor_id IS NULL) <> (pharmacy_id IS NULL)),
    CHECK (within_zone OR length(btrim(coalesce(reason, ''))) > 0),
    CHECK ((status = 'completed') = (completed_at IS NOT NULL))
);
-- a rep's visits by day, the supervisor's flagged list, and a doctor's or pharmacy's visit history
CREATE INDEX visit_rep_idx ON visit (rep_id, created_at DESC);
CREATE INDEX visit_flagged_idx ON visit (created_at DESC) WHERE NOT within_zone OR mock_location;
CREATE INDEX visit_doctor_idx ON visit (doctor_id, created_at DESC) WHERE doctor_id IS NOT NULL;
CREATE INDEX visit_pharmacy_idx ON visit (pharmacy_id, created_at DESC) WHERE pharmacy_id IS NOT NULL;
-- a planned visit is fulfilled once
CREATE UNIQUE INDEX visit_plan_item_uq ON visit (plan_item_id) WHERE plan_item_id IS NOT NULL;
CREATE TRIGGER visit_updated_at BEFORE UPDATE ON visit FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION visit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'a visit is a record and cannot be deleted' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status = 'completed' THEN
        RAISE EXCEPTION 'a completed visit is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id OR NEW.pharmacy_id IS DISTINCT FROM OLD.pharmacy_id
       OR NEW.client_visit_id <> OLD.client_visit_id OR NEW.latitude <> OLD.latitude OR NEW.longitude <> OLD.longitude
       OR NEW.accuracy_m IS DISTINCT FROM OLD.accuracy_m OR NEW.distance_m IS DISTINCT FROM OLD.distance_m
       OR NEW.within_zone <> OLD.within_zone OR NEW.reason IS DISTINCT FROM OLD.reason OR NEW.mock_location <> OLD.mock_location
       OR NEW.device_time IS DISTINCT FROM OLD.device_time OR NEW.plan_item_id IS DISTINCT FROM OLD.plan_item_id THEN
        RAISE EXCEPTION 'the check-in facts of a visit cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER visit_guard BEFORE UPDATE OR DELETE ON visit FOR EACH ROW EXECUTE FUNCTION visit_guard();

-- the call report: what happened and what comes next. One per visit.
CREATE TABLE visit_report (
    visit_id         uuid PRIMARY KEY REFERENCES visit (id) ON DELETE RESTRICT,
    notes            text CHECK (notes IS NULL OR length(notes) <= 2000),
    next_action      text CHECK (next_action IS NULL OR length(next_action) <= 500),
    next_visit_date  date,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER visit_report_updated_at BEFORE UPDATE ON visit_report FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- samples handed over during a visit
CREATE TABLE visit_sample (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id    uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    units       integer NOT NULL CHECK (units > 0),
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (visit_id, product_id)
);

-- voice notes: the audio is a stored_file (owner_type 'visit_voice_note'); the transcript is filled later (transcription is a later version)
CREATE TABLE visit_voice_note (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id     uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    file_id      uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    duration_s   integer CHECK (duration_s IS NULL OR duration_s > 0),
    transcript   text,
    -- the phone's id for this note, so a retry does not store it twice
    client_note_id uuid UNIQUE,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX visit_voice_note_visit_idx ON visit_voice_note (visit_id);

-- Once a visit is completed its report and samples are locked (write them before completing). A voice note may still arrive afterwards,
-- because the audio can sync late from an offline phone, and its transcript is filled in later; a voice note is never deleted from a completed visit.
CREATE FUNCTION visit_child_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v uuid;
    s text;
BEGIN
    v := CASE WHEN TG_OP = 'DELETE' THEN OLD.visit_id ELSE NEW.visit_id END;
    SELECT status INTO s FROM visit WHERE id = v;
    IF s = 'completed' AND NOT (TG_TABLE_NAME = 'visit_voice_note' AND TG_OP <> 'DELETE') THEN
        RAISE EXCEPTION 'a completed visit is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.visit_id <> OLD.visit_id THEN
        RAISE EXCEPTION 'a visit record cannot move to another visit' USING ERRCODE = 'check_violation';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER visit_report_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_report FOR EACH ROW EXECUTE FUNCTION visit_child_guard();
CREATE TRIGGER visit_sample_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_sample FOR EACH ROW EXECUTE FUNCTION visit_child_guard();
CREATE TRIGGER visit_voice_note_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_voice_note FOR EACH ROW EXECUTE FUNCTION visit_child_guard();

-- AXILR-140 rep suggestions to change doctor or pharmacy data, and generated codes. Forward-only.
-- A rep proposes changes to a doctor or a pharmacy; the district manager (doctors) or tele sales (pharmacies) approves or rejects them after seeing a
-- before/after diff, and the BE applies an approved change. Pharmacy and doctor codes come from one per-company sequence each (PH-20602 style).

CREATE TABLE master_data_suggestion (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type  text NOT NULL CHECK (entity_type IN ('doctor', 'pharmacy')),
    -- the doctor or pharmacy the change is for (no foreign key: the two tables differ; the BE checks it)
    entity_id    uuid NOT NULL,
    -- only the fields the rep wants changed, as {"field": {"from": old, "to": new}} so the screen can show the diff without reading the row again
    changes      jsonb NOT NULL CHECK (jsonb_typeof(changes) = 'object' AND changes <> '{}'::jsonb),
    note         text CHECK (note IS NULL OR length(note) <= 500),
    proposed_by  uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    status       text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    reviewed_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reviewed_at  timestamptz,
    reject_reason text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    -- generated on the phone so an offline retry is not stored twice
    client_suggestion_id uuid UNIQUE,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),

    CHECK ((status = 'pending') = (reviewed_at IS NULL)),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0)
);
CREATE INDEX master_data_suggestion_pending_idx ON master_data_suggestion (entity_type, created_at) WHERE status = 'pending';
CREATE INDEX master_data_suggestion_entity_idx ON master_data_suggestion (entity_type, entity_id);
CREATE INDEX master_data_suggestion_rep_idx ON master_data_suggestion (proposed_by, created_at DESC);
CREATE TRIGGER master_data_suggestion_updated_at BEFORE UPDATE ON master_data_suggestion FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION master_data_suggestion_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'pending' THEN RAISE EXCEPTION 'a reviewed suggestion cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'pending' THEN RAISE EXCEPTION 'a % suggestion is final', OLD.status USING ERRCODE = 'check_violation'; END IF;
    IF NEW.entity_type <> OLD.entity_type OR NEW.entity_id <> OLD.entity_id OR NEW.proposed_by <> OLD.proposed_by OR NEW.changes <> OLD.changes THEN
        RAISE EXCEPTION 'a suggestion cannot change what it proposes; send a new one' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER master_data_suggestion_guard BEFORE UPDATE OR DELETE ON master_data_suggestion FOR EACH ROW EXECUTE FUNCTION master_data_suggestion_guard();

-- one sequence per code; the BE calls the function when it creates a pharmacy or a doctor. The start numbers are assumptions (5 digits like the
-- prototype's PH-20602). A company that already has codes sets the sequences past its highest one when it is set up (see the upgrade notes).
CREATE SEQUENCE pharmacy_code_seq START 20001;
CREATE SEQUENCE doctor_code_seq START 10001;

CREATE FUNCTION next_pharmacy_code() RETURNS text LANGUAGE sql AS $$ SELECT 'PH-' || nextval('pharmacy_code_seq') $$;
CREATE FUNCTION next_doctor_code() RETURNS text LANGUAGE sql AS $$ SELECT 'DR-' || nextval('doctor_code_seq') $$;

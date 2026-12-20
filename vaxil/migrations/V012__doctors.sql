-- AXILR-76 doctors, links to pharmacies, rep assignment (with history) and medical rep territories.
-- Specialties, areas and classes (customer_class, kind = doctor) are master data from V004. Doctors are entered one by one: no bulk import.

CREATE TABLE doctor (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- the company's own code, when it has one
    code            text UNIQUE CHECK (code IS NULL OR length(btrim(code)) > 0),
    full_name       text NOT NULL CHECK (length(btrim(full_name)) > 0),
    title           text,
    specialty_id    uuid REFERENCES specialty (id) ON DELETE RESTRICT,
    class_id        uuid REFERENCES customer_class (id) ON DELETE SET NULL,
    area_id         uuid REFERENCES area (id) ON DELETE RESTRICT,
    phone           text,
    clinic_address  text,
    latitude        numeric(9,6) CHECK (latitude BETWEEN -90 AND 90),
    longitude       numeric(9,6) CHECK (longitude BETWEEN -180 AND 180),
    patients_per_week integer CHECK (patients_per_week IS NULL OR patients_per_week >= 0),
    is_prescriber   boolean NOT NULL DEFAULT false,
    -- when the doctor can be visited: ISO weekdays (1 Monday .. 7 Sunday) and a time range; both empty means any time
    visit_days      smallint[] CHECK (visit_days IS NULL OR (cardinality(visit_days) BETWEEN 1 AND 7 AND visit_days <@ ARRAY[1,2,3,4,5,6,7]::smallint[])),
    visit_from      time,
    visit_to        time,
    active          boolean NOT NULL DEFAULT true,
    added_by        uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    CHECK ((latitude IS NULL) = (longitude IS NULL)),
    CHECK ((visit_from IS NULL) = (visit_to IS NULL)),
    CHECK (visit_from IS NULL OR visit_from < visit_to)
);
CREATE INDEX doctor_area_idx ON doctor (area_id);
CREATE INDEX doctor_specialty_idx ON doctor (specialty_id);
CREATE INDEX doctor_name_idx ON doctor (lower(full_name));
CREATE TRIGGER doctor_updated_at BEFORE UPDATE ON doctor FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- the class of a doctor must be a doctor class
CREATE FUNCTION doctor_class_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.class_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM customer_class WHERE id = NEW.class_id AND kind = 'doctor') THEN
        RAISE EXCEPTION 'a doctor needs a doctor class' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER doctor_class_guard BEFORE INSERT OR UPDATE OF class_id ON doctor FOR EACH ROW EXECUTE FUNCTION doctor_class_guard();

-- a doctor works with several pharmacies and a pharmacy with several doctors
CREATE TABLE doctor_pharmacy (
    doctor_id    uuid NOT NULL REFERENCES doctor (id) ON DELETE CASCADE,
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE CASCADE,
    linked_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (doctor_id, pharmacy_id)
);
CREATE INDEX doctor_pharmacy_pharmacy_idx ON doctor_pharmacy (pharmacy_id);

-- which rep looks after a doctor. One open row per doctor; moving a doctor closes it and opens another, so the history stays.
CREATE TABLE doctor_assignment (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id    uuid NOT NULL REFERENCES doctor (id) ON DELETE CASCADE,
    rep_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    assigned_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    assigned_at  timestamptz NOT NULL DEFAULT now(),
    ended_at     timestamptz,
    ended_by     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reason       text,
    CHECK (ended_at IS NULL OR ended_at >= assigned_at),
    CHECK (ended_by IS NULL OR ended_at IS NOT NULL)
);
CREATE UNIQUE INDEX doctor_assignment_one_open_idx ON doctor_assignment (doctor_id) WHERE ended_at IS NULL;
CREATE INDEX doctor_assignment_rep_idx ON doctor_assignment (rep_id) WHERE ended_at IS NULL;
CREATE INDEX doctor_assignment_doctor_idx ON doctor_assignment (doctor_id, assigned_at DESC);

CREATE FUNCTION doctor_assignment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'assignment history cannot be deleted' USING ERRCODE = 'raise_exception';
    END IF;
    IF NEW.doctor_id <> OLD.doctor_id OR NEW.rep_id <> OLD.rep_id OR NEW.assigned_at <> OLD.assigned_at THEN
        RAISE EXCEPTION 'an assignment cannot change doctor, rep or start (end it and assign again)' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.ended_at IS NOT NULL AND (NEW.ended_at IS DISTINCT FROM OLD.ended_at OR NEW.ended_by IS DISTINCT FROM OLD.ended_by) THEN
        RAISE EXCEPTION 'an ended assignment cannot change' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER doctor_assignment_guard BEFORE UPDATE OR DELETE ON doctor_assignment FOR EACH ROW EXECUTE FUNCTION doctor_assignment_guard();

-- the areas a medical rep covers (the rep's territory)
CREATE TABLE rep_area (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    area_id      uuid NOT NULL REFERENCES area (id) ON DELETE RESTRICT,
    assigned_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    assigned_at  timestamptz NOT NULL DEFAULT now(),
    ended_at     timestamptz,
    CHECK (ended_at IS NULL OR ended_at >= assigned_at)
);
CREATE UNIQUE INDEX rep_area_one_open_idx ON rep_area (rep_id, area_id) WHERE ended_at IS NULL;
CREATE INDEX rep_area_area_idx ON rep_area (area_id) WHERE ended_at IS NULL;

-- Pharmacies linked to a rep through the rep's current doctors. A pharmacy linked to several of the rep's doctors appears once:
-- this is the list rep targets and totals count from.
CREATE VIEW rep_linked_pharmacy AS
SELECT DISTINCT a.rep_id, dp.pharmacy_id
FROM doctor_assignment a
JOIN doctor d ON d.id = a.doctor_id AND d.active
JOIN doctor_pharmacy dp ON dp.doctor_id = a.doctor_id
WHERE a.ended_at IS NULL;

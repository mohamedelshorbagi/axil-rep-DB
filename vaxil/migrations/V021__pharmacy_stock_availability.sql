-- AXILR-129 what the rep finds on a pharmacy's shelves: stock records, product availability recorded during a visit, and visit photos. Forward-only.
-- Stock records are a history (never edited); availability belongs to one visit, so every visit keeps what was found at that time.

CREATE TABLE pharmacy_stock_record (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    product_id   uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    quantity     integer NOT NULL CHECK (quantity >= 0),
    -- the visit during which it was counted, when there was one
    visit_id     uuid REFERENCES visit (id) ON DELETE RESTRICT,
    recorded_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    recorded_at  timestamptz NOT NULL DEFAULT now(),
    -- generated on the phone so an offline retry is not stored twice
    client_record_id uuid UNIQUE
);
-- the latest count of a product at a pharmacy, and the whole history
CREATE INDEX pharmacy_stock_record_idx ON pharmacy_stock_record (pharmacy_id, product_id, recorded_at DESC);
CREATE INDEX pharmacy_stock_record_visit_idx ON pharmacy_stock_record (visit_id) WHERE visit_id IS NOT NULL;

CREATE FUNCTION pharmacy_stock_record_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.recorded_by IS NOT NULL AND NEW.recorded_by IS NULL
       AND NEW.pharmacy_id = OLD.pharmacy_id AND NEW.product_id = OLD.product_id AND NEW.quantity = OLD.quantity
       AND NEW.visit_id IS NOT DISTINCT FROM OLD.visit_id AND NEW.recorded_at = OLD.recorded_at AND NEW.client_record_id IS NOT DISTINCT FROM OLD.client_record_id THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'a stock record is history and cannot be changed; record a new count' USING ERRCODE = 'check_violation';
END $$;
CREATE TRIGGER pharmacy_stock_record_guard BEFORE UPDATE OR DELETE ON pharmacy_stock_record FOR EACH ROW EXECUTE FUNCTION pharmacy_stock_record_guard();
CREATE TRIGGER pharmacy_stock_record_no_truncate BEFORE TRUNCATE ON pharmacy_stock_record FOR EACH STATEMENT EXECUTE FUNCTION pharmacy_stock_record_guard();

-- is the product on the shelf during this visit, and how many (the rep may only tick it)
CREATE TABLE visit_availability (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id    uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    available   boolean NOT NULL,
    quantity    integer CHECK (quantity IS NULL OR quantity >= 0),
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (visit_id, product_id),
    CHECK (available OR coalesce(quantity, 0) = 0)
);

-- photos taken during a visit (shelf, display ...): a stored_file with owner_type 'visit_photo'
CREATE TABLE visit_photo (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id   uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    file_id    uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    caption    text CHECK (caption IS NULL OR length(caption) <= 200),
    taken_at   timestamptz,
    client_photo_id uuid UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX visit_photo_visit_idx ON visit_photo (visit_id);

-- availability is locked with the completed visit; photos may still sync late (like voice notes) but are never deleted from it
CREATE OR REPLACE FUNCTION visit_child_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v uuid;
    s text;
BEGIN
    v := CASE WHEN TG_OP = 'DELETE' THEN OLD.visit_id ELSE NEW.visit_id END;
    SELECT status INTO s FROM visit WHERE id = v;
    IF s = 'completed' AND NOT (TG_TABLE_NAME IN ('visit_voice_note', 'visit_photo') AND TG_OP <> 'DELETE') THEN
        RAISE EXCEPTION 'a completed visit is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.visit_id <> OLD.visit_id THEN
        RAISE EXCEPTION 'a visit record cannot move to another visit' USING ERRCODE = 'check_violation';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER visit_availability_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_availability FOR EACH ROW EXECUTE FUNCTION visit_child_guard();
CREATE TRIGGER visit_photo_guard BEFORE INSERT OR UPDATE OR DELETE ON visit_photo FOR EACH ROW EXECUTE FUNCTION visit_child_guard();

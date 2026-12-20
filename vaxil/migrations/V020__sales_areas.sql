-- AXILR-126 sales areas and the tele sales / sales rep assigned to each pharmacy. Forward-only.
-- A sales area is a company's own grouping of pharmacies for selling and delivery (separate from the geographic area list of master data).
-- Each pharmacy sits in at most one sales area and has at most one open tele sales and one open sales rep assignment; ended assignments stay as history.

CREATE TABLE sales_area (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (length(btrim(code)) > 0),
    name_en     text NOT NULL CHECK (length(btrim(name_en)) > 0),
    name_ar     text NOT NULL CHECK (length(btrim(name_ar)) > 0),
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER sales_area_updated_at BEFORE UPDATE ON sales_area FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- the sales area of a pharmacy (a pharmacy without a row has none yet)
CREATE TABLE pharmacy_sales_area (
    pharmacy_id    uuid PRIMARY KEY REFERENCES pharmacy (id) ON DELETE CASCADE,
    sales_area_id  uuid NOT NULL REFERENCES sales_area (id) ON DELETE RESTRICT,
    updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX pharmacy_sales_area_idx ON pharmacy_sales_area (sales_area_id);
CREATE TRIGGER pharmacy_sales_area_updated_at BEFORE UPDATE ON pharmacy_sales_area FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE pharmacy_assignment (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE CASCADE,
    role         text NOT NULL CHECK (role IN ('tele_sales', 'sales_rep')),
    user_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    assigned_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    assigned_at  timestamptz NOT NULL DEFAULT now(),
    ended_at     timestamptz,
    ended_by     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reason       text CHECK (reason IS NULL OR length(reason) <= 500),
    CHECK (ended_at IS NULL OR ended_at >= assigned_at),
    CHECK (ended_by IS NULL OR ended_at IS NOT NULL)
);
-- one open tele sales and one open sales rep per pharmacy
CREATE UNIQUE INDEX pharmacy_assignment_one_open_idx ON pharmacy_assignment (pharmacy_id, role) WHERE ended_at IS NULL;
CREATE INDEX pharmacy_assignment_user_idx ON pharmacy_assignment (user_id, role) WHERE ended_at IS NULL;
CREATE INDEX pharmacy_assignment_history_idx ON pharmacy_assignment (pharmacy_id, role, assigned_at DESC);

CREATE FUNCTION pharmacy_assignment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'assignment history cannot be deleted' USING ERRCODE = 'raise_exception';
    END IF;
    IF NEW.pharmacy_id <> OLD.pharmacy_id OR NEW.role <> OLD.role OR NEW.user_id <> OLD.user_id OR NEW.assigned_at <> OLD.assigned_at THEN
        RAISE EXCEPTION 'an assignment cannot change pharmacy, role, person or start (end it and assign again)' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.ended_at IS NOT NULL AND (NEW.ended_at IS DISTINCT FROM OLD.ended_at OR NEW.ended_by IS DISTINCT FROM OLD.ended_by OR NEW.reason IS DISTINCT FROM OLD.reason) THEN
        RAISE EXCEPTION 'an ended assignment cannot change' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER pharmacy_assignment_guard BEFORE UPDATE OR DELETE ON pharmacy_assignment FOR EACH ROW EXECUTE FUNCTION pharmacy_assignment_guard();

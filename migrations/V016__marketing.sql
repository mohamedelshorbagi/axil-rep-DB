-- AXILR-113 marketing activities for doctors, the money spent on them and the monthly sales of linked pharmacies (for ROI). Forward-only.
-- ROI per doctor = (sales increase - cost) / cost against the preceding equal period: the BE computes it; a pharmacy linked to many doctors
-- counts once in team and rep totals. The database keeps one sales row per pharmacy and month and a clean approval and spend history.

CREATE TABLE marketing_request (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id          uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    doctor_id       uuid NOT NULL REFERENCES doctor (id) ON DELETE RESTRICT,
    -- what the activity is (a dinner, a conference sponsorship ...): free text, the company's own words
    activity        text NOT NULL CHECK (length(btrim(activity)) > 0 AND length(activity) <= 200),
    details         text CHECK (details IS NULL OR length(details) <= 1000),
    planned_date    date,
    -- what the rep asks to spend (EGP)
    requested_amount numeric(12,2) NOT NULL CHECK (requested_amount > 0),
    status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
    decided_by      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at      timestamptz,
    reject_reason   text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    -- client-generated so an offline retry is not stored twice
    client_request_id uuid UNIQUE,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),

    CHECK (status = 'pending' OR status = 'cancelled' OR decided_at IS NOT NULL),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0)
);
CREATE INDEX marketing_request_rep_idx ON marketing_request (rep_id, created_at DESC);
CREATE INDEX marketing_request_doctor_idx ON marketing_request (doctor_id);
CREATE INDEX marketing_request_pending_idx ON marketing_request (created_at) WHERE status = 'pending';
CREATE TRIGGER marketing_request_updated_at BEFORE UPDATE ON marketing_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- pending -> approved / rejected / cancelled (by the rep); a decided request is final and its facts never change
CREATE FUNCTION marketing_request_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'pending' OR EXISTS (SELECT 1 FROM marketing_spend WHERE request_id = OLD.id) THEN
            RAISE EXCEPTION 'only a pending request with no spend can be deleted' USING ERRCODE = 'check_violation';
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'pending' THEN
        RAISE EXCEPTION 'a % request is final', OLD.status USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.doctor_id <> OLD.doctor_id THEN
        RAISE EXCEPTION 'a request cannot move to another rep or doctor' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER marketing_request_guard BEFORE UPDATE OR DELETE ON marketing_request FOR EACH ROW EXECUTE FUNCTION marketing_request_guard();

-- actual spend, with the receipt (a stored_file with owner_type 'marketing_receipt'). Only an approved request can be spent on; spend rows are records.
CREATE TABLE marketing_spend (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id   uuid NOT NULL REFERENCES marketing_request (id) ON DELETE RESTRICT,
    amount       numeric(12,2) NOT NULL CHECK (amount > 0),
    spent_on     date NOT NULL,
    receipt_file_id uuid REFERENCES stored_file (id) ON DELETE RESTRICT,
    note         text CHECK (note IS NULL OR length(note) <= 500),
    recorded_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX marketing_spend_request_idx ON marketing_spend (request_id);

CREATE FUNCTION marketing_spend_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    s text;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        RAISE EXCEPTION 'a spend record cannot be changed or deleted; record a correction instead' USING ERRCODE = 'check_violation';
    END IF;
    SELECT status INTO s FROM marketing_request WHERE id = NEW.request_id;
    IF s <> 'approved' THEN
        RAISE EXCEPTION 'spend can be recorded only on an approved request, not a % one', s USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER marketing_spend_guard BEFORE INSERT OR UPDATE OR DELETE ON marketing_spend FOR EACH ROW EXECUTE FUNCTION marketing_spend_guard();

-- monthly sales of a pharmacy, uploaded by the district manager after a validated preview. One row per pharmacy and month; a re-upload replaces it
-- (the BE updates the row and the history stays in the audit log).
CREATE TABLE linked_pharmacy_sales (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    -- the first day of the month
    month        date NOT NULL CHECK (month = date_trunc('month', month)::date),
    amount       numeric(14,2) NOT NULL CHECK (amount >= 0),
    uploaded_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (pharmacy_id, month)
);
CREATE INDEX linked_pharmacy_sales_month_idx ON linked_pharmacy_sales (month);
CREATE TRIGGER linked_pharmacy_sales_updated_at BEFORE UPDATE ON linked_pharmacy_sales FOR EACH ROW EXECUTE FUNCTION set_updated_at();

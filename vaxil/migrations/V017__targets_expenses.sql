-- AXILR-114 targets per rep and period, and expense claims. Forward-only.
-- Targets are by value, visits or coverage, set by managers (single entry or Excel/CSV upload checked by the BE; a re-upload replaces the row).
-- Expenses are submitted with a receipt and approved or rejected by the manager; the payment itself happens outside the system.

CREATE TABLE target_period (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    period_start  date NOT NULL,
    period_end    date NOT NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE (period_start, period_end),
    CHECK (period_end >= period_start)
);

CREATE TABLE target (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    period_id   uuid NOT NULL REFERENCES target_period (id) ON DELETE RESTRICT,
    rep_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    -- value: sales in EGP; visits: number of visits; coverage: percent of the rep's doctors visited
    metric      text NOT NULL CHECK (metric IN ('value', 'visits', 'coverage')),
    amount      numeric(14,2) NOT NULL CHECK (amount >= 0),
    set_by      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (period_id, rep_id, metric),
    CHECK (metric <> 'coverage' OR amount <= 100)
);
CREATE INDEX target_rep_idx ON target (rep_id, period_id);
CREATE TRIGGER target_updated_at BEFORE UPDATE ON target FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE expense_claim (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rep_id           uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    expense_type_id  uuid NOT NULL REFERENCES expense_type (id) ON DELETE RESTRICT,
    amount           numeric(12,2) NOT NULL CHECK (amount > 0),
    expense_date     date NOT NULL,
    description      text CHECK (description IS NULL OR length(description) <= 500),
    -- the receipt: a stored_file with owner_type 'expense_receipt'
    receipt_file_id  uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    status           text NOT NULL DEFAULT 'submitted' CHECK (status IN ('submitted', 'approved', 'rejected')),
    decided_by       uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at       timestamptz,
    reject_reason    text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    -- generated on the phone so an offline retry is not stored twice
    client_claim_id  uuid UNIQUE,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),

    CHECK ((status = 'submitted') = (decided_at IS NULL)),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0)
);
CREATE INDEX expense_claim_rep_idx ON expense_claim (rep_id, expense_date DESC);
CREATE INDEX expense_claim_pending_idx ON expense_claim (created_at) WHERE status = 'submitted';
CREATE TRIGGER expense_claim_updated_at BEFORE UPDATE ON expense_claim FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- submitted -> approved or rejected; a decided claim is final, and a claim's facts never change after it is sent
CREATE FUNCTION expense_claim_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'submitted' THEN RAISE EXCEPTION 'a decided claim cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'submitted' THEN
        RAISE EXCEPTION 'a % claim is final', OLD.status USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.rep_id <> OLD.rep_id OR NEW.expense_type_id <> OLD.expense_type_id OR NEW.amount <> OLD.amount
       OR NEW.expense_date <> OLD.expense_date OR NEW.receipt_file_id <> OLD.receipt_file_id THEN
        RAISE EXCEPTION 'a submitted claim cannot be changed; withdraw it and send a new one' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER expense_claim_guard BEFORE UPDATE OR DELETE ON expense_claim FOR EACH ROW EXECUTE FUNCTION expense_claim_guard();

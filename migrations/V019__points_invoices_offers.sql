-- AXILR-118 loyalty points, supplier invoices and time-limited offers. Forward-only.
-- Points: an append-only ledger per pharmacy (earned on delivered orders and approved supplier invoices, redeemed at checkout, expired after the
-- company's number of months, or adjusted by a person with a reason). The balance can never go below zero and changes only through the ledger.
-- The BE decides how many points an order or invoice earns (setting: points per EGP 10, point value EGP 0.10, expiry 12 months).

CREATE TABLE points_ledger (
    id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    type         text NOT NULL CHECK (type IN ('earn', 'redeem', 'expire', 'adjust')),
    points       integer NOT NULL CHECK (points <> 0),
    -- what caused it: ('order', <order id>) or ('supplier_invoice', <invoice id>)
    ref_type     text CHECK (ref_type IS NULL OR ref_type IN ('order', 'supplier_invoice')),
    ref_id       uuid,
    -- an earned entry stops counting from this moment (set by the BE from the company's expiry months)
    expires_at   timestamptz,
    -- for type 'expire': the earned entry that lapsed (each earned entry lapses once)
    expired_entry_id bigint UNIQUE REFERENCES points_ledger (id) ON DELETE RESTRICT,
    user_id      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    note         text CHECK (note IS NULL OR length(note) <= 500),
    created_at   timestamptz NOT NULL DEFAULT now(),

    CHECK ((ref_type IS NULL) = (ref_id IS NULL)),
    CHECK (type <> 'earn' OR (points > 0 AND ref_type IS NOT NULL AND expires_at IS NOT NULL AND expires_at > created_at)),
    CHECK (type = 'earn' OR expires_at IS NULL),
    CHECK (type <> 'redeem' OR (points < 0 AND ref_type = 'order')),
    CHECK (type <> 'expire' OR (points < 0 AND expired_entry_id IS NOT NULL)),
    CHECK (type = 'expire' OR expired_entry_id IS NULL),
    CHECK (type <> 'adjust' OR length(btrim(coalesce(note, ''))) > 0)
);
CREATE INDEX points_ledger_pharmacy_idx ON points_ledger (pharmacy_id, created_at);
-- the expiry job: earned entries by expiry date
CREATE INDEX points_ledger_expiry_idx ON points_ledger (expires_at) WHERE type = 'earn';
-- an order or an invoice earns points once, and an order redeems once
CREATE UNIQUE INDEX points_ledger_earn_once ON points_ledger (ref_type, ref_id) WHERE type = 'earn';
CREATE UNIQUE INDEX points_ledger_redeem_once ON points_ledger (ref_id) WHERE type = 'redeem';

CREATE FUNCTION points_ledger_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.user_id IS NOT NULL AND NEW.user_id IS NULL
       AND NEW.pharmacy_id = OLD.pharmacy_id AND NEW.type = OLD.type AND NEW.points = OLD.points AND NEW.ref_type IS NOT DISTINCT FROM OLD.ref_type
       AND NEW.ref_id IS NOT DISTINCT FROM OLD.ref_id AND NEW.expires_at IS NOT DISTINCT FROM OLD.expires_at
       AND NEW.expired_entry_id IS NOT DISTINCT FROM OLD.expired_entry_id AND NEW.note IS NOT DISTINCT FROM OLD.note AND NEW.created_at = OLD.created_at THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'the points ledger is append-only' USING ERRCODE = 'check_violation';
END $$;
CREATE TRIGGER points_ledger_append_only BEFORE UPDATE OR DELETE ON points_ledger FOR EACH ROW EXECUTE FUNCTION points_ledger_append_only();
CREATE TRIGGER points_ledger_no_truncate BEFORE TRUNCATE ON points_ledger FOR EACH STATEMENT EXECUTE FUNCTION points_ledger_append_only();

CREATE TABLE points_balance (
    pharmacy_id  uuid PRIMARY KEY REFERENCES pharmacy (id) ON DELETE RESTRICT,
    points       integer NOT NULL DEFAULT 0 CHECK (points >= 0),
    updated_at   timestamptz NOT NULL DEFAULT now()
);

-- a ledger entry moves the balance; a redemption or an expiry that would take it below zero is refused and the entry is rolled back
CREATE FUNCTION points_ledger_apply() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    lapsed integer;
BEGIN
    IF NEW.type = 'expire' THEN
        SELECT points INTO lapsed FROM points_ledger WHERE id = NEW.expired_entry_id AND type = 'earn' AND pharmacy_id = NEW.pharmacy_id;
        IF lapsed IS NULL THEN
            RAISE EXCEPTION 'an expiry must name an earned entry of the same pharmacy' USING ERRCODE = 'check_violation';
        END IF;
        IF -NEW.points > lapsed THEN
            RAISE EXCEPTION 'an expiry cannot take more points than the entry earned' USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    UPDATE points_balance SET points = points + NEW.points, updated_at = now() WHERE pharmacy_id = NEW.pharmacy_id;
    IF NOT FOUND THEN
        INSERT INTO points_balance (pharmacy_id, points) VALUES (NEW.pharmacy_id, NEW.points);
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER points_ledger_apply AFTER INSERT ON points_ledger FOR EACH ROW EXECUTE FUNCTION points_ledger_apply();

CREATE FUNCTION points_balance_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF pg_trigger_depth() < 2 THEN
        RAISE EXCEPTION 'a points balance changes only through the ledger' USING ERRCODE = 'check_violation';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER points_balance_guard BEFORE INSERT OR UPDATE OR DELETE ON points_balance FOR EACH ROW EXECUTE FUNCTION points_balance_guard();

-- ---- supplier invoices -----------------------------------------------------------------------------------------------------------------------
-- A pharmacy uploads an invoice from a supplier; an approved invoice earns points. A repeated invoice number only warns (the BE finds it with the
-- index below), it is not blocked.
CREATE TABLE supplier_invoice (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id   uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    supplier_name text NOT NULL CHECK (length(btrim(supplier_name)) > 0 AND length(supplier_name) <= 200),
    invoice_no    text NOT NULL CHECK (length(btrim(invoice_no)) > 0 AND length(invoice_no) <= 100),
    invoice_date  date NOT NULL,
    amount        numeric(12,2) NOT NULL CHECK (amount > 0),
    -- the photo or PDF: a stored_file with owner_type 'supplier_invoice'
    file_id       uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    status        text NOT NULL DEFAULT 'submitted' CHECK (status IN ('submitted', 'approved', 'rejected')),
    decided_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at    timestamptz,
    reject_reason text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    points_awarded integer CHECK (points_awarded IS NULL OR points_awarded >= 0),
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),

    CHECK ((status = 'submitted') = (decided_at IS NULL)),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0),
    CHECK (status = 'approved' OR points_awarded IS NULL)
);
CREATE INDEX supplier_invoice_no_idx ON supplier_invoice (lower(btrim(invoice_no)), lower(btrim(supplier_name)));
CREATE INDEX supplier_invoice_pending_idx ON supplier_invoice (created_at) WHERE status = 'submitted';
CREATE INDEX supplier_invoice_pharmacy_idx ON supplier_invoice (pharmacy_id, created_at DESC);
CREATE TRIGGER supplier_invoice_updated_at BEFORE UPDATE ON supplier_invoice FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION supplier_invoice_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'submitted' THEN RAISE EXCEPTION 'a decided invoice cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status <> 'submitted' THEN
        RAISE EXCEPTION 'a % invoice is final', OLD.status USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.pharmacy_id <> OLD.pharmacy_id OR NEW.amount <> OLD.amount OR NEW.invoice_no <> OLD.invoice_no OR NEW.file_id <> OLD.file_id THEN
        RAISE EXCEPTION 'a sent invoice cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER supplier_invoice_guard BEFORE UPDATE OR DELETE ON supplier_invoice FOR EACH ROW EXECUTE FUNCTION supplier_invoice_guard();

-- ---- offers ----------------------------------------------------------------------------------------------------------------------------------
-- Created by the sales manager, time limited, sent by push or by push and SMS (with an estimated cost shown before sending).
CREATE TABLE offer (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    title_en      text NOT NULL CHECK (length(btrim(title_en)) > 0 AND length(title_en) <= 200),
    title_ar      text NOT NULL CHECK (length(btrim(title_ar)) > 0 AND length(title_ar) <= 200),
    body_en       text CHECK (body_en IS NULL OR length(body_en) <= 1000),
    body_ar       text CHECK (body_ar IS NULL OR length(body_ar) <= 1000),
    starts_at     timestamptz NOT NULL,
    ends_at       timestamptz NOT NULL,
    channel       text NOT NULL DEFAULT 'push' CHECK (channel IN ('push', 'push_sms')),
    -- who gets it: one area, or every pharmacy when empty
    area_id       uuid REFERENCES area (id) ON DELETE RESTRICT,
    -- shown to the manager before an SMS offer is sent
    sms_estimated_count integer CHECK (sms_estimated_count IS NULL OR sms_estimated_count >= 0),
    sms_estimated_cost  numeric(10,2) CHECK (sms_estimated_cost IS NULL OR sms_estimated_cost >= 0),
    status        text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'cancelled')),
    sent_at       timestamptz,
    created_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),

    CHECK (ends_at > starts_at),
    -- a draft was never sent; a sent offer has its send time, which a later cancellation keeps; a draft can be cancelled without one
    CHECK (status <> 'sent' OR sent_at IS NOT NULL),
    CHECK (status <> 'draft' OR sent_at IS NULL)
);
CREATE INDEX offer_active_idx ON offer (starts_at, ends_at) WHERE status = 'sent';
CREATE TRIGGER offer_updated_at BEFORE UPDATE ON offer FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- draft -> sent or cancelled; a sent offer keeps its content (it may be cancelled to stop it early)
CREATE FUNCTION offer_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'draft' THEN RAISE EXCEPTION 'a sent offer cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status = 'cancelled' THEN RAISE EXCEPTION 'a cancelled offer is final' USING ERRCODE = 'check_violation'; END IF;
    IF OLD.status = 'sent' AND (NEW.status NOT IN ('sent', 'cancelled') OR NEW.title_en <> OLD.title_en OR NEW.title_ar <> OLD.title_ar
        OR NEW.starts_at <> OLD.starts_at OR NEW.channel <> OLD.channel OR NEW.area_id IS DISTINCT FROM OLD.area_id) THEN
        RAISE EXCEPTION 'a sent offer cannot be changed, only cancelled or ended early' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER offer_guard BEFORE UPDATE OR DELETE ON offer FOR EACH ROW EXECUTE FUNCTION offer_guard();

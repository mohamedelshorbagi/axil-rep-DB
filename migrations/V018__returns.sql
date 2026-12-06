-- AXILR-116 returns of expired stock and the replacement. Forward-only.
-- A pharmacy submits a return (product, quantity, expiry, batch); tele sales approves it (choosing the replacement product for each line) or rejects it
-- with a reason; approval creates a replacement order that a sales rep delivers (the BE creates the customer_order and links it here); the warehouse
-- receives the returned goods as sellable or damaged. Stock movements and the replacement order are written by the BE; the database keeps the states.

CREATE TABLE return_request (
    id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- the number people read out; never reused
    return_no             bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
    pharmacy_id           uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    -- the order the goods came from, when the pharmacy knows it
    order_id              uuid REFERENCES customer_order (id) ON DELETE SET NULL,
    submitted_by          uuid REFERENCES app_user (id) ON DELETE SET NULL,
    status                text NOT NULL DEFAULT 'submitted' CHECK (status IN ('submitted', 'approved', 'rejected', 'received')),
    note                  text CHECK (note IS NULL OR length(note) <= 500),
    decided_by            uuid REFERENCES app_user (id) ON DELETE SET NULL,
    decided_at            timestamptz,
    reject_reason         text CHECK (reject_reason IS NULL OR length(reject_reason) <= 500),
    -- the replacement order created on approval (delivered by a sales rep)
    replacement_order_id  uuid UNIQUE REFERENCES customer_order (id) ON DELETE SET NULL,
    received_by           uuid REFERENCES app_user (id) ON DELETE SET NULL,
    received_at           timestamptz,
    created_at            timestamptz NOT NULL DEFAULT now(),
    updated_at            timestamptz NOT NULL DEFAULT now(),

    CHECK ((status = 'submitted') = (decided_at IS NULL)),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0),
    CHECK ((status = 'received') = (received_at IS NOT NULL)),
    CHECK (replacement_order_id IS NULL OR status IN ('approved', 'received'))
);
CREATE INDEX return_request_pharmacy_idx ON return_request (pharmacy_id, created_at DESC);
CREATE INDEX return_request_open_idx ON return_request (created_at) WHERE status IN ('submitted', 'approved');
CREATE TRIGGER return_request_updated_at BEFORE UPDATE ON return_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE return_line (
    id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id              uuid NOT NULL REFERENCES return_request (id) ON DELETE CASCADE,
    product_id              uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    quantity                integer NOT NULL CHECK (quantity > 0),
    expiry_date             date NOT NULL,
    batch_no                text CHECK (batch_no IS NULL OR (length(btrim(batch_no)) > 0 AND length(batch_no) <= 100)),
    -- chosen by tele sales when approving; empty means the same product
    replacement_product_id  uuid REFERENCES product (id) ON DELETE RESTRICT,
    replacement_quantity    integer CHECK (replacement_quantity IS NULL OR replacement_quantity > 0),
    -- how the warehouse found the goods on receipt
    received_condition      text CHECK (received_condition IS NULL OR received_condition IN ('sellable', 'damaged')),
    received_quantity       integer CHECK (received_quantity IS NULL OR received_quantity >= 0),
    UNIQUE (request_id, product_id, batch_no),
    CHECK ((received_condition IS NULL) = (received_quantity IS NULL)),
    CHECK (replacement_quantity IS NULL OR replacement_product_id IS NOT NULL)
);
CREATE INDEX return_line_request_idx ON return_line (request_id);

-- submitted -> approved or rejected; approved -> received; rejected and received are final. Lines are the pharmacy's to set only while submitted
-- (the decision adds the replacement, receipt adds the condition) and are never deleted from a decided request.
CREATE FUNCTION return_request_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status <> 'submitted' THEN RAISE EXCEPTION 'a decided return cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF NEW.pharmacy_id <> OLD.pharmacy_id THEN
        RAISE EXCEPTION 'a return cannot move to another pharmacy' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status <> OLD.status AND NOT ((OLD.status = 'submitted' AND NEW.status IN ('approved', 'rejected')) OR (OLD.status = 'approved' AND NEW.status = 'received')) THEN
        RAISE EXCEPTION 'a % return cannot become %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status IN ('rejected', 'received') THEN
        RAISE EXCEPTION 'a % return is final', OLD.status USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER return_request_guard BEFORE UPDATE OR DELETE ON return_request FOR EACH ROW EXECUTE FUNCTION return_request_guard();

CREATE FUNCTION return_line_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    s text;
BEGIN
    SELECT status INTO s FROM return_request WHERE id = CASE WHEN TG_OP = 'DELETE' THEN OLD.request_id ELSE NEW.request_id END;
    IF TG_OP = 'INSERT' THEN
        IF s <> 'submitted' THEN RAISE EXCEPTION 'lines can be added only to a submitted return' USING ERRCODE = 'check_violation'; END IF;
    ELSIF TG_OP = 'DELETE' THEN
        IF s IS NOT NULL AND s <> 'submitted' THEN RAISE EXCEPTION 'lines of a decided return cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
    ELSE
        IF NEW.request_id <> OLD.request_id OR NEW.product_id <> OLD.product_id OR NEW.quantity <> OLD.quantity
           OR NEW.expiry_date <> OLD.expiry_date OR NEW.batch_no IS DISTINCT FROM OLD.batch_no THEN
            RAISE EXCEPTION 'what the pharmacy returned cannot be changed' USING ERRCODE = 'check_violation';
        END IF;
        IF (NEW.replacement_product_id IS DISTINCT FROM OLD.replacement_product_id OR NEW.replacement_quantity IS DISTINCT FROM OLD.replacement_quantity)
           AND s <> 'submitted' THEN
            RAISE EXCEPTION 'the replacement is chosen when the return is decided' USING ERRCODE = 'check_violation';
        END IF;
        IF (NEW.received_condition IS DISTINCT FROM OLD.received_condition OR NEW.received_quantity IS DISTINCT FROM OLD.received_quantity)
           AND s <> 'approved' THEN
            RAISE EXCEPTION 'goods are received only against an approved return' USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER return_line_guard BEFORE INSERT OR UPDATE OR DELETE ON return_line FOR EACH ROW EXECUTE FUNCTION return_line_guard();

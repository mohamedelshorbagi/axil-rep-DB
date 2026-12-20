-- AXILR-71 inventory: batches with expiry, an append-only movement log, minimum levels and reservations for open orders. Forward-only.
-- One warehouse per company. Stock only changes through stock_movement: a movement updates its batch, the batch can never go below zero,
-- and nobody can edit the on-hand number directly. The BE decides which batch to pick (earliest expiry first) and writes the movements.

CREATE TABLE stock_batch (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id   uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    batch_no     text NOT NULL CHECK (length(btrim(batch_no)) > 0 AND length(batch_no) <= 100),
    expiry_date  date NOT NULL,
    -- on hand now; starts at 0 and changes only by movements
    units        integer NOT NULL DEFAULT 0 CHECK (units >= 0),
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (product_id, batch_no)
);
-- picking and expiry reports: batches that still hold stock, earliest expiry first
CREATE INDEX stock_batch_pick_idx ON stock_batch (product_id, expiry_date) WHERE units > 0;
CREATE TRIGGER stock_batch_updated_at BEFORE UPDATE ON stock_batch FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION stock_batch_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.units <> 0 THEN
            RAISE EXCEPTION 'a new batch starts empty; receive stock with a movement' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.product_id <> OLD.product_id OR NEW.batch_no <> OLD.batch_no THEN
        RAISE EXCEPTION 'a batch cannot change its product or batch number' USING ERRCODE = 'check_violation';
    END IF;
    -- the on-hand number is changed only by the movement trigger (which runs one level deeper than a plain statement)
    IF NEW.units <> OLD.units AND pg_trigger_depth() < 2 THEN
        RAISE EXCEPTION 'stock changes only through stock movements' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER stock_batch_guard BEFORE INSERT OR UPDATE ON stock_batch FOR EACH ROW EXECUTE FUNCTION stock_batch_guard();

-- The movement log. Units are signed: receipts and sellable returns add, issues and write-offs take away, an adjustment (stock count) may be either
-- and needs a note. A row is never changed or deleted.
CREATE TABLE stock_movement (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id    uuid NOT NULL REFERENCES stock_batch (id) ON DELETE RESTRICT,
    type        text NOT NULL CHECK (type IN ('receipt', 'issue', 'adjustment', 'return_in', 'write_off')),
    units       integer NOT NULL CHECK (units <> 0),
    -- what caused it, e.g. ('order', <order id>) or ('return', <return id>)
    ref_type    text CHECK (ref_type IS NULL OR ref_type ~ '^[a-z][a-z_]*$'),
    ref_id      uuid,
    user_id     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    note        text CHECK (note IS NULL OR length(note) <= 500),
    created_at  timestamptz NOT NULL DEFAULT now(),

    CHECK ((ref_type IS NULL) = (ref_id IS NULL)),
    CHECK (type NOT IN ('receipt', 'return_in') OR units > 0),
    CHECK (type NOT IN ('issue', 'write_off') OR units < 0),
    CHECK (type <> 'adjustment' OR length(btrim(coalesce(note, ''))) > 0)
);
CREATE INDEX stock_movement_batch_idx ON stock_movement (batch_id, created_at);
CREATE INDEX stock_movement_ref_idx ON stock_movement (ref_type, ref_id) WHERE ref_id IS NOT NULL;

CREATE FUNCTION stock_movement_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- the only change allowed is the database clearing the user when that user is deleted
    IF TG_OP = 'UPDATE' AND OLD.user_id IS NOT NULL AND NEW.user_id IS NULL
       AND NEW.batch_id = OLD.batch_id AND NEW.type = OLD.type AND NEW.units = OLD.units AND NEW.ref_type IS NOT DISTINCT FROM OLD.ref_type
       AND NEW.ref_id IS NOT DISTINCT FROM OLD.ref_id AND NEW.note IS NOT DISTINCT FROM OLD.note AND NEW.created_at = OLD.created_at THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'the stock movement log is append-only' USING ERRCODE = 'check_violation';
END $$;

CREATE FUNCTION stock_movement_apply() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- the batch's own CHECK (units >= 0) refuses a movement that would take stock below zero, and the whole movement is rolled back
    UPDATE stock_batch SET units = units + NEW.units WHERE id = NEW.batch_id;
    RETURN NEW;
END $$;
CREATE TRIGGER stock_movement_apply AFTER INSERT ON stock_movement FOR EACH ROW EXECUTE FUNCTION stock_movement_apply();
CREATE TRIGGER stock_movement_append_only BEFORE UPDATE OR DELETE ON stock_movement FOR EACH ROW EXECUTE FUNCTION stock_movement_append_only();
-- TRUNCATE would empty the log without a trace
CREATE TRIGGER stock_movement_no_truncate BEFORE TRUNCATE ON stock_movement FOR EACH STATEMENT EXECUTE FUNCTION stock_movement_append_only();

-- the level under which the warehouse is warned
CREATE TABLE stock_min_level (
    product_id  uuid PRIMARY KEY REFERENCES product (id) ON DELETE CASCADE,
    min_units   integer NOT NULL CHECK (min_units >= 0),
    updated_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER stock_min_level_updated_at BEFORE UPDATE ON stock_min_level FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Stock held for an open order so two orders cannot promise the same units. Active until the order is cancelled or rejected (released) or its stock
-- has been issued (fulfilled). The total held for a product can never be more than what is on hand.
CREATE TABLE stock_reservation (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id     uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    product_id   uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    units        integer NOT NULL CHECK (units > 0),
    status       text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'released', 'fulfilled')),
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    closed_at    timestamptz,
    CHECK ((status = 'active') = (closed_at IS NULL))
);
-- one active reservation per order line; resizing is an update, not a second row
CREATE UNIQUE INDEX stock_reservation_one_active_idx ON stock_reservation (order_id, product_id) WHERE status = 'active';
CREATE INDEX stock_reservation_product_idx ON stock_reservation (product_id) WHERE status = 'active';
CREATE INDEX stock_reservation_order_idx ON stock_reservation (order_id);
CREATE TRIGGER stock_reservation_updated_at BEFORE UPDATE ON stock_reservation FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE FUNCTION stock_reservation_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    on_hand bigint;
    held    bigint;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.order_id <> OLD.order_id OR NEW.product_id <> OLD.product_id THEN
            RAISE EXCEPTION 'a reservation cannot move to another order or product' USING ERRCODE = 'check_violation';
        END IF;
        IF OLD.status <> 'active' AND (NEW.status <> OLD.status OR NEW.units <> OLD.units) THEN
            RAISE EXCEPTION 'a % reservation cannot change', OLD.status USING ERRCODE = 'check_violation';
        END IF;
    ELSIF NEW.status <> 'active' THEN
        RAISE EXCEPTION 'a reservation starts active' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.status = 'active' THEN
        -- two orders reserving the same product at once take turns
        PERFORM pg_advisory_xact_lock(hashtextextended(NEW.product_id::text, 0));
        SELECT coalesce(sum(units), 0) INTO on_hand FROM stock_batch WHERE product_id = NEW.product_id;
        SELECT coalesce(sum(units), 0) INTO held FROM stock_reservation
         WHERE product_id = NEW.product_id AND status = 'active' AND id <> NEW.id;
        IF held + NEW.units > on_hand THEN
            RAISE EXCEPTION 'only % units are available to reserve', greatest(on_hand - held, 0) USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER stock_reservation_guard BEFORE INSERT OR UPDATE ON stock_reservation FOR EACH ROW EXECUTE FUNCTION stock_reservation_guard();

-- What the shop and the warehouse read: on hand, held for open orders and free to sell, per product (products with no batch show zero).
CREATE VIEW product_stock AS
SELECT p.id AS product_id,
       coalesce(b.on_hand, 0)  AS on_hand,
       coalesce(r.reserved, 0) AS reserved,
       coalesce(b.on_hand, 0) - coalesce(r.reserved, 0) AS available,
       m.min_units
  FROM product p
  LEFT JOIN (SELECT product_id, sum(units)::bigint AS on_hand FROM stock_batch GROUP BY product_id) b ON b.product_id = p.id
  LEFT JOIN (SELECT product_id, sum(units)::bigint AS reserved FROM stock_reservation WHERE status = 'active' GROUP BY product_id) r ON r.product_id = p.id
  LEFT JOIN stock_min_level m ON m.product_id = p.id;

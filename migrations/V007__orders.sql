-- AXILR-59 orders: orders, lines, status history and saved carts. Prices are numeric(12,2) EGP.
-- The BE calculates every figure (product discount, then cash discount, then special discount, then points); the database keeps the snapshot
-- so an old order never changes when a price or a rule changes later, and enforces the order lifecycle.

CREATE TABLE customer_order (
    id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- the number people read out and search by (#1042); never reused
    order_no                bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
    pharmacy_id             uuid NOT NULL REFERENCES pharmacy (id) ON DELETE RESTRICT,
    -- the pharmacy's own account, or the sales rep who ordered on the pharmacy's behalf (then placed_by_rep is true)
    placed_by               uuid REFERENCES app_user (id) ON DELETE SET NULL,
    placed_by_rep           boolean NOT NULL DEFAULT false,
    -- the part of a split order that is waiting for stock points at the order it was split from
    parent_order_id         uuid REFERENCES customer_order (id) ON DELETE RESTRICT,
    status                  text NOT NULL CHECK (status IN ('preorder', 'requested', 'awaiting', 'accepted', 'preparing', 'ontheway', 'delivered', 'cancelled', 'rejected')),
    payment_method          text NOT NULL CHECK (payment_method IN ('cash', 'credit')),
    note                    text,

    -- totals snapshot
    gross_total             numeric(12,2) NOT NULL DEFAULT 0 CHECK (gross_total >= 0),
    product_discount_total  numeric(12,2) NOT NULL DEFAULT 0 CHECK (product_discount_total >= 0),
    cash_discount_pct       numeric(5,2)  NOT NULL DEFAULT 0 CHECK (cash_discount_pct >= 0 AND cash_discount_pct <= 100),
    cash_discount_amount    numeric(12,2) NOT NULL DEFAULT 0 CHECK (cash_discount_amount >= 0),
    -- the sales manager enters a percent or an EGP value; the pharmacy only asks (AXILR-104 holds the request)
    special_discount_kind   text CHECK (special_discount_kind IN ('percent', 'egp')),
    special_discount_value  numeric(12,2) CHECK (special_discount_value >= 0),
    special_discount_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (special_discount_amount >= 0),
    special_discount_by     uuid REFERENCES app_user (id) ON DELETE SET NULL,
    special_discount_at     timestamptz,
    points_used             integer NOT NULL DEFAULT 0 CHECK (points_used >= 0),
    points_value            numeric(12,2) NOT NULL DEFAULT 0 CHECK (points_value >= 0),
    net_total               numeric(12,2) NOT NULL DEFAULT 0 CHECK (net_total >= 0),

    reject_reason           text,
    cancel_reason           text,
    created_at              timestamptz NOT NULL DEFAULT now(),
    updated_at              timestamptz NOT NULL DEFAULT now(),

    CHECK (parent_order_id IS NULL OR parent_order_id <> id),
    -- credit orders get no cash discount
    CHECK (payment_method = 'cash' OR (cash_discount_pct = 0 AND cash_discount_amount = 0)),
    CHECK ((special_discount_kind IS NULL) = (special_discount_value IS NULL)),
    CHECK (special_discount_kind IS NOT NULL OR special_discount_amount = 0),
    CHECK (special_discount_kind <> 'percent' OR special_discount_value <= 100),
    CHECK (status <> 'rejected' OR length(btrim(coalesce(reject_reason, ''))) > 0),
    CHECK (points_used > 0 OR points_value = 0)
);
CREATE INDEX customer_order_pharmacy_idx ON customer_order (pharmacy_id, created_at DESC);
CREATE INDEX customer_order_status_idx ON customer_order (status, created_at);
CREATE INDEX customer_order_parent_idx ON customer_order (parent_order_id) WHERE parent_order_id IS NOT NULL;
CREATE TRIGGER customer_order_updated_at BEFORE UPDATE ON customer_order FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Lifecycle. An order starts as Requested, or as Pre-order when stock is out. Cancel is allowed only before the order is accepted
-- (Requested, Awaiting discount, Pre-order). Awaiting discount returns to Requested once the sales manager decides.
CREATE FUNCTION customer_order_check_lifecycle() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    parent customer_order%ROWTYPE;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status NOT IN ('requested', 'preorder') THEN
            RAISE EXCEPTION 'a new order starts as requested or preorder, not %', NEW.status USING ERRCODE = 'check_violation';
        END IF;
        IF NEW.parent_order_id IS NOT NULL THEN
            SELECT * INTO parent FROM customer_order WHERE id = NEW.parent_order_id;
            IF parent.pharmacy_id <> NEW.pharmacy_id THEN
                RAISE EXCEPTION 'a split order must belong to the same pharmacy as its parent' USING ERRCODE = 'check_violation';
            END IF;
            IF parent.parent_order_id IS NOT NULL THEN
                RAISE EXCEPTION 'an order that was split from another cannot be split again' USING ERRCODE = 'check_violation';
            END IF;
        END IF;
        RETURN NEW;
    END IF;

    IF NEW.status = OLD.status THEN RETURN NEW; END IF;
    IF NOT (
        (OLD.status = 'preorder'  AND NEW.status IN ('requested', 'cancelled')) OR
        (OLD.status = 'requested' AND NEW.status IN ('awaiting', 'accepted', 'rejected', 'cancelled')) OR
        (OLD.status = 'awaiting'  AND NEW.status IN ('requested', 'rejected', 'cancelled')) OR
        (OLD.status = 'accepted'  AND NEW.status = 'preparing') OR
        (OLD.status = 'preparing' AND NEW.status = 'ontheway') OR
        (OLD.status = 'ontheway'  AND NEW.status = 'delivered')
    ) THEN
        RAISE EXCEPTION 'an order cannot go from % to %', OLD.status, NEW.status USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER customer_order_lifecycle BEFORE INSERT OR UPDATE OF status ON customer_order FOR EACH ROW EXECUTE FUNCTION customer_order_check_lifecycle();

CREATE TABLE order_line (
    id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id              uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    product_id            uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    qty_requested         integer NOT NULL CHECK (qty_requested > 0),
    -- set when tele sales accepts; may be lower than requested (0 removes the line from fulfilment)
    qty_accepted          integer CHECK (qty_accepted >= 0),
    -- price snapshot at the moment of ordering
    unit_price            numeric(12,2) NOT NULL CHECK (unit_price >= 0),
    product_discount_pct  numeric(5,2) NOT NULL DEFAULT 0 CHECK (product_discount_pct >= 0 AND product_discount_pct <= 100),
    unit_net_price        numeric(12,2) NOT NULL CHECK (unit_net_price >= 0),
    created_at            timestamptz NOT NULL DEFAULT now(),
    UNIQUE (order_id, product_id),
    CHECK (unit_net_price <= unit_price)
);
CREATE INDEX order_line_product_idx ON order_line (product_id);

CREATE TABLE order_status_history (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id     uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    from_status  text CHECK (from_status IN ('preorder', 'requested', 'awaiting', 'accepted', 'preparing', 'ontheway', 'delivered', 'cancelled', 'rejected')),
    to_status    text NOT NULL CHECK (to_status IN ('preorder', 'requested', 'awaiting', 'accepted', 'preparing', 'ontheway', 'delivered', 'cancelled', 'rejected')),
    changed_by   uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reason       text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CHECK (from_status IS DISTINCT FROM to_status)
);
CREATE INDEX order_status_history_order_idx ON order_status_history (order_id, created_at);

-- a cart the pharmacy keeps for later or for reordering; the live cart itself stays on the device
CREATE TABLE saved_cart (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id  uuid NOT NULL REFERENCES pharmacy (id) ON DELETE CASCADE,
    name         text NOT NULL CHECK (length(btrim(name)) > 0),
    created_by   uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX saved_cart_name_idx ON saved_cart (pharmacy_id, lower(btrim(name)));
CREATE TRIGGER saved_cart_updated_at BEFORE UPDATE ON saved_cart FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE saved_cart_line (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cart_id     uuid NOT NULL REFERENCES saved_cart (id) ON DELETE CASCADE,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE CASCADE,
    qty         integer NOT NULL CHECK (qty > 0),
    UNIQUE (cart_id, product_id)
);

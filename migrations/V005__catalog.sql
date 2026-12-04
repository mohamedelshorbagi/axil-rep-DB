-- AXILR-50 catalog: product lines and products. Prices are numeric(12,2) EGP.
-- The BE recalculates every order price from these rows; clients never own totals.

CREATE TABLE product_line (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (length(code) > 0),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    active      boolean NOT NULL DEFAULT true,
    sort_order  integer NOT NULL DEFAULT 0,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER product_line_updated_at BEFORE UPDATE ON product_line FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE product (
    id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code                   text NOT NULL UNIQUE CHECK (length(code) > 0),
    line_id                uuid NOT NULL REFERENCES product_line (id) ON DELETE RESTRICT,
    name_en                text NOT NULL,
    name_ar                text NOT NULL,
    dose                   text,
    pack                   text,
    pharmacy_price         numeric(12,2) NOT NULL CHECK (pharmacy_price >= 0),
    public_price           numeric(12,2) NOT NULL CHECK (public_price >= 0),
    product_discount_pct   numeric(5,2) NOT NULL DEFAULT 0 CHECK (product_discount_pct >= 0 AND product_discount_pct <= 100),
    description_en         text,
    description_ar         text,
    use_en                 text,
    use_ar                 text,
    how_to_en              text,
    how_to_ar              text,
    storage_en             text,
    storage_ar             text,
    -- auto: availability follows stock; available/unavailable: manual override by the warehouse or admin
    availability_override  text NOT NULL DEFAULT 'auto' CHECK (availability_override IN ('auto', 'available', 'unavailable')),
    active                 boolean NOT NULL DEFAULT true,
    created_at             timestamptz NOT NULL DEFAULT now(),
    updated_at             timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX product_line_idx ON product (line_id);
CREATE INDEX product_active_idx ON product (active, code);
CREATE TRIGGER product_updated_at BEFORE UPDATE ON product FOR EACH ROW EXECUTE FUNCTION set_updated_at();

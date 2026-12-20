-- AXILR-102 pricing/loyalty rules and master data. One database per company.
-- Master data tables are empty by design: each company supplies its own areas, specialties, classes, expense types.

CREATE TABLE pricing_rule (
    key          text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]*$'),
    value        numeric(14,4) NOT NULL CHECK (value >= 0),
    unit         text NOT NULL CHECK (unit IN ('percent', 'egp', 'points', 'months')),
    description  text NOT NULL DEFAULT '',
    updated_by   uuid REFERENCES app_user (id) ON DELETE SET NULL,
    updated_at   timestamptz NOT NULL DEFAULT now(),
    CHECK (unit <> 'percent' OR value <= 100)
);
CREATE TRIGGER pricing_rule_updated_at BEFORE UPDATE ON pricing_rule
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE area (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (length(code) > 0),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    parent_id   uuid REFERENCES area (id) ON DELETE RESTRICT,
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    CHECK (parent_id IS NULL OR parent_id <> id)
);
CREATE INDEX area_parent_idx ON area (parent_id);
CREATE TRIGGER area_updated_at BEFORE UPDATE ON area FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE specialty (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (length(code) > 0),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER specialty_updated_at BEFORE UPDATE ON specialty FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- classes group doctors (kind = doctor) or pharmacies (kind = pharmacy), for example A / B / C
CREATE TABLE customer_class (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind        text NOT NULL CHECK (kind IN ('doctor', 'pharmacy')),
    code        text NOT NULL CHECK (length(code) > 0),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (kind, code)
);
CREATE TRIGGER customer_class_updated_at BEFORE UPDATE ON customer_class FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE expense_type (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL UNIQUE CHECK (length(code) > 0),
    name_en     text NOT NULL,
    name_ar     text NOT NULL,
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER expense_type_updated_at BEFORE UPDATE ON expense_type FOR EACH ROW EXECUTE FUNCTION set_updated_at();

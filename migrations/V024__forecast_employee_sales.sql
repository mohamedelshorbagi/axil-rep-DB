-- AXILR-143 sales forecast and uploaded employee sales. Forward-only.
-- Forecast: the expected quantity of a product in a period (monthly), one row per period and product. Employee sales: figures the company uploads per
-- employee and month (an Excel/CSV import checked and previewed by the BE); each upload is kept as a batch and a month's figure for an employee
-- and product is replaced by a later upload.

CREATE TABLE forecast (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- first day of the month
    period       date NOT NULL CHECK (period = date_trunc('month', period)::date),
    product_id   uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    quantity     integer NOT NULL CHECK (quantity >= 0),
    set_by       uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (period, product_id)
);
CREATE INDEX forecast_product_idx ON forecast (product_id, period);
CREATE TRIGGER forecast_updated_at BEFORE UPDATE ON forecast FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- one row per uploaded file, so a figure can be traced back to the upload that set it
CREATE TABLE employee_sales_import (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    uploaded_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    original_name text CHECK (original_name IS NULL OR length(original_name) <= 255),
    row_count    integer NOT NULL CHECK (row_count >= 0),
    created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE employee_sales (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    import_id    uuid NOT NULL REFERENCES employee_sales_import (id) ON DELETE RESTRICT,
    employee_id  uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    -- first day of the month
    month        date NOT NULL CHECK (month = date_trunc('month', month)::date),
    -- the product, or empty for the employee's total
    product_id   uuid REFERENCES product (id) ON DELETE RESTRICT,
    quantity     integer CHECK (quantity IS NULL OR quantity >= 0),
    amount       numeric(14,2) NOT NULL CHECK (amount >= 0),
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);
-- one figure per employee, month and product (and one total per employee and month)
CREATE UNIQUE INDEX employee_sales_product_uq ON employee_sales (employee_id, month, product_id) WHERE product_id IS NOT NULL;
CREATE UNIQUE INDEX employee_sales_total_uq ON employee_sales (employee_id, month) WHERE product_id IS NULL;
CREATE INDEX employee_sales_month_idx ON employee_sales (month);
CREATE INDEX employee_sales_import_idx ON employee_sales (import_id);
CREATE TRIGGER employee_sales_updated_at BEFORE UPDATE ON employee_sales FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- AXILR-123 support for phones that work offline and sync later. Forward-only.
-- 1. A change log: every insert, update and delete on the data a phone downloads is noted (what, which row, when) with an increasing number, so the
--    phone asks "what changed after number N?" and downloads only that. The log keeps the pointer, not the data.
-- 2. A record of client operations: an operation a phone sends without a table of its own (for example "submit this week's plan") carries a client id,
--    and a retry of the same id returns the first result instead of repeating the work. The tables that store phone-made records already have a unique
--    client id of their own (client_visit_id, client_checkin_id, client_request_id ...).
-- 3. Reporting views and indexes the supervisor and manager screens read.

CREATE TABLE sync_change (
    seq         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entity      text NOT NULL CHECK (entity ~ '^[a-z][a-z_]*$'),
    entity_id   uuid NOT NULL,
    op          text NOT NULL CHECK (op IN ('upsert', 'delete')),
    changed_at  timestamptz NOT NULL DEFAULT now()
);
-- "what changed for this kind of data after number N"
CREATE INDEX sync_change_entity_idx ON sync_change (entity, seq);
-- the same row changed many times is read once: the newest entry per row
CREATE INDEX sync_change_row_idx ON sync_change (entity, entity_id, seq DESC);

-- the log is written only by the triggers below
CREATE FUNCTION sync_change_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' AND pg_trigger_depth() >= 2 THEN RETURN NEW; END IF;
    IF TG_OP = 'DELETE' AND current_setting('axil.sync_purge', true) = 'on' THEN RETURN OLD; END IF;
    RAISE EXCEPTION 'the sync change log is written by the database only (old entries may be purged by the maintenance job)' USING ERRCODE = 'check_violation';
END $$;
CREATE TRIGGER sync_change_guard BEFORE INSERT OR UPDATE OR DELETE ON sync_change FOR EACH ROW EXECUTE FUNCTION sync_change_guard();

-- trigger arguments: the entity name the phone knows, and the column that holds that entity's id on the changed table
CREATE FUNCTION track_change() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    id_col text := TG_ARGV[1];
    row_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        row_id := (to_jsonb(OLD) ->> id_col)::uuid;
        INSERT INTO sync_change (entity, entity_id, op) VALUES (TG_ARGV[0], row_id, CASE WHEN TG_ARGV[0] = TG_TABLE_NAME THEN 'delete' ELSE 'upsert' END);
        RETURN OLD;
    END IF;
    row_id := (to_jsonb(NEW) ->> id_col)::uuid;
    INSERT INTO sync_change (entity, entity_id, op) VALUES (TG_ARGV[0], row_id, 'upsert');
    RETURN NEW;
END $$;

CREATE TRIGGER track_doctor            AFTER INSERT OR UPDATE OR DELETE ON doctor            FOR EACH ROW EXECUTE FUNCTION track_change('doctor', 'id');
CREATE TRIGGER track_doctor_assignment AFTER INSERT OR UPDATE OR DELETE ON doctor_assignment FOR EACH ROW EXECUTE FUNCTION track_change('doctor', 'doctor_id');
CREATE TRIGGER track_doctor_pharmacy   AFTER INSERT OR UPDATE OR DELETE ON doctor_pharmacy   FOR EACH ROW EXECUTE FUNCTION track_change('doctor', 'doctor_id');
CREATE TRIGGER track_pharmacy          AFTER INSERT OR UPDATE OR DELETE ON pharmacy          FOR EACH ROW EXECUTE FUNCTION track_change('pharmacy', 'id');
CREATE TRIGGER track_product           AFTER INSERT OR UPDATE OR DELETE ON product           FOR EACH ROW EXECUTE FUNCTION track_change('product', 'id');
CREATE TRIGGER track_product_line      AFTER INSERT OR UPDATE OR DELETE ON product_line      FOR EACH ROW EXECUTE FUNCTION track_change('product_line', 'id');
CREATE TRIGGER track_weekly_plan       AFTER INSERT OR UPDATE OR DELETE ON weekly_plan       FOR EACH ROW EXECUTE FUNCTION track_change('weekly_plan', 'id');
CREATE TRIGGER track_plan_day          AFTER INSERT OR UPDATE OR DELETE ON plan_day          FOR EACH ROW EXECUTE FUNCTION track_change('weekly_plan', 'plan_id');
CREATE TRIGGER track_plan_item         AFTER INSERT OR UPDATE OR DELETE ON plan_item         FOR EACH ROW EXECUTE FUNCTION track_change('weekly_plan', 'plan_id');
CREATE TRIGGER track_deck_version      AFTER INSERT OR UPDATE OR DELETE ON deck_version      FOR EACH ROW EXECUTE FUNCTION track_change('deck_version', 'id');
CREATE TRIGGER track_delivery          AFTER INSERT OR UPDATE OR DELETE ON delivery_assignment FOR EACH ROW EXECUTE FUNCTION track_change('delivery_assignment', 'id');

-- ---- client operations -----------------------------------------------------------------------------------------------------------------------
CREATE TABLE client_operation (
    client_id    uuid PRIMARY KEY,
    user_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    kind         text NOT NULL CHECK (kind ~ '^[a-z][a-z_.]*$'),
    -- what the first run produced, returned again on a retry
    result       jsonb,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX client_operation_user_idx ON client_operation (user_id, created_at DESC);

-- ---- reporting -------------------------------------------------------------------------------------------------------------------------------
-- the supervisor's list of check-ins to look at: outside the zone or reported as mocked, from deliveries and from visits
CREATE VIEW flagged_checkin AS
SELECT 'delivery'::text AS source, c.id, c.user_id AS rep_id, c.created_at, c.within_zone, c.mock_location, c.distance_m, c.reason, c.assignment_id AS ref_id
FROM checkin c WHERE NOT c.within_zone OR c.mock_location
UNION ALL
SELECT 'visit'::text, v.id, v.rep_id, v.created_at, v.within_zone, v.mock_location, v.distance_m, v.reason, v.id
FROM visit v WHERE NOT v.within_zone OR v.mock_location;

-- each doctor's and pharmacy's latest visit, for coverage and "not visited for N days" lists
CREATE VIEW last_visit AS
SELECT DISTINCT ON (coalesce(doctor_id, pharmacy_id))
       coalesce(doctor_id, pharmacy_id) AS target_id, CASE WHEN doctor_id IS NOT NULL THEN 'doctor' ELSE 'pharmacy' END AS target_type,
       rep_id, id AS visit_id, created_at AS visited_at
FROM visit
ORDER BY coalesce(doctor_id, pharmacy_id), created_at DESC;
CREATE INDEX visit_created_idx ON visit (created_at);
CREATE INDEX visit_status_idx ON visit (status, rep_id) WHERE status = 'checked_in';

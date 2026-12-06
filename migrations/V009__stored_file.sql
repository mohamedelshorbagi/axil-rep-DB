-- AXILR-124 file metadata and retention. The bytes live in file storage (local disk or S3-compatible, chosen per company by the BE);
-- this table is the record of every stored file: who owns it, where it is, how big and when it may be purged.
-- Used by delivery proof photos, invoices, receipts, decks and visit photos. Forward-only.
-- Retention is `retention.files_years` in company_setting (2 by default, edited per company): when a file is inserted without an
-- expiry the trigger below sets it from that setting. Changing the setting later does not move expiries already set.

CREATE TABLE stored_file (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- what the file belongs to, e.g. ('delivery_pod', <delivery id>), ('invoice', <supplier invoice id>), ('deck_version', ...)
    owner_type     text NOT NULL CHECK (owner_type ~ '^[a-z][a-z_]*$'),
    owner_id       uuid NOT NULL,
    -- where the storage adapter keeps it (a path or object key); one row per stored object
    storage_key    text NOT NULL UNIQUE CHECK (length(btrim(storage_key)) > 0 AND length(storage_key) <= 500),
    original_name  text CHECK (original_name IS NULL OR length(original_name) <= 255),
    content_type   text NOT NULL CHECK (content_type ~ '^[a-z0-9][a-z0-9.+-]*/[a-z0-9][a-z0-9.+-]*$'),
    size_bytes     bigint NOT NULL CHECK (size_bytes > 0),
    uploaded_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    -- the file may be purged from this moment on; filled from the company retention setting when left out
    expires_at     timestamptz NOT NULL,
    -- set by the retention job when it has removed the stored object; the row stays as a record
    purged_at      timestamptz,

    CHECK (expires_at > created_at),
    CHECK (purged_at IS NULL OR purged_at >= created_at)
);
-- everything that belongs to one owner (a delivery, an invoice ...)
CREATE INDEX stored_file_owner_idx ON stored_file (owner_type, owner_id);
-- the retention job: files past their expiry whose object is still stored, oldest first
CREATE INDEX stored_file_retention_idx ON stored_file (expires_at) WHERE purged_at IS NULL;

CREATE FUNCTION stored_file_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    years numeric;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.expires_at IS NULL THEN
            SELECT (value #>> '{}')::numeric INTO years FROM company_setting
             WHERE key = 'retention.files_years' AND jsonb_typeof(value) = 'number';
            IF years IS NULL OR years <= 0 THEN years := 2; END IF;
            NEW.expires_at := NEW.created_at + (interval '1 year' * years::float8);
        END IF;
        IF NEW.purged_at IS NOT NULL THEN
            RAISE EXCEPTION 'a file cannot be inserted already purged' USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    -- what was stored never changes: only the expiry (to keep a file longer) and the purge mark may be updated
    IF NEW.owner_type <> OLD.owner_type OR NEW.owner_id <> OLD.owner_id OR NEW.storage_key <> OLD.storage_key
       OR NEW.content_type <> OLD.content_type OR NEW.size_bytes <> OLD.size_bytes OR NEW.created_at <> OLD.created_at
       OR NEW.original_name IS DISTINCT FROM OLD.original_name THEN
        RAISE EXCEPTION 'a stored file cannot be changed, only its expiry and purge mark' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.purged_at IS NOT NULL AND (NEW.purged_at IS DISTINCT FROM OLD.purged_at OR NEW.expires_at <> OLD.expires_at) THEN
        RAISE EXCEPTION 'a purged file cannot change' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER stored_file_guard BEFORE INSERT OR UPDATE ON stored_file FOR EACH ROW EXECUTE FUNCTION stored_file_guard();

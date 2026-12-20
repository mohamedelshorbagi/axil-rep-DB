-- AXILR-55 pharmacies, registration requests and document references.
-- File bytes live outside the database; documents hold a storage reference until the file metadata table (AXILR-124) exists.

CREATE TABLE pharmacy (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    system_code          text NOT NULL UNIQUE CHECK (length(system_code) > 0),
    name                 text NOT NULL,
    owner_name           text,
    phone                text,
    license_no           text,
    commercial_register  text,
    tax_no               text,
    area_id              uuid REFERENCES area (id) ON DELETE RESTRICT,
    address              text,
    latitude             numeric(9,6) CHECK (latitude BETWEEN -90 AND 90),
    longitude            numeric(9,6) CHECK (longitude BETWEEN -180 AND 180),
    app_registered       boolean NOT NULL DEFAULT false,
    -- the pharmacy's own sign-in account (phone based), set when its registration is approved
    app_user_id          uuid UNIQUE REFERENCES app_user (id) ON DELETE SET NULL,
    class_id             uuid REFERENCES customer_class (id) ON DELETE SET NULL,
    added_by             uuid REFERENCES app_user (id) ON DELETE SET NULL,
    active               boolean NOT NULL DEFAULT true,
    created_at           timestamptz NOT NULL DEFAULT now(),
    updated_at           timestamptz NOT NULL DEFAULT now(),
    CHECK ((latitude IS NULL) = (longitude IS NULL)),
    CHECK (NOT app_registered OR app_user_id IS NOT NULL)
);
CREATE INDEX pharmacy_area_idx ON pharmacy (area_id);
CREATE INDEX pharmacy_phone_idx ON pharmacy (phone);
CREATE TRIGGER pharmacy_updated_at BEFORE UPDATE ON pharmacy FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- a request either names an existing pharmacy code (pharmacy_id set) or carries the details of a new pharmacy
CREATE TABLE registration_request (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id          uuid REFERENCES pharmacy (id) ON DELETE CASCADE,
    requested_code       text,
    name                 text,
    owner_name           text,
    phone                text NOT NULL CHECK (length(phone) > 0),
    license_no           text,
    commercial_register  text,
    tax_no               text,
    area_id              uuid REFERENCES area (id) ON DELETE SET NULL,
    address              text,
    latitude             numeric(9,6) CHECK (latitude BETWEEN -90 AND 90),
    longitude            numeric(9,6) CHECK (longitude BETWEEN -180 AND 180),
    status               text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    reason               text,
    reviewed_by          uuid REFERENCES app_user (id) ON DELETE SET NULL,
    reviewed_at          timestamptz,
    created_at           timestamptz NOT NULL DEFAULT now(),
    updated_at           timestamptz NOT NULL DEFAULT now(),
    CHECK (pharmacy_id IS NOT NULL OR name IS NOT NULL),
    CHECK ((latitude IS NULL) = (longitude IS NULL)),
    CHECK (status <> 'rejected' OR (reason IS NOT NULL AND length(btrim(reason)) > 0)),
    CHECK (status = 'pending' OR reviewed_at IS NOT NULL)
);
CREATE INDEX registration_request_status_idx ON registration_request (status, created_at);
-- at most one open request per existing pharmacy code
CREATE UNIQUE INDEX registration_request_one_pending_idx ON registration_request (pharmacy_id) WHERE status = 'pending' AND pharmacy_id IS NOT NULL;
CREATE TRIGGER registration_request_updated_at BEFORE UPDATE ON registration_request FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE pharmacy_document (
    id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id              uuid REFERENCES pharmacy (id) ON DELETE CASCADE,
    registration_request_id  uuid REFERENCES registration_request (id) ON DELETE CASCADE,
    kind                     text NOT NULL CHECK (kind IN ('license', 'commercial_register', 'tax_card', 'other')),
    storage_ref              text NOT NULL CHECK (length(storage_ref) > 0),
    file_name                text,
    created_at               timestamptz NOT NULL DEFAULT now(),
    CHECK (pharmacy_id IS NOT NULL OR registration_request_id IS NOT NULL)
);
CREATE INDEX pharmacy_document_pharmacy_idx ON pharmacy_document (pharmacy_id);
CREATE INDEX pharmacy_document_request_idx ON pharmacy_document (registration_request_id);

-- the SMS log may now reference the pharmacy (column was created without a key in V002)
ALTER TABLE sms_messages
    ADD CONSTRAINT sms_messages_pharmacy_id_fkey FOREIGN KEY (pharmacy_id) REFERENCES pharmacy (id) ON DELETE SET NULL;

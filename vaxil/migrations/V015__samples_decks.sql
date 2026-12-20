-- AXILR-111 samples held by each rep and e-detailing decks. Forward-only.
-- Samples: a rep holds a balance per product. The balance changes only through sample_movement (the manager allocates, the rep hands samples out
-- on a visit, returns or is adjusted); a movement that would take a balance below zero is refused, so sample stock never goes negative.
-- Decks: a presentation with versions (draft, then published and locked). The phone records how long each slide was shown during a visit.

CREATE TABLE sample_balance (
    rep_id      uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    product_id  uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    units       integer NOT NULL DEFAULT 0 CHECK (units >= 0),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (rep_id, product_id)
);

CREATE TABLE sample_movement (
    id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rep_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE RESTRICT,
    product_id   uuid NOT NULL REFERENCES product (id) ON DELETE RESTRICT,
    type         text NOT NULL CHECK (type IN ('allocation', 'visit', 'return', 'adjustment')),
    units        integer NOT NULL CHECK (units <> 0),
    -- the sample line this movement hands out, for type 'visit'
    visit_sample_id uuid UNIQUE REFERENCES visit_sample (id) ON DELETE RESTRICT,
    user_id      uuid REFERENCES app_user (id) ON DELETE SET NULL,
    note         text CHECK (note IS NULL OR length(note) <= 500),
    created_at   timestamptz NOT NULL DEFAULT now(),

    CHECK (type <> 'allocation' OR units > 0),
    CHECK (type NOT IN ('visit', 'return') OR units < 0),
    CHECK ((type = 'visit') = (visit_sample_id IS NOT NULL)),
    CHECK (type <> 'adjustment' OR length(btrim(coalesce(note, ''))) > 0)
);
CREATE INDEX sample_movement_rep_idx ON sample_movement (rep_id, product_id, created_at);

CREATE FUNCTION sample_movement_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.user_id IS NOT NULL AND NEW.user_id IS NULL
       AND NEW.rep_id = OLD.rep_id AND NEW.product_id = OLD.product_id AND NEW.type = OLD.type AND NEW.units = OLD.units
       AND NEW.visit_sample_id IS NOT DISTINCT FROM OLD.visit_sample_id AND NEW.note IS NOT DISTINCT FROM OLD.note AND NEW.created_at = OLD.created_at THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'the sample movement log is append-only' USING ERRCODE = 'check_violation';
END $$;
CREATE TRIGGER sample_movement_append_only BEFORE UPDATE OR DELETE ON sample_movement FOR EACH ROW EXECUTE FUNCTION sample_movement_append_only();
CREATE TRIGGER sample_movement_no_truncate BEFORE TRUNCATE ON sample_movement FOR EACH STATEMENT EXECUTE FUNCTION sample_movement_append_only();

-- apply to the balance; the balance's CHECK (units >= 0) refuses a movement that would go below zero and the movement is rolled back
CREATE FUNCTION sample_movement_apply() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- the row is updated first: an insert proposing a negative number would fail its CHECK before ON CONFLICT could add it to the balance
    UPDATE sample_balance SET units = units + NEW.units, updated_at = now() WHERE rep_id = NEW.rep_id AND product_id = NEW.product_id;
    IF NOT FOUND THEN
        INSERT INTO sample_balance (rep_id, product_id, units) VALUES (NEW.rep_id, NEW.product_id, NEW.units);
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER sample_movement_apply AFTER INSERT ON sample_movement FOR EACH ROW EXECUTE FUNCTION sample_movement_apply();

-- nobody edits a balance by hand: it moves only with a movement
CREATE FUNCTION sample_balance_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF pg_trigger_depth() < 2 THEN
        RAISE EXCEPTION 'a sample balance changes only through a movement' USING ERRCODE = 'check_violation';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER sample_balance_guard BEFORE INSERT OR UPDATE OR DELETE ON sample_balance FOR EACH ROW EXECUTE FUNCTION sample_balance_guard();

-- ---- decks -----------------------------------------------------------------------------------------------------------------------------------
CREATE TABLE deck (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    title       text NOT NULL CHECK (length(btrim(title)) > 0 AND length(title) <= 200),
    -- optional link to a product line the deck presents
    line_id     uuid REFERENCES product_line (id) ON DELETE SET NULL,
    active      boolean NOT NULL DEFAULT true,
    created_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER deck_updated_at BEFORE UPDATE ON deck FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- a version is a draft until published; a published version never changes (a change is a new version). Reps receive the latest published one.
CREATE TABLE deck_version (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    deck_id       uuid NOT NULL REFERENCES deck (id) ON DELETE RESTRICT,
    version_no    integer NOT NULL CHECK (version_no >= 1),
    -- pdf, PowerPoint, Word, image or video, kept in file storage (stored_file owner_type 'deck_version')
    kind          text NOT NULL CHECK (kind IN ('pdf', 'pptx', 'docx', 'image', 'video')),
    file_id       uuid NOT NULL UNIQUE REFERENCES stored_file (id) ON DELETE RESTRICT,
    slide_count   integer CHECK (slide_count IS NULL OR slide_count >= 1),
    status        text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published')),
    published_at  timestamptz,
    published_by  uuid REFERENCES app_user (id) ON DELETE SET NULL,
    note          text CHECK (note IS NULL OR length(note) <= 500),
    created_by    uuid REFERENCES app_user (id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE (deck_id, version_no),
    CHECK ((status = 'published') = (published_at IS NOT NULL))
);
-- the version a rep gets: the latest published
CREATE INDEX deck_version_published_idx ON deck_version (deck_id, version_no DESC) WHERE status = 'published';

CREATE FUNCTION deck_version_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status = 'published' THEN RAISE EXCEPTION 'a published deck version cannot be deleted' USING ERRCODE = 'check_violation'; END IF;
        RETURN OLD;
    END IF;
    IF OLD.status = 'published' THEN
        RAISE EXCEPTION 'a published deck version is locked' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.deck_id <> OLD.deck_id OR NEW.version_no <> OLD.version_no THEN
        RAISE EXCEPTION 'a version cannot move to another deck or number' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER deck_version_guard BEFORE UPDATE OR DELETE ON deck_version FOR EACH ROW EXECUTE FUNCTION deck_version_guard();

-- how long each slide was shown during a visit (recorded on the phone, uploaded at sync)
CREATE TABLE slide_usage_event (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    visit_id         uuid NOT NULL REFERENCES visit (id) ON DELETE RESTRICT,
    deck_version_id  uuid NOT NULL REFERENCES deck_version (id) ON DELETE RESTRICT,
    slide_no         integer NOT NULL CHECK (slide_no >= 1),
    seconds          integer NOT NULL CHECK (seconds >= 0),
    shown_at         timestamptz,
    client_event_id  uuid NOT NULL UNIQUE,
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX slide_usage_visit_idx ON slide_usage_event (visit_id);
CREATE INDEX slide_usage_deck_idx ON slide_usage_event (deck_version_id, slide_no);

CREATE FUNCTION slide_usage_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    n integer;
    st text;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        RAISE EXCEPTION 'slide usage is a record and cannot be changed' USING ERRCODE = 'check_violation';
    END IF;
    SELECT slide_count, status INTO n, st FROM deck_version WHERE id = NEW.deck_version_id;
    IF st <> 'published' THEN
        RAISE EXCEPTION 'only a published deck version is presented' USING ERRCODE = 'check_violation';
    END IF;
    IF n IS NOT NULL AND NEW.slide_no > n THEN
        RAISE EXCEPTION 'slide % is beyond the deck''s % slides', NEW.slide_no, n USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER slide_usage_guard BEFORE INSERT OR UPDATE OR DELETE ON slide_usage_event FOR EACH ROW EXECUTE FUNCTION slide_usage_guard();

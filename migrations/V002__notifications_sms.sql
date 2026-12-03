-- AXILR-120 notifications, device tokens and the separate sms_messages table.
-- Forward-only. sms_messages is NOT the notification table: every outgoing SMS is one row here.
-- pharmacy_id has no foreign key yet; the pharmacy table arrives with AXILR-55 and adds the FK.

CREATE TABLE notification (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    event_type  text NOT NULL CHECK (event_type ~ '^[a-z][a-z_.]*$'),
    title_en    text NOT NULL,
    title_ar    text NOT NULL,
    body_en     text NOT NULL,
    body_ar     text NOT NULL,
    -- optional deep link target, e.g. order id
    ref_type    text,
    ref_id      uuid,
    read_at     timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CHECK ((ref_type IS NULL) = (ref_id IS NULL))
);
CREATE INDEX notification_user_unread_idx ON notification (user_id, created_at DESC) WHERE read_at IS NULL;
CREATE INDEX notification_user_idx ON notification (user_id, created_at DESC);

CREATE TABLE device_token (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    platform      text NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
    token         text NOT NULL CHECK (length(token) > 0),
    last_seen_at  timestamptz NOT NULL DEFAULT now(),
    created_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE (token)
);
CREATE INDEX device_token_user_idx ON device_token (user_id);

CREATE TABLE sms_messages (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    recipient_phone      text NOT NULL CHECK (length(recipient_phone) > 0),
    user_id              uuid REFERENCES app_user (id) ON DELETE SET NULL,
    pharmacy_id          uuid,
    event_type           text NOT NULL CHECK (event_type ~ '^[a-z][a-z_.]*$'),
    body                 text NOT NULL,
    language             text NOT NULL DEFAULT 'en' CHECK (language IN ('en', 'ar')),
    provider             text,
    provider_message_id  text,
    status               text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'sent', 'delivered', 'failed')),
    error                text,
    attempts             integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at           timestamptz NOT NULL DEFAULT now(),
    sent_at              timestamptz,
    delivered_at         timestamptz,
    CHECK (status <> 'failed' OR error IS NOT NULL),
    CHECK (status NOT IN ('sent', 'delivered') OR sent_at IS NOT NULL),
    CHECK (status <> 'delivered' OR delivered_at IS NOT NULL)
);
CREATE INDEX sms_messages_status_idx ON sms_messages (status, created_at);
CREATE INDEX sms_messages_phone_idx ON sms_messages (recipient_phone, created_at DESC);
CREATE INDEX sms_messages_event_idx ON sms_messages (event_type, created_at DESC);

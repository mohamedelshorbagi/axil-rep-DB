-- AXILR-148 per-pharmacy SMS switches and web push subscriptions. Forward-only.
-- The prototype lets a pharmacy turn off three kinds of SMS: special-discount decisions, new offers (when the offer's creator picked SMS) and loyalty
-- points. All default on. Password links and resets are always sent and have no switch. Web push (browser notifications) needs a subscription per
-- browser, which the BE uses with the push service; mobile apps keep using device_token.

ALTER TABLE pharmacy
    ADD COLUMN sms_special_discount boolean NOT NULL DEFAULT true,
    ADD COLUMN sms_offers           boolean NOT NULL DEFAULT true,
    ADD COLUMN sms_points           boolean NOT NULL DEFAULT true;

CREATE TABLE web_push_subscription (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    -- the push service address of this browser and its keys (from the browser's subscription)
    endpoint    text NOT NULL CHECK (length(endpoint) > 0 AND length(endpoint) <= 2000),
    p256dh      text NOT NULL CHECK (length(p256dh) > 0),
    auth        text NOT NULL CHECK (length(auth) > 0),
    user_agent  text CHECK (user_agent IS NULL OR length(user_agent) <= 500),
    created_at  timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (endpoint)
);
CREATE INDEX web_push_subscription_user_idx ON web_push_subscription (user_id);

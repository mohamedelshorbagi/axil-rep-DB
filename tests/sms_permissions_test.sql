\set ON_ERROR_STOP on
DO $$ BEGIN
  IF (SELECT count(*) FROM permission WHERE code IN ('sms.view', 'sms.resend')) <> 2 THEN RAISE EXCEPTION 'FAIL sms permissions not seeded'; END IF;
  IF (SELECT count(*) FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code = 'admin' AND p.code IN ('sms.view', 'sms.resend')) <> 2 THEN RAISE EXCEPTION 'FAIL admin lacks an sms permission'; END IF;
  IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code <> 'admin' AND p.code LIKE 'sms.%') THEN RAISE EXCEPTION 'FAIL a non-admin role holds an sms permission'; END IF;
  RAISE NOTICE 'PASS sms.view and sms.resend seeded, admin only';
END $$;

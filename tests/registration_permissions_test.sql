\set ON_ERROR_STOP on
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM permission WHERE code = 'registrations.review') THEN RAISE EXCEPTION 'FAIL registrations.review not seeded'; END IF;
  IF (SELECT count(*) FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE p.code = 'registrations.review' AND r.code IN ('admin', 'tele_sales')) <> 2 THEN RAISE EXCEPTION 'FAIL admin and tele sales must hold registrations.review'; END IF;
  IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE p.code = 'registrations.review' AND r.code NOT IN ('admin', 'tele_sales')) THEN RAISE EXCEPTION 'FAIL an unexpected role holds registrations.review'; END IF;
  RAISE NOTICE 'PASS registrations.review seeded (admin, tele sales)';
END $$;

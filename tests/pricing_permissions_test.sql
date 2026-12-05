\set ON_ERROR_STOP on
DO $$ BEGIN
  IF (SELECT count(*) FROM permission WHERE code IN ('pricing.manage', 'master_data.manage')) <> 2 THEN RAISE EXCEPTION 'FAIL pricing permissions not seeded'; END IF;
  IF (SELECT count(*) FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code = 'admin' AND p.code IN ('pricing.manage', 'master_data.manage')) <> 2 THEN RAISE EXCEPTION 'FAIL admin lacks a pricing permission'; END IF;
  IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code <> 'admin' AND p.code IN ('pricing.manage', 'master_data.manage')) THEN RAISE EXCEPTION 'FAIL a non-admin role holds a pricing permission'; END IF;
  RAISE NOTICE 'PASS pricing.manage and master_data.manage seeded, admin only';
END $$;

\set ON_ERROR_STOP on
DO $$ BEGIN
  IF (SELECT count(*) FROM permission WHERE code IN ('catalog.manage', 'catalog.availability')) <> 2 THEN RAISE EXCEPTION 'FAIL catalog permissions not seeded'; END IF;
  IF (SELECT count(*) FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code = 'admin' AND p.code IN ('catalog.manage', 'catalog.availability')) <> 2 THEN RAISE EXCEPTION 'FAIL admin lacks a catalog permission'; END IF;
  IF NOT EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE r.code = 'warehouse_manager' AND p.code = 'catalog.availability') THEN RAISE EXCEPTION 'FAIL warehouse manager lacks catalog.availability'; END IF;
  IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE p.code = 'catalog.manage' AND r.code <> 'admin') THEN RAISE EXCEPTION 'FAIL a non-admin role holds catalog.manage'; END IF;
  IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE p.code = 'catalog.availability' AND r.code NOT IN ('admin', 'warehouse_manager')) THEN RAISE EXCEPTION 'FAIL an unexpected role holds catalog.availability'; END IF;
  RAISE NOTICE 'PASS catalog.manage (admin) and catalog.availability (admin, warehouse manager) seeded';
END $$;

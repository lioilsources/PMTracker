-- ============================================================
-- PMTracker — Nobody promotes themselves
-- 20261218020000_protect_profile_columns.sql
-- ============================================================
-- 1) The policy profiles_update_own lets a signed-in user update their own
--    row, and RLS cannot limit which columns. A member could set their own
--    role to admin, pick another manager or move to another company with one
--    request. A trigger now allows only an admin to change role, manager_id
--    and company_id, and nobody to move a profile to another company.
-- 2) The policy profiles_admin_all had no company filter: an admin of one
--    company could read and rewrite profiles of every company.
--
-- Requests without a signed-in user (the secret key used by
-- scripts/setup-company.mjs, migrations, the SQL editor) are not limited.

CREATE OR REPLACE FUNCTION protect_profile_columns() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.company_id IS DISTINCT FROM OLD.company_id THEN
    RAISE EXCEPTION 'A profile cannot be moved to another account or company'
      USING ERRCODE = '42501';
  END IF;

  IF (NEW.role IS DISTINCT FROM OLD.role
      OR NEW.manager_id IS DISTINCT FROM OLD.manager_id)
     AND NOT COALESCE(is_admin(), FALSE) THEN
    RAISE EXCEPTION 'Only an admin can change a role or a manager'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION protect_profile_columns() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_profiles_protect_columns ON profiles;
CREATE TRIGGER trg_profiles_protect_columns
  BEFORE UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION protect_profile_columns();

DROP POLICY IF EXISTS "profiles_admin_all" ON profiles;
CREATE POLICY "profiles_admin_all" ON profiles FOR ALL
  USING (is_admin() AND company_id = get_my_company_id())
  WITH CHECK (is_admin() AND company_id = get_my_company_id());

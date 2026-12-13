-- Profile fields that clients must not write, and in-app account deletion.
--
-- 1. The profile email is a copy of the account email. A client could set it
--    to someone else's address and, through the UNIQUE constraint, make that
--    person's sign-up fail in create_liftcycle_profile. Uniqueness already
--    lives in auth.users, so the copy loses its constraint and API clients
--    can no longer change it.
-- 2. use_kg changed with a plain UPDATE left every stored weight in the old
--    unit (and NewAsana reading them as the new one). Only
--    change_weight_units, which converts the weights in the same
--    transaction, may change it now.
-- 3. delete_user removes the auth account; every table cascades from it.
--
-- Backward compatible: current app versions never change email or use_kg
-- with an UPDATE, so this can be applied before the next release.
BEGIN;

DO $$
DECLARE c TEXT;
BEGIN
  FOR c IN
    SELECT con.conname FROM pg_constraint con
    JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = ANY(con.conkey)
    WHERE con.conrelid = 'public.users'::regclass AND con.contype = 'u'
      AND array_length(con.conkey, 1) = 1 AND a.attname = 'email'
  LOOP
    EXECUTE format('ALTER TABLE public.users DROP CONSTRAINT %I', c);
  END LOOP;
END $$;

-- Undo any copy that drifted from (or was pointed away from) the account email.
UPDATE public.users u SET email = a.email, updated_at = now()
  FROM auth.users a
  WHERE a.id = u.id AND a.email IS NOT NULL AND u.email IS DISTINCT FROM a.email;

-- Applies to API requests only (roles anon and authenticated): migrations,
-- the dashboard and service-role jobs can still repair data.
CREATE OR REPLACE FUNCTION public.guard_user_profile()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF NEW.email IS DISTINCT FROM OLD.email THEN
      RAISE EXCEPTION 'The profile email follows the account email'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF NEW.use_kg IS DISTINCT FROM OLD.use_kg
       AND current_setting('liftcycle.changing_units', true) IS DISTINCT FROM 'on' THEN
      RAISE EXCEPTION 'Units change only through change_weight_units'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_user_profile() FROM PUBLIC;
DROP TRIGGER IF EXISTS guard_user_profile ON public.users;
CREATE TRIGGER guard_user_profile BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.guard_user_profile();

-- Same body as in 20260923_120000_data_integrity, plus the transaction-local
-- flag that lets the guard accept this one use_kg change. Clients cannot set
-- the flag: PostgREST runs no SQL of theirs, only exposed functions.
CREATE OR REPLACE FUNCTION public.change_weight_units(p_use_kg BOOLEAN)
RETURNS JSONB LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_user public.users;
  v_factor NUMERIC;
BEGIN
  IF p_use_kg IS NULL THEN RAISE EXCEPTION 'Units are required'; END IF;
  SELECT * INTO v_user FROM public.users WHERE id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF v_user.use_kg IS DISTINCT FROM p_use_kg THEN
    v_factor := CASE WHEN p_use_kg THEN 0.45359237 ELSE 1 / 0.45359237 END;
    UPDATE public.set_logs SET weight = weight * v_factor, updated_at = now()
      WHERE workout_log_id IN (SELECT id FROM public.workout_logs WHERE user_id = auth.uid());
    UPDATE public.body_metrics SET weight = weight * v_factor, updated_at = now()
      WHERE user_id = auth.uid() AND weight IS NOT NULL;
    PERFORM set_config('liftcycle.changing_units', 'on', true);
    UPDATE public.users SET use_kg = p_use_kg, updated_at = now()
      WHERE id = auth.uid() RETURNING * INTO v_user;
    PERFORM set_config('liftcycle.changing_units', '', true);
  END IF;
  RETURN to_jsonb(v_user);
END;
$$;
REVOKE ALL ON FUNCTION public.change_weight_units(BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.change_weight_units(BOOLEAN) TO authenticated;

-- Deletes the caller's own account. public.users cascades from auth.users and
-- every other table from public.users; the deferred history foreign keys are
-- satisfied at commit because the whole account goes in one statement.
CREATE OR REPLACE FUNCTION public.delete_user()
RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user UUID := auth.uid();
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  DELETE FROM auth.users WHERE id = v_user;
  IF NOT FOUND THEN RAISE EXCEPTION 'Account not found'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.delete_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_user() TO authenticated;

COMMIT;

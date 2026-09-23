BEGIN;

ALTER TABLE public.exercises
  ADD COLUMN IF NOT EXISTS video_url TEXT,
  ADD COLUMN IF NOT EXISTS last_set_intensity_technique TEXT,
  ADD COLUMN IF NOT EXISTS warmup_sets INT,
  ADD COLUMN IF NOT EXISTS working_sets INT,
  ADD COLUMN IF NOT EXISTS reps_min INT,
  ADD COLUMN IF NOT EXISTS reps_max INT,
  ADD COLUMN IF NOT EXISTS early_set_rpe NUMERIC(3, 1),
  ADD COLUMN IF NOT EXISTS last_set_rpe NUMERIC(3, 1),
  ADD COLUMN IF NOT EXISTS rest_seconds INT;
ALTER TABLE public.programs ADD COLUMN IF NOT EXISTS max_cycles INT;
ALTER TABLE public.body_metrics ADD COLUMN IF NOT EXISTS steps INT;

-- Keep measurements precise when converting repeatedly between kg and lb.
ALTER TABLE public.set_logs ALTER COLUMN weight TYPE NUMERIC;
ALTER TABLE public.body_metrics ALTER COLUMN weight TYPE NUMERIC;

-- A template with history cannot be deleted. Account deletion remains cascading.
ALTER TABLE public.workout_logs DROP CONSTRAINT IF EXISTS workout_logs_session_type_id_fkey;
ALTER TABLE public.workout_logs ADD CONSTRAINT workout_logs_session_type_id_fkey
  FOREIGN KEY (session_type_id) REFERENCES public.session_types(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE public.workout_logs DROP CONSTRAINT IF EXISTS workout_logs_program_id_fkey;
ALTER TABLE public.workout_logs ADD CONSTRAINT workout_logs_program_id_fkey
  FOREIGN KEY (program_id) REFERENCES public.programs(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE public.set_logs DROP CONSTRAINT IF EXISTS set_logs_exercise_id_fkey;
ALTER TABLE public.set_logs ADD CONSTRAINT set_logs_exercise_id_fkey
  FOREIGN KEY (exercise_id) REFERENCES public.exercises(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;

DROP POLICY IF EXISTS "Users can insert own profile" ON public.users;
CREATE POLICY "Users can insert own profile" ON public.users FOR INSERT
  WITH CHECK (auth.uid() = id);
DROP POLICY IF EXISTS "Users can update own profile" ON public.users;
CREATE POLICY "Users can update own profile" ON public.users FOR UPDATE
  USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

-- Email confirmation may leave signUp without a session. Profile creation must
-- happen on the server, not through an anonymous INSERT with permissive RLS.
CREATE OR REPLACE FUNCTION public.create_liftcycle_profile()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.users (id, name, email)
  VALUES (NEW.id, split_part(NEW.email, '@', 1), NEW.email)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.create_liftcycle_profile() FROM PUBLIC;
DROP TRIGGER IF EXISTS create_liftcycle_profile ON auth.users;
CREATE TRIGGER create_liftcycle_profile AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.create_liftcycle_profile();

CREATE OR REPLACE FUNCTION public.complete_workout(
  p_workout_id UUID, p_sets JSONB, p_use_kg BOOLEAN
) RETURNS VOID LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_user public.users;
  v_workout public.workout_logs;
BEGIN
  -- Same lock order as unit conversion. Serializes completion with conversion.
  SELECT * INTO v_user FROM public.users WHERE id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  SELECT * INTO v_workout FROM public.workout_logs
    WHERE id = p_workout_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Workout not found'; END IF;
  -- A lost HTTP response can be retried without overwriting a completed workout.
  IF v_workout.is_completed THEN RETURN; END IF;
  IF p_use_kg IS DISTINCT FROM v_user.use_kg THEN RAISE EXCEPTION 'units_changed'; END IF;
  IF p_sets IS NULL OR jsonb_typeof(p_sets) <> 'array' THEN
    RAISE EXCEPTION 'Expected a nonempty set array';
  END IF;
  IF jsonb_array_length(p_sets) = 0 THEN RAISE EXCEPTION 'Expected a nonempty set array'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_populate_recordset(NULL::public.set_logs, p_sets) s
    WHERE s.id IS NULL OR s.workout_log_id IS DISTINCT FROM p_workout_id
      OR s.weight IS NULL OR s.weight < 0 OR s.weight::TEXT IN ('NaN', 'Infinity', '-Infinity')
      OR s.reps IS NULL OR s.reps <= 0 OR s.set_number IS NULL OR s.set_number <= 0
      OR (s.rpe IS NOT NULL AND (s.rpe < 1 OR s.rpe > 10))
      OR NOT EXISTS (SELECT 1 FROM public.exercises e WHERE e.id = s.exercise_id AND e.user_id = auth.uid())
  ) THEN RAISE EXCEPTION 'Invalid set'; END IF;
  IF EXISTS (
    SELECT id FROM jsonb_populate_recordset(NULL::public.set_logs, p_sets)
    GROUP BY id HAVING count(*) > 1
  ) THEN RAISE EXCEPTION 'Duplicate set ID'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_populate_recordset(NULL::public.set_logs, p_sets) s
    JOIN public.set_logs existing ON existing.id = s.id
    WHERE existing.workout_log_id <> p_workout_id
  ) THEN RAISE EXCEPTION 'Set belongs to another workout'; END IF;

  -- Replaces partial saves left by older clients, inside this transaction.
  DELETE FROM public.set_logs WHERE workout_log_id = p_workout_id;
  INSERT INTO public.set_logs
    (id, workout_log_id, exercise_id, set_number, weight, reps, rpe, rest_seconds, notes, created_at, updated_at)
  SELECT id, p_workout_id, exercise_id, set_number, weight, reps, rpe, rest_seconds, notes,
    coalesce(created_at, now()), now()
  FROM jsonb_populate_recordset(NULL::public.set_logs, p_sets);
  UPDATE public.workout_logs SET is_completed = true, end_time = now(), updated_at = now()
    WHERE id = p_workout_id;
END;
$$;
REVOKE ALL ON FUNCTION public.complete_workout(UUID, JSONB, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.complete_workout(UUID, JSONB, BOOLEAN) TO authenticated;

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
    UPDATE public.users SET use_kg = p_use_kg, updated_at = now()
      WHERE id = auth.uid() RETURNING * INTO v_user;
  END IF;
  RETURN to_jsonb(v_user);
END;
$$;
REVOKE ALL ON FUNCTION public.change_weight_units(BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.change_weight_units(BOOLEAN) TO authenticated;
COMMIT;

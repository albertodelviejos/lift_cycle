-- Offline-first workouts: the phone creates the workout id and sends the whole
-- workout once, possibly hours later. Retrying the same payload is harmless.
BEGIN;
CREATE OR REPLACE FUNCTION public.save_workout(
  p_workout_id UUID, p_session_type_id UUID, p_program_id UUID,
  p_start TIMESTAMPTZ, p_end TIMESTAMPTZ, p_sets JSONB, p_use_kg BOOLEAN
) RETURNS VOID LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_end TIMESTAMPTZ;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF p_workout_id IS NULL OR p_start IS NULL OR p_start > now() + interval '1 day'
     OR p_start < now() - interval '60 days' THEN
    RAISE EXCEPTION 'Invalid workout';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.session_types s
                 WHERE s.id = p_session_type_id AND s.program_id = p_program_id
                   AND s.user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Invalid session';
  END IF;
  -- The id may already exist (older clients, or a retry after a lost response).
  INSERT INTO public.workout_logs(id, user_id, session_type_id, program_id, start_time)
  VALUES (p_workout_id, auth.uid(), p_session_type_id, p_program_id, p_start)
  ON CONFLICT (id) DO NOTHING;
  -- Validates ownership, units and sets; returns early if already completed.
  PERFORM public.complete_workout(p_workout_id, p_sets, p_use_kg);
  -- Keep the real finishing time from the phone, not the sync time.
  v_end := least(greatest(coalesce(p_end, now()), p_start), now());
  UPDATE public.workout_logs SET end_time = v_end
   WHERE id = p_workout_id AND user_id = auth.uid()
     AND updated_at = now();
END;
$$;
REVOKE ALL ON FUNCTION public.save_workout(UUID, UUID, UUID, TIMESTAMPTZ, TIMESTAMPTZ, JSONB, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_workout(UUID, UUID, UUID, TIMESTAMPTZ, TIMESTAMPTZ, JSONB, BOOLEAN) TO authenticated;
COMMIT;

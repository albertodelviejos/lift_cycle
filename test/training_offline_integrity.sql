-- Run only against the disposable database created by scripts/test_database.sh.
CREATE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF; END $$;
INSERT INTO auth.users(id,email) VALUES
 ('00000000-0000-0000-0000-0000000000a1','starter@example.test'),
 ('00000000-0000-0000-0000-0000000000a2','other@example.test');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
SELECT pg_temp.assert_true(public.seed_starter_training(), 'seeds an empty account');
SELECT pg_temp.assert_true(NOT public.seed_starter_training(), 'never seeds twice');
SELECT pg_temp.assert_true((SELECT count(*) = 12 FROM public.exercises WHERE user_id = auth.uid()), 'twelve exercises');
SELECT pg_temp.assert_true((SELECT count(*) = 2 FROM public.session_types WHERE user_id = auth.uid()
  AND cardinality(exercise_ids) = 6), 'two sessions with six exercises');

-- Offline workout: created on the phone, synced later, retried safely.
DO $$
DECLARE s public.session_types; e UUID; sets JSONB; w UUID := gen_random_uuid();
BEGIN
  SELECT * INTO s FROM public.session_types WHERE label = 'A' AND user_id = auth.uid();
  e := s.exercise_ids[1]::UUID;
  sets := jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'workout_log_id', w,
    'exercise_id', e, 'set_number', 1, 'weight', 60, 'reps', 8));
  PERFORM public.save_workout(w, s.id, s.program_id, now() - interval '3 hours',
    now() - interval '2 hours', sets, true);
  PERFORM public.save_workout(w, s.id, s.program_id, now() - interval '3 hours',
    now() - interval '2 hours', sets, true);
  PERFORM pg_temp.assert_true((SELECT is_completed AND end_time < now() - interval '1 hour'
    FROM public.workout_logs WHERE id = w), 'keeps the phone finishing time');
  PERFORM pg_temp.assert_true((SELECT count(*) = 1 FROM public.set_logs WHERE workout_log_id = w),
    'a retry does not duplicate sets');
  BEGIN
    PERFORM public.save_workout(gen_random_uuid(), s.id, s.program_id, now(), now(),
      jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'workout_log_id', w,
      'exercise_id', e, 'set_number', 1, 'weight', 60, 'reps', 8)), true);
    RAISE EXCEPTION 'FAIL: accepted sets for another workout';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'FAIL:%' THEN RAISE; END IF;
  END;
END $$;

-- Another user cannot write into someone else's session.
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a2',false);
DO $$ BEGIN
  PERFORM public.save_workout(gen_random_uuid(),
    (SELECT id FROM public.session_types LIMIT 1), gen_random_uuid(), now(), now(), '[]', true);
  RAISE EXCEPTION 'FAIL: saved into a foreign session';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'FAIL:%' THEN RAISE; END IF;
END $$;
RESET ROLE;

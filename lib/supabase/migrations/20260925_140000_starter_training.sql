-- New accounts start with a small exercise catalog and a two-day full-body
-- program instead of an empty app. Runs only for accounts with no training data.
BEGIN;
CREATE OR REPLACE FUNCTION public.seed_starter_training() RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_user UUID := auth.uid();
  v_program UUID := gen_random_uuid();
  v_a UUID := gen_random_uuid();
  v_b UUID := gen_random_uuid();
  v_a_ids TEXT[];
  v_b_ids TEXT[];
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  -- Serialize concurrent calls from two devices of the same person.
  PERFORM 1 FROM public.users WHERE id = v_user FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.exercises WHERE user_id = v_user)
     OR EXISTS (SELECT 1 FROM public.programs WHERE user_id = v_user) THEN
    RETURN false;
  END IF;
  WITH src(day,pos,name,muscle,equipment,reps_min,reps_max,rest) AS (VALUES
   ('A',1,'Back Squat','Quads','Barbell',6,10,150),
   ('A',2,'Bench Press','Chest','Barbell',6,10,150),
   ('A',3,'Seated Cable Row','Back','Cable',8,12,120),
   ('A',4,'Dumbbell Lateral Raise','Side Delts','Dumbbell',10,15,90),
   ('A',5,'Dumbbell Curl','Biceps','Dumbbell',10,15,90),
   ('A',6,'Plank','Abs','Bodyweight',30,60,60),
   ('B',1,'Romanian Deadlift','Hamstrings','Barbell',6,10,150),
   ('B',2,'Dumbbell Shoulder Press','Shoulders','Dumbbell',8,12,120),
   ('B',3,'Lat Pulldown','Lats','Cable',8,12,120),
   ('B',4,'Leg Press','Quads','Machine',10,15,120),
   ('B',5,'Hip Thrust','Glutes','Barbell',8,12,120),
   ('B',6,'Triceps Pushdown','Triceps','Cable',10,15,90)),
  ins AS (
    INSERT INTO public.exercises(user_id,name,muscle_group,equipment,warmup_sets,
      working_sets,reps_min,reps_max,early_set_rpe,last_set_rpe,rest_seconds,notes)
    SELECT v_user, name, muscle, equipment, CASE WHEN pos <= 2 THEN 1 ELSE 0 END,
      3, reps_min, reps_max, 7, 8, rest,
      CASE WHEN name = 'Plank' THEN 'Reps = seconds held.' END
    FROM src RETURNING id, name)
  SELECT array_agg(ins.id::TEXT ORDER BY src.pos) FILTER (WHERE src.day = 'A'),
         array_agg(ins.id::TEXT ORDER BY src.pos) FILTER (WHERE src.day = 'B')
    INTO v_a_ids, v_b_ids
    FROM ins JOIN src USING (name);
  INSERT INTO public.programs(id,user_id,name,session_type_ids,is_active)
  VALUES (v_program, v_user, 'Full Body (starter)', ARRAY[v_a::TEXT, v_b::TEXT], true);
  INSERT INTO public.session_types(id,user_id,program_id,name,label,exercise_ids) VALUES
   (v_a, v_user, v_program, 'Full Body A', 'A', v_a_ids),
   (v_b, v_user, v_program, 'Full Body B', 'B', v_b_ids);
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.seed_starter_training() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.seed_starter_training() TO authenticated;
COMMIT;

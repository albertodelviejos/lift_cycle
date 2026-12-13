-- Run only against the disposable database created by scripts/test_database.sh.
-- Profile fields clients cannot write, and in-app account deletion.
CREATE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF; END $$;
GRANT USAGE ON SCHEMA public, auth TO authenticated, anon;
GRANT ALL ON ALL TABLES IN SCHEMA public TO authenticated, anon;

INSERT INTO auth.users(id,email) VALUES
 ('d0000000-0000-0000-0000-000000000001','account-owner@example.test'),
 ('d0000000-0000-0000-0000-000000000002','account-other@example.test');
-- A full account for the owner, and one row of the other user's to keep.
INSERT INTO public.exercises(id,user_id,name,muscle_group) VALUES
 ('d1000000-0000-0000-0000-000000000001','d0000000-0000-0000-0000-000000000001','Bench','Chest'),
 ('d1000000-0000-0000-0000-000000000002','d0000000-0000-0000-0000-000000000002','Row','Back');
INSERT INTO public.programs(id,user_id,name) VALUES
 ('d2000000-0000-0000-0000-000000000001','d0000000-0000-0000-0000-000000000001','Program');
INSERT INTO public.session_types(id,user_id,program_id,name,label) VALUES
 ('d3000000-0000-0000-0000-000000000001','d0000000-0000-0000-0000-000000000001','d2000000-0000-0000-0000-000000000001','Session','A');
INSERT INTO public.workout_logs(id,user_id,session_type_id,program_id,start_time,is_completed) VALUES
 ('d4000000-0000-0000-0000-000000000001','d0000000-0000-0000-0000-000000000001','d3000000-0000-0000-0000-000000000001','d2000000-0000-0000-0000-000000000001',now(),true);
INSERT INTO public.set_logs(workout_log_id,exercise_id,set_number,weight,reps) VALUES
 ('d4000000-0000-0000-0000-000000000001','d1000000-0000-0000-0000-000000000001',1,100,5);
INSERT INTO public.body_metrics(user_id,date,weight) VALUES
 ('d0000000-0000-0000-0000-000000000001',now(),80);
INSERT INTO public.nutrition_entries(user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat) VALUES
 ('d0000000-0000-0000-0000-000000000001',current_date,'Comida','Rice','g',100,130,3,28,0);

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','d0000000-0000-0000-0000-000000000001',false);

-- Editable profile fields still save, including the unchanged email the app sends.
UPDATE public.users SET name='Owner', height_cm=180, email='account-owner@example.test' WHERE id=auth.uid();
SELECT pg_temp.assert_true((SELECT name='Owner' AND height_cm=180 FROM public.users WHERE id=auth.uid()), 'profile fields are editable');

DO $$ BEGIN
  BEGIN
    UPDATE public.users SET email='account-other@example.test' WHERE id=auth.uid();
    RAISE EXCEPTION 'FAIL: changed the profile email';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    UPDATE public.users SET use_kg=false WHERE id=auth.uid();
    RAISE EXCEPTION 'FAIL: changed units without converting weights';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT pg_temp.assert_true((SELECT use_kg FROM public.users WHERE id=auth.uid()), 'units unchanged after a direct update');

-- The conversion RPC remains the way to change units.
SELECT public.change_weight_units(false);
SELECT pg_temp.assert_true((SELECT NOT use_kg FROM public.users WHERE id=auth.uid()), 'change_weight_units changes units');
SELECT pg_temp.assert_true((SELECT abs(weight - 80 / 0.45359237) < 0.000001 FROM public.body_metrics WHERE user_id=auth.uid()), 'change_weight_units converts weights');
SELECT pg_temp.assert_true(current_setting('liftcycle.changing_units', true) IS DISTINCT FROM 'on', 'unit flag does not outlive the RPC');
DO $$ BEGIN
  BEGIN
    UPDATE public.users SET use_kg=true WHERE id=auth.uid();
    RAISE EXCEPTION 'FAIL: direct unit change after the RPC';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT public.change_weight_units(true);

-- A profile email that equals a newcomer's address no longer blocks sign-up.
RESET ROLE;
UPDATE public.users SET email='account-newcomer@example.test' WHERE id='d0000000-0000-0000-0000-000000000002';
INSERT INTO auth.users(id,email) VALUES ('d0000000-0000-0000-0000-000000000003','account-newcomer@example.test');
SELECT pg_temp.assert_true((SELECT count(*) = 1 FROM public.users WHERE id='d0000000-0000-0000-0000-000000000003'), 'sign-up with a copied profile email succeeds');

-- Account deletion: anonymous callers cannot, the owner removes everything.
SET ROLE anon;
SELECT set_config('request.jwt.claim.sub','',false);
DO $$ BEGIN
  BEGIN
    PERFORM public.delete_user();
    RAISE EXCEPTION 'FAIL: anonymous account deletion';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','d0000000-0000-0000-0000-000000000001',false);
SELECT public.delete_user();
RESET ROLE;
SELECT pg_temp.assert_true(NOT EXISTS (SELECT 1 FROM auth.users WHERE id='d0000000-0000-0000-0000-000000000001'), 'auth account deleted');
SELECT pg_temp.assert_true(NOT EXISTS (SELECT 1 FROM public.users WHERE id='d0000000-0000-0000-0000-000000000001'), 'profile deleted');
SELECT pg_temp.assert_true(NOT EXISTS (SELECT 1 FROM public.exercises WHERE user_id='d0000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.programs WHERE user_id='d0000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.session_types WHERE user_id='d0000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.workout_logs WHERE user_id='d0000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.set_logs WHERE workout_log_id='d4000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.body_metrics WHERE user_id='d0000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.nutrition_entries WHERE user_id='d0000000-0000-0000-0000-000000000001'), 'account data deleted');
SELECT pg_temp.assert_true(EXISTS (SELECT 1 FROM public.exercises WHERE user_id='d0000000-0000-0000-0000-000000000002'), 'other account untouched');

-- Calling it again after the account is gone fails instead of reporting success.
SET ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM public.delete_user();
    RAISE EXCEPTION 'FAIL: deleted a missing account';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'Account not found' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
SELECT 'All account integrity checks passed' AS result;

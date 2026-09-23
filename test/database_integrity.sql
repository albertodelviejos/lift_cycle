-- Run only against the disposable database created by scripts/test_database.sh.
CREATE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF; END $$;

INSERT INTO auth.users(id,email) VALUES
 ('00000000-0000-0000-0000-000000000001','one@example.test'),
 ('00000000-0000-0000-0000-000000000002','two@example.test'),
 ('00000000-0000-0000-0000-000000000003','three@example.test');
SELECT pg_temp.assert_true((SELECT count(*) = 3 FROM public.users), 'auth trigger creates profiles');
DELETE FROM public.users WHERE id = '00000000-0000-0000-0000-000000000003';
GRANT USAGE ON SCHEMA public, auth TO authenticated, anon;
GRANT ALL ON ALL TABLES IN SCHEMA public TO authenticated, anon;

INSERT INTO public.programs(id,user_id,name) VALUES
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','Program');
INSERT INTO public.session_types(id,user_id,program_id,name,label) VALUES
 ('20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Session','A');
INSERT INTO public.exercises(id,user_id,name,muscle_group) VALUES
 ('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','Bench','Chest'),
 ('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','Private','Chest');
INSERT INTO public.workout_logs(id,user_id,session_type_id,program_id,start_time) VALUES
 ('40000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001', now());
INSERT INTO public.body_metrics(user_id,date,weight) VALUES
 ('00000000-0000-0000-0000-000000000001',now(),80),
 ('00000000-0000-0000-0000-000000000002',now(),90);

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
DO $$ BEGIN
  BEGIN
    INSERT INTO public.users(id,name,email) VALUES ('00000000-0000-0000-0000-000000000003','Spoof','spoof@example.test');
    RAISE EXCEPTION 'FAIL: inserted another user profile';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    UPDATE public.users SET id='00000000-0000-0000-0000-000000000003' WHERE id=auth.uid();
    RAISE EXCEPTION 'FAIL: changed profile owner';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- Inject a failure after series insertion: the whole RPC must roll back.
RESET ROLE;
CREATE FUNCTION public.fail_completion_test() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'simulated completion failure'; END $$;
CREATE TRIGGER fail_completion_test BEFORE UPDATE ON public.workout_logs FOR EACH ROW EXECUTE FUNCTION public.fail_completion_test();
SET ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM public.complete_workout('40000000-0000-0000-0000-000000000001',
      '[{"id":"50000000-0000-0000-0000-000000000001","workout_log_id":"40000000-0000-0000-0000-000000000001","exercise_id":"30000000-0000-0000-0000-000000000001","set_number":1,"weight":60,"reps":8}]',true);
    RAISE EXCEPTION 'FAIL: expected injected failure';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'simulated completion failure' THEN RAISE; END IF;
  END;
END $$;
SELECT pg_temp.assert_true((SELECT count(*) = 0 FROM public.set_logs), 'failed completion leaves no partial series');
SELECT pg_temp.assert_true((SELECT NOT is_completed FROM public.workout_logs LIMIT 1), 'failed completion leaves workout open');
RESET ROLE;
DROP TRIGGER fail_completion_test ON public.workout_logs;
DROP FUNCTION public.fail_completion_test();
SET ROLE authenticated;

-- Reject somebody else's exercise even when its UUID is known.
DO $$ BEGIN
  BEGIN
    PERFORM public.complete_workout('40000000-0000-0000-0000-000000000001',
      '[{"id":"50000000-0000-0000-0000-000000000001","workout_log_id":"40000000-0000-0000-0000-000000000001","exercise_id":"30000000-0000-0000-0000-000000000002","set_number":1,"weight":60,"reps":8}]',true);
    RAISE EXCEPTION 'FAIL: used another user exercise';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'Invalid set' THEN RAISE; END IF; END;
END $$;

-- Simulate one saved series left over from the old sequential client.
INSERT INTO public.set_logs(id,workout_log_id,exercise_id,set_number,weight,reps)
VALUES ('50000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',1,40,5);
SELECT public.complete_workout('40000000-0000-0000-0000-000000000001',
  '[{"id":"50000000-0000-0000-0000-000000000001","workout_log_id":"40000000-0000-0000-0000-000000000001","exercise_id":"30000000-0000-0000-0000-000000000001","set_number":1,"weight":60,"reps":8}]',true);
SELECT pg_temp.assert_true((SELECT count(*) = 1 AND min(weight) = 60 FROM public.set_logs), 'recovers partial save');
SELECT pg_temp.assert_true((SELECT is_completed AND end_time IS NOT NULL FROM public.workout_logs LIMIT 1), 'completes workout');
SELECT public.complete_workout('40000000-0000-0000-0000-000000000001','[]',true);
SELECT pg_temp.assert_true((SELECT count(*) = 1 FROM public.set_logs), 'retry does not duplicate or erase series');

DO $$ BEGIN
  BEGIN DELETE FROM public.programs; SET CONSTRAINTS ALL IMMEDIATE; RAISE EXCEPTION 'FAIL: deleted program history';
    EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN DELETE FROM public.session_types; SET CONSTRAINTS ALL IMMEDIATE; RAISE EXCEPTION 'FAIL: deleted session history';
    EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN DELETE FROM public.exercises; SET CONSTRAINTS ALL IMMEDIATE; RAISE EXCEPTION 'FAIL: deleted exercise history';
    EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;
SELECT pg_temp.assert_true((SELECT count(*) = 1 FROM public.set_logs), 'history survives delete attempts');
INSERT INTO public.workout_logs(id,user_id,session_type_id,program_id,start_time) VALUES
 ('40000000-0000-0000-0000-000000000002',auth.uid(),'20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',now());
DO $$ BEGIN
  BEGIN
    PERFORM public.complete_workout('40000000-0000-0000-0000-000000000002','[]',false);
    RAISE EXCEPTION 'FAIL: accepted stale weight units';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'units_changed' THEN RAISE; END IF; END;
END $$;
SELECT public.change_weight_units(false);
SELECT pg_temp.assert_true((SELECT abs(weight - 60 / 0.45359237) < 0.000001 FROM public.set_logs LIMIT 1), 'series converted to lb');
SELECT pg_temp.assert_true((SELECT abs(weight - 80 / 0.45359237) < 0.000001 FROM public.body_metrics LIMIT 1), 'body weight converted to lb');
SELECT public.change_weight_units(false);
SELECT pg_temp.assert_true((SELECT abs(weight - 60 / 0.45359237) < 0.000001 FROM public.set_logs LIMIT 1), 'unit retry is idempotent');
SELECT public.change_weight_units(true);
SELECT pg_temp.assert_true((SELECT abs(weight - 60) < 0.000001 FROM public.set_logs LIMIT 1), 'round trip preserves weight');

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
SELECT pg_temp.assert_true((SELECT weight = 90 FROM public.body_metrics LIMIT 1), 'other user weight untouched');
DO $$ BEGIN
  BEGIN
    PERFORM public.complete_workout('40000000-0000-0000-0000-000000000001','[]',true);
    RAISE EXCEPTION 'FAIL: completed another user workout';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'Workout not found' THEN RAISE; END IF; END;
END $$;
SET ROLE anon;
SELECT set_config('request.jwt.claim.sub','',false);
DO $$ BEGIN
  BEGIN
    INSERT INTO public.users(id,name,email) VALUES ('00000000-0000-0000-0000-000000000003','Spoof','spoof@example.test');
    RAISE EXCEPTION 'FAIL: anonymous profile creation';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DELETE FROM auth.users WHERE id='00000000-0000-0000-0000-000000000001';
SELECT pg_temp.assert_true((SELECT count(*) = 0 FROM public.workout_logs), 'account deletion still works');
SELECT 'All database integrity checks passed' AS result;

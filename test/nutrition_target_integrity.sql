BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.check_true(ok BOOLEAN) RETURNS VOID LANGUAGE plpgsql AS $$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'Target assertion failed'; END IF; END $$;
INSERT INTO auth.users(id,email) VALUES('c0000000-0000-0000-0000-000000000001','target1@example.com'),('c0000000-0000-0000-0000-000000000002','target2@example.com');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','c0000000-0000-0000-0000-000000000001',true);
UPDATE users SET birth_date='1990-01-01' WHERE id=auth.uid();
SELECT save_nutrition_target(current_date,75,.25,1.4,'{"calories":2200,"protein":150,"carbs":250,"fat":66.6666666667}','{"source":"apple_health","expenditure":2475}',true);
SELECT pg_temp.check_true((SELECT automatic AND calculated_on=current_date FROM nutrition_coaching WHERE user_id=auth.uid()));
SELECT pg_temp.check_true((SELECT calories=2200 FROM nutrition_goals WHERE user_id=auth.uid()));
-- A second device cannot run a second weekly update.
SELECT save_nutrition_target(current_date,75,.25,1.4,'{"calories":2600,"protein":150,"carbs":350,"fat":66.6666666667}','{"source":"profile","expenditure":2875}',false);
SELECT pg_temp.check_true((SELECT calories=2200 FROM nutrition_goals WHERE user_id=auth.uid()));
UPDATE nutrition_coaching SET calculated_on=current_date-7 WHERE user_id=auth.uid();
SELECT save_nutrition_target(current_date,75,.25,1.4,'{"calories":2600,"protein":150,"carbs":350,"fat":66.6666666667}','{"source":"profile","expenditure":2875}',false);
SELECT pg_temp.check_true((SELECT calories=2350 AND abs(calories-protein*4-carbs*4-fat*9)<.01 FROM nutrition_goals WHERE user_id=auth.uid()));
INSERT INTO nutrition_health_energy VALUES(auth.uid(),current_date-1,1800,700,.95);
DO $$
DECLARE ctx JSONB; p JSONB:='{"reply":"No","recipes":[],"changes":[],"goal":{"calories":2200,"protein":150,"carbs":250,"fat":66}}';
BEGIN
 ctx:=diet_context('2026-09-21');
 PERFORM pg_temp.check_true((ctx->'snapshot'->'coaching'->>'automatic')::boolean);
 BEGIN
  PERFORM save_diet_reply('2026-09-21',0,'c0000000-0000-0000-0000-000000000011','Cambiar calorías',ctx->>'fingerprint',p);
  RAISE EXCEPTION 'AI overwrote automatic goal';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='AI overwrote automatic goal' THEN RAISE; END IF; END;
 p:=jsonb_set(p,'{goal}','null');
 PERFORM save_diet_reply('2026-09-21',0,'c0000000-0000-0000-0000-000000000011','Cambiar alimentos',ctx->>'fingerprint',p);
 BEGIN
  PERFORM save_nutrition_target(current_date,75,.25,1.4,'{"calories":1000,"protein":150,"carbs":100,"fat":0}','{"source":"profile"}',true);
  RAISE EXCEPTION 'Invalid target accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='Invalid target accepted' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub','c0000000-0000-0000-0000-000000000002',true);
SELECT pg_temp.check_true((SELECT count(*)=0 FROM nutrition_health_energy));
SELECT pg_temp.check_true((SELECT count(*)=0 FROM nutrition_coaching));
DO $$ BEGIN
 BEGIN
  INSERT INTO nutrition_health_energy VALUES('c0000000-0000-0000-0000-000000000001',current_date,1800,500,1);
  RAISE EXCEPTION 'Cross-user energy write accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;

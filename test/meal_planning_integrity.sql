BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF; END $$;
INSERT INTO auth.users(id,email) VALUES ('a0000000-0000-0000-0000-000000000001','plan1@example.test'),('a0000000-0000-0000-0000-000000000002','plan2@example.test');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-0000-0000-000000000001',true);
INSERT INTO nutrition_recipes(id,user_id,name,servings,ingredients) VALUES
 ('a1000000-0000-0000-0000-000000000001',auth.uid(),'Rice',2,'[{"name":"Rice","unit":"g","quantity":200,"calories":260,"protein":5.4,"carbs":56,"fat":0.6}]');
INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients,instructions)
 SELECT 'a2000000-0000-0000-0000-000000000001',user_id,current_date,'Comida',name,servings,ingredients,'1. Cocer el arroz. 2. Reposar.' FROM nutrition_recipes;
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_entries),'planning does not add consumption');
UPDATE nutrition_recipes SET ingredients='[{"name":"Rice","unit":"g","quantity":100,"calories":130,"protein":2.7,"carbs":28,"fat":0.3}]';
DELETE FROM nutrition_recipes;
SELECT pg_temp.assert_true((SELECT (ingredients->0->>'calories')::numeric=260 FROM nutrition_plans),'planned snapshot survives recipe changes');
DO $$ BEGIN
 BEGIN UPDATE nutrition_plans SET ingredients='[{"name":"Broken","unit":"g"}]'; RAISE EXCEPTION 'FAIL: missing nutrients'; EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN UPDATE nutrition_plans SET ingredients='{}'; RAISE EXCEPTION 'FAIL: non-array ingredients'; EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SELECT copy_nutrition_week(date_trunc('week',current_date)::date,date_trunc('week',current_date)::date+7);
SELECT copy_nutrition_week(date_trunc('week',current_date)::date,date_trunc('week',current_date)::date+7);
SELECT pg_temp.assert_true((SELECT count(*)=2 FROM nutrition_plans),'week copy retries do not duplicate plans');
SELECT pg_temp.assert_true((SELECT bool_and(instructions='1. Cocer el arroz. 2. Reposar.') FROM nutrition_plans),'preparation survives recipe deletion and week copy');
INSERT INTO nutrition_shopping VALUES(auth.uid(),current_date,'rice|g|200.000',true,NULL);
INSERT INTO nutrition_goals VALUES(auth.uid(),current_date,2000,150,200,66);
INSERT INTO nutrition_coaching VALUES(auth.uid(),75,.25,true);
SELECT accept_nutrition_review(current_date,'{"calories":2100,"protein":150,"carbs":226.5,"fat":66}',2300);
SELECT accept_nutrition_review(current_date,'{"calories":2100,"protein":150,"carbs":226.5,"fat":66}',2300);
SELECT pg_temp.assert_true((SELECT count(*)=1 FROM nutrition_reviews),'review retry idempotent');
SELECT pg_temp.assert_true((SELECT calories=2100 FROM nutrition_goals WHERE date=current_date),'accepted review updates dated goal');
DO $$ BEGIN
 BEGIN PERFORM accept_nutrition_review(current_date,'{"calories":2150,"protein":150,"carbs":239,"fat":66}',2300); RAISE EXCEPTION 'FAIL: accepted second weekly adjustment';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Review already accepted' THEN RAISE; END IF; END;
END $$;
SELECT reserve_nutrition_scan() FROM generate_series(1,20);
DO $$ BEGIN
 BEGIN PERFORM reserve_nutrition_scan(); RAISE EXCEPTION 'FAIL: exceeded scan quota'; EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-0000-0000-000000000002',true);
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_plans),'other user cannot read plans');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_shopping),'other user cannot read shopping list');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_reviews),'other user cannot read reviews');
DO $$ BEGIN
 BEGIN INSERT INTO nutrition_shopping VALUES('a0000000-0000-0000-0000-000000000001',current_date,'attack',true,NULL); RAISE EXCEPTION 'FAIL: wrote another shopping list'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT reserve_nutrition_scan(); -- another user has an independent quota
RESET ROLE;
DELETE FROM auth.users WHERE id='a0000000-0000-0000-0000-000000000001';
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_plans),'account deletion removes plans');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM nutrition_reviews),'account deletion removes reviews');
ROLLBACK;
SELECT 'Meal planning, quota and review checks passed' AS result;

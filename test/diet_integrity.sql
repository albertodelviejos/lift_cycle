BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.check_true(ok BOOLEAN) RETURNS VOID LANGUAGE plpgsql AS $$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'Diet assertion failed'; END IF; END $$;
INSERT INTO auth.users(id,email) VALUES('b0000000-0000-0000-0000-000000000001','diet1@example.com'),('b0000000-0000-0000-0000-000000000002','diet2@example.com');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','b0000000-0000-0000-0000-000000000001',true);
INSERT INTO nutrition_diet_profiles(user_id,preferences) VALUES(auth.uid(),'{"allergies":"ninguna"}');
SELECT pg_temp.check_true((diet_context('2026-09-21')->'thread'->>'revision')::int=0);
INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients) VALUES('b0000000-0000-0000-0000-000000000011',auth.uid(),'2026-09-21','Comida','Anterior',1,'[{"name":"Arroz","unit":"g","quantity":100,"calories":130,"protein":3,"carbs":28,"fat":1}]'),('b0000000-0000-0000-0000-000000000012',auth.uid(),'2026-09-22','Cena','Conservar',1,'[{"name":"Arroz","unit":"g","quantity":100,"calories":130,"protein":3,"carbs":28,"fat":1}]');
INSERT INTO nutrition_entries(id,user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat) VALUES('b0000000-0000-0000-0000-000000000011',auth.uid(),'2026-09-21','Comida','Anterior','porción',1,130,3,28,1);
DO $$
DECLARE p JSONB:='{"reply":"Cambiar comida","recipes":[{"name":"Nuevo arroz","instructions":"Cocer","ingredients":[{"name":"Arroz crudo","unit":"g","quantity":100,"calories":360,"protein":7,"carbs":80,"fat":1}]}],"changes":[{"date":"2026-09-21","meal":"Comida","recipe":0,"servings":2}],"goal":{"calories":2200,"protein":150,"carbs":250,"fat":66}}'; ctx JSONB; fingerprint TEXT;
BEGIN
 fingerprint:=md5(diet_snapshot('2026-09-21')::text);
 PERFORM pg_temp.check_true(valid_diet_proposal(p,'2026-09-21'));
 PERFORM pg_temp.check_true(NOT valid_diet_proposal(jsonb_set(p,'{changes,0,date}','"2026-09-29"'),'2026-09-21'));
 PERFORM pg_temp.check_true(NOT valid_diet_proposal(jsonb_set(p,'{changes,0,recipe}','42'),'2026-09-21'));
 PERFORM pg_temp.check_true(NOT valid_diet_proposal(jsonb_set(p,'{changes}',(p->'changes')||(p->'changes')),'2026-09-21'));
 PERFORM save_diet_reply('2026-09-21',0,'b0000000-0000-0000-0000-000000000021','Cambia comida',fingerprint,p);
 PERFORM save_diet_reply('2026-09-21',0,'b0000000-0000-0000-0000-000000000021','Cambia comida',fingerprint,p);
 ctx:=diet_context('2026-09-21');
 PERFORM pg_temp.check_true((ctx->'thread'->>'revision')::int=1 AND jsonb_array_length(ctx->'thread'->'messages')=2);
 PERFORM pg_temp.check_true((SELECT name='Anterior' FROM nutrition_plans WHERE id='b0000000-0000-0000-0000-000000000011'));
 BEGIN
  PERFORM save_diet_reply('2026-09-21',0,'b0000000-0000-0000-0000-000000000022','Otra petición',fingerprint,p);
  RAISE EXCEPTION 'Concurrent reply was accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='Concurrent reply was accepted' THEN RAISE; END IF; END;
 UPDATE nutrition_plans SET name='Edición manual' WHERE id='b0000000-0000-0000-0000-000000000011';
 BEGIN
  PERFORM apply_diet_proposal('2026-09-21','b0000000-0000-0000-0000-000000000021',(now() AT TIME ZONE 'UTC')::date);
  RAISE EXCEPTION 'Stale proposal was accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='Stale proposal was accepted' THEN RAISE; END IF; END;
 PERFORM save_diet_reply('2026-09-21',1,'b0000000-0000-0000-0000-000000000022','Actualizar',md5(diet_snapshot('2026-09-21')::text),p);
 PERFORM apply_diet_proposal('2026-09-21','b0000000-0000-0000-0000-000000000022',(now() AT TIME ZONE 'UTC')::date);
 PERFORM apply_diet_proposal('2026-09-21','b0000000-0000-0000-0000-000000000022',(now() AT TIME ZONE 'UTC')::date);
 PERFORM pg_temp.check_true((SELECT count(*)=2 FROM nutrition_plans));
 PERFORM pg_temp.check_true((SELECT (ingredients->0->>'calories')::numeric=720 FROM nutrition_plans WHERE name='Nuevo arroz'));
 PERFORM pg_temp.check_true((SELECT count(*)=1 FROM nutrition_recipes));
 PERFORM pg_temp.check_true((SELECT instructions='Cocer' FROM nutrition_plans WHERE name='Nuevo arroz'));
 PERFORM pg_temp.check_true((SELECT name='Anterior' AND calories=130 FROM nutrition_entries WHERE id='b0000000-0000-0000-0000-000000000011'));
 PERFORM pg_temp.check_true((SELECT calories=2200 FROM nutrition_goals WHERE user_id=auth.uid()));
END $$;
-- A progress preview becomes invalid when a meal is logged after generation.
DO $$
DECLARE day DATE:=current_date+8; week DATE; ctx JSONB; p JSONB; rejected BOOLEAN:=false;
BEGIN
 week:=day-(extract(isodow FROM day)::int-1);
 ctx:=diet_context(week);
 p:=jsonb_build_object('reply','Ajuste de progreso','adapt_to_progress',true,'goal',null,
 'recipes','[{"name":"Arroz","instructions":"Cocer","ingredients":[{"name":"Arroz","unit":"g","quantity":100,"calories":360,"protein":7,"carbs":80,"fat":1}]}]'::jsonb,
 'changes',jsonb_build_array(jsonb_build_object('date',day,'meal','Cena','recipe',0,'servings',1)));
 PERFORM save_diet_reply(week,0,'b0000000-0000-0000-0000-000000000031','Adaptar',ctx->>'fingerprint',p);
 INSERT INTO nutrition_entries(id,user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat)
 VALUES('b0000000-0000-0000-0000-000000000032',auth.uid(),day,'Cena','Registrado','porción',1,360,7,80,1);
 PERFORM pg_temp.check_true(nutrition_logged_dates(week)=jsonb_build_array(day));
 BEGIN
  PERFORM apply_diet_proposal(week,'b0000000-0000-0000-0000-000000000031',current_date);
 EXCEPTION WHEN OTHERS THEN rejected:=SQLERRM LIKE 'Adaptation expired%'; END;
 PERFORM pg_temp.check_true(rejected);
 PERFORM pg_temp.check_true(NOT EXISTS(SELECT 1 FROM nutrition_plans WHERE date=day));
 DELETE FROM nutrition_entries WHERE id='b0000000-0000-0000-0000-000000000032';
 PERFORM apply_diet_proposal(week,'b0000000-0000-0000-0000-000000000031',current_date);
 PERFORM pg_temp.check_true((SELECT instructions='Cocer' FROM nutrition_plans WHERE date=day));
END $$;
SELECT set_config('request.jwt.claim.sub','b0000000-0000-0000-0000-000000000002',true);
SELECT pg_temp.check_true((SELECT count(*)=0 FROM nutrition_diet_threads));
SELECT pg_temp.check_true((SELECT count(*)=0 FROM nutrition_diet_profiles));
DO $$ BEGIN
 BEGIN PERFORM apply_diet_proposal('2026-09-21','b0000000-0000-0000-0000-000000000022',current_date); RAISE EXCEPTION 'Other user applied';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='Other user applied' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
DELETE FROM auth.users WHERE id='b0000000-0000-0000-0000-000000000001';
SELECT pg_temp.check_true((SELECT count(*)=0 FROM nutrition_diet_threads WHERE user_id='b0000000-0000-0000-0000-000000000001'));
ROLLBACK;
SELECT 'Diet creation, acceptance, retries, conflicts and privacy passed';

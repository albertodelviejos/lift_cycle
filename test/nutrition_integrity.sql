-- Disposable DB only. Independent transaction leaves the earlier suite unchanged.
BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF; END $$;
INSERT INTO auth.users(id,email) VALUES
 ('90000000-0000-0000-0000-000000000001','nutrition1@example.test'),
 ('90000000-0000-0000-0000-000000000002','nutrition2@example.test');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',true);
INSERT INTO public.nutrition_foods(id,user_id,name,unit,base_quantity,calories,protein,carbs,fat)
 VALUES ('91000000-0000-0000-0000-000000000001',auth.uid(),'Rice','g',100,130,2.7,28,.3);
INSERT INTO public.nutrition_entries(id,user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat)
 VALUES ('92000000-0000-0000-0000-000000000001',auth.uid(),'2026-09-23','Comida','Rice','g',250,325,6.75,70,.75);
-- Retry must not create another entry.
INSERT INTO public.nutrition_entries(id,user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat)
 VALUES ('92000000-0000-0000-0000-000000000001',auth.uid(),'2026-09-23','Comida','Rice','g',250,325,6.75,70,.75)
 ON CONFLICT (id) DO UPDATE SET quantity = EXCLUDED.quantity;
SELECT pg_temp.assert_true((SELECT count(*)=1 FROM public.nutrition_entries), 'entry retry is idempotent');
UPDATE public.nutrition_foods SET calories=999;
DELETE FROM public.nutrition_foods;
SELECT pg_temp.assert_true((SELECT calories=325 FROM public.nutrition_entries), 'catalog edits and deletion preserve snapshot');
INSERT INTO public.nutrition_goals VALUES
 (auth.uid(),'2026-09-20',2000,150,200,66), (auth.uid(),'2026-09-25',2200,150,250,66);
SELECT pg_temp.assert_true((SELECT calories=2000 FROM public.nutrition_goals WHERE date<='2026-09-23' ORDER BY date DESC LIMIT 1), 'goals respect effective dates');
INSERT INTO public.nutrition_days VALUES (auth.uid(),'2026-09-23',true);
UPDATE public.nutrition_entries SET quantity=200 WHERE id='92000000-0000-0000-0000-000000000001';
SELECT pg_temp.assert_true((SELECT NOT is_complete FROM public.nutrition_days), 'editing reopens completed day');
DO $$ BEGIN
 BEGIN
  INSERT INTO public.nutrition_foods(user_id,name,unit,base_quantity,calories,protein,carbs,fat)
   VALUES(auth.uid(),'Invalid','g',0,0,0,0,0);
  RAISE EXCEPTION 'FAIL: accepted zero quantity';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  UPDATE public.nutrition_entries SET calories='NaN';
  RAISE EXCEPTION 'FAIL: accepted NaN';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000002',true);
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM public.nutrition_entries), 'other user cannot read diary');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM public.nutrition_goals), 'other user cannot read goals');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM public.nutrition_days), 'other user cannot read completion');
UPDATE public.nutrition_entries SET name='Attacked';
DO $$ BEGIN
 BEGIN
  INSERT INTO public.nutrition_days VALUES ('90000000-0000-0000-0000-000000000001','2026-09-24',true);
  RAISE EXCEPTION 'FAIL: wrote another user day';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  INSERT INTO public.nutrition_entries(id,user_id,date,meal,name,unit,quantity,calories,protein,carbs,fat)
   VALUES ('92000000-0000-0000-0000-000000000001',auth.uid(),'2026-09-23','Cena','Attack','g',1,0,0,0,0)
   ON CONFLICT (id) DO UPDATE SET user_id=excluded.user_id;
  RAISE EXCEPTION 'FAIL: hijacked another user entry';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT pg_temp.assert_true((SELECT name='Rice' FROM public.nutrition_entries), 'other user cannot modify entry');
DELETE FROM auth.users WHERE id='90000000-0000-0000-0000-000000000001';
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM public.nutrition_entries), 'account deletion removes nutrition');
SELECT pg_temp.assert_true((SELECT count(*)=0 FROM public.nutrition_goals), 'account deletion removes goals');
ROLLBACK;
SELECT 'Nutrition integrity checks passed' AS result;

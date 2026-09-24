BEGIN;
ALTER TABLE public.nutrition_plans ADD COLUMN IF NOT EXISTS instructions TEXT NOT NULL DEFAULT '' CHECK(length(instructions)<=10000);
-- Recover only unambiguous matches for existing plans. Names alone are not a
-- reliable link: ingredients and scaled quantities must also match.
WITH matches AS (
 SELECT p.id,min(r.instructions) AS instructions
 FROM nutrition_plans p JOIN nutrition_recipes r ON r.user_id=p.user_id AND r.name=p.name
 WHERE p.instructions='' AND r.instructions<>'' AND jsonb_array_length(p.ingredients)=jsonb_array_length(r.ingredients)
 AND NOT EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.ingredients) WITH ORDINALITY pi(value,ord)
   JOIN jsonb_array_elements(r.ingredients) WITH ORDINALITY ri(value,ord) USING(ord)
   WHERE pi.value->>'name' IS DISTINCT FROM ri.value->>'name'
      OR pi.value->>'unit' IS DISTINCT FROM ri.value->>'unit'
      OR abs((pi.value->>'quantity')::numeric-(ri.value->>'quantity')::numeric*p.servings/r.servings)>.001
 ) GROUP BY p.id HAVING count(DISTINCT r.instructions)=1
)
UPDATE nutrition_plans p SET instructions=m.instructions FROM matches m WHERE p.id=m.id;
CREATE OR REPLACE FUNCTION public.copy_nutrition_week(p_source DATE,p_target DATE) RETURNS VOID
LANGUAGE plpgsql SECURITY INVOKER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF p_source IS NULL OR p_target IS NULL OR p_source=p_target OR extract(isodow FROM p_source)<>1 OR extract(isodow FROM p_target)<>1 THEN RAISE EXCEPTION 'Select different weeks'; END IF;
 -- Stable target IDs make a retry safe without overwriting an edited target plan.
 INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients,instructions)
 SELECT md5(auth.uid()::text || id::text || p_target::text)::uuid,auth.uid(),date+(p_target-p_source),meal,name,servings,ingredients,instructions
 FROM nutrition_plans WHERE user_id=auth.uid() AND date>=p_source AND date<p_source+7
 ON CONFLICT(id) DO NOTHING;
END $$;
CREATE OR REPLACE FUNCTION public.apply_diet_proposal(p_week DATE,p_proposal UUID,p_today DATE) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t nutrition_diet_threads; c JSONB; r JSONB; scaled JSONB; i INTEGER; goal_date DATE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 -- ponytail: global table lock for this personal app; per-user advisory locks
 -- on every writer if multi-user throughput becomes necessary.
 LOCK TABLE nutrition_plans,nutrition_goals,nutrition_diet_profiles IN SHARE ROW EXCLUSIVE MODE;
 SELECT * INTO t FROM nutrition_diet_threads WHERE user_id=auth.uid() AND week=p_week FOR UPDATE;
 IF NOT FOUND OR p_proposal IS NULL THEN RAISE EXCEPTION 'Missing proposal'; END IF;
 IF t.applied_id=p_proposal THEN RETURN; END IF;
 IF t.proposal_id IS DISTINCT FROM p_proposal OR t.proposal IS NULL OR NOT valid_diet_proposal(t.proposal,p_week) THEN RAISE EXCEPTION 'Proposal replaced'; END IF;
 IF md5(diet_snapshot(p_week)::text) IS DISTINCT FROM t.base_fingerprint THEN RAISE EXCEPTION 'Diet changed; ask for a new proposal'; END IF;
 IF p_today IS NULL OR abs(p_today-(now() AT TIME ZONE 'UTC')::date)>1 THEN RAISE EXCEPTION 'Invalid current date'; END IF;
 FOR c IN SELECT * FROM jsonb_array_elements(t.proposal->'changes') LOOP
  DELETE FROM nutrition_plans WHERE user_id=auth.uid() AND date=(c->>'date')::date AND meal=c->>'meal';
  i:=(c->>'recipe')::integer;
  IF i>=0 THEN
   r:=t.proposal->'recipes'->i;
   INSERT INTO nutrition_recipes(id,user_id,name,servings,instructions,ingredients)
    VALUES(md5(auth.uid()::text||p_proposal::text||'recipe'||i)::uuid,auth.uid(),r->>'name',1,r->>'instructions',r->'ingredients') ON CONFLICT DO NOTHING;
   SELECT jsonb_agg(value||jsonb_build_object('quantity',(value->>'quantity')::numeric*(c->>'servings')::numeric,
    'calories',(value->>'calories')::numeric*(c->>'servings')::numeric,'protein',(value->>'protein')::numeric*(c->>'servings')::numeric,
    'carbs',(value->>'carbs')::numeric*(c->>'servings')::numeric,'fat',(value->>'fat')::numeric*(c->>'servings')::numeric)) INTO scaled FROM jsonb_array_elements(r->'ingredients');
   INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients,instructions) VALUES(
    md5(auth.uid()::text||p_proposal::text||(c->>'date')||(c->>'meal'))::uuid,auth.uid(),(c->>'date')::date,c->>'meal',r->>'name',(c->>'servings')::numeric,scaled,r->>'instructions');
  END IF;
 END LOOP;
 IF t.proposal->'goal'<>'null'::jsonb THEN
  r:=t.proposal->'goal'; goal_date:=greatest(p_week,p_today);
  INSERT INTO nutrition_goals(user_id,date,calories,protein,carbs,fat) VALUES(auth.uid(),goal_date,(r->>'calories')::numeric,(r->>'protein')::numeric,(r->>'carbs')::numeric,(r->>'fat')::numeric)
   ON CONFLICT(user_id,date) DO UPDATE SET calories=excluded.calories,protein=excluded.protein,carbs=excluded.carbs,fat=excluded.fat;
 END IF;
 UPDATE nutrition_diet_threads SET applied_id=p_proposal,proposal=NULL,revision=revision+1,
 messages=messages||jsonb_build_array(jsonb_build_object('role','assistant','text','Propuesta aplicada al menú.')) WHERE user_id=auth.uid() AND week=p_week;
END $$;
COMMIT;

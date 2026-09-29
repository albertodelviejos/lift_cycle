-- The app is now in English: the fixed assistant messages written when a diet
-- proposal is applied or discarded follow. Function bodies are otherwise the
-- ones from 20260924_120000_adaptive_diet and 20260923_190000_diet_chat.
-- Messages already stored in existing threads are left as they are.
BEGIN;
CREATE OR REPLACE FUNCTION public.apply_diet_proposal(p_week DATE,p_proposal UUID,p_today DATE) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t nutrition_diet_threads; c JSONB; r JSONB; scaled JSONB; i INTEGER; goal_date DATE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 -- ponytail: global table lock for this personal app; per-user advisory locks
 -- on every writer if multi-user throughput becomes necessary.
 LOCK TABLE nutrition_plans,nutrition_goals,nutrition_diet_profiles,nutrition_entries IN SHARE ROW EXCLUSIVE MODE;
 SELECT * INTO t FROM nutrition_diet_threads WHERE user_id=auth.uid() AND week=p_week FOR UPDATE;
 IF NOT FOUND OR p_proposal IS NULL THEN RAISE EXCEPTION 'Missing proposal'; END IF;
 IF t.applied_id=p_proposal THEN RETURN; END IF;
 IF t.proposal_id IS DISTINCT FROM p_proposal OR t.proposal IS NULL OR NOT valid_diet_proposal(t.proposal,p_week) THEN RAISE EXCEPTION 'Proposal replaced'; END IF;
 IF md5(diet_snapshot(p_week)::text) IS DISTINCT FROM t.base_fingerprint THEN RAISE EXCEPTION 'Diet changed; ask for a new proposal'; END IF;
 IF p_today IS NULL OR abs(p_today-(now() AT TIME ZONE 'UTC')::date)>1 THEN RAISE EXCEPTION 'Invalid current date'; END IF;
 IF t.proposal->>'adapt_to_progress'='true' AND EXISTS (
  SELECT 1 FROM jsonb_array_elements(t.proposal->'changes') change
  WHERE (change->>'date')::date<=p_today OR EXISTS (
   SELECT 1 FROM nutrition_entries e WHERE e.user_id=auth.uid() AND e.date=(change->>'date')::date
  )
 ) THEN RAISE EXCEPTION 'Adaptation expired or food already logged; request a new proposal'; END IF;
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
 messages=messages||jsonb_build_array(jsonb_build_object('role','assistant','text','Proposal applied to your menu.')) WHERE user_id=auth.uid() AND week=p_week;
END $$;
CREATE OR REPLACE FUNCTION public.discard_diet_proposal(p_week DATE,p_proposal UUID) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 UPDATE nutrition_diet_threads SET proposal=NULL,revision=revision+1,
 messages=messages||jsonb_build_array(jsonb_build_object('role','assistant','text','Proposal discarded; your menu is unchanged.'))
 WHERE user_id=auth.uid() AND week=p_week AND proposal_id=p_proposal AND proposal IS NOT NULL;
END $$;
COMMIT;

BEGIN;
CREATE TABLE IF NOT EXISTS public.nutrition_diet_profiles (
 user_id UUID PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
 preferences JSONB NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(preferences)='object' AND octet_length(preferences::text)<=12000)
);
CREATE TABLE IF NOT EXISTS public.nutrition_diet_threads (
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 week DATE NOT NULL CHECK(extract(isodow FROM week)=1),
 revision INTEGER NOT NULL DEFAULT 0,
 messages JSONB NOT NULL DEFAULT '[]',
 proposal JSONB,
 proposal_id UUID,
 applied_id UUID,
 last_request UUID,
 base_fingerprint TEXT,
 PRIMARY KEY(user_id,week)
);
ALTER TABLE public.nutrition_diet_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_diet_threads ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS diet_profiles_owner ON public.nutrition_diet_profiles;
CREATE POLICY diet_profiles_owner ON public.nutrition_diet_profiles FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
DROP POLICY IF EXISTS diet_threads_owner ON public.nutrition_diet_threads;
CREATE POLICY diet_threads_owner ON public.nutrition_diet_threads FOR SELECT TO authenticated USING(user_id=auth.uid());
GRANT SELECT,INSERT,UPDATE,DELETE ON public.nutrition_diet_profiles TO authenticated;
GRANT SELECT ON public.nutrition_diet_threads TO authenticated;

CREATE OR REPLACE FUNCTION public.diet_snapshot(p_week DATE) RETURNS JSONB
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT jsonb_build_object(
 'plans',COALESCE((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM nutrition_plans p WHERE user_id=auth.uid() AND date>=p_week AND date<p_week+7),'[]'::jsonb),
 'goals',COALESCE((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.date) FROM nutrition_goals g WHERE user_id=auth.uid()),'[]'::jsonb),
 'preferences',COALESCE((SELECT preferences FROM nutrition_diet_profiles WHERE user_id=auth.uid()),'{}'::jsonb))
$$;
CREATE OR REPLACE FUNCTION public.diet_context(p_week DATE) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE snap JSONB; thread JSONB;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF p_week IS NULL OR extract(isodow FROM p_week)<>1 THEN RAISE EXCEPTION 'Invalid week'; END IF;
 INSERT INTO nutrition_diet_threads(user_id,week) VALUES(auth.uid(),p_week) ON CONFLICT DO NOTHING;
 snap:=diet_snapshot(p_week);
 SELECT to_jsonb(t) INTO thread FROM nutrition_diet_threads t WHERE user_id=auth.uid() AND week=p_week;
 RETURN jsonb_build_object('thread',thread,'snapshot',snap,'fingerprint',md5(snap::text));
END $$;

-- Only changed slots are replaced, and the diary is never modified.
CREATE OR REPLACE FUNCTION public.valid_diet_proposal(p JSONB,p_week DATE) RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE SET search_path=public AS $$
DECLARE r JSONB; c JSONB; n INTEGER; k TEXT; slots TEXT[]:='{}'; slot TEXT;
BEGIN
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR jsonb_typeof(p->'reply') IS DISTINCT FROM 'string' OR length(p->>'reply') NOT BETWEEN 1 AND 6000
 OR jsonb_typeof(p->'recipes') IS DISTINCT FROM 'array' OR jsonb_typeof(p->'changes') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 n:=jsonb_array_length(p->'recipes');
 IF n>21 OR jsonb_array_length(p->'changes')>28 THEN RETURN false; END IF;
 FOR r IN SELECT * FROM jsonb_array_elements(p->'recipes') LOOP
  IF jsonb_typeof(r->'name') IS DISTINCT FROM 'string' OR length(btrim(r->>'name')) NOT BETWEEN 1 AND 200
   OR jsonb_typeof(r->'instructions') IS DISTINCT FROM 'string' OR length(r->>'instructions')>3000
   OR NOT valid_nutrition_ingredients(r->'ingredients') THEN RETURN false; END IF;
 END LOOP;
 FOR c IN SELECT * FROM jsonb_array_elements(p->'changes') LOOP
  IF (c->>'date') !~ '^\d{4}-\d{2}-\d{2}$' OR (c->>'date')::date<p_week OR (c->>'date')::date>=p_week+7 OR c->>'date' IS NULL
   OR c->>'meal' IS NULL OR (c->>'meal') NOT IN ('Desayuno','Comida','Cena','Snacks')
   OR jsonb_typeof(c->'recipe') IS DISTINCT FROM 'number' OR (c->>'recipe')::numeric<>trunc((c->>'recipe')::numeric)
   OR (c->>'recipe')::integer NOT BETWEEN -1 AND n-1
   OR jsonb_typeof(c->'servings') IS DISTINCT FROM 'number' OR NOT ((c->>'servings')::numeric>0 AND (c->>'servings')::numeric<=10) THEN RETURN false; END IF;
  slot:=(c->>'date')||'|'||(c->>'meal');
  IF slot=ANY(slots) THEN RETURN false; END IF; slots:=array_append(slots,slot);
 END LOOP;
 IF NOT (p ? 'goal') THEN RETURN false; END IF;
 IF p->'goal'<>'null'::jsonb THEN
  FOREACH k IN ARRAY ARRAY['calories','protein','carbs','fat'] LOOP
   IF jsonb_typeof(p->'goal'->k) IS DISTINCT FROM 'number' OR NOT ((p->'goal'->>k)::numeric BETWEEN 0 AND 5000) THEN RETURN false; END IF;
  END LOOP;
  IF NOT ((p->'goal'->>'calories')::numeric BETWEEN 1500 AND 5000) THEN RETURN false; END IF;
 END IF;
 RETURN true;
EXCEPTION WHEN OTHERS THEN RETURN false;
END $$;

CREATE OR REPLACE FUNCTION public.save_diet_reply(p_week DATE,p_revision INTEGER,p_request UUID,p_message TEXT,p_fingerprint TEXT,p_proposal JSONB) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t nutrition_diet_threads; msgs JSONB;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 SELECT * INTO t FROM nutrition_diet_threads WHERE user_id=auth.uid() AND week=p_week FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Reload conversation'; END IF;
 IF p_request IS NULL THEN RAISE EXCEPTION 'Missing request'; END IF;
 IF t.last_request=p_request THEN RETURN diet_context(p_week); END IF;
 IF t.revision<>p_revision OR md5(diet_snapshot(p_week)::text) IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'Diet changed; reload conversation'; END IF;
 IF p_message IS NULL OR length(btrim(p_message)) NOT BETWEEN 1 AND 3000 OR NOT valid_diet_proposal(p_proposal,p_week) THEN RAISE EXCEPTION 'Invalid proposal'; END IF;
 -- Retain the latest 40 messages; preferences remain separate and persistent.
 SELECT COALESCE(jsonb_agg(value ORDER BY ord),'[]') INTO msgs FROM jsonb_array_elements(t.messages) WITH ORDINALITY a(value,ord) WHERE ord>jsonb_array_length(t.messages)-38;
 msgs:=msgs||jsonb_build_array(jsonb_build_object('role','user','text',p_message),jsonb_build_object('role','assistant','text',p_proposal->>'reply'));
 UPDATE nutrition_diet_threads SET messages=msgs,proposal=p_proposal,proposal_id=p_request,last_request=p_request,
  base_fingerprint=p_fingerprint,revision=revision+1 WHERE user_id=auth.uid() AND week=p_week;
 RETURN diet_context(p_week);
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
   INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients) VALUES(
    md5(auth.uid()::text||p_proposal::text||(c->>'date')||(c->>'meal'))::uuid,auth.uid(),(c->>'date')::date,c->>'meal',r->>'name',(c->>'servings')::numeric,scaled);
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
CREATE OR REPLACE FUNCTION public.discard_diet_proposal(p_week DATE,p_proposal UUID) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 UPDATE nutrition_diet_threads SET proposal=NULL,revision=revision+1,
 messages=messages||jsonb_build_array(jsonb_build_object('role','assistant','text','Propuesta descartada; el menú no cambió.'))
 WHERE user_id=auth.uid() AND week=p_week AND proposal_id=p_proposal AND proposal IS NOT NULL;
END $$;
REVOKE ALL ON FUNCTION public.diet_snapshot(DATE),public.diet_context(DATE),public.save_diet_reply(DATE,INTEGER,UUID,TEXT,TEXT,JSONB),public.apply_diet_proposal(DATE,UUID,DATE),public.discard_diet_proposal(DATE,UUID) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.diet_snapshot(DATE),public.diet_context(DATE),public.save_diet_reply(DATE,INTEGER,UUID,TEXT,TEXT,JSONB),public.apply_diet_proposal(DATE,UUID,DATE),public.discard_diet_proposal(DATE,UUID) TO authenticated;
COMMIT;

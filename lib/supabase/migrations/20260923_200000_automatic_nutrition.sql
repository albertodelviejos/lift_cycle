BEGIN;
CREATE TABLE IF NOT EXISTS public.nutrition_health_energy (
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 date DATE NOT NULL,
 basal NUMERIC CHECK(basal BETWEEN 0 AND 20000),
 active NUMERIC CHECK(active BETWEEN 0 AND 20000),
 coverage NUMERIC NOT NULL CHECK(coverage BETWEEN 0 AND 1),
 PRIMARY KEY(user_id,date)
);
ALTER TABLE public.nutrition_health_energy ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS energy_owner ON public.nutrition_health_energy;
CREATE POLICY energy_owner ON public.nutrition_health_energy FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
GRANT SELECT,INSERT,UPDATE,DELETE ON public.nutrition_health_energy TO authenticated;
ALTER TABLE public.nutrition_coaching
 ADD COLUMN IF NOT EXISTS automatic BOOLEAN NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS activity_factor NUMERIC NOT NULL DEFAULT 1.4 CHECK(activity_factor IN (1.2,1.4,1.6,1.8)),
 ADD COLUMN IF NOT EXISTS calculated_on DATE,
 ADD COLUMN IF NOT EXISTS calculation JSONB NOT NULL DEFAULT '{}';

CREATE OR REPLACE FUNCTION public.save_nutrition_target(p_date DATE,p_target NUMERIC,p_rate NUMERIC,p_activity NUMERIC,p_nutrients JSONB,p_calculation JSONB,p_configure BOOLEAN DEFAULT false) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE owner UUID:=auth.uid(); config nutrition_coaching; k TEXT; kcal NUMERIC; old_kcal NUMERIC; carbs NUMERIC;
BEGIN
 IF owner IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 PERFORM 1 FROM users WHERE id=owner FOR UPDATE;
 IF p_date IS NULL OR abs(p_date-(now() AT TIME ZONE 'UTC')::date)>1 OR
    p_target IS NULL OR p_target NOT BETWEEN 30 AND 350 OR
    p_rate IS NULL OR p_rate NOT BETWEEN 0 AND 1 OR
    p_activity IS NULL OR p_activity NOT IN (1.2,1.4,1.6,1.8) THEN RAISE EXCEPTION 'Invalid target settings'; END IF;
 IF NOT EXISTS(SELECT 1 FROM users WHERE id=owner AND birth_date IS NOT NULL AND
    extract(year FROM age(p_date,birth_date)) BETWEEN 18 AND 100) THEN RAISE EXCEPTION 'Adult profile required'; END IF;
 FOREACH k IN ARRAY ARRAY['calories','protein','carbs','fat'] LOOP
  IF jsonb_typeof(p_nutrients->k) IS DISTINCT FROM 'number' OR NOT ((p_nutrients->>k)::numeric BETWEEN 0 AND 5000) THEN RAISE EXCEPTION 'Invalid nutrients'; END IF;
 END LOOP;
 kcal:=(p_nutrients->>'calories')::numeric;
 IF kcal NOT BETWEEN 1500 AND 5000 OR jsonb_typeof(p_calculation) IS DISTINCT FROM 'object' OR octet_length(p_calculation::text)>4000 OR
    COALESCE(p_calculation->>'source','') NOT IN ('apple_health','profile','intake_trend') THEN RAISE EXCEPTION 'Invalid calculation'; END IF;
 IF abs(kcal-((p_nutrients->>'protein')::numeric*4+(p_nutrients->>'carbs')::numeric*4+(p_nutrients->>'fat')::numeric*9))>10 THEN RAISE EXCEPTION 'Incoherent macros'; END IF;
 SELECT * INTO config FROM nutrition_coaching WHERE user_id=owner FOR UPDATE;
 IF NOT COALESCE(p_configure,false) THEN
  IF config.user_id IS NULL OR NOT config.automatic OR NOT config.eligible THEN RETURN; END IF;
  IF config.target_weight_kg<>p_target OR config.weekly_rate_kg<>p_rate OR config.activity_factor<>p_activity THEN RAISE EXCEPTION 'Settings changed'; END IF;
  IF config.calculated_on IS NOT NULL AND p_date-config.calculated_on<7 THEN RETURN; END IF;
  SELECT calories INTO old_kcal FROM nutrition_goals WHERE user_id=owner AND date<=p_date ORDER BY date DESC LIMIT 1;
  IF old_kcal IS NOT NULL THEN kcal:=greatest(1500,least(5000,greatest(old_kcal-150,least(old_kcal+150,kcal)))); END IF;
 END IF;
 carbs:=(kcal-(p_nutrients->>'protein')::numeric*4-(p_nutrients->>'fat')::numeric*9)/4;
 IF carbs<0 THEN RAISE EXCEPTION 'Invalid macros'; END IF;
 INSERT INTO nutrition_coaching(user_id,target_weight_kg,weekly_rate_kg,eligible,automatic,activity_factor,calculated_on,calculation)
 VALUES(owner,p_target,p_rate,true,true,p_activity,p_date,p_calculation||jsonb_build_object('calories',kcal))
 ON CONFLICT(user_id) DO UPDATE SET target_weight_kg=excluded.target_weight_kg,weekly_rate_kg=excluded.weekly_rate_kg,
 eligible=true,automatic=true,activity_factor=excluded.activity_factor,calculated_on=excluded.calculated_on,calculation=excluded.calculation;
 -- Automatic setup supersedes scheduled manual targets; past history remains.
 IF p_configure THEN DELETE FROM nutrition_goals WHERE user_id=owner AND date>p_date; END IF;
 INSERT INTO nutrition_goals(user_id,date,calories,protein,carbs,fat)
 VALUES(owner,p_date,kcal,(p_nutrients->>'protein')::numeric,carbs,(p_nutrients->>'fat')::numeric)
 ON CONFLICT(user_id,date) DO UPDATE SET calories=excluded.calories,protein=excluded.protein,carbs=excluded.carbs,fat=excluded.fat;
END $$;
REVOKE ALL ON FUNCTION public.save_nutrition_target(DATE,NUMERIC,NUMERIC,NUMERIC,JSONB,JSONB,BOOLEAN) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_nutrition_target(DATE,NUMERIC,NUMERIC,NUMERIC,JSONB,JSONB,BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.diet_snapshot(p_week DATE) RETURNS JSONB
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT jsonb_build_object(
 'plans',COALESCE((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM nutrition_plans p WHERE user_id=auth.uid() AND date>=p_week AND date<p_week+7),'[]'::jsonb),
 'goals',COALESCE((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.date) FROM nutrition_goals g WHERE user_id=auth.uid()),'[]'::jsonb),
 'coaching',COALESCE((SELECT to_jsonb(c)-'user_id' FROM nutrition_coaching c WHERE user_id=auth.uid()),'{}'::jsonb),
 'preferences',COALESCE((SELECT preferences FROM nutrition_diet_profiles WHERE user_id=auth.uid()),'{}'::jsonb))
$$;
-- Protect automatic goals even from an older client or a saved model response.
CREATE OR REPLACE FUNCTION public.guard_automatic_diet_goal() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NEW.proposal IS NOT NULL AND NEW.proposal->'goal'<>'null'::jsonb AND
    EXISTS(SELECT 1 FROM nutrition_coaching WHERE user_id=NEW.user_id AND automatic) THEN
   RAISE EXCEPTION 'Automatic calorie targets must be changed through weight settings';
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS automatic_diet_goal ON public.nutrition_diet_threads;
CREATE TRIGGER automatic_diet_goal BEFORE INSERT OR UPDATE OF proposal ON public.nutrition_diet_threads
 FOR EACH ROW EXECUTE FUNCTION public.guard_automatic_diet_goal();
CREATE OR REPLACE FUNCTION public.accept_nutrition_review(p_date DATE,p_nutrients JSONB,p_expenditure NUMERIC) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE owner UUID:=auth.uid(); current_calories NUMERIC; k TEXT; last_date DATE;
BEGIN
 IF owner IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF EXISTS(SELECT 1 FROM nutrition_coaching WHERE user_id=owner AND automatic) THEN RAISE EXCEPTION 'Automatic review enabled'; END IF;
 -- Per-account lock serializes multi-device acceptance.
 PERFORM 1 FROM public.users WHERE id=owner FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM nutrition_coaching WHERE user_id=owner AND eligible) THEN RAISE EXCEPTION 'Coaching not enabled'; END IF;
 IF p_date IS NULL OR abs(p_date-(now() AT TIME ZONE 'UTC')::date)>1 THEN RAISE EXCEPTION 'Invalid review date'; END IF;
 SELECT max(date) INTO last_date FROM nutrition_reviews WHERE user_id=owner;
 IF last_date=p_date AND EXISTS(SELECT 1 FROM nutrition_reviews WHERE user_id=owner AND date=p_date AND nutrients=p_nutrients) THEN RETURN; END IF;
 IF last_date IS NOT NULL AND p_date-last_date<7 THEN RAISE EXCEPTION 'Review already accepted'; END IF;
 FOREACH k IN ARRAY ARRAY['calories','protein','carbs','fat'] LOOP
  IF jsonb_typeof(p_nutrients->k) IS DISTINCT FROM 'number' OR NOT ((p_nutrients->>k)::numeric BETWEEN 0 AND 1000000) THEN RAISE EXCEPTION 'Invalid nutrients'; END IF;
 END LOOP;
 SELECT calories INTO current_calories FROM nutrition_goals WHERE user_id=owner AND date<=p_date ORDER BY date DESC LIMIT 1;
 IF current_calories IS NULL OR abs((p_nutrients->>'calories')::numeric-current_calories)>150 OR NOT ((p_nutrients->>'calories')::numeric BETWEEN 1500 AND 5000) THEN RAISE EXCEPTION 'Invalid adjustment'; END IF;
 INSERT INTO nutrition_reviews VALUES(owner,p_date,p_expenditure,p_nutrients);
 INSERT INTO nutrition_goals(user_id,date,calories,protein,carbs,fat) VALUES(owner,p_date,(p_nutrients->>'calories')::numeric,(p_nutrients->>'protein')::numeric,(p_nutrients->>'carbs')::numeric,(p_nutrients->>'fat')::numeric)
 ON CONFLICT(user_id,date) DO UPDATE SET calories=excluded.calories,protein=excluded.protein,carbs=excluded.carbs,fat=excluded.fat;
END $$;
COMMIT;

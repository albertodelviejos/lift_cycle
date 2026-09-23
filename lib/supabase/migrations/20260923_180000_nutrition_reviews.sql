BEGIN;
CREATE TABLE IF NOT EXISTS public.nutrition_coaching (
 user_id UUID PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
 target_weight_kg NUMERIC NOT NULL CHECK(target_weight_kg BETWEEN 30 AND 350),
 weekly_rate_kg NUMERIC NOT NULL CHECK(weekly_rate_kg BETWEEN 0 AND 1),
 eligible BOOLEAN NOT NULL DEFAULT false
);
CREATE TABLE IF NOT EXISTS public.nutrition_reviews (
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 date DATE NOT NULL,
 expenditure NUMERIC NOT NULL CHECK(expenditure BETWEEN 1500 AND 5000),
 nutrients JSONB NOT NULL,
 PRIMARY KEY(user_id,date)
);
ALTER TABLE public.nutrition_coaching ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_reviews ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS coaching_owner ON public.nutrition_coaching;
CREATE POLICY coaching_owner ON public.nutrition_coaching FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
DROP POLICY IF EXISTS reviews_owner ON public.nutrition_reviews;
CREATE POLICY reviews_owner ON public.nutrition_reviews FOR SELECT TO authenticated USING(user_id=auth.uid());
GRANT SELECT,INSERT,UPDATE,DELETE ON public.nutrition_coaching TO authenticated;
GRANT SELECT ON public.nutrition_reviews TO authenticated;
CREATE OR REPLACE FUNCTION public.accept_nutrition_review(p_date DATE,p_nutrients JSONB,p_expenditure NUMERIC) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE owner UUID:=auth.uid(); current_calories NUMERIC; k TEXT; last_date DATE;
BEGIN
 IF owner IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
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
REVOKE ALL ON FUNCTION public.accept_nutrition_review(DATE,JSONB,NUMERIC) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.accept_nutrition_review(DATE,JSONB,NUMERIC) TO authenticated;
COMMIT;

BEGIN;
-- Validate nested snapshots at the database boundary as well as in the editor.
CREATE OR REPLACE FUNCTION public.valid_nutrition_ingredients(items JSONB) RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE item JSONB; key TEXT;
BEGIN
 IF jsonb_typeof(items) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 IF jsonb_array_length(items) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR item IN SELECT * FROM jsonb_array_elements(items) LOOP
  IF jsonb_typeof(item->'name') IS DISTINCT FROM 'string' OR length(btrim(item->>'name')) NOT BETWEEN 1 AND 200
    OR (item->>'unit') IS NULL OR (item->>'unit') NOT IN ('g','ml','porción') THEN RETURN false; END IF;
  FOREACH key IN ARRAY ARRAY['quantity','calories','protein','carbs','fat'] LOOP
   IF jsonb_typeof(item->key) IS DISTINCT FROM 'number' THEN RETURN false; END IF;
   IF NOT ((item->>key)::numeric BETWEEN 0 AND 1000000) THEN RETURN false; END IF;
  END LOOP;
  IF (item->>'quantity')::numeric <= 0 THEN RETURN false; END IF;
 END LOOP;
 RETURN true;
END $$;
CREATE TABLE IF NOT EXISTS public.nutrition_recipes (
 id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 name TEXT NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 200),
 servings NUMERIC NOT NULL CHECK(servings > 0 AND servings <= 10000),
 cooked_weight NUMERIC CHECK(cooked_weight > 0 AND cooked_weight <= 1000000),
 instructions TEXT NOT NULL DEFAULT '' CHECK(length(instructions) <= 10000),
 ingredients JSONB NOT NULL CHECK(public.valid_nutrition_ingredients(ingredients))
);
CREATE INDEX IF NOT EXISTS nutrition_recipes_user ON public.nutrition_recipes(user_id);
CREATE TABLE IF NOT EXISTS public.nutrition_plans (
 id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 date DATE NOT NULL,
 meal TEXT NOT NULL CHECK(meal IN ('Desayuno','Comida','Cena','Snacks')),
 name TEXT NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 200),
 servings NUMERIC NOT NULL CHECK(servings > 0 AND servings <= 10000),
 ingredients JSONB NOT NULL CHECK(public.valid_nutrition_ingredients(ingredients))
);
CREATE INDEX IF NOT EXISTS nutrition_plans_day ON public.nutrition_plans(user_id,date);
CREATE TABLE IF NOT EXISTS public.nutrition_shopping (
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 week DATE NOT NULL,
 item_key TEXT NOT NULL CHECK(length(item_key) BETWEEN 1 AND 300),
 checked BOOLEAN NOT NULL DEFAULT false,
 manual_name TEXT CHECK(length(btrim(manual_name)) BETWEEN 1 AND 200),
 PRIMARY KEY(user_id,week,item_key)
);
ALTER TABLE public.nutrition_recipes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_shopping ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS recipes_owner ON public.nutrition_recipes;
CREATE POLICY recipes_owner ON public.nutrition_recipes FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
DROP POLICY IF EXISTS plans_owner ON public.nutrition_plans;
CREATE POLICY plans_owner ON public.nutrition_plans FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
DROP POLICY IF EXISTS shopping_owner ON public.nutrition_shopping;
CREATE POLICY shopping_owner ON public.nutrition_shopping FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
GRANT SELECT,INSERT,UPDATE,DELETE ON public.nutrition_recipes,public.nutrition_plans,public.nutrition_shopping TO authenticated;
CREATE OR REPLACE FUNCTION public.copy_nutrition_week(p_source DATE,p_target DATE) RETURNS VOID
LANGUAGE plpgsql SECURITY INVOKER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF p_source IS NULL OR p_target IS NULL OR p_source=p_target OR extract(isodow FROM p_source)<>1 OR extract(isodow FROM p_target)<>1 THEN RAISE EXCEPTION 'Select different weeks'; END IF;
 -- Stable target IDs make a retry safe without overwriting an edited target plan.
 INSERT INTO nutrition_plans(id,user_id,date,meal,name,servings,ingredients)
 SELECT md5(auth.uid()::text || id::text || p_target::text)::uuid,auth.uid(),date+(p_target-p_source),meal,name,servings,ingredients
 FROM nutrition_plans WHERE user_id=auth.uid() AND date>=p_source AND date<p_source+7
 ON CONFLICT(id) DO NOTHING;
END $$;
REVOKE ALL ON FUNCTION public.copy_nutrition_week(DATE,DATE) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.copy_nutrition_week(DATE,DATE) TO authenticated;
COMMIT;

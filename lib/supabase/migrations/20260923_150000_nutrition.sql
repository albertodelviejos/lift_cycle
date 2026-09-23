BEGIN;

CREATE TABLE IF NOT EXISTS public.nutrition_foods (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 200),
  unit TEXT NOT NULL CHECK (unit IN ('g', 'ml', 'porción')),
  base_quantity NUMERIC NOT NULL CHECK (base_quantity > 0 AND base_quantity <= 1000000),
  calories NUMERIC NOT NULL CHECK (calories BETWEEN 0 AND 1000000),
  protein NUMERIC NOT NULL CHECK (protein BETWEEN 0 AND 1000000),
  carbs NUMERIC NOT NULL CHECK (carbs BETWEEN 0 AND 1000000),
  fat NUMERIC NOT NULL CHECK (fat BETWEEN 0 AND 1000000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS nutrition_foods_owner ON public.nutrition_foods(user_id, name);

CREATE TABLE IF NOT EXISTS public.nutrition_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  date DATE NOT NULL,
  meal TEXT NOT NULL CHECK (meal IN ('Desayuno', 'Comida', 'Cena', 'Snacks')),
  name TEXT NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 200),
  unit TEXT NOT NULL CHECK (unit IN ('g', 'ml', 'porción')),
  quantity NUMERIC NOT NULL CHECK (quantity > 0 AND quantity <= 1000000),
  -- Snapshot of the consumed quantity: no catalog FK can rewrite history.
  calories NUMERIC NOT NULL CHECK (calories BETWEEN 0 AND 1000000),
  protein NUMERIC NOT NULL CHECK (protein BETWEEN 0 AND 1000000),
  carbs NUMERIC NOT NULL CHECK (carbs BETWEEN 0 AND 1000000),
  fat NUMERIC NOT NULL CHECK (fat BETWEEN 0 AND 1000000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS nutrition_entries_day ON public.nutrition_entries(user_id, date, created_at);

CREATE TABLE IF NOT EXISTS public.nutrition_goals (
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  date DATE NOT NULL,
  calories NUMERIC NOT NULL CHECK (calories > 0 AND calories <= 1000000),
  protein NUMERIC NOT NULL CHECK (protein BETWEEN 0 AND 1000000),
  carbs NUMERIC NOT NULL CHECK (carbs BETWEEN 0 AND 1000000),
  fat NUMERIC NOT NULL CHECK (fat BETWEEN 0 AND 1000000),
  PRIMARY KEY(user_id, date)
);

CREATE TABLE IF NOT EXISTS public.nutrition_days (
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  date DATE NOT NULL,
  is_complete BOOLEAN NOT NULL DEFAULT false,
  PRIMARY KEY(user_id, date)
);

ALTER TABLE public.nutrition_foods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_days ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS nutrition_foods_owner ON public.nutrition_foods;
CREATE POLICY nutrition_foods_owner ON public.nutrition_foods FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
DROP POLICY IF EXISTS nutrition_entries_owner ON public.nutrition_entries;
CREATE POLICY nutrition_entries_owner ON public.nutrition_entries FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
DROP POLICY IF EXISTS nutrition_goals_owner ON public.nutrition_goals;
CREATE POLICY nutrition_goals_owner ON public.nutrition_goals FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
DROP POLICY IF EXISTS nutrition_days_owner ON public.nutrition_days;
CREATE POLICY nutrition_days_owner ON public.nutrition_days FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
GRANT SELECT, INSERT, UPDATE, DELETE ON public.nutrition_foods,
  public.nutrition_entries, public.nutrition_goals, public.nutrition_days TO authenticated;

-- Any diary edit reopens the affected day atomically, including deletes and moves.
CREATE OR REPLACE FUNCTION public.reopen_nutrition_day() RETURNS trigger
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF TG_OP IN ('UPDATE', 'DELETE') THEN
    UPDATE public.nutrition_days SET is_complete = false
      WHERE user_id = OLD.user_id AND date = OLD.date;
  END IF;
  IF TG_OP IN ('INSERT', 'UPDATE') THEN
    UPDATE public.nutrition_days SET is_complete = false
      WHERE user_id = NEW.user_id AND date = NEW.date;
  END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS nutrition_entry_reopens_day ON public.nutrition_entries;
CREATE TRIGGER nutrition_entry_reopens_day AFTER INSERT OR UPDATE OR DELETE
  ON public.nutrition_entries FOR EACH ROW EXECUTE FUNCTION public.reopen_nutrition_day();
COMMIT;

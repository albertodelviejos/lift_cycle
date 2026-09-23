BEGIN;
ALTER TABLE public.nutrition_entries ADD COLUMN IF NOT EXISTS source TEXT NOT NULL DEFAULT 'manual'
 CHECK(source IN ('manual','photo_ai','label_ai','catalog'));
CREATE TABLE IF NOT EXISTS public.nutrition_scan_usage (
 user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
 day DATE NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')::date,
 calls INTEGER NOT NULL CHECK(calls BETWEEN 1 AND 20),
 PRIMARY KEY(user_id,day)
);
ALTER TABLE public.nutrition_scan_usage ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nutrition_scan_usage FROM anon,authenticated;
CREATE OR REPLACE FUNCTION public.reserve_nutrition_scan() RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 INSERT INTO public.nutrition_scan_usage(user_id,day,calls) VALUES(auth.uid(),(now() AT TIME ZONE 'UTC')::date,1)
 ON CONFLICT(user_id,day) DO UPDATE SET calls=nutrition_scan_usage.calls+1;
END $$;
REVOKE ALL ON FUNCTION public.reserve_nutrition_scan() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.reserve_nutrition_scan() TO authenticated;
COMMIT;

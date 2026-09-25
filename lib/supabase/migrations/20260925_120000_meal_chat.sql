-- Food logged by describing it in the meal chat is marked as its own AI source.
BEGIN;
SET LOCAL lock_timeout='5s';
ALTER TABLE public.nutrition_entries DROP CONSTRAINT IF EXISTS nutrition_entries_source_check;
ALTER TABLE public.nutrition_entries ADD CONSTRAINT nutrition_entries_source_check
 CHECK(source IN ('manual','photo_ai','label_ai','catalog','chat_ai'));
COMMIT;

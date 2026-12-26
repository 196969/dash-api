-- Item 658 · 26 Dec 2026 · three more questions in Dash Ascend's survey bank:
--   speakup   I can raise a problem or a mistake without being blamed for it
--   debate    My team can disagree openly and still work well together
--   followup  People on my team do what they say they will do
-- The rules stay as they are: at most three bank questions a survey, answers stored with no name, results held under five answers.
-- Nothing else changes and nothing is deleted. Re-runnable. Run once in the Supabase SQL editor.

create or replace function public.ascend_bank() returns text[] language sql immutable as $$
  select array['tools','recognised','growth','trust','teamwork','purpose','feedback','stay','wellbeing','inclusion','speakup','debate','followup']::text[] $$;

select cardinality(public.ascend_bank()) as survey_questions_in_the_bank;

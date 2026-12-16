-- Привязка финансовых целей к конкретным матчам расписания.
-- Несколько целей могут быть привязаны к одному матчу.
begin;

alter table public.finance_goals
  add column if not exists match_event_id text;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'finance_goals_match_event_id_fkey'
      and conrelid = 'public.finance_goals'::regclass
  ) then
    alter table public.finance_goals
      add constraint finance_goals_match_event_id_fkey
      foreign key (match_event_id)
      references public.schedule_events(id)
      on delete set null;
  end if;
end $$;

create index if not exists finance_goals_match_event_id_idx
  on public.finance_goals(match_event_id)
  where match_event_id is not null;

commit;

-- Минимальный публичный endpoint для Android-виджета ближайших матчей.
-- Возвращает только название, дату, время и место двух ближайших матчей.
begin;

create or replace function public.widget_upcoming_matches()
returns table (
  title text,
  event_date date,
  event_time time,
  location text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    se.title,
    se.event_date,
    se.event_time,
    se.location
  from public.schedule_events se
  where se.type = 'match'
    and se.match_id is not null
    and se.event_date >= current_date
  order by se.event_date asc, se.event_time asc nulls last
  limit 2;
$$;

revoke all on function public.widget_upcoming_matches() from public;
grant execute on function public.widget_upcoming_matches() to anon, authenticated;

commit;

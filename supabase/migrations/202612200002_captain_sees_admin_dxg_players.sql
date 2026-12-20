-- Показывать капитану игроков Д×Г, добавленных администратором.
-- Капитан видит только ручные записи своей команды; свои протоколы и админские права сохраняются.

begin;

drop policy if exists "captains and admins can read DXG captain protocols"
  on public.dxg_captain_protocols;

create policy "captains and admins can read DXG captain protocols"
on public.dxg_captain_protocols
for select
to authenticated
using (
  captain_user_id = auth.uid()
  or exists (
    select 1
    from public.profiles p
    where p.user_id = auth.uid()
      and p.role = 'admin'
  )
  or (
    captain_user_id is null
    and exists (
      select 1
      from public.profiles p
      where p.user_id = auth.uid()
        and p.role = 'captain'
        and p.captain_team = dxg_captain_protocols.team
    )
  )
);

commit;

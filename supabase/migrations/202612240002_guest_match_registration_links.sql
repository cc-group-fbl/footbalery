-- Дополнение к гостевой регистрации: выдача токена капитану и публичные данные матча.
-- Выполнить после 202612240001_guest_match_team_registration.sql.

begin;

drop function if exists public.create_guest_match_team(bigint,text,text,text);
create function public.create_guest_match_team(
  p_match_id bigint, p_team_name text, p_captain_name text, p_captain_contact text
) returns jsonb
language plpgsql security definer
set search_path=public,auth
as $$
declare v_team public.guest_match_teams%rowtype;
begin
  if not exists (
    select 1 from public.matches
    where id=p_match_id and is_open=true and guest_registration_open=true
  ) then raise exception 'Регистрация гостевых команд на этот матч закрыта'; end if;
  if p_team_name is null or char_length(trim(p_team_name)) not between 2 and 100 then raise exception 'Укажи название команды'; end if;
  if p_captain_name is null or char_length(trim(p_captain_name)) not between 1 and 120 then raise exception 'Укажи имя капитана'; end if;
  if p_captain_contact is null or char_length(trim(p_captain_contact)) not between 5 and 160 then raise exception 'Укажи телефон или другой контакт капитана'; end if;
  insert into public.guest_match_teams(match_id,team_name,captain_name,captain_contact)
  values(p_match_id,trim(p_team_name),trim(p_captain_name),trim(p_captain_contact))
  returning * into v_team;
  return jsonb_build_object('team_id',v_team.id,'invite_token',v_team.invite_token);
exception when unique_violation then
  raise exception 'Команда с таким названием уже подала заявку на этот матч';
end;
$$;

create or replace function public.get_guest_team_public_info(p_invite_token uuid)
returns table(team_name text, match_title text, match_date date, match_time time, match_location text)
language sql security definer
set search_path=public,auth
as $$
  select t.team_name,m.title,m.match_date,m.match_time,m.location
  from public.guest_match_teams t
  join public.matches m on m.id=t.match_id
  where t.invite_token=p_invite_token
    and t.status<>'rejected'
    and m.is_open=true
    and m.guest_registration_open=true;
$$;

revoke all on function public.create_guest_match_team(bigint,text,text,text) from public;
revoke all on function public.get_guest_team_public_info(uuid) from public;
grant execute on function public.create_guest_match_team(bigint,text,text,text) to anon,authenticated;
grant execute on function public.get_guest_team_public_info(uuid) to anon,authenticated;

commit;

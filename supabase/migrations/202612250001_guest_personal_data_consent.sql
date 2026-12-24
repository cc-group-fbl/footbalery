-- Согласие гостей на обработку персональных данных и принятие Регламентов СС «ФУТБОЛЁРЫ».
-- Выполнить в Supabase → SQL Editor после предыдущих гостевых миграций.

begin;

alter table public.guest_match_teams
  add column if not exists captain_consent_at timestamptz,
  add column if not exists captain_consent_version text;

alter table public.guest_match_players
  add column if not exists consent_at timestamptz,
  add column if not exists consent_version text;

-- Пересоздаём RPC с обязательным параметром согласия.
drop function if exists public.complete_guest_match_team(uuid,text,text,text);
create function public.complete_guest_match_team(
  p_invite_token uuid,
  p_team_name text,
  p_captain_name text,
  p_captain_contact text,
  p_consent boolean
) returns jsonb
language plpgsql
security definer
set search_path=public,auth
as $$
declare
  v_team public.guest_match_teams%rowtype;
begin
  if p_consent is distinct from true then
    raise exception 'Для отправки данных необходимо подтвердить согласие на обработку персональных данных и Регламенты';
  end if;

  if p_team_name is null or char_length(trim(p_team_name)) not between 2 and 100 then
    raise exception 'Укажи название команды';
  end if;
  if p_captain_name is null or char_length(trim(p_captain_name)) not between 1 and 120 then
    raise exception 'Укажи имя капитана';
  end if;
  if p_captain_contact is null or char_length(trim(p_captain_contact)) not between 5 and 160 then
    raise exception 'Укажи телефон или другой контакт капитана';
  end if;

  update public.guest_match_teams t
  set team_name=trim(p_team_name),
      captain_name=trim(p_captain_name),
      captain_contact=trim(p_captain_contact),
      info_completed=true,
      captain_consent_at=now(),
      captain_consent_version='2026-12-25-v1'
  from public.matches m
  where t.match_id=m.id
    and t.invite_token=p_invite_token
    and t.info_completed=false
    and t.status<>'rejected'
    and m.is_open=true
    and m.guest_registration_open=true
  returning t.* into v_team;

  if not found then
    raise exception 'Ссылка капитана недействительна или данные команды уже заполнены';
  end if;

  return jsonb_build_object('team_id',v_team.id,'invite_token',v_team.invite_token);
exception when unique_violation then
  raise exception 'Команда с таким названием уже подала заявку на этот матч';
end;
$$;

drop function if exists public.submit_guest_match_player(uuid,text,text,text,integer,text);
create function public.submit_guest_match_player(
  p_invite_token uuid,
  p_first_name text,
  p_last_name text,
  p_phone text,
  p_player_number integer,
  p_position text,
  p_consent boolean
) returns uuid
language plpgsql
security definer
set search_path=public,auth
as $$
declare
  v_id uuid;
  v_team public.guest_match_teams%rowtype;
begin
  if p_consent is distinct from true then
    raise exception 'Для отправки данных необходимо подтвердить согласие на обработку персональных данных и Регламенты';
  end if;

  select t.* into v_team
  from public.guest_match_teams t
  join public.matches m on m.id=t.match_id
  where t.invite_token=p_invite_token
    and t.status<>'rejected'
    and t.info_completed=true
    and m.is_open=true
    and m.guest_registration_open=true;

  if not found then
    raise exception 'Ссылка недействительна, данные команды ещё не заполнены или регистрация закрыта';
  end if;
  if p_first_name is null or char_length(trim(p_first_name)) not between 1 and 80 then
    raise exception 'Укажи имя';
  end if;
  if p_last_name is null or char_length(trim(p_last_name)) not between 1 and 80 then
    raise exception 'Укажи фамилию';
  end if;
  if p_phone is null or char_length(trim(p_phone)) not between 5 and 40 then
    raise exception 'Укажи телефон';
  end if;
  if p_player_number is null or p_player_number not between 0 and 99 then
    raise exception 'Игровой номер должен быть от 0 до 99';
  end if;
  if p_position is null or char_length(trim(p_position)) not between 2 and 40 then
    raise exception 'Укажи позицию';
  end if;

  insert into public.guest_match_players(
    team_id,first_name,last_name,phone,player_number,position,consent_at,consent_version
  )
  values(
    v_team.id,trim(p_first_name),trim(p_last_name),trim(p_phone),
    p_player_number,trim(p_position),now(),'2026-12-25-v1'
  )
  returning id into v_id;

  return v_id;
exception when unique_violation then
  raise exception 'Этот игровой номер или телефон уже использован в заявке команды';
end;
$$;

revoke all on function public.complete_guest_match_team(uuid,text,text,text,boolean) from public;
revoke all on function public.submit_guest_match_player(uuid,text,text,text,integer,text,boolean) from public;
grant execute on function public.complete_guest_match_team(uuid,text,text,text,boolean) to anon,authenticated;
grant execute on function public.submit_guest_match_player(uuid,text,text,text,integer,text,boolean) to anon,authenticated;

commit;

-- Ручное добавление игроков Д×Г администратором.
-- Разрешает хранить записи без captain_user_id: они помечаются как добавленные администратором.

begin;

alter table public.dxg_captain_protocols
  alter column captain_user_id drop not null;

create or replace function public.admin_add_dxg_protocol_player(
  p_match_id text,
  p_team text,
  p_player jsonb
)
returns bigint
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_role text;
  v_tournament text;
  v_number integer;
  v_id bigint;
  v_is_member boolean;
  v_phone text;
begin
  if auth.uid() is null then
    raise exception 'Необходима авторизация.';
  end if;

  select role into v_role
  from public.profiles
  where user_id = auth.uid();

  if v_role is distinct from 'admin' then
    raise exception 'Добавлять игроков вручную может только администратор.';
  end if;

  if nullif(btrim(p_match_id), '') is null then
    raise exception 'Не выбран матч.';
  end if;

  if p_team not in ('ДЕРЕВЕНСКИЕ', 'ГОРОДСКИЕ') then
    raise exception 'Выбери команду: ДЕРЕВЕНСКИЕ или ГОРОДСКИЕ.';
  end if;

  select coalesce(
    (select se.tournament
     from public.schedule_events se
     where se.match_id::text = m.id::text
     order by se.event_date desc
     limit 1),
    m.tournament
  )
  into v_tournament
  from public.matches m
  where m.id::text = p_match_id
  limit 1;

  if not found then
    raise exception 'Матч не найден.';
  end if;

  if coalesce(v_tournament, '') !~* '(dxg|д[[:space:]]*[×xх][[:space:]]*г|деревенские.*городские)' then
    raise exception 'Выбранный матч не относится к Д×Г.';
  end if;

  if p_player is null or jsonb_typeof(p_player) <> 'object' then
    raise exception 'Не переданы данные игрока.';
  end if;

  if nullif(btrim(p_player->>'last_name'), '') is null
     or nullif(btrim(p_player->>'first_name'), '') is null
     or nullif(btrim(p_player->>'position'), '') is null then
    raise exception 'Укажи фамилию, имя и позицию игрока.';
  end if;

  if coalesce(p_player->>'number', '') !~ '^[0-9]{1,2}$' then
    raise exception 'Игровой номер должен быть числом от 0 до 99.';
  end if;

  v_number := (p_player->>'number')::integer;
  if v_number < 0 or v_number > 99 then
    raise exception 'Игровой номер должен быть от 0 до 99.';
  end if;

  v_is_member := coalesce((p_player->>'is_member')::boolean, false);
  v_phone := nullif(btrim(p_player->>'phone'), '');

  if not v_is_member and (
    v_phone is null
    or length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 7
  ) then
    raise exception 'Для игрока не из Сообщества укажи номер телефона.';
  end if;

  insert into public.dxg_captain_protocols (
    match_id, captain_user_id, team, players, status, created_at, updated_at
  )
  values (
    p_match_id,
    null,
    p_team,
    jsonb_build_array(jsonb_build_object(
      'last_name', btrim(p_player->>'last_name'),
      'first_name', btrim(p_player->>'first_name'),
      'number', v_number,
      'position', btrim(p_player->>'position'),
      'is_member', v_is_member,
      'phone', case when v_is_member then null else v_phone end
    )),
    'submitted',
    now(),
    now()
  )
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.admin_add_dxg_protocol_player(text, text, jsonb) from public;
grant execute on function public.admin_add_dxg_protocol_player(text, text, jsonb) to authenticated;

commit;

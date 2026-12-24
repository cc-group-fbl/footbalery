-- Гостевые команды и индивидуальные заявки игроков на матч.
-- Выполнить один раз в Supabase → SQL Editor.

begin;

alter table public.matches
  add column if not exists guest_registration_open boolean not null default false;

create table if not exists public.guest_match_teams (
  id uuid primary key default gen_random_uuid(),
  match_id bigint not null references public.matches(id) on delete cascade,
  team_name text not null check (char_length(trim(team_name)) between 2 and 100),
  captain_name text not null check (char_length(trim(captain_name)) between 2 and 120),
  captain_contact text not null check (char_length(trim(captain_contact)) between 5 and 160),
  invite_token uuid not null unique default gen_random_uuid(),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  unique (match_id, team_name)
);

create table if not exists public.guest_match_players (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.guest_match_teams(id) on delete cascade,
  first_name text not null check (char_length(trim(first_name)) between 1 and 80),
  last_name text not null check (char_length(trim(last_name)) between 1 and 80),
  phone text not null check (char_length(trim(phone)) between 5 and 40),
  player_number integer not null check (player_number between 0 and 99),
  position text not null check (char_length(trim(position)) between 2 and 40),
  created_at timestamptz not null default now(),
  unique (team_id, player_number),
  unique (team_id, phone)
);

create index if not exists guest_match_teams_match_idx on public.guest_match_teams(match_id, created_at desc);
create index if not exists guest_match_players_team_idx on public.guest_match_players(team_id, created_at);

alter table public.guest_match_teams enable row level security;
alter table public.guest_match_players enable row level security;

drop policy if exists "Admins manage guest match teams" on public.guest_match_teams;
create policy "Admins manage guest match teams" on public.guest_match_teams
for all to authenticated
using (exists (select 1 from public.profiles p where p.user_id=auth.uid() and p.role='admin'))
with check (exists (select 1 from public.profiles p where p.user_id=auth.uid() and p.role='admin'));

drop policy if exists "Admins manage guest match players" on public.guest_match_players;
create policy "Admins manage guest match players" on public.guest_match_players
for all to authenticated
using (exists (select 1 from public.profiles p where p.user_id=auth.uid() and p.role='admin'))
with check (exists (select 1 from public.profiles p where p.user_id=auth.uid() and p.role='admin'));

grant select, insert, update, delete on public.guest_match_teams, public.guest_match_players to authenticated;

create or replace function public.create_guest_match_team(
  p_match_id bigint, p_team_name text, p_captain_name text, p_captain_contact text
) returns uuid
language plpgsql security definer
set search_path=public,auth
as $$
declare v_id uuid;
begin
  if not exists (select 1 from public.matches where id=p_match_id and is_open=true and guest_registration_open=true) then
    raise exception 'Регистрация гостевых команд на этот матч закрыта';
  end if;
  if p_team_name is null or char_length(trim(p_team_name)) not between 2 and 100 then raise exception 'Укажи название команды'; end if;
  if p_captain_name is null or char_length(trim(p_captain_name)) not between 1 and 120 then raise exception 'Укажи имя капитана'; end if;
  if p_captain_contact is null or char_length(trim(p_captain_contact)) not between 5 and 160 then raise exception 'Укажи телефон или другой контакт капитана'; end if;
  insert into public.guest_match_teams(match_id,team_name,captain_name,captain_contact)
  values(p_match_id,trim(p_team_name),trim(p_captain_name),trim(p_captain_contact))
  returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Команда с таким названием уже подала заявку на этот матч';
end;
$$;

create or replace function public.submit_guest_match_player(
  p_invite_token uuid, p_first_name text, p_last_name text,
  p_phone text, p_player_number integer, p_position text
) returns uuid
language plpgsql security definer
set search_path=public,auth
as $$
declare v_id uuid; v_team public.guest_match_teams%rowtype;
begin
  select t.* into v_team
  from public.guest_match_teams t
  join public.matches m on m.id=t.match_id
  where t.invite_token=p_invite_token and t.status<>'rejected'
    and m.is_open=true and m.guest_registration_open=true;
  if not found then raise exception 'Ссылка недействительна или регистрация закрыта'; end if;
  if p_first_name is null or char_length(trim(p_first_name)) not between 1 and 80 then raise exception 'Укажи имя'; end if;
  if p_last_name is null or char_length(trim(p_last_name)) not between 1 and 80 then raise exception 'Укажи фамилию'; end if;
  if p_phone is null or char_length(trim(p_phone)) not between 5 and 40 then raise exception 'Укажи телефон'; end if;
  if p_player_number is null or p_player_number not between 0 and 99 then raise exception 'Игровой номер должен быть от 0 до 99'; end if;
  if p_position is null or char_length(trim(p_position)) not between 2 and 40 then raise exception 'Укажи позицию'; end if;
  insert into public.guest_match_players(team_id,first_name,last_name,phone,player_number,position)
  values(v_team.id,trim(p_first_name),trim(p_last_name),trim(p_phone),p_player_number,trim(p_position))
  returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Этот игровой номер или телефон уже использован в заявке команды';
end;
$$;

revoke all on function public.create_guest_match_team(bigint,text,text,text) from public;
revoke all on function public.submit_guest_match_player(uuid,text,text,text,integer,text) from public;
grant execute on function public.create_guest_match_team(bigint,text,text,text) to anon, authenticated;
grant execute on function public.submit_guest_match_player(uuid,text,text,text,integer,text) to anon, authenticated;

commit;
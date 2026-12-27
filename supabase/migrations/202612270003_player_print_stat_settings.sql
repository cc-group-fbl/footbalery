begin;

create table if not exists public.player_print_stat_settings (
  player_id text primary key,
  category_keys jsonb not null default '[]'::jsonb
    check (jsonb_typeof(category_keys) = 'array'),
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);

alter table public.player_print_stat_settings enable row level security;

drop policy if exists player_print_stats_admin_all
  on public.player_print_stat_settings;

create policy player_print_stats_admin_all
  on public.player_print_stat_settings
  for all
  to authenticated
  using (
    exists (
      select 1
      from public.profiles p
      where p.user_id = auth.uid()
        and p.role = 'admin'
    )
  )
  with check (
    exists (
      select 1
      from public.profiles p
      where p.user_id = auth.uid()
        and p.role = 'admin'
    )
  );

revoke all on public.player_print_stat_settings from anon, public;
grant select, insert, update, delete
  on public.player_print_stat_settings to authenticated;

commit;

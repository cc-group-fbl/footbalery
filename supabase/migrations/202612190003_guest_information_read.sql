-- Публичное чтение только материалов раздела «Информация» для страницы /guest/.
-- Изменение и удаление материалов остаются доступными только по существующим политикам.
begin;

alter table public.community_information_sections enable row level security;
alter table public.community_information_files enable row level security;

grant select on table public.community_information_sections to anon, authenticated;
grant select on table public.community_information_files to anon, authenticated;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'community_information_sections'
      and policyname = 'guest_read_community_information_sections'
  ) then
    create policy guest_read_community_information_sections
      on public.community_information_sections
      for select
      to anon, authenticated
      using (true);
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'community_information_files'
      and policyname = 'guest_read_community_information_files'
  ) then
    create policy guest_read_community_information_files
      on public.community_information_files
      for select
      to anon, authenticated
      using (true);
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and policyname = 'guest_read_community_information_storage'
  ) then
    create policy guest_read_community_information_storage
      on storage.objects
      for select
      to anon, authenticated
      using (bucket_id = 'community-information');
  end if;
end
$$;

commit;

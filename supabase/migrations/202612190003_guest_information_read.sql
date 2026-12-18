-- Публичное чтение только материалов для гостей на странице /guest/.
-- Разрешённые темы: сведения о сообществе, регламенты, контакты Главы и вступление.
-- Доступ авторизованных участников к полному разделу «Информация» сохраняется.
begin;

alter table public.community_information_sections enable row level security;
alter table public.community_information_files enable row level security;

grant select on table public.community_information_sections to anon, authenticated;
grant select on table public.community_information_files to anon, authenticated;

drop policy if exists guest_read_community_information_sections on public.community_information_sections;
create policy guest_read_community_information_sections
  on public.community_information_sections
  for select
  to anon
  using (title ~* '(сообществ|регламент|правил|положен|контакт|глава|руководител|вступ|попасть|как стать|футбол[её]р)');

drop policy if exists authenticated_read_community_information_sections on public.community_information_sections;
create policy authenticated_read_community_information_sections
  on public.community_information_sections
  for select
  to authenticated
  using (true);

drop policy if exists guest_read_community_information_files on public.community_information_files;
create policy guest_read_community_information_files
  on public.community_information_files
  for select
  to anon
  using (
    exists (
      select 1
      from public.community_information_sections s
      where s.id = community_information_files.section_id
        and s.title ~* '(сообществ|регламент|правил|положен|контакт|глава|руководител|вступ|попасть|как стать|футбол[её]р)'
    )
  );

drop policy if exists authenticated_read_community_information_files on public.community_information_files;
create policy authenticated_read_community_information_files
  on public.community_information_files
  for select
  to authenticated
  using (true);

drop policy if exists guest_read_community_information_storage on storage.objects;
create policy guest_read_community_information_storage
  on storage.objects
  for select
  to anon
  using (
    bucket_id = 'community-information'
    and exists (
      select 1
      from public.community_information_files f
      join public.community_information_sections s on s.id = f.section_id
      where f.file_path = storage.objects.name
        and s.title ~* '(сообществ|регламент|правил|положен|контакт|глава|руководител|вступ|попасть|как стать|футбол[её]р)'
    )
  );

drop policy if exists authenticated_read_community_information_storage on storage.objects;
create policy authenticated_read_community_information_storage
  on storage.objects
  for select
  to authenticated
  using (bucket_id = 'community-information');

commit;

-- Позволяет авторизованным участникам читать PDF-протоколы матчей.
-- Загрузка и удаление по-прежнему регулируются отдельными политиками Storage.
begin;

do $$
begin
  if not exists (
    select 1
    from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and policyname = 'Authenticated users can read schedule attachments'
  ) then
    create policy "Authenticated users can read schedule attachments"
      on storage.objects
      for select
      to authenticated
      using (bucket_id = 'schedule-attachments' and name like 'protocol-pdf/%');
  end if;
end
$$;

commit;

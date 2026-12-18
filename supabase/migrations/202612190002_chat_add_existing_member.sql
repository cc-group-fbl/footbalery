-- Добавление нового участника в существующий групповой чат.
begin;

create or replace function public.chat_add_member(
  p_conversation_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path=public,auth
as $$
declare
  v_type text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Необходима авторизация';
  end if;

  if p_user_id is null then
    raise exception 'Не выбран участник';
  end if;

  select c.type into v_type
  from public.chat_conversations c
  where c.id=p_conversation_id
    and c.created_by=auth.uid()
  for update;

  if not found or v_type<>'group' then
    raise exception 'Добавлять участников может только владелец группового чата';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=p_user_id
  ) then
    raise exception 'Пользователь не найден';
  end if;

  if exists (
    select 1 from public.chat_members cm
    where cm.conversation_id=p_conversation_id
      and cm.user_id=p_user_id
  ) then
    raise exception 'Этот пользователь уже состоит в чате';
  end if;

  select count(*) into v_count
  from public.chat_members cm
  where cm.conversation_id=p_conversation_id;

  if v_count>=50 then
    raise exception 'В групповом чате может быть не более 50 участников';
  end if;

  insert into public.chat_members(conversation_id,user_id)
  values(p_conversation_id,p_user_id);

  update public.chat_conversations
  set updated_at=now()
  where id=p_conversation_id;
end;
$$;

revoke all on function public.chat_add_member(uuid,uuid) from public;
grant execute on function public.chat_add_member(uuid,uuid) to authenticated;

notify pgrst,'reload schema';
commit;

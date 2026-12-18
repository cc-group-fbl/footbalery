begin;

-- Automatically assign owner role to the creator in every newly created chat.
create or replace function public.assign_chat_creator_role()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if exists (
    select 1 from public.chat_conversations c
    where c.id=new.conversation_id and c.created_by=new.user_id
  ) then
    new.role := 'owner';
  end if;
  return new;
end;
$$;
drop trigger if exists chat_members_assign_owner on public.chat_members;
create trigger chat_members_assign_owner
before insert on public.chat_members
for each row execute function public.assign_chat_creator_role();

create or replace function public.chat_update_settings(p_conversation_id uuid,p_title text,p_avatar_url text)
returns void language plpgsql security definer set search_path=public,auth
as $$
declare v_type text;
begin
  if auth.uid() is null then raise exception 'Необходима авторизация'; end if;
  select type into v_type from public.chat_conversations where id=p_conversation_id and created_by=auth.uid() for update;
  if not found or v_type<>'group' then raise exception 'Настраивать групповой чат может только его владелец'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 1 and 60 then raise exception 'Название чата должно содержать от 1 до 60 символов'; end if;
  if p_avatar_url is not null and (length(p_avatar_url)>2048 or p_avatar_url !~* '^https://') then raise exception 'Аватар должен быть HTTPS-ссылкой'; end if;
  update public.chat_conversations set title=trim(p_title),avatar_url=nullif(trim(p_avatar_url),'') where id=p_conversation_id;
end; $$;
revoke all on function public.chat_update_settings(uuid,text,text) from public;
grant execute on function public.chat_update_settings(uuid,text,text) to authenticated;

create or replace function public.chat_set_member_permissions(p_conversation_id uuid,p_user_id uuid,p_role text,p_can_send boolean)
returns void language plpgsql security definer set search_path=public,auth
as $$
begin
  if auth.uid() is null then raise exception 'Необходима авторизация'; end if;
  if not exists(select 1 from public.chat_conversations c where c.id=p_conversation_id and c.created_by=auth.uid() and c.type='group') then raise exception 'Изменять права может только владелец группы'; end if;
  if p_user_id=auth.uid() then raise exception 'Нельзя менять собственные права владельца'; end if;
  if p_role not in ('moderator','member') then raise exception 'Недопустимая роль'; end if;
  update public.chat_members set role=p_role,can_send=coalesce(p_can_send,true) where conversation_id=p_conversation_id and user_id=p_user_id;
  if not found then raise exception 'Участник не найден'; end if;
end; $$;
revoke all on function public.chat_set_member_permissions(uuid,uuid,text,boolean) from public;
grant execute on function public.chat_set_member_permissions(uuid,uuid,text,boolean) to authenticated;

create or replace function public.chat_mute_member(p_conversation_id uuid,p_user_id uuid,p_minutes integer)
returns timestamptz language plpgsql security definer set search_path=public,auth
as $$
declare v_until timestamptz;
begin
  if auth.uid() is null then raise exception 'Необходима авторизация'; end if;
  if not exists(select 1 from public.chat_conversations c where c.id=p_conversation_id and c.created_by=auth.uid() and c.type='group') then raise exception 'Ограничивать отправку может только владелец группы'; end if;
  if p_user_id=auth.uid() then raise exception 'Нельзя ограничить самого владельца'; end if;
  if p_minutes is null or p_minutes<1 or p_minutes>43200 then raise exception 'Укажи срок от 1 минуты до 30 дней'; end if;
  v_until:=now()+make_interval(mins=>p_minutes);
  update public.chat_members set muted_until=v_until where conversation_id=p_conversation_id and user_id=p_user_id;
  if not found then raise exception 'Участник не найден'; end if;
  return v_until;
end; $$;
revoke all on function public.chat_mute_member(uuid,uuid,integer) from public;
grant execute on function public.chat_mute_member(uuid,uuid,integer) to authenticated;

create or replace function public.chat_unmute_member(p_conversation_id uuid,p_user_id uuid)
returns void language plpgsql security definer set search_path=public,auth
as $$
begin
  if auth.uid() is null then raise exception 'Необходима авторизация'; end if;
  if not exists(select 1 from public.chat_conversations c where c.id=p_conversation_id and c.created_by=auth.uid() and c.type='group') then raise exception 'Снять ограничение может только владелец группы'; end if;
  update public.chat_members set muted_until=null where conversation_id=p_conversation_id and user_id=p_user_id;
  if not found then raise exception 'Участник не найден'; end if;
end; $$;
revoke all on function public.chat_unmute_member(uuid,uuid) from public;
grant execute on function public.chat_unmute_member(uuid,uuid) to authenticated;

create or replace function public.chat_remove_member(p_conversation_id uuid,p_user_id uuid)
returns void language plpgsql security definer set search_path=public,auth
as $$
begin
  if auth.uid() is null then raise exception 'Необходима авторизация'; end if;
  if not exists(select 1 from public.chat_conversations c where c.id=p_conversation_id and c.created_by=auth.uid() and c.type='group') then raise exception 'Исключать участников может только владелец группы'; end if;
  if p_user_id=auth.uid() then raise exception 'Владелец не может исключить самого себя'; end if;
  delete from public.chat_members where conversation_id=p_conversation_id and user_id=p_user_id;
  if not found then raise exception 'Участник не найден'; end if;
end; $$;
revoke all on function public.chat_remove_member(uuid,uuid) from public;
grant execute on function public.chat_remove_member(uuid,uuid) to authenticated;

-- Enforce mute and can_send at the database layer.
drop policy if exists "Chat members can send messages as themselves" on public.chat_messages;
create policy "Chat members can send messages as themselves"
on public.chat_messages for insert to authenticated
with check (
  sender_id=auth.uid()
  and exists(
    select 1 from public.chat_members cm
    where cm.conversation_id=chat_messages.conversation_id
      and cm.user_id=auth.uid()
      and cm.can_send=true
      and (cm.muted_until is null or cm.muted_until<=now())
  )
);

-- Public image bucket for group avatars; uploads are restricted to the group owner.
insert into storage.buckets(id,name,public,file_size_limit)
values('chat-avatars','chat-avatars',true,5242880)
on conflict(id) do update set public=true,file_size_limit=5242880;

drop policy if exists "Chat owners upload group avatars" on storage.objects;
create policy "Chat owners upload group avatars" on storage.objects
for insert to authenticated with check(
  bucket_id='chat-avatars'
  and exists(select 1 from public.chat_conversations c
    where c.id::text=(storage.foldername(name))[1]
      and c.created_by=auth.uid() and c.type='group')
);
drop policy if exists "Chat owners update group avatars" on storage.objects;
create policy "Chat owners update group avatars" on storage.objects
for update to authenticated using(
  bucket_id='chat-avatars'
  and exists(select 1 from public.chat_conversations c
    where c.id::text=(storage.foldername(name))[1]
      and c.created_by=auth.uid() and c.type='group')
) with check(
  bucket_id='chat-avatars'
  and exists(select 1 from public.chat_conversations c
    where c.id::text=(storage.foldername(name))[1]
      and c.created_by=auth.uid() and c.type='group')
);

notify pgrst,'reload schema';
commit;
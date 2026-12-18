begin;
alter table public.chat_conversations add column if not exists avatar_url text;
alter table public.chat_members add column if not exists role text not null default 'member' check (role in ('owner','moderator','member'));
alter table public.chat_members add column if not exists can_send boolean not null default true;
alter table public.chat_members add column if not exists muted_until timestamptz;
update public.chat_members cm set role='owner' from public.chat_conversations c where c.id=cm.conversation_id and c.created_by=cm.user_id;
notify pgrst, 'reload schema';
commit;
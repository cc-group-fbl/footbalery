-- Лайки под новостями Footbalery
begin;

create table if not exists public.news_likes (
  id uuid primary key default gen_random_uuid(),
  news_id uuid not null references public.news(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint news_likes_news_user_unique unique (news_id,user_id)
);

create index if not exists news_likes_news_id_idx
  on public.news_likes(news_id);

alter table public.news_likes enable row level security;

drop policy if exists "news likes visible to news readers" on public.news_likes;
create policy "news likes visible to news readers"
on public.news_likes
for select to authenticated
using (public.can_view_news(news_id));

drop policy if exists "users like visible news as themselves" on public.news_likes;
create policy "users like visible news as themselves"
on public.news_likes
for insert to authenticated
with check (
  user_id=auth.uid()
  and public.can_view_news(news_id)
);

drop policy if exists "users remove their own news likes" on public.news_likes;
create policy "users remove their own news likes"
on public.news_likes
for delete to authenticated
using (user_id=auth.uid());

grant select,insert,delete on public.news_likes to authenticated;

notify pgrst,'reload schema';
commit;

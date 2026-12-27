-- Автоматический финансовый реестр: три счета, раздельный учет ₽ и FC.
-- Выполнить один раз в Supabase → SQL Editor.

begin;

create table if not exists public.finance_ledger_transactions (
  id bigint generated always as identity primary key,
  account_key text not null check (account_key in ('community','village','city')),
  currency text not null check (currency in ('RUB','FC')),
  amount_signed numeric(14,2) not null check (amount_signed <> 0),
  occurred_at timestamptz not null,
  operation_type text not null,
  payment_method text,
  category text,
  linked_event text,
  note text,
  from_party text,
  from_person text,
  from_team text,
  to_party text,
  to_person text,
  to_team text,
  source_account text,
  source_row integer,
  source_file text,
  imported_at timestamptz not null default now(),
  created_by uuid references auth.users(id)
);

create index if not exists finance_ledger_account_date_idx
  on public.finance_ledger_transactions(account_key, occurred_at desc);
create index if not exists finance_ledger_currency_idx
  on public.finance_ledger_transactions(currency);

alter table public.finance_ledger_transactions enable row level security;

drop policy if exists "Authenticated read finance ledger" on public.finance_ledger_transactions;
create policy "Authenticated read finance ledger"
  on public.finance_ledger_transactions
  for select to authenticated
  using (true);

revoke all on public.finance_ledger_transactions from anon, public;
grant select on public.finance_ledger_transactions to authenticated;
revoke insert, update, delete on public.finance_ledger_transactions from authenticated;

create or replace view public.finance_account_balances
with (security_invoker = true)
as
with accounts(account_key,account_name,currency) as (
  values
    ('community'::text,'СС «ФУТБОЛЁРЫ»'::text,'RUB'::text),
    ('village'::text,'ФК «ДЕРЕВЕНСКИЕ»'::text,'FC'::text),
    ('city'::text,'ФК «ГОРОДСКИЕ»'::text,'FC'::text)
)
select
  a.account_key,
  a.account_name,
  a.currency,
  coalesce(sum(t.amount_signed),0)::numeric(14,2) as balance,
  max(t.imported_at) as imported_at,
  count(t.id)::bigint as operations_count
from accounts a
left join public.finance_ledger_transactions t
  on t.account_key=a.account_key and t.currency=a.currency
group by a.account_key,a.account_name,a.currency;

grant select on public.finance_account_balances to authenticated;

create or replace function public.admin_replace_finance_ledger(
  p_rows jsonb,
  p_source_file text
) returns jsonb
language plpgsql
security definer
set search_path=public,auth,pg_temp
as $$
declare
  v_count integer;
  v_imported_at timestamptz := now();
begin
  if not exists (
    select 1 from public.profiles
    where user_id=auth.uid() and role='admin'
  ) then
    raise exception 'Недостаточно прав';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'Ожидался массив финансовых операций';
  end if;

  v_count := jsonb_array_length(p_rows);
  if v_count < 1 or v_count > 10000 then
    raise exception 'Количество операций должно быть от 1 до 10000';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_rows) as x(
      account_key text,
      currency text,
      amount_signed numeric,
      occurred_at timestamptz,
      operation_type text
    )
    where x.account_key not in ('community','village','city')
       or (x.account_key='community' and x.currency<>'RUB')
       or (x.account_key in ('village','city') and x.currency<>'FC')
       or x.amount_signed is null
       or x.amount_signed=0
       or x.occurred_at is null
       or nullif(trim(x.operation_type),'') is null
  ) then
    raise exception 'В файле найдены операции с неверным счетом, валютой, суммой или датой';
  end if;

  delete from public.finance_ledger_transactions;

  insert into public.finance_ledger_transactions(
    account_key,currency,amount_signed,occurred_at,operation_type,
    payment_method,category,linked_event,note,
    from_party,from_person,from_team,to_party,to_person,to_team,
    source_account,source_row,source_file,imported_at,created_by
  )
  select
    x.account_key,x.currency,x.amount_signed,x.occurred_at,x.operation_type,
    x.payment_method,x.category,x.linked_event,x.note,
    x.from_party,x.from_person,x.from_team,x.to_party,x.to_person,x.to_team,
    x.source_account,x.source_row,left(coalesce(p_source_file,''),255),v_imported_at,auth.uid()
  from jsonb_to_recordset(p_rows) as x(
    account_key text,
    currency text,
    amount_signed numeric,
    occurred_at timestamptz,
    operation_type text,
    payment_method text,
    category text,
    linked_event text,
    note text,
    from_party text,
    from_person text,
    from_team text,
    to_party text,
    to_person text,
    to_team text,
    source_account text,
    source_row integer
  );

  return jsonb_build_object(
    'imported_count',v_count,
    'imported_at',v_imported_at,
    'source_file',left(coalesce(p_source_file,''),255)
  );
end;
$$;

revoke all on function public.admin_replace_finance_ledger(jsonb,text) from public,anon;
grant execute on function public.admin_replace_finance_ledger(jsonb,text) to authenticated;

commit;

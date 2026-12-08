-- Orange Communication: safe additive migration for employee collection handover

-- Keep the payment-method list aligned with the collection screen (including Rocket).
do $
declare c record;
begin
  for c in
    select conname
    from pg_constraint
    where conrelid = 'public.payments'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%payment_method%'
  loop
    execute format('alter table public.payments drop constraint %I', c.conname);
  end loop;
end $;

alter table public.payments
  add constraint payments_payment_method_allowed
  check (payment_method in ('cash', 'bkash', 'nagad', 'rocket', 'bank', 'other'));

-- Run this file once in Supabase SQL Editor. It does not alter or delete existing records.

create table if not exists public.employee_cash_deposits (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.profiles(id),
  amount numeric(12,2) not null check (amount > 0),
  deposit_date date not null default current_date,
  confirmed_by uuid not null references public.profiles(id),
  notes text,
  created_at timestamptz not null default now()
);

create index if not exists employee_cash_deposits_employee_date_idx
  on public.employee_cash_deposits(employee_id, deposit_date desc);

alter table public.employee_cash_deposits enable row level security;

drop policy if exists "Admins can read employee cash deposits" on public.employee_cash_deposits;
create policy "Admins can read employee cash deposits"
  on public.employee_cash_deposits for select to authenticated
  using (public.is_admin());

drop policy if exists "Admins can record employee cash deposits" on public.employee_cash_deposits;
create policy "Admins can record employee cash deposits"
  on public.employee_cash_deposits for insert to authenticated
  with check (public.is_admin() and confirmed_by = auth.uid());

drop policy if exists "Admins can update employee cash deposits" on public.employee_cash_deposits;
create policy "Admins can update employee cash deposits"
  on public.employee_cash_deposits for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select, insert, update on public.employee_cash_deposits to authenticated;

-- Orange Communication ISP Billing System
-- Run this file in Supabase SQL Editor after creating a Supabase project.
-- This creates the initial database structure; it does not create Supabase credentials.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  email text unique,
  role text not null default 'staff' check (role in ('admin', 'staff')),
  created_at timestamptz not null default now()
);

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  customer_code text unique not null,
  full_name text not null,
  phone text,
  address text,
  connection_status text not null default 'active'
    check (connection_status in ('active', 'inactive', 'suspended')),
  monthly_fee numeric(12,2) not null default 0 check (monthly_fee >= 0),
  due_day integer check (due_day between 1 and 31),
  notes text,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);

create table if not exists public.zones (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  created_at timestamptz not null default now()
);

insert into public.zones (name)
values ('জোন ১'), ('জোন ২'), ('জোন ৩'), ('জোন ৪'), ('জোন ৫')
on conflict (name) do nothing;

alter table public.customers
  add column if not exists zone_id uuid references public.zones(id);

create index if not exists customers_zone_id_idx on public.customers(zone_id);

create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_no text unique not null,
  customer_id uuid not null references public.customers(id),
  billing_month date not null,
  amount numeric(12,2) not null check (amount >= 0),
  status text not null default 'unpaid'
    check (status in ('unpaid', 'partial', 'paid', 'cancelled')),
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  unique (customer_id, billing_month)
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices(id),
  customer_id uuid not null references public.customers(id),
  amount numeric(12,2) not null check (amount > 0),
  payment_method text not null default 'cash'
    check (payment_method in ('cash', 'bkash', 'nagad', 'bank', 'other')),
  reference_no text,
  paid_at timestamptz not null default now(),
  received_by uuid references public.profiles(id),
  notes text
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, email, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    new.email,
    case
      when lower(coalesce(new.email, '')) in
        ('zakirjoian@gmail.com', 'roverrakibcpi@gmail.com')
      then 'admin'
      else 'staff'
    end
  )
  on conflict (id) do update
    set email = excluded.email;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.customers enable row level security;\nalter table public.zones enable row level security;
alter table public.invoices enable row level security;
alter table public.payments enable row level security;

drop policy if exists "Users can read own profile or admins can read all" on public.profiles;
create policy "Users can read own profile or admins can read all"
  on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());

drop policy if exists "Admins can manage profiles" on public.profiles;
create policy "Admins can manage profiles"
  on public.profiles for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "Authenticated staff and admins can read customers" on public.customers;
create policy "Authenticated staff and admins can read customers"
  on public.customers for select to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Authenticated staff and admins can manage customers" on public.customers;
create policy "Authenticated staff and admins can manage customers"
  on public.customers for all to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()))
  with check (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Authenticated users can read zones" on public.zones;
create policy "Authenticated users can read zones"
  on public.zones for select to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Admins can manage zones" on public.zones;
create policy "Admins can manage zones"
  on public.zones for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "Authenticated staff and admins can read invoices" on public.invoices;
create policy "Authenticated staff and admins can read invoices"
  on public.invoices for select to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Authenticated staff and admins can manage invoices" on public.invoices;
create policy "Authenticated staff and admins can manage invoices"
  on public.invoices for all to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()))
  with check (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Authenticated staff and admins can read payments" on public.payments;
create policy "Authenticated staff and admins can read payments"
  on public.payments for select to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()));

drop policy if exists "Authenticated staff and admins can manage payments" on public.payments;
create policy "Authenticated staff and admins can manage payments"
  on public.payments for all to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid()))
  with check (exists (select 1 from public.profiles where id = auth.uid()));

grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.profiles, public.customers, public.zones, public.invoices, public.payments
  to authenticated;

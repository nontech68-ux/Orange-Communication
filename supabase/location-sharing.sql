-- Orange Communication: employee-controlled location sharing
-- Run once in Supabase SQL Editor.
create table if not exists public.user_locations (
  user_id uuid primary key references auth.users(id) on delete cascade,
  latitude double precision,
  longitude double precision,
  accuracy double precision,
  sharing_enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  constraint user_locations_latitude_range check (latitude is null or latitude between -90 and 90),
  constraint user_locations_longitude_range check (longitude is null or longitude between -180 and 180),
  constraint user_locations_coordinates_pair check ((latitude is null) = (longitude is null)),
  constraint user_locations_sharing_coordinates check (sharing_enabled = false or (latitude is not null and longitude is not null))
);

alter table public.user_locations enable row level security;

drop policy if exists "Users can read own location" on public.user_locations;
create policy "Users can read own location"
on public.user_locations for select
to authenticated
using (user_id = auth.uid());

drop policy if exists "Admins can read all shared locations" on public.user_locations;
create policy "Admins can read all shared locations"
on public.user_locations for select
to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin' and p.is_active is distinct from false
  )
);

drop policy if exists "Users can insert own location" on public.user_locations;
create policy "Users can insert own location"
on public.user_locations for insert
to authenticated
with check (user_id = auth.uid());

drop policy if exists "Users can update own location" on public.user_locations;
create policy "Users can update own location"
on public.user_locations for update
to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

grant select, insert, update on public.user_locations to authenticated;

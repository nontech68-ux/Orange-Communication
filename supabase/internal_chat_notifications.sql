-- Orange Communication: Internal chat and notifications (run once in Supabase SQL Editor)
create table if not exists public.conversations (
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('direct','group')),
 title text,
 created_by uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now()
);
create table if not exists public.conversation_members (
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 joined_at timestamptz not null default now(),
 last_read_at timestamptz,
 primary key(conversation_id,user_id)
);
create table if not exists public.messages (
 id uuid primary key default gen_random_uuid(),
 conversation_id uuid not null references public.conversations(id) on delete cascade,
 sender_id uuid not null references public.profiles(id) on delete cascade,
 body text,
 attachment_path text,
 attachment_name text,
 attachment_type text,
 created_at timestamptz not null default now(),
 check(coalesce(length(trim(body)),0)>0 or attachment_path is not null)
);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id,created_at desc);
create table if not exists public.notifications (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 actor_id uuid references public.profiles(id) on delete set null,
 kind text not null,title text not null,body text,target_type text,target_id uuid,
 is_read boolean not null default false,created_at timestamptz not null default now()
);
create index if not exists notifications_user_created_idx on public.notifications(user_id,created_at desc);
create or replace function public.is_conversation_member(p_id uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.conversation_members where conversation_id=p_id and user_id=auth.uid()); $$;

create or replace function public.create_or_get_direct_conversation(p_other uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid;
begin
 if auth.uid() is null or p_other=auth.uid() then raise exception 'Invalid participant'; end if;
 if not exists(select 1 from public.profiles where id=p_other and coalesce(is_active,true)) then raise exception 'User is inactive'; end if;
 select c.id into v_id from public.conversations c
 where c.kind='direct'
 and exists(select 1 from public.conversation_members m where m.conversation_id=c.id and m.user_id=auth.uid())
 and exists(select 1 from public.conversation_members m where m.conversation_id=c.id and m.user_id=p_other)
 and (select count(*) from public.conversation_members m where m.conversation_id=c.id)=2 limit 1;
 if v_id is null then
  insert into public.conversations(kind,created_by) values('direct',auth.uid()) returning id into v_id;
  insert into public.conversation_members(conversation_id,user_id) values(v_id,auth.uid()),(v_id,p_other);
 end if;
 return v_id;
end; $$;

create or replace function public.create_group_conversation(p_title text,p_members uuid[])
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_uid uuid;
begin
 v_uid:=auth.uid();
 if v_uid is null then raise exception 'Login required'; end if;
 if length(trim(coalesce(p_title,'')))=0 then raise exception 'Group name required'; end if;
 if coalesce(array_length(p_members,1),0)<1 then raise exception 'Select group members'; end if;
 if exists(select 1 from unnest(p_members) x where not exists(select 1 from public.profiles p where p.id=x and coalesce(p.is_active,true))) then raise exception 'Invalid or inactive member'; end if;
 insert into public.conversations(kind,title,created_by) values('group',left(trim(p_title),80),v_uid) returning id into v_id;
 insert into public.conversation_members(conversation_id,user_id)
 select v_id,x from (select distinct unnest(p_members) x) s where x<>v_uid on conflict do nothing;
 insert into public.conversation_members(conversation_id,user_id) values(v_id,v_uid) on conflict do nothing;
 return v_id;
end; $$;

alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.notifications enable row level security;
drop policy if exists "chat members read conversations" on public.conversations;
create policy "chat members read conversations" on public.conversations for select to authenticated using(public.is_conversation_member(id));
drop policy if exists "chat members read members" on public.conversation_members;
create policy "chat members read members" on public.conversation_members for select to authenticated using(public.is_conversation_member(conversation_id));
drop policy if exists "chat members read messages" on public.messages;
create policy "chat members read messages" on public.messages for select to authenticated using(public.is_conversation_member(conversation_id));
drop policy if exists "chat members send messages" on public.messages;
create policy "chat members send messages" on public.messages for insert to authenticated with check(sender_id=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "users read own notifications" on public.notifications;
create policy "users read own notifications" on public.notifications for select to authenticated using(user_id=auth.uid());
drop policy if exists "users update own notifications" on public.notifications;
create policy "users update own notifications" on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
drop policy if exists "users delete own notifications" on public.notifications;
create policy "users delete own notifications" on public.notifications for delete to authenticated using(user_id=auth.uid());
grant execute on function public.is_conversation_member(uuid) to authenticated;
grant execute on function public.create_or_get_direct_conversation(uuid) to authenticated;
grant execute on function public.create_group_conversation(text,uuid[]) to authenticated;

create or replace function public.notify_chat_message()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_sender text; v_kind text; v_group text; v_body text;
begin
 select coalesce(full_name,email,'একজন ব্যবহারকারী') into v_sender from public.profiles where id=new.sender_id;
 select kind,title into v_kind,v_group from public.conversations where id=new.conversation_id;
 v_body:=case when new.attachment_name is not null then v_sender||' একটি ফাইল পাঠিয়েছেন' else v_sender||': '||left(coalesce(new.body,''),120) end;
 insert into public.notifications(user_id,actor_id,kind,title,body,target_type,target_id)
 select m.user_id,new.sender_id,'message',case when v_kind='group' then 'গ্রুপে নতুন মেসেজ' else 'নতুন মেসেজ' end,
 case when v_kind='group' then coalesce(v_group,'গ্রুপ')||' · '||v_body else v_body end,'conversation',new.conversation_id
 from public.conversation_members m where m.conversation_id=new.conversation_id and m.user_id<>new.sender_id;
 return new;
end; $$;
drop trigger if exists trg_notify_chat_message on public.messages;
create trigger trg_notify_chat_message after insert on public.messages for each row execute function public.notify_chat_message();

create or replace function public.notify_payment_received()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_customer text; v_actor text;
begin
 select full_name into v_customer from public.customers where id=new.customer_id;
 select coalesce(full_name,email,'ব্যবহারকারী') into v_actor from public.profiles where id=new.received_by;
 insert into public.notifications(user_id,actor_id,kind,title,body,target_type,target_id)
 select p.id,new.received_by,'payment','গ্রাহকের বিল পরিশোধ হয়েছে',
 coalesce(v_customer,'একজন গ্রাহক')||' · ৳'||trim(to_char(new.amount,'FM999999999990.00'))||' · গ্রহণ করেছেন: '||coalesce(v_actor,'ব্যবহারকারী'),
 'customer',new.customer_id
 from public.profiles p where coalesce(p.is_active,true)=true and p.id is distinct from new.received_by;
 return new;
end; $$;
drop trigger if exists trg_notify_payment_received on public.payments;
create trigger trg_notify_payment_received after insert on public.payments for each row execute function public.notify_payment_received();

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('orange-chat-files','orange-chat-files',false,5242880,array['image/jpeg','image/png','image/webp','image/gif','application/pdf','text/plain','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict(id) do nothing;
drop policy if exists "chat members upload attachments" on storage.objects;
create policy "chat members upload attachments" on storage.objects for insert to authenticated
with check(bucket_id='orange-chat-files' and public.is_conversation_member(((storage.foldername(name))[1])::uuid));
drop policy if exists "chat members read attachments" on storage.objects;
create policy "chat members read attachments" on storage.objects for select to authenticated
using(bucket_id='orange-chat-files' and public.is_conversation_member(((storage.foldername(name))[1])::uuid));

do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='messages') then alter publication supabase_realtime add table public.messages; end if;
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications') then alter publication supabase_realtime add table public.notifications; end if;
end $$;


-- Return only the public chat directory fields (never phone/address).
create or replace function public.get_chat_directory()
returns table(id uuid,full_name text,email text,role text)
language sql stable security definer set search_path=public
as $$
 select p.id,p.full_name,p.email,p.role
 from public.profiles p
 where auth.uid() is not null and coalesce(p.is_active,true)=true
 order by coalesce(p.full_name,p.email);
$$;
grant execute on function public.get_chat_directory() to authenticated;

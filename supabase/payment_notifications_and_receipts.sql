-- Orange Communication: notify every active user, including the employee who collected the payment.
-- Run once in Supabase SQL Editor.
create or replace function public.notify_payment_received()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer text;
  v_actor text;
begin
  select full_name into v_customer
  from public.customers
  where id = new.customer_id;

  select coalesce(full_name, email, 'ব্যবহারকারী') into v_actor
  from public.profiles
  where id = new.received_by;

  insert into public.notifications
    (user_id, actor_id, kind, title, body, target_type, target_id)
  select
    p.id,
    new.received_by,
    'payment',
    'গ্রাহকের বিল পরিশোধ হয়েছে',
    coalesce(v_customer, 'একজন গ্রাহক')
      || ' · ৳' || trim(to_char(new.amount, 'FM999999999990.00'))
      || ' · গ্রহণ করেছেন: ' || coalesce(v_actor, 'ব্যবহারকারী'),
    'customer',
    new.customer_id
  from public.profiles p
  where coalesce(p.is_active, true) = true;

  return new;
end;
$$;

drop trigger if exists trg_notify_payment_received on public.payments;
create trigger trg_notify_payment_received
after insert on public.payments
for each row
execute function public.notify_payment_received();

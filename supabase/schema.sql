-- XYZ Cards V4: single-restaurant-per-owner schema.
-- Safe to run in a fresh Supabase project. Existing V3 tables are upgraded in place.
create extension if not exists pgcrypto;

create table if not exists public.restaurants (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 slug text not null unique,
 status text not null default 'active' check (status in ('active','suspended')),
 phone text, address text, created_at timestamptz not null default now()
);
alter table public.restaurants add column if not exists phone text;
alter table public.restaurants add column if not exists address text;

create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text not null default '',
 role text not null default 'restaurant_admin' check (role in ('super_admin','restaurant_admin')),
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 restaurant_id uuid references public.restaurants(id) on delete set null,
 created_at timestamptz not null default now()
);

create unique index if not exists profiles_one_owner_per_restaurant on public.profiles(restaurant_id) where role='restaurant_admin' and status='approved' and restaurant_id is not null;

create table if not exists public.access_requests (
 id uuid primary key default gen_random_uuid(),
 user_id uuid unique references auth.users(id) on delete set null,
 full_name text not null, email text not null, restaurant_name text not null,
 phone text, address text,
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 created_at timestamptz not null default now()
);
alter table public.access_requests alter column user_id drop not null;
alter table public.access_requests add column if not exists phone text;
alter table public.access_requests add column if not exists address text;

create table if not exists public.menu_items (
 id uuid primary key default gen_random_uuid(),
 restaurant_id uuid not null references public.restaurants(id) on delete cascade,
 name text not null, description text not null default '',
 price numeric(10,2) not null check (price > 0),
 category text not null default 'Main course',
 available boolean not null default true, is_hidden boolean not null default false, image_url text,
 created_at timestamptz not null default now()
);
create table if not exists public.restaurant_tables (
 id uuid primary key default gen_random_uuid(),
 restaurant_id uuid not null references public.restaurants(id) on delete cascade,
 table_number text not null, qr_token text not null unique, is_active boolean not null default true, destination_url text check(destination_url is null or destination_url ~* '^https?://'), created_at timestamptz not null default now(),
 unique(restaurant_id,table_number)
);
create table if not exists public.orders (
 id uuid primary key default gen_random_uuid(),
 restaurant_id uuid not null references public.restaurants(id) on delete cascade,
 order_number text not null, customer_name text not null, table_number text not null,
 total numeric(10,2) not null check (total >= 0),
 status text not null default 'pending',
 payment_method text not null default 'pay_at_counter' check(payment_method='pay_at_counter'),
 created_at timestamptz not null default now(),
 constraint orders_status_v4 check(status in ('pending','accepted','preparing','ready','completed','rejected'))
);
-- Migrate the old V3 "new" status to the V4 workflow.
alter table public.orders drop constraint if exists orders_status_check;
alter table public.orders drop constraint if exists orders_status_v4;
update public.orders set status='pending' where status='new';
alter table public.orders add constraint orders_status_v4 check(status in ('pending','accepted','preparing','ready','completed','rejected'));
alter table public.orders alter column status set default 'pending';
alter table public.orders add column if not exists payment_method text not null default 'pay_at_counter';
alter table public.orders drop constraint if exists orders_payment_method_check;
alter table public.orders add constraint orders_payment_method_check check(payment_method='pay_at_counter');

create table if not exists public.order_items (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id) on delete cascade,
 menu_item_id uuid references public.menu_items(id) on delete set null,
 item_name text not null, unit_price numeric(10,2) not null,
 quantity integer not null check(quantity > 0), line_total numeric(10,2) not null
);
create table if not exists public.waiter_calls (
 id uuid primary key default gen_random_uuid(),
 restaurant_id uuid not null references public.restaurants(id) on delete cascade,
 table_number text not null,
 status text not null default 'pending' check(status in ('pending','acknowledged','resolved')),
 created_at timestamptz not null default now(),
 resolved_at timestamptz
);


create index if not exists orders_restaurant_created_at_idx on public.orders(restaurant_id,created_at desc);
create index if not exists orders_restaurant_status_idx on public.orders(restaurant_id,status);
create index if not exists order_items_order_id_idx on public.order_items(order_id);
create index if not exists waiter_calls_restaurant_created_at_idx on public.waiter_calls(restaurant_id,created_at desc);

drop trigger if exists on_auth_user_created on auth.users;
drop function if exists public.handle_new_user();

create or replace function public.make_super_admin(admin_email text) returns void
language plpgsql security definer set search_path=public as $$
declare target_id uuid;
begin
 select id into target_id from auth.users where lower(email)=lower(admin_email);
 if target_id is null then raise exception 'Create this user in Supabase Authentication first'; end if;
 insert into public.profiles(id,full_name,role,status,restaurant_id)
 values(target_id,'Platform Owner','super_admin','approved',null)
 on conflict(id) do update set role='super_admin',status='approved',restaurant_id=null;
end; $$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='super_admin' and status='approved');
$$;
create or replace function public.my_restaurant_id() returns uuid
language sql stable security definer set search_path=public as $$
 select restaurant_id from public.profiles where id=auth.uid() and role='restaurant_admin' and status='approved';
$$;


-- Prevent owners from rewriting order totals or skipping the defined workflow.
create or replace function public.guard_order_update() returns trigger
language plpgsql set search_path=public as $$
begin
 if new.restaurant_id<>old.restaurant_id or new.total<>old.total or new.payment_method<>old.payment_method
    or new.order_number<>old.order_number or new.created_at<>old.created_at then
  raise exception 'Order identity, amount and payment method are immutable';
 end if;
 if new.status<>old.status and not (
   (old.status='pending' and new.status in ('accepted','rejected')) or
   (old.status='accepted' and new.status in ('preparing','rejected')) or
   (old.status='preparing' and new.status='ready') or
   (old.status='ready' and new.status='completed')
 ) then raise exception 'Invalid order status transition'; end if;
 return new;
end; $$;
drop trigger if exists guard_order_update on public.orders;
create trigger guard_order_update before update on public.orders
for each row execute function public.guard_order_update();

alter table public.restaurants enable row level security;
alter table public.profiles enable row level security;
alter table public.access_requests enable row level security;
alter table public.menu_items enable row level security;
alter table public.restaurant_tables enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.waiter_calls enable row level security;

do $$ declare p record; begin
 for p in select schemaname,tablename,policyname from pg_policies where schemaname='public' and tablename=any(array['restaurants','profiles','access_requests','menu_items','restaurant_tables','orders','order_items','waiter_calls']) loop
  execute format('drop policy if exists %I on %I.%I',p.policyname,p.schemaname,p.tablename);
 end loop;
end $$;

create policy "profile self or super admin read" on public.profiles for select to authenticated
 using(id=auth.uid() or public.is_super_admin());
create policy "super admin update profiles" on public.profiles for update to authenticated
 using(public.is_super_admin()) with check(public.is_super_admin());

create policy "public submit access request" on public.access_requests for insert to anon,authenticated
 with check(status='pending' and user_id is null and length(trim(full_name))>0 and length(trim(email))>3 and length(trim(restaurant_name))>0);
create policy "super admin read access requests" on public.access_requests for select to authenticated using(public.is_super_admin());
create policy "super admin update access requests" on public.access_requests for update to authenticated using(public.is_super_admin()) with check(public.is_super_admin());

create policy "active restaurants public read" on public.restaurants for select to anon,authenticated
 using(status='active' or public.is_super_admin() or id=public.my_restaurant_id());
create policy "super admin manage restaurants" on public.restaurants for all to authenticated
 using(public.is_super_admin()) with check(public.is_super_admin());

create policy "available menu public read" on public.menu_items for select to anon,authenticated
 using((available=true and exists(select 1 from public.restaurants r where r.id=restaurant_id and r.status='active')) or restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin insert menu" on public.menu_items for insert to authenticated with check(restaurant_id=public.my_restaurant_id());
create policy "restaurant admin update menu" on public.menu_items for update to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin()) with check(restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin delete menu" on public.menu_items for delete to authenticated using(restaurant_id=public.my_restaurant_id() or public.is_super_admin());

create policy "restaurant admin read tables" on public.restaurant_tables for select to authenticated using(restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin manage tables" on public.restaurant_tables for all to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin()) with check(restaurant_id=public.my_restaurant_id() or public.is_super_admin());

create policy "restaurant admin read orders" on public.orders for select to authenticated using(restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin update orders" on public.orders for update to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin()) with check(restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin read order items" on public.order_items for select to authenticated
 using(exists(select 1 from public.orders o where o.id=order_id and (o.restaurant_id=public.my_restaurant_id() or public.is_super_admin())));
create policy "restaurant admin read waiter calls" on public.waiter_calls for select to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin());
create policy "restaurant admin update waiter calls" on public.waiter_calls for update to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin()) with check(restaurant_id=public.my_restaurant_id() or public.is_super_admin());

-- Customer waiter requests are inserted only through the Edge Function.
revoke insert,update,delete on public.waiter_calls from anon,authenticated;
revoke insert,update,delete on public.orders from anon,authenticated;
revoke insert,update,delete on public.order_items from anon,authenticated;
grant select,update on public.orders to authenticated;
grant select on public.orders to anon;
grant select on public.order_items to authenticated;
grant select,update on public.waiter_calls to authenticated;
grant insert on public.access_requests to anon,authenticated;
grant select,update on public.access_requests to authenticated;
grant select on public.restaurants to anon,authenticated;
grant select,insert,update,delete on public.menu_items to authenticated;
grant select on public.menu_items to anon;
grant select,insert,update,delete on public.restaurant_tables to authenticated;
grant select on public.profiles to authenticated;
revoke all on function public.make_super_admin(text) from public,anon,authenticated;
grant execute on function public.make_super_admin(text) to service_role;

-- Realtime feeds owner order and waiter-call dashboard updates.
do $$ begin
 alter publication supabase_realtime add table public.orders;
exception when duplicate_object or undefined_object then null; end $$;
do $$ begin
 alter publication supabase_realtime add table public.waiter_calls;
exception when duplicate_object or undefined_object then null; end $$;

-- Public menu images bucket; owners may upload only into their restaurant folder.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('menu-images','menu-images',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
drop policy if exists "public read menu images" on storage.objects;
create policy "public read menu images" on storage.objects for select using(bucket_id='menu-images');
drop policy if exists "owner upload own menu images" on storage.objects;
create policy "owner upload own menu images" on storage.objects for insert to authenticated
 with check(bucket_id='menu-images' and (storage.foldername(name))[1]=public.my_restaurant_id()::text);
drop policy if exists "owner update own menu images" on storage.objects;
create policy "owner update own menu images" on storage.objects for update to authenticated
 using(bucket_id='menu-images' and (storage.foldername(name))[1]=public.my_restaurant_id()::text)
 with check(bucket_id='menu-images' and (storage.foldername(name))[1]=public.my_restaurant_id()::text);

-- XYZ Cards V5: direct owner onboarding, live QR table mapping and platform monitoring.
create extension if not exists pgcrypto;

-- Retire access-request workflow; retain legacy rows for audit only.
update public.profiles set status='approved' where role='restaurant_admin' and status='pending';
alter table public.profiles alter column status set default 'approved';
drop index if exists public.profiles_one_owner_per_restaurant;
create unique index if not exists profiles_one_owner_per_restaurant on public.profiles(restaurant_id) where role='restaurant_admin' and restaurant_id is not null;

-- A QR is a stable token mapped to one active table. Changing the mapping does not change the QR.
alter table public.restaurant_tables add column if not exists qr_token text;
alter table public.restaurant_tables add column if not exists is_active boolean not null default true;
update public.restaurant_tables set qr_token=encode(gen_random_bytes(18),'hex') where qr_token is null;
alter table public.restaurant_tables alter column qr_token set not null;
create unique index if not exists restaurant_tables_qr_token_uidx on public.restaurant_tables(qr_token);
create unique index if not exists restaurant_tables_active_number_uidx on public.restaurant_tables(restaurant_id,table_number) where is_active;

-- Signup's relational records are created in one database transaction via this RPC.
create or replace function public.create_owner_workspace(p_user_id uuid,p_full_name text,p_restaurant_name text,p_phone text,p_address text,p_slug text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare rid uuid;
begin
 if p_user_id is null or length(trim(coalesce(p_full_name,'')))=0 or length(trim(coalesce(p_restaurant_name,'')))=0 then
   raise exception 'Owner and restaurant name are required';
 end if;
 insert into public.restaurants(name,slug,phone,address,status)
 values(trim(p_restaurant_name),p_slug,nullif(trim(coalesce(p_phone,'')),''),nullif(trim(coalesce(p_address,'')),''),'active')
 returning id into rid;
 insert into public.profiles(id,full_name,role,status,restaurant_id)
 values(p_user_id,trim(p_full_name),'restaurant_admin','approved',rid);
 return jsonb_build_object('restaurant_id',rid);
end; $$;
revoke all on function public.create_owner_workspace(uuid,text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.create_owner_workspace(uuid,text,text,text,text,text) to service_role;

-- Super Admin can monitor all restaurants, profiles and orders without approving owners.
drop policy if exists "super admin update profiles" on public.profiles;
create policy "super admin read all profiles" on public.profiles for select to authenticated using(id=auth.uid() or public.is_super_admin());
create policy "super admin update restaurants" on public.restaurants for update to authenticated using(public.is_super_admin()) with check(public.is_super_admin());

-- QR table records can only be managed by their restaurant owner or platform admin.
drop policy if exists "restaurant admin manage tables" on public.restaurant_tables;
create policy "restaurant admin manage tables" on public.restaurant_tables for all to authenticated
 using(restaurant_id=public.my_restaurant_id() or public.is_super_admin())
 with check(restaurant_id=public.my_restaurant_id() or public.is_super_admin());

-- Public role may read active table mapping only; mutation remains owner-only.
drop policy if exists "public read active qr table" on public.restaurant_tables;
create policy "public read active qr table" on public.restaurant_tables for select to anon,authenticated using(is_active=true);
grant select on public.restaurant_tables to anon;
grant select,insert,update,delete on public.restaurant_tables to authenticated;

-- Super Admin monitoring access to platform-wide order and menu activity.
drop policy if exists "super admin read all orders" on public.orders;
create policy "super admin read all orders" on public.orders for select to authenticated using(public.is_super_admin());
drop policy if exists "super admin read all menu" on public.menu_items;
create policy "super admin read all menu" on public.menu_items for select to authenticated using(public.is_super_admin());

-- Owner status is no longer an approval gate.
create or replace function public.my_restaurant_id() returns uuid language sql stable security definer set search_path=public as $$
 select restaurant_id from public.profiles where id=auth.uid() and role='restaurant_admin' and status='approved';
$$;

-- The V5 product no longer exposes or depends on access requests.
drop table if exists public.access_requests cascade;

do $$ begin
 alter publication supabase_realtime add table public.menu_items;
exception when duplicate_object or undefined_object then null; end $$;

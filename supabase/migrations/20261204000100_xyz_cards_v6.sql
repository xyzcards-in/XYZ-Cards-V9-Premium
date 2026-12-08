-- XYZ Cards V6: hideable dishes, public-menu privacy filter and owner menu management.
alter table public.menu_items add column if not exists is_hidden boolean not null default false;

-- Hidden dishes remain visible to their owner for management, but are never exposed to customers.
drop policy if exists "available menu public read" on public.menu_items;
create policy "available menu public read" on public.menu_items for select to anon,authenticated
 using((available=true and is_hidden=false and exists(select 1 from public.restaurants r where r.id=restaurant_id and r.status='active'))
   or restaurant_id=public.my_restaurant_id() or public.is_super_admin());

grant select,insert,update,delete on public.menu_items to authenticated;
grant select on public.menu_items to anon;

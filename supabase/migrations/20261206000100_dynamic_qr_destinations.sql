-- Dynamic QR destinations: update where a QR points without changing its token/printed image.
alter table public.restaurant_tables
  add column if not exists destination_url text;

-- Only allow HTTP(S) destinations when a custom destination is supplied.
alter table public.restaurant_tables
  drop constraint if exists restaurant_tables_destination_url_check;
alter table public.restaurant_tables
  add constraint restaurant_tables_destination_url_check
  check (destination_url is null or destination_url ~* '^https?://');

-- WEFTLINE self-serve commercial MVP additions.
-- Apply only to weft-staging after supabase-multisupplier-migration.sql.
-- New users can apply themselves; a WEFT administrator must approve their company role.

create table if not exists public.pilot_registration_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  requested_role text not null check (requested_role in ('buyer','supplier')),
  company_name text not null,
  contact_name text not null,
  country text not null default '',
  phone text not null default '',
  business_email text not null,
  product_categories text[] not null default '{}',
  company_website text not null default '',
  application_status text not null default 'pending' check (application_status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  review_note text not null default ''
);

alter table public.pilot_members add column if not exists country text not null default '';
alter table public.pilot_members add column if not exists contact_email text not null default '';

create or replace function public.weft_register_new_user()
returns trigger language plpgsql security definer set search_path=public,auth as $$
declare role_value text; company_value text; contact_value text; country_value text; phone_value text; categories_value text[];
begin
  role_value := lower(coalesce(new.raw_user_meta_data->>'weft_role',''));
  if role_value not in ('buyer','supplier') then return new; end if;
  company_value := left(trim(coalesce(new.raw_user_meta_data->>'company_name','')),160);
  contact_value := left(trim(coalesce(new.raw_user_meta_data->>'contact_name','')),120);
  country_value := left(trim(coalesce(new.raw_user_meta_data->>'country','')),80);
  phone_value := left(trim(coalesce(new.raw_user_meta_data->>'phone','')),50);
  if company_value='' or contact_value='' then return new; end if;
  categories_value := coalesce(array(select jsonb_array_elements_text(coalesce(new.raw_user_meta_data->'product_categories','[]'::jsonb))), '{}');
  insert into public.pilot_registration_applications(user_id,requested_role,company_name,contact_name,country,phone,business_email,product_categories,company_website)
  values(new.id,role_value,company_value,contact_value,country_value,phone_value,coalesce(new.email,''),categories_value,left(coalesce(new.raw_user_meta_data->>'company_website',''),200))
  on conflict(user_id) do nothing;
  insert into public.pilot_members(user_id,role,company_name,display_name,active,country,contact_email)
  values(new.id,role_value,company_value,contact_value,false,country_value,coalesce(new.email,''))
  on conflict(user_id) do nothing;
  return new;
end $$;

drop trigger if exists weft_auth_user_registered on auth.users;
create trigger weft_auth_user_registered after insert on auth.users
for each row execute function public.weft_register_new_user();

alter table public.pilot_registration_applications enable row level security;
drop policy if exists "users read own registration application" on public.pilot_registration_applications;
create policy "users read own registration application" on public.pilot_registration_applications
for select to authenticated using (user_id=auth.uid());
grant select on public.pilot_registration_applications to authenticated;

create table if not exists public.pilot_demand_posts (
  id uuid primary key default gen_random_uuid(),
  buyer_id uuid not null references auth.users(id) on delete cascade,
  buyer_company text not null,
  title text not null check(length(trim(title)) between 3 and 160),
  category text not null default '',
  description text not null default '',
  material_spec text not null default '',
  target_quantity integer not null check(target_quantity>0),
  target_date date,
  target_price_amount numeric(10,2),
  currency text not null default 'EUR' check(currency in ('EUR','USD','CNY')),
  destination text not null default 'Germany',
  photo_path text not null default '',
  status text not null default 'open' check(status in ('open','paused','matched','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pilot_supply_products (
  id uuid primary key default gen_random_uuid(),
  supplier_user_id uuid not null references auth.users(id) on delete cascade,
  supplier_code text not null references public.pilot_suppliers(supplier_code),
  title text not null check(length(trim(title)) between 3 and 160),
  category text not null default '',
  description text not null default '',
  material_spec text not null default '',
  price_amount numeric(10,2),
  currency text not null default 'EUR' check(currency in ('EUR','USD','CNY')),
  moq_quantity integer not null default 1 check(moq_quantity>0),
  lead_days integer,
  reorder_days integer,
  monthly_capacity integer,
  photo_path text not null,
  status text not null default 'published' check(status in ('draft','published','paused')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pilot_demand_responses (
  id uuid primary key default gen_random_uuid(),
  demand_id uuid not null references public.pilot_demand_posts(id) on delete cascade,
  supplier_user_id uuid not null references auth.users(id) on delete cascade,
  supplier_code text not null references public.pilot_suppliers(supplier_code),
  price_amount numeric(10,2) not null check(price_amount>=0),
  currency text not null check(currency in ('EUR','USD','CNY')),
  moq_quantity integer not null check(moq_quantity>0),
  lead_days integer,
  reorder_days integer,
  terms text not null default '',
  note text not null default '',
  response_status text not null default 'submitted' check(response_status in ('submitted','buyer_accepted','declined')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(demand_id,supplier_user_id)
);

create table if not exists public.pilot_trade_orders (
  id uuid primary key default gen_random_uuid(),
  order_no text not null unique,
  demand_id uuid not null references public.pilot_demand_posts(id),
  response_id uuid not null references public.pilot_demand_responses(id),
  buyer_id uuid not null references auth.users(id),
  supplier_user_id uuid not null references auth.users(id),
  supplier_code text not null references public.pilot_suppliers(supplier_code),
  quantity integer not null check(quantity>0),
  unit_price_amount numeric(10,2) not null,
  currency text not null check(currency in ('EUR','USD','CNY')),
  trade_terms text not null default '',
  status text not null default 'buyer_requested' check(status in ('buyer_requested','supplier_accepted','declined','sampling','sample_ready','sample_approved','production','shipped','delivered','cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.pilot_demand_posts enable row level security;
alter table public.pilot_supply_products enable row level security;
alter table public.pilot_demand_responses enable row level security;
alter table public.pilot_trade_orders enable row level security;

drop policy if exists "buyers and suppliers read relevant demands" on public.pilot_demand_posts;
create policy "buyers and suppliers read relevant demands" on public.pilot_demand_posts for select to authenticated
using ((public.pilot_role()='buyer' and buyer_id=auth.uid()) or (public.pilot_role()='supplier' and status='open'));
drop policy if exists "buyers create own demands" on public.pilot_demand_posts;
create policy "buyers create own demands" on public.pilot_demand_posts for insert to authenticated
with check (public.pilot_role()='buyer' and buyer_id=auth.uid());
drop policy if exists "buyers update own demands" on public.pilot_demand_posts;
create policy "buyers update own demands" on public.pilot_demand_posts for update to authenticated
using (public.pilot_role()='buyer' and buyer_id=auth.uid()) with check (public.pilot_role()='buyer' and buyer_id=auth.uid());

drop policy if exists "buyers read published supply and suppliers read own" on public.pilot_supply_products;
create policy "buyers read published supply and suppliers read own" on public.pilot_supply_products for select to authenticated
using ((public.pilot_role()='buyer' and status='published') or (public.pilot_role()='supplier' and supplier_user_id=auth.uid()));
drop policy if exists "suppliers create own supply" on public.pilot_supply_products;
create policy "suppliers create own supply" on public.pilot_supply_products for insert to authenticated
with check (public.pilot_role()='supplier' and supplier_user_id=auth.uid() and supplier_code=public.pilot_supplier_code());
drop policy if exists "suppliers update own supply" on public.pilot_supply_products;
create policy "suppliers update own supply" on public.pilot_supply_products for update to authenticated
using (public.pilot_role()='supplier' and supplier_user_id=auth.uid())
with check (public.pilot_role()='supplier' and supplier_user_id=auth.uid() and supplier_code=public.pilot_supplier_code());

drop policy if exists "participants read own demand responses" on public.pilot_demand_responses;
create policy "participants read own demand responses" on public.pilot_demand_responses for select to authenticated
using ((public.pilot_role()='supplier' and supplier_user_id=auth.uid()) or (public.pilot_role()='buyer' and exists(select 1 from public.pilot_demand_posts d where d.id=demand_id and d.buyer_id=auth.uid())));
drop policy if exists "suppliers respond to open demands" on public.pilot_demand_responses;
create policy "suppliers respond to open demands" on public.pilot_demand_responses for insert to authenticated
with check (public.pilot_role()='supplier' and supplier_user_id=auth.uid() and supplier_code=public.pilot_supplier_code() and exists(select 1 from public.pilot_demand_posts d where d.id=demand_id and d.status='open'));
drop policy if exists "participants update own response" on public.pilot_demand_responses;

drop policy if exists "buyer or supplier reads own market orders" on public.pilot_trade_orders;
create policy "buyer or supplier reads own market orders" on public.pilot_trade_orders for select to authenticated
using (buyer_id=auth.uid() or supplier_user_id=auth.uid());
grant select,insert,update on public.pilot_demand_posts,public.pilot_supply_products to authenticated;
grant select,insert on public.pilot_demand_responses to authenticated;
grant select on public.pilot_trade_orders to authenticated;

create or replace function public.create_market_order(p_demand_id uuid,p_response_id uuid,p_quantity integer,p_trade_terms text default '')
returns uuid language plpgsql security definer set search_path=public as $$
declare d public.pilot_demand_posts%rowtype; r public.pilot_demand_responses%rowtype; new_id uuid; new_no text;
begin
  if public.pilot_role() is distinct from 'buyer' then raise exception 'Only an active buyer can request an order'; end if;
  if p_quantity is null or p_quantity<1 then raise exception 'Quantity must be greater than zero'; end if;
  select * into d from public.pilot_demand_posts where id=p_demand_id and buyer_id=auth.uid() and status='open';
  if not found then raise exception 'Open demand owned by this buyer is required'; end if;
  select * into r from public.pilot_demand_responses where id=p_response_id and demand_id=p_demand_id and response_status='submitted';
  if not found then raise exception 'A submitted supplier response is required'; end if;
  if p_quantity<r.moq_quantity then raise exception 'Quantity is below supplier minimum order quantity'; end if;
  new_no:='WF-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
  insert into public.pilot_trade_orders(order_no,demand_id,response_id,buyer_id,supplier_user_id,supplier_code,quantity,unit_price_amount,currency,trade_terms)
  values(new_no,p_demand_id,p_response_id,auth.uid(),r.supplier_user_id,r.supplier_code,p_quantity,r.price_amount,r.currency,coalesce(p_trade_terms,'')) returning id into new_id;
  update public.pilot_demand_responses set response_status='buyer_accepted',updated_at=now() where id=r.id;
  return new_id;
end $$;

create or replace function public.advance_market_order(p_order_id uuid,p_status text)
returns void language plpgsql security definer set search_path=public as $$
declare o public.pilot_trade_orders%rowtype; role_name text; allowed boolean:=false;
begin
  role_name:=public.pilot_role();
  select * into o from public.pilot_trade_orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if role_name='supplier' and o.supplier_user_id=auth.uid() then
    allowed:=(o.status='buyer_requested' and p_status in ('supplier_accepted','declined')) or (o.status='supplier_accepted' and p_status='sampling') or (o.status='sampling' and p_status='sample_ready') or (o.status='sample_approved' and p_status='production') or (o.status='production' and p_status='shipped') or (o.status='shipped' and p_status='delivered');
  elsif role_name='buyer' and o.buyer_id=auth.uid() then
    allowed:=(o.status='sample_ready' and p_status='sample_approved') or (o.status in ('buyer_requested','supplier_accepted') and p_status='cancelled');
  end if;
  if not allowed then raise exception 'Status change is not available for this account or order stage'; end if;
  update public.pilot_trade_orders set status=p_status,updated_at=now() where id=p_order_id;
end $$;

revoke all on function public.create_market_order(uuid,uuid,integer,text) from public,anon;
revoke all on function public.advance_market_order(uuid,text) from public,anon;
grant execute on function public.create_market_order(uuid,uuid,integer,text) to authenticated;
grant execute on function public.advance_market_order(uuid,text) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('weft-assets','weft-assets',false,8388608,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "weft company uploads demand and product photos" on storage.objects;
create policy "weft company uploads demand and product photos" on storage.objects for insert to authenticated
with check (bucket_id='weft-assets' and ((storage.foldername(name))[1]='demand' and (storage.foldername(name))[2]=auth.uid()::text and public.pilot_role()='buyer' or (storage.foldername(name))[1]='products' and (storage.foldername(name))[2]=auth.uid()::text and public.pilot_role()='supplier'));
drop policy if exists "weft participants read matching photos" on storage.objects;
create policy "weft participants read matching photos" on storage.objects for select to authenticated
using (bucket_id='weft-assets' and ((storage.foldername(name))[1]='demand' and ((public.pilot_role()='buyer' and (storage.foldername(name))[2]=auth.uid()::text) or (public.pilot_role()='supplier' and exists(select 1 from public.pilot_demand_posts d where d.photo_path=name and d.status='open'))) or (storage.foldername(name))[1]='products' and ((public.pilot_role()='supplier' and (storage.foldername(name))[2]=auth.uid()::text) or (public.pilot_role()='buyer' and exists(select 1 from public.pilot_supply_products p where p.photo_path=name and p.status='published')))));

-- Admin approval is intentionally manual in the first commercial release:
-- approve the application in Supabase, activate the pilot_members row, and
-- for suppliers create their pilot_suppliers row and assign supplier_code.


-- WEFTLINE adjustable platform margin and conversion incentive.
-- Apply after supabase-commercial-mvp.sql. Default pricing is neutral (0%).

alter table public.pilot_members
  add column if not exists is_platform_admin boolean not null default false;

create table if not exists public.pilot_platform_pricing (
  singleton_id integer primary key default 1 check (singleton_id = 1),
  base_markup_rate numeric(6,5) not null default 0 check (base_markup_rate between 0 and 0.30),
  conversion_discount_rate numeric(6,5) not null default 0 check (conversion_discount_rate between 0 and 1),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
insert into public.pilot_platform_pricing(singleton_id) values (1) on conflict (singleton_id) do nothing;
alter table public.pilot_platform_pricing enable row level security;
revoke all on public.pilot_platform_pricing from anon, authenticated;

alter table public.pilot_trade_orders
  add column if not exists buyer_unit_price_amount numeric(10,2),
  add column if not exists platform_fee_unit_amount numeric(10,2),
  add column if not exists applied_markup_rate numeric(6,5) not null default 0,
  add column if not exists applied_conversion_discount_rate numeric(6,5) not null default 0;

drop policy if exists "platform admins read market orders" on public.pilot_trade_orders;
create policy "platform admins read market orders" on public.pilot_trade_orders for select to authenticated
using (exists(select 1 from public.pilot_members m where m.user_id=auth.uid() and m.active and m.is_platform_admin));

create or replace function public.get_market_pricing_policy()
returns table(base_markup_rate numeric, conversion_discount_rate numeric)
language plpgsql stable security definer set search_path=public as $$
begin
  if public.pilot_role() is null then raise exception 'Approved marketplace account required'; end if;
  return query select p.base_markup_rate, p.conversion_discount_rate
    from public.pilot_platform_pricing p where p.singleton_id=1;
end $$;

create or replace function public.set_market_pricing_policy(p_base_markup_rate numeric,p_conversion_discount_rate numeric)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not exists(select 1 from public.pilot_members m where m.user_id=auth.uid() and m.active and m.is_platform_admin) then
    raise exception 'WEFTLINE platform administrator required';
  end if;
  if p_base_markup_rate is null or p_base_markup_rate < 0 or p_base_markup_rate > 0.30 then
    raise exception 'Base markup must be between 0 and 30 percent';
  end if;
  if p_conversion_discount_rate is null or p_conversion_discount_rate < 0 or p_conversion_discount_rate > 1 then
    raise exception 'Conversion discount must be between 0 and 100 percent of platform markup';
  end if;
  update public.pilot_platform_pricing set
    base_markup_rate=p_base_markup_rate,
    conversion_discount_rate=p_conversion_discount_rate,
    updated_at=now(),updated_by=auth.uid()
  where singleton_id=1;
end $$;

create or replace function public.get_platform_fee_summary()
returns table(order_count bigint, recorded_platform_fees jsonb)
language plpgsql stable security definer set search_path=public as $$
begin
  if not exists(select 1 from public.pilot_members m where m.user_id=auth.uid() and m.active and m.is_platform_admin) then
    raise exception 'WEFTLINE platform administrator required';
  end if;
  return query select count(*), coalesce((
    select jsonb_object_agg(f.currency,f.amount) from (
      select o.currency,sum(coalesce(o.platform_fee_unit_amount,0)*o.quantity) as amount
      from public.pilot_trade_orders o where o.status not in ('declined','cancelled') group by o.currency
    ) f
  ),'{}'::jsonb) from public.pilot_trade_orders o where o.status not in ('declined','cancelled');
end $$;

create or replace function public.create_market_order(p_demand_id uuid,p_response_id uuid,p_quantity integer,p_trade_terms text default '')
returns uuid language plpgsql security definer set search_path=public as $$
declare
  d public.pilot_demand_posts%rowtype;
  r public.pilot_demand_responses%rowtype;
  new_id uuid;
  new_no text;
  markup numeric(6,5):=0;
  discount numeric(6,5):=0;
  buyer_price numeric(10,2);
  fee_amount numeric(10,2);
begin
  if public.pilot_role() is distinct from 'buyer' then raise exception 'Only an active buyer can request an order'; end if;
  if p_quantity is null or p_quantity<1 then raise exception 'Quantity must be greater than zero'; end if;
  select * into d from public.pilot_demand_posts where id=p_demand_id and buyer_id=auth.uid() and status='open';
  if not found then raise exception 'Open demand owned by this buyer is required'; end if;
  select * into r from public.pilot_demand_responses where id=p_response_id and demand_id=p_demand_id and response_status='submitted';
  if not found then raise exception 'A submitted supplier response is required'; end if;
  if p_quantity<r.moq_quantity then raise exception 'Quantity is below supplier minimum order quantity'; end if;
  select p.base_markup_rate,p.conversion_discount_rate into markup,discount
    from public.pilot_platform_pricing p where p.singleton_id=1;
  buyer_price:=round(r.price_amount*(1+markup*(1-discount)),2);
  fee_amount:=buyer_price-r.price_amount;
  new_no:='WF-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
  insert into public.pilot_trade_orders(order_no,demand_id,response_id,buyer_id,supplier_user_id,supplier_code,quantity,unit_price_amount,currency,trade_terms,buyer_unit_price_amount,platform_fee_unit_amount,applied_markup_rate,applied_conversion_discount_rate)
  values(new_no,p_demand_id,p_response_id,auth.uid(),r.supplier_user_id,r.supplier_code,p_quantity,r.price_amount,r.currency,coalesce(p_trade_terms,''),buyer_price,fee_amount,markup,discount)
  returning id into new_id;
  update public.pilot_demand_responses set response_status='buyer_accepted',updated_at=now() where id=r.id;
  return new_id;
end $$;

revoke all on function public.get_market_pricing_policy() from public,anon;
revoke all on function public.set_market_pricing_policy(numeric,numeric) from public,anon;
revoke all on function public.get_platform_fee_summary() from public,anon;
grant execute on function public.get_market_pricing_policy() to authenticated;
grant execute on function public.set_market_pricing_policy(numeric,numeric) to authenticated;
grant execute on function public.get_platform_fee_summary() to authenticated;
revoke all on function public.create_market_order(uuid,uuid,integer,text) from public,anon;
grant execute on function public.create_market_order(uuid,uuid,integer,text) to authenticated;


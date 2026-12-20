-- ZMAPOS consolidated Supabase schema / migration
-- Run once in Supabase SQL Editor. Never put service_role keys in the client.
create extension if not exists pgcrypto;

create table if not exists public.zmapos_stores (
 id uuid primary key default gen_random_uuid(), name text not null,
 currency text not null default 'MMK', created_at timestamptz not null default now()
);
create table if not exists public.zmapos_members (
 store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'owner' check(role in ('owner','admin','manager','cashier')),
 created_at timestamptz not null default now(), primary key(store_id,user_id)
);
create table if not exists public.zmapos_products (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 name text not null, sku text, cost numeric(14,2) not null default 0 check(cost>=0),
 price numeric(14,2) not null default 0 check(price>=0), stock numeric(14,3) not null default 0,
 category text, unit text default 'pcs', expiry_date date, created_at timestamptz not null default now()
);
create unique index if not exists zmapos_products_store_sku on public.zmapos_products(store_id,sku) where sku is not null and sku<>'';
-- Enforce non-negative inventory for existing and future rows.
do $$ begin
 if not exists (select 1 from pg_constraint where conname='zmapos_products_stock_nonnegative') then
  alter table public.zmapos_products add constraint zmapos_products_stock_nonnegative check (stock >= 0);
 end if;
end $$;
create table if not exists public.zmapos_customers (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 name text not null, phone text, note text, created_at timestamptz not null default now()
);
create table if not exists public.zmapos_sales (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 client_request_id uuid, customer_id uuid references public.zmapos_customers(id) on delete set null,
 total numeric(14,2) not null default 0, profit numeric(14,2) not null default 0,
 payment_method text not null default 'cash' check(payment_method in ('cash','kpay','wavepay','bank','credit')),
 discount numeric(14,2) not null default 0, paid numeric(14,2) not null default 0,
 created_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create unique index if not exists zmapos_sales_idempotency on public.zmapos_sales(store_id,client_request_id) where client_request_id is not null;
create table if not exists public.zmapos_sale_items (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 sale_id uuid not null references public.zmapos_sales(id) on delete cascade,
 product_id uuid references public.zmapos_products(id) on delete set null,
 name text not null, qty numeric(14,3) not null check(qty>0), price numeric(14,2) not null, cost numeric(14,2) not null default 0
);
create table if not exists public.zmapos_licenses (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 license_key_hash text not null unique, plan text not null default 'standard',
 status text not null default 'active' check(status in ('active','expired','revoked')),
 expires_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.zmapos_expenses (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 title text not null, category text, amount numeric(14,2) not null check(amount>=0), paid_at timestamptz not null default now(), created_by uuid references auth.users(id)
);
create table if not exists public.zmapos_suppliers (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 name text not null, phone text, note text, created_at timestamptz not null default now()
);
create table if not exists public.zmapos_purchases (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 supplier_id uuid references public.zmapos_suppliers(id) on delete set null, total numeric(14,2) not null default 0,
 paid numeric(14,2) not null default 0, created_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.zmapos_audit (
 id bigint generated always as identity primary key, store_id uuid not null references public.zmapos_stores(id) on delete cascade,
 actor uuid references auth.users(id), action text not null, entity text not null, entity_id text, detail jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);

create or replace function public.zmapos_is_member(sid uuid)
returns boolean language sql stable security definer set search_path=public,auth
as $$ select exists(select 1 from public.zmapos_members m where m.store_id=sid and m.user_id=auth.uid()); $$;
create or replace function public.zmapos_has_role(sid uuid, roles text[])
returns boolean language sql stable security definer set search_path=public,auth
as $$ select exists(select 1 from public.zmapos_members m where m.store_id=sid and m.user_id=auth.uid() and m.role=any(roles)); $$;
revoke all on function public.zmapos_is_member(uuid) from public;
revoke all on function public.zmapos_has_role(uuid,text[]) from public;
grant execute on function public.zmapos_is_member(uuid) to authenticated;
grant execute on function public.zmapos_has_role(uuid,text[]) to authenticated;

create or replace function public.zmapos_create_store(store_name text)
returns uuid language plpgsql security definer set search_path=public,auth
as $$ declare sid uuid; begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 insert into public.zmapos_stores(name) values(coalesce(nullif(trim(store_name),''),'ZMAPOS Shop')) returning id into sid;
 insert into public.zmapos_members(store_id,user_id,role) values(sid,auth.uid(),'owner');
 insert into public.zmapos_licenses(store_id,license_key_hash,plan,status,expires_at,issued_by,updated_at)
 values(sid,encode(digest(gen_random_bytes(32),'sha256'),'hex'),'free','active',null,auth.uid(),now()) on conflict(store_id) do nothing;
 return sid;
end; $$;
revoke all on function public.zmapos_create_store(text) from public, anon;
grant execute on function public.zmapos_create_store(text) to authenticated;

-- Atomic, idempotent checkout: sale, items and stock changes commit or roll back together.
create or replace function public.zmapos_checkout(p_store_id uuid,p_request_id uuid,p_lines jsonb,p_customer_id uuid default null,p_payment_method text default 'cash',p_discount numeric default 0,p_paid numeric default 0)
returns uuid language plpgsql security definer set search_path=public,auth
as $$
declare v_sale uuid; v_line jsonb; v_product public.zmapos_products%rowtype; v_qty numeric; v_total numeric:=0; v_cost numeric:=0; v_id uuid;
begin
 if auth.uid() is null or not public.zmapos_is_member(p_store_id) then raise exception 'Not authorized'; end if;
 if not exists(select 1 from public.zmapos_licenses l where l.store_id=p_store_id and l.status='active' and (l.expires_at is null or l.expires_at>now())) then raise exception 'ZMAPOS license is inactive or expired'; end if;
 if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Cart is empty'; end if;
 if p_payment_method not in ('cash','kpay','wavepay','bank','credit') then raise exception 'Invalid payment method'; end if;
 if p_request_id is null then raise exception 'Request ID required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_store_id::text||':'||p_request_id::text,0));
 select id into v_sale from public.zmapos_sales where store_id=p_store_id and client_request_id=p_request_id;
 if v_sale is not null then return v_sale; end if;
 if p_discount<0 or p_paid<0 then raise exception 'Invalid discount or payment'; end if;
 if p_customer_id is not null and not exists(select 1 from public.zmapos_customers where id=p_customer_id and store_id=p_store_id) then raise exception 'Customer not found'; end if;
 insert into public.zmapos_sales(store_id,client_request_id,customer_id,created_by,payment_method,discount,paid)
 values(p_store_id,p_request_id,p_customer_id,auth.uid(),p_payment_method,greatest(p_discount,0),greatest(p_paid,0)) returning id into v_sale;
 for v_line in select * from jsonb_array_elements(p_lines) loop
   v_id:=(v_line->>'product_id')::uuid; v_qty:=(v_line->>'qty')::numeric;
   if v_qty<=0 then raise exception 'Invalid quantity'; end if;
   select * into v_product from public.zmapos_products where id=v_id and store_id=p_store_id for update;
   if not found then raise exception 'Product not found'; end if;
   if v_product.stock<v_qty then raise exception 'Insufficient stock: %',v_product.name; end if;
   update public.zmapos_products set stock=stock-v_qty where id=v_id;
   v_total:=v_total+(v_product.price*v_qty); v_cost:=v_cost+(v_product.cost*v_qty);
   insert into public.zmapos_sale_items(store_id,sale_id,product_id,name,qty,price,cost)
   values(p_store_id,v_sale,v_id,v_product.name,v_qty,v_product.price,v_product.cost);
 end loop;
 if p_discount>v_total then raise exception 'Discount exceeds subtotal'; end if;
 if p_paid>greatest(v_total-p_discount,0) then raise exception 'Paid amount exceeds total'; end if;
 update public.zmapos_sales set total=greatest(v_total-p_discount,0),profit=v_total-v_cost-p_discount where id=v_sale;
 insert into public.zmapos_audit(store_id,actor,action,entity,entity_id,detail)
 values(p_store_id,auth.uid(),'checkout','sale',v_sale::text,jsonb_build_object('total',v_total,'payment_method',p_payment_method));
 return v_sale;
end; $$;
revoke all on function public.zmapos_checkout(uuid,uuid,jsonb,uuid,text,numeric,numeric) from public;
grant execute on function public.zmapos_checkout(uuid,uuid,jsonb,uuid,text,numeric,numeric) to authenticated;

-- RLS policies are recreated idempotently.
do $$ declare p record; begin
 for p in select schemaname,tablename,policyname from pg_policies where schemaname='public' and tablename like 'zmapos_%' loop
   execute format('drop policy if exists %I on %I.%I',p.policyname,p.schemaname,p.tablename);
 end loop;
end $$;
do $$ declare t text; begin
 foreach t in array array['zmapos_stores','zmapos_members','zmapos_products','zmapos_customers','zmapos_sales','zmapos_sale_items','zmapos_licenses','zmapos_expenses','zmapos_suppliers','zmapos_purchases','zmapos_audit'] loop
  execute format('alter table public.%I enable row level security',t);
 end loop;
end $$;
create policy stores_read on public.zmapos_stores for select to authenticated using(public.zmapos_is_member(id));
create policy stores_update on public.zmapos_stores for update to authenticated using(public.zmapos_has_role(id,array['owner','admin'])) with check(public.zmapos_has_role(id,array['owner','admin']));
create policy members_read on public.zmapos_members for select to authenticated using(public.zmapos_is_member(store_id));
create policy members_manage on public.zmapos_members for delete to authenticated using(public.zmapos_has_role(store_id,array['owner']));
create policy products_read on public.zmapos_products for select to authenticated using(public.zmapos_is_member(store_id));
create policy products_write on public.zmapos_products for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager'])) with check(public.zmapos_has_role(store_id,array['owner','admin','manager']));
create policy customers_read on public.zmapos_customers for select to authenticated using(public.zmapos_is_member(store_id));
create policy customers_write on public.zmapos_customers for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager','cashier'])) with check(public.zmapos_has_role(store_id,array['owner','admin','manager','cashier']));
create policy sales_read on public.zmapos_sales for select to authenticated using(public.zmapos_is_member(store_id));
create policy sale_items_read on public.zmapos_sale_items for select to authenticated using(public.zmapos_is_member(store_id));
create policy licenses_read on public.zmapos_licenses for select to authenticated using(public.zmapos_is_member(store_id));
create policy expenses_access on public.zmapos_expenses for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager'])) with check(public.zmapos_has_role(store_id,array['owner','admin','manager']));
create policy suppliers_access on public.zmapos_suppliers for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager'])) with check(public.zmapos_has_role(store_id,array['owner','admin','manager']));
create policy purchases_access on public.zmapos_purchases for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager'])) with check(public.zmapos_has_role(store_id,array['owner','admin','manager']));
create policy audit_read on public.zmapos_audit for select to authenticated using(public.zmapos_is_member(store_id));
-- No client write policy for sales/items/licenses/audit: writes use trusted RPCs only.


-- Additional operational records: returns, credit repayments, cash shifts, stock movements and branches.
create table if not exists public.zmapos_returns (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, sale_id uuid not null references public.zmapos_sales(id), amount numeric(14,2) not null check(amount>0), reason text, created_by uuid references auth.users(id), created_at timestamptz not null default now());
create table if not exists public.zmapos_credit_payments (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, sale_id uuid not null references public.zmapos_sales(id), amount numeric(14,2) not null check(amount>0), method text not null default 'cash' check(method in ('cash','kpay','wavepay','bank')), created_by uuid references auth.users(id), created_at timestamptz not null default now());
create table if not exists public.zmapos_shifts (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, cashier_id uuid not null references auth.users(id), opening_cash numeric(14,2) not null default 0 check(opening_cash>=0), closing_cash numeric(14,2), expected_cash numeric(14,2), opened_at timestamptz not null default now(), closed_at timestamptz);
create table if not exists public.zmapos_stock_movements (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, product_id uuid not null references public.zmapos_products(id), movement_type text not null check(movement_type in ('purchase','adjustment','damage','loss','transfer_in','transfer_out','return')), qty numeric(14,3) not null check(qty<>0), note text, created_by uuid references auth.users(id), created_at timestamptz not null default now());
create table if not exists public.zmapos_branches (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, name text not null, address text, created_at timestamptz not null default now());
create table if not exists public.zmapos_purchase_items (id uuid primary key default gen_random_uuid(), store_id uuid not null references public.zmapos_stores(id) on delete cascade, purchase_id uuid not null references public.zmapos_purchases(id) on delete cascade, product_id uuid references public.zmapos_products(id), name text not null, qty numeric(14,3) not null check(qty>0), cost numeric(14,2) not null check(cost>=0));

do $$ declare t text; begin foreach t in array array['zmapos_returns','zmapos_credit_payments','zmapos_shifts','zmapos_stock_movements','zmapos_branches','zmapos_purchase_items'] loop execute format('alter table public.%I enable row level security',t); end loop; end $$;
drop policy if exists returns_read on public.zmapos_returns;
drop policy if exists credit_read on public.zmapos_credit_payments;
drop policy if exists shifts_access on public.zmapos_shifts;
drop policy if exists movements_read on public.zmapos_stock_movements;
drop policy if exists branches_access on public.zmapos_branches;
drop policy if exists purchase_items_read on public.zmapos_purchase_items;
create policy returns_read on public.zmapos_returns for select to authenticated using(public.zmapos_is_member(store_id));
create policy credit_read on public.zmapos_credit_payments for select to authenticated using(public.zmapos_is_member(store_id));
drop policy if exists shifts_access on public.zmapos_shifts;
create policy shifts_read on public.zmapos_shifts for select to authenticated using(public.zmapos_is_member(store_id));
create policy shifts_insert on public.zmapos_shifts for insert to authenticated with check(public.zmapos_is_member(store_id) and cashier_id=auth.uid());
create policy shifts_update on public.zmapos_shifts for update to authenticated using(public.zmapos_has_role(store_id,array['owner','admin','manager']) or (public.zmapos_is_member(store_id) and cashier_id=auth.uid() and closed_at is null)) with check(public.zmapos_has_role(store_id,array['owner','admin','manager']) or (public.zmapos_is_member(store_id) and cashier_id=auth.uid()));
create policy movements_read on public.zmapos_stock_movements for select to authenticated using(public.zmapos_is_member(store_id));
create policy branches_access on public.zmapos_branches for all to authenticated using(public.zmapos_has_role(store_id,array['owner','admin'])) with check(public.zmapos_has_role(store_id,array['owner','admin']));
create policy purchase_items_read on public.zmapos_purchase_items for select to authenticated using(public.zmapos_is_member(store_id));

-- Safe staff provisioning: owner/admin may add only non-privileged staff roles.
create or replace function public.zmapos_add_staff(p_store_id uuid,p_user_id uuid,p_role text) returns void
language plpgsql security definer set search_path=public,auth as $$
begin
 if auth.uid() is null or not public.zmapos_has_role(p_store_id,array['owner','admin']) then raise exception 'Not authorized'; end if;
 if p_role not in ('manager','cashier') then raise exception 'Only manager/cashier roles can be assigned'; end if;
 insert into public.zmapos_members(store_id,user_id,role) values(p_store_id,p_user_id,p_role) on conflict(store_id,user_id) do update set role=excluded.role;
end; $$;
revoke all on function public.zmapos_add_staff(uuid,uuid,text) from public;
grant execute on function public.zmapos_add_staff(uuid,uuid,text) to authenticated;


-- Trusted administration metadata. Superadmin writes are performed only by Edge Function.
alter table public.zmapos_licenses add column if not exists issued_by uuid references auth.users(id);
alter table public.zmapos_licenses add column if not exists updated_at timestamptz not null default now();
create unique index if not exists zmapos_licenses_store_unique on public.zmapos_licenses(store_id);

-- Existing stores with no license receive a free license without altering existing licenses.
insert into public.zmapos_licenses(store_id,license_key_hash,plan,status,expires_at)
select s.id,encode(digest(gen_random_bytes(32),'sha256'),'hex'),'free','active',null
from public.zmapos_stores s where not exists(select 1 from public.zmapos_licenses l where l.store_id=s.id)
on conflict(store_id) do nothing;

-- Atomic stock purchase: record purchase, line, inventory increase and movement in one transaction.
create or replace function public.zmapos_record_purchase(p_store_id uuid,p_product_id uuid,p_qty numeric,p_cost numeric,p_paid numeric default 0)
returns uuid language plpgsql security definer set search_path=public,auth as $$
declare v_purchase uuid; v_product public.zmapos_products%rowtype; v_total numeric;
begin
 if auth.uid() is null or not public.zmapos_has_role(p_store_id,array['owner','admin','manager']) then raise exception 'Not authorized'; end if;
 if not exists(select 1 from public.zmapos_licenses l where l.store_id=p_store_id and l.status='active' and (l.expires_at is null or l.expires_at>now())) then raise exception 'ZMAPOS license is inactive or expired'; end if;
 if p_qty is null or p_qty<=0 or p_cost is null or p_cost<0 or p_paid is null or p_paid<0 then raise exception 'Invalid purchase values'; end if;
 v_total:=p_qty*p_cost; if p_paid>v_total then raise exception 'Paid amount exceeds purchase total'; end if;
 select * into v_product from public.zmapos_products where id=p_product_id and store_id=p_store_id for update;
 if not found then raise exception 'Product not found in this shop'; end if;
 insert into public.zmapos_purchases(store_id,total,paid,created_by) values(p_store_id,v_total,p_paid,auth.uid()) returning id into v_purchase;
 insert into public.zmapos_purchase_items(store_id,purchase_id,product_id,name,qty,cost) values(p_store_id,v_purchase,p_product_id,v_product.name,p_qty,p_cost);
 update public.zmapos_products set stock=stock+p_qty,cost=p_cost where id=p_product_id and store_id=p_store_id;
 insert into public.zmapos_stock_movements(store_id,product_id,movement_type,qty,note,created_by) values(p_store_id,p_product_id,'purchase',p_qty,'Purchase #'||v_purchase::text,auth.uid());
 insert into public.zmapos_audit(store_id,actor,action,entity,entity_id,detail) values(p_store_id,auth.uid(),'purchase_recorded','purchase',v_purchase::text,jsonb_build_object('product_id',p_product_id,'qty',p_qty,'cost',p_cost,'total',v_total,'paid',p_paid));
 return v_purchase;
end; $$;
revoke all on function public.zmapos_record_purchase(uuid,uuid,numeric,numeric,numeric) from public,anon;
grant execute on function public.zmapos_record_purchase(uuid,uuid,numeric,numeric,numeric) to authenticated;

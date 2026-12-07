-- In-app purchases (Soma Flight Pro): App Store purchases verified by the appstore-sync and
-- appstore-notifications functions, and the plan they give.
--
-- One row per original transaction id (one subscription line or the lifetime purchase). The row belongs
-- to the account that first posted it: another account posting the same id is refused
-- (purchase_owned_elsewhere), unless the owner's account was deleted (the row then moves). Rows are
-- removed with the auth user (on delete cascade), so a deleted account frees its purchases.
--
-- profiles.plan_expires_at: when the store-given Pro ends. Null with plan 'pro' means no end (lifetime,
-- or Pro granted by hand). plan_follow_allowed treats a Pro past its end as free.

alter table public.profiles add column if not exists plan_expires_at timestamptz;

create table if not exists public.app_store_purchases (
  original_transaction_id text primary key,
  user_id                 uuid not null references auth.users (id) on delete cascade,
  product_id              text not null,
  environment             text not null
    check (environment in ('Production', 'Sandbox', 'Xcode', 'LocalTesting')),
  -- Subscription period end; null for the lifetime purchase.
  expires_at              timestamptz,
  -- Apple billing grace end (renewal info gracePeriodExpiresDate), from notifications only.
  grace_expires_at        timestamptz,
  revoked_at              timestamptz,
  last_transaction_id     text,
  -- purchaseDate of last_transaction_id: an older transaction never overwrites a newer one.
  last_purchase_at        timestamptz,
  updated_at              timestamptz not null default now(),
  created_at              timestamptz not null default now()
);
create index if not exists app_store_purchases_user on public.app_store_purchases (user_id);
alter table public.app_store_purchases enable row level security;
-- No policy and no client grants: service role only. Reassert in case default privileges change.
revoke all on public.app_store_purchases from anon, authenticated;

-- Records one verified transaction. p_user is the signed-in caller (appstore-sync) or null (a server
-- notification, which only updates a known row). Returns one row (status, owner):
--   'ok'              written; owner is the row's user
--   'owned_elsewhere' the id belongs to another live account; nothing written; owner is that account
--   'unknown'         p_user is null and no row has this id; nothing written
-- The transaction's state (expiry, revocation, product) applies when its purchase date is not older than
-- the one stored, so a stale or out of order transaction never rolls a renewal back. p_set_grace writes
-- grace_expires_at (null clears it) whatever the order, as renewal info always describes the present.
create or replace function public.record_app_store_transaction(
  p_user uuid,
  p_original text,
  p_product text,
  p_environment text,
  p_transaction text,
  p_purchased_at timestamptz,
  p_expires_at timestamptz,
  p_revoked_at timestamptz,
  p_set_grace boolean default false,
  p_grace_expires_at timestamptz default null
)
returns table (status text, owner uuid)
language plpgsql security definer set search_path = '' as $$
declare
  r public.app_store_purchases%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended('appstore:' || p_original, 0));
  select * into r from public.app_store_purchases where original_transaction_id = p_original;
  if not found then
    if p_user is null then
      return query select 'unknown'::text, null::uuid;
      return;
    end if;
    insert into public.app_store_purchases (
      original_transaction_id, user_id, product_id, environment, expires_at, grace_expires_at,
      revoked_at, last_transaction_id, last_purchase_at)
    values (
      p_original, p_user, p_product, p_environment, p_expires_at,
      case when p_set_grace then p_grace_expires_at end,
      p_revoked_at, p_transaction, p_purchased_at);
    return query select 'ok'::text, p_user;
    return;
  end if;

  if p_user is not null and r.user_id <> p_user then
    if not exists (
      select 1 from public.profiles pr where pr.user_id = r.user_id and pr.status = 'deleted'
    ) then
      return query select 'owned_elsewhere'::text, r.user_id;
      return;
    end if;
    -- The owner deleted their account: the purchase moves to the caller.
    update public.app_store_purchases set user_id = p_user where original_transaction_id = p_original;
    r.user_id := p_user;
  end if;

  if r.last_purchase_at is null or p_purchased_at >= r.last_purchase_at then
    update public.app_store_purchases set
      product_id = p_product,
      environment = p_environment,
      expires_at = p_expires_at,
      revoked_at = p_revoked_at,
      last_transaction_id = p_transaction,
      last_purchase_at = p_purchased_at
    where original_transaction_id = p_original;
  end if;
  if p_set_grace then
    update public.app_store_purchases set grace_expires_at = p_grace_expires_at
    where original_transaction_id = p_original;
  end if;
  update public.app_store_purchases set updated_at = now() where original_transaction_id = p_original;
  return query select 'ok'::text, r.user_id;
end;
$$;

-- Recomputes a user's plan from their purchases and writes it to profiles. Same rules as
-- entitlementFrom in supabase/functions/_shared/appstore.ts: revoked purchases count for nothing; the
-- lifetime product is Pro with no end; a subscription is Pro until the later of its period end and its
-- grace end, plus p_leeway (RENEWAL_LEEWAY_MS, one hour: a renewal is charged in the 24 hours before the
-- end, the hour covers clock skew and a late notification). A user with no purchase row at all is left
-- untouched, so Pro granted by hand survives an app sync. Returns the plan and its end.
create or replace function public.apply_app_store_entitlement(
  p_user uuid,
  p_leeway interval default interval '1 hour'
)
returns table (plan public.plan, plan_expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_lifetime boolean;
  v_end timestamptz;
  v_plan public.plan;
  v_expires timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended('entitlement:' || p_user::text, 0));
  if not exists (select 1 from public.app_store_purchases where user_id = p_user) then
    return query select p.plan, p.plan_expires_at from public.profiles p where p.user_id = p_user;
    return;
  end if;
  select
    coalesce(bool_or(a.product_id = 'me.somalabs.flight.pro.lifetime'), false),
    max(greatest(a.expires_at, a.grace_expires_at))
      filter (where a.product_id <> 'me.somalabs.flight.pro.lifetime')
  into v_lifetime, v_end
  from public.app_store_purchases a
  where a.user_id = p_user and a.revoked_at is null;

  if v_lifetime then
    v_plan := 'pro';
    v_expires := null;
  elsif v_end is not null and v_end + p_leeway > now() then
    v_plan := 'pro';
    v_expires := v_end + p_leeway;
  else
    v_plan := 'free';
    v_expires := null;
  end if;
  update public.profiles p set plan = v_plan, plan_expires_at = v_expires where p.user_id = p_user;
  return query select v_plan, v_expires;
end;
$$;

-- A Pro past its end counts as free for the follow limit (the subscription lapsed and no sync or
-- notification has written it back to free yet).
create or replace function public.plan_follow_allowed(p_user uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when exists (
      select 1 from public.profiles
      where user_id = p_user and plan = 'pro' and (plan_expires_at is null or plan_expires_at > now())
    ) then true
    else (
      select count(*) from public.user_flights uf
      join public.flights f on f.id = uf.flight_id
      where uf.user_id = p_user and f.status not in ('arrived', 'canceled')
    ) < 3
  end;
$$;

revoke execute on function
  public.record_app_store_transaction(uuid, text, text, text, text, timestamptz, timestamptz, timestamptz,
    boolean, timestamptz),
  public.apply_app_store_entitlement(uuid, interval),
  public.plan_follow_allowed(uuid)
from public, anon, authenticated;
grant execute on function
  public.record_app_store_transaction(uuid, text, text, text, text, timestamptz, timestamptz, timestamptz,
    boolean, timestamptz),
  public.apply_app_store_entitlement(uuid, interval),
  public.plan_follow_allowed(uuid)
to service_role;

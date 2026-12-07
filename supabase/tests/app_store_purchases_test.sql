begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

-- A and B buy; C has Pro granted by hand and no purchase.
insert into auth.users (id, instance_id, aud, role, email) values
  ('a5000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sa@test.local'),
  ('a5000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sb@test.local'),
  ('a5000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sc@test.local');
update profiles set plan = 'pro' where user_id = 'a5000000-0000-0000-0000-00000000000c';

-- A buys a monthly subscription (ends in 10 days).
select is((select status from public.record_app_store_transaction('a5000000-0000-0000-0000-00000000000a', 'T1',
  'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-1', now() - interval '20 days', now() + interval '10 days', null)),
  'ok', 'a first purchase is recorded');
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000a')), 'pro'::plan,
  'an active subscription gives Pro');
select ok((select plan_expires_at between now() + interval '10 days 59 minutes' and now() + interval '10 days 61 minutes'
  from profiles where user_id = 'a5000000-0000-0000-0000-00000000000a'), 'Pro ends at the period end plus an hour');

-- B posts A's purchase: refused, nothing moves.
select is((select status from public.record_app_store_transaction('a5000000-0000-0000-0000-00000000000b', 'T1',
  'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-1', now() - interval '20 days', now() + interval '10 days', null)),
  'owned_elsewhere', 'another account cannot take a purchase');
select is((select user_id from app_store_purchases where original_transaction_id = 'T1'),
  'a5000000-0000-0000-0000-00000000000a'::uuid, 'the purchase stays with its owner');
select is((select plan from profiles where user_id = 'a5000000-0000-0000-0000-00000000000b'), 'free'::plan,
  'the other account stays free');

-- An older transaction of the same line does not roll the period back.
select public.record_app_store_transaction('a5000000-0000-0000-0000-00000000000a', 'T1',
  'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-0', now() - interval '50 days', now() - interval '20 days', null);
select is((select last_transaction_id from app_store_purchases where original_transaction_id = 'T1'), 'T1-1',
  'an older transaction is ignored');

-- A server notification with an unknown id changes nothing.
select is((select status from public.record_app_store_transaction(null, 'T-unknown',
  'me.somalabs.flight.pro.monthly', 'Production', 'X', now(), now() + interval '30 days', null)),
  'unknown', 'a notification never creates a row');
select is((select count(*) from app_store_purchases where original_transaction_id = 'T-unknown'), 0::bigint,
  'no row for the unknown id');

-- Expiry, then billing grace from a notification, then grace over.
select public.record_app_store_transaction(null, 'T1', 'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-1',
  now() - interval '20 days', now() - interval '2 days', null);
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000a')), 'free'::plan,
  'an expired subscription is free');
select is((select plan_expires_at from profiles where user_id = 'a5000000-0000-0000-0000-00000000000a'), null,
  'free has no end');
select public.record_app_store_transaction(null, 'T1', 'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-1',
  now() - interval '20 days', now() - interval '2 days', null, true, now() + interval '4 days');
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000a')), 'pro'::plan,
  'billing grace keeps Pro');
select public.record_app_store_transaction(null, 'T1', 'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-1',
  now() - interval '20 days', now() - interval '2 days', null, true, null);
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000a')), 'free'::plan,
  'grace cleared, free again');

-- Lifetime, then refunded.
select public.record_app_store_transaction('a5000000-0000-0000-0000-00000000000b', 'L1',
  'me.somalabs.flight.pro.lifetime', 'Production', 'L1', now() - interval '1 day', null, null);
select is((select plan_expires_at from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000b')), null,
  'lifetime has no end');
select is((select plan from profiles where user_id = 'a5000000-0000-0000-0000-00000000000b'), 'pro'::plan,
  'lifetime gives Pro');
select public.record_app_store_transaction(null, 'L1', 'me.somalabs.flight.pro.lifetime', 'Production', 'L1',
  now() - interval '1 day', null, now());
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000b')), 'free'::plan,
  'a refunded lifetime is free');

-- No purchase at all: the hand-granted plan is left alone.
select is((select plan from public.apply_app_store_entitlement('a5000000-0000-0000-0000-00000000000c')), 'pro'::plan,
  'a user with no purchase keeps their plan');

-- Follow limit: an expired Pro counts as free.
update profiles set plan = 'pro', plan_expires_at = now() - interval '1 minute'
where user_id = 'a5000000-0000-0000-0000-00000000000b';
insert into flights (id, provider_id, ident) values
  ('a5000000-1111-0000-0000-000000000001', 'iap-test-1', 'AF1'),
  ('a5000000-1111-0000-0000-000000000002', 'iap-test-2', 'AF2'),
  ('a5000000-1111-0000-0000-000000000003', 'iap-test-3', 'AF3');
insert into user_flights (user_id, flight_id)
select 'a5000000-0000-0000-0000-00000000000b', id from flights where provider_id like 'iap-test-%';
select is(public.plan_follow_allowed('a5000000-0000-0000-0000-00000000000b'), false,
  'an expired Pro is held to the free limit');
update profiles set plan_expires_at = now() + interval '1 day' where user_id = 'a5000000-0000-0000-0000-00000000000b';
select is(public.plan_follow_allowed('a5000000-0000-0000-0000-00000000000b'), true, 'an active Pro follows freely');
update profiles set plan_expires_at = null where user_id = 'a5000000-0000-0000-0000-00000000000b';
select is(public.plan_follow_allowed('a5000000-0000-0000-0000-00000000000b'), true, 'Pro with no end follows freely');

-- A deleted account frees its purchases: the row moves to the next account that posts it.
update profiles set status = 'deleted' where user_id = 'a5000000-0000-0000-0000-00000000000a';
select is((select status from public.record_app_store_transaction('a5000000-0000-0000-0000-00000000000b', 'T1',
  'me.somalabs.flight.pro.monthly', 'Sandbox', 'T1-2', now(), now() + interval '30 days', null)),
  'ok', 'a deleted owner''s purchase moves');
delete from auth.users where id = 'a5000000-0000-0000-0000-00000000000b';
select is((select count(*) from app_store_purchases where original_transaction_id in ('T1', 'L1')), 0::bigint,
  'purchases go with the auth user');

-- Clients have no access.
select is(has_table_privilege('authenticated', 'public.app_store_purchases', 'select'), false,
  'clients cannot read purchases');
select is(has_function_privilege('authenticated',
  'public.apply_app_store_entitlement(uuid, interval)', 'execute'), false, 'clients cannot recompute a plan');
select is(has_function_privilege('authenticated',
  'public.record_app_store_transaction(uuid, text, text, text, text, timestamptz, timestamptz, timestamptz, boolean, timestamptz)',
  'execute'), false, 'clients cannot record a purchase');
select is(has_column_privilege('authenticated', 'public.profiles', 'plan_expires_at', 'update'), false,
  'clients cannot change their plan end');

select * from finish();
rollback;

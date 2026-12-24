begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, instance_id, aud, role, email)
values ('b7000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000000', 'authenticated',
        'authenticated', 'retention@test.local');

insert into flights (id, provider_id, ident, origin_icao, destination_icao, status, scheduled_out, scheduled_in, updated_at)
values
  ('b7100000-0000-0000-0000-000000000001', 'RT-old', 'RT1', 'KSFO', 'LFPG', 'arrived',
   now() - interval '9 days', now() - interval '8 days', now() - interval '20 days'),
  ('b7100000-0000-0000-0000-000000000002', 'RT-recent', 'RT2', 'KSFO', 'LFPG', 'arrived',
   now() - interval '6 days', now() - interval '6 days', now() - interval '20 days'),
  ('b7100000-0000-0000-0000-000000000003', 'RT-followed', 'RT3', 'KSFO', 'LFPG', 'scheduled',
   now() - interval '9 days', now() - interval '8 days', now() - interval '20 days'),
  ('b7100000-0000-0000-0000-000000000004', 'RT-ahead', 'RT4', 'KSFO', 'LFPG', 'scheduled',
   now() + interval '30 days', now() + interval '30 days', now() - interval '20 days');
insert into user_flights (user_id, flight_id)
values ('b7000000-0000-0000-0000-000000000001', 'b7100000-0000-0000-0000-000000000003');
insert into past_flights (user_id, flight_id, date, ident, origin_icao, destination_icao)
values ('b7000000-0000-0000-0000-000000000001', 'b7100000-0000-0000-0000-000000000001', current_date - 9, 'RT1', 'KSFO', 'LFPG');
insert into flight_gate_days (ident, origin_icao, day, operator, gate)
values ('RT1', 'KSFO', current_date - 8, 'RT', 'A1'), ('RT1', 'KSFO', current_date - 7, 'RT', 'A2');

select lives_ok($$select prune_provider_contents()$$, 'the prune runs');
select is((select count(*) from flights where provider_id = 'RT-old'), 0::bigint, 'a week after landing the flight row goes');
select is((select count(*) from flights where provider_id = 'RT-recent'), 1::bigint, 'a flight of this week stays');
select is((select count(*) from flights where provider_id = 'RT-followed'), 1::bigint, 'a followed flight stays');
select is((select count(*) from flights where provider_id = 'RT-ahead'), 1::bigint, 'a coming flight stays');
select results_eq(
  $$select ident, flight_id from past_flights where user_id = 'b7000000-0000-0000-0000-000000000001'$$,
  $$values ('RT1'::text, null::uuid)$$,
  'the traveller keeps their own record of it');
select results_eq($$select gate from flight_gate_days where ident = 'RT1'$$, $$values ('A2'::text)$$,
  'gate days go after a week');
select is((select count(*) from cron.job where jobname = 'gate-history-prune'), 0::bigint, 'the 30 day prune is gone');
select is((select count(*) from cron.job where jobname = 'provider-contents-prune'), 1::bigint, 'the daily prune is scheduled');

select * from finish();
rollback;

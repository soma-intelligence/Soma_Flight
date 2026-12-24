-- Flight data bought from a provider is kept a week, then deleted (AeroDataBox terms 5.5, read
-- 2026-12-23: seven days on its standard plans). What a traveller keeps of a flight they took is their
-- own record (terms 5.8) and lives in past_flights, which this never touches: its flight_id goes null.
--
-- A flight row goes a week after its last known time or change, once nobody follows it. Its events, position
-- lease, insights, texts and shared links go with it (on delete cascade).
create function public.prune_provider_contents(p_batch int default 2000, p_max_loops int default 20)
returns jsonb
language plpgsql set search_path = '' as $$
declare
  n int; i int; n_flights int := 0; n_gates int; n_boards int;
begin
  for i in 1..p_max_loops loop
    delete from public.flights where id in (
      select f.id from public.flights f
      where greatest(f.scheduled_out, f.estimated_out, f.actual_out, f.scheduled_in, f.estimated_in,
                     f.actual_on, f.actual_in, f.updated_at) < now() - interval '7 days'
        and not exists (select 1 from public.user_flights uf where uf.flight_id = f.id)
      limit p_batch);
    get diagnostics n = row_count; n_flights := n_flights + n;
    exit when n < p_batch;
  end loop;
  delete from public.flight_gate_days where day < current_date - 7;
  get diagnostics n_gates = row_count;
  -- prune_maintenance keeps a board while people open it; its contents still expire.
  delete from public.airport_snapshots where fetched_at < now() - interval '7 days';
  get diagnostics n_boards = row_count;
  return jsonb_build_object('flights', n_flights, 'flight_gate_days', n_gates, 'airport_snapshots', n_boards);
end;
$$;
revoke execute on function public.prune_provider_contents(int, int) from public, anon, authenticated;
grant execute on function public.prune_provider_contents(int, int) to service_role;

-- Replaces the 30 day prune of the gate days. cron.schedule upserts by name.
select cron.unschedule('gate-history-prune');
select cron.schedule('provider-contents-prune', '40 3 * * *',
  $$select public.prune_provider_contents()$$);

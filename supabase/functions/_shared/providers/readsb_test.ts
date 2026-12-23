// adsb.lol and adsb.fi (one readsb shape) against a real adsb.lol answer (2026-12-22). No network.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { ApiError } from "../errors.ts";
import { memoryQuota } from "./quota.ts";
import { Readsb } from "./readsb.ts";
import { fakeFetch, fixture } from "./test_support.ts";

const EMPTY = '{"ac":[],"msg":"No error","now":1797993376000,"total":0}';

Deno.test("a real aircraft found by callsign becomes our position columns", async () => {
  const body = await fixture("adsblol_callsign_sjx012_20261222.json");
  const f = fakeFetch(() => new Response(body));
  const charge = memoryQuota(10);
  const p = await new Readsb("adsblol", { fetchFn: f.fetchFn, charge })
    .position({ provider_id: "x", callsign: "sjx012" });
  assertEquals(p, {
    position_lat: 37.320464,
    position_lon: -122.594585,
    position_altitude_ft: 8925,
    position_ground_speed_kt: 285,
    position_heading: 74,
    position_at: "2026-12-23T02:33:35.113Z", // now minus seen_pos
  });
  assertEquals(f.calls[0].url.href, "https://api.adsb.lol/v2/callsign/SJX012");
  assertEquals(charge.used(), 1);
});

Deno.test("an unknown callsign falls back to the registration", async () => {
  const body = await fixture("adsblol_callsign_sjx012_20261222.json");
  const f = fakeFetch((u) =>
    new Response(u.pathname.includes("/registration/") ? body : EMPTY)
  );
  const p = await new Readsb("adsbfi", {
    fetchFn: f.fetchFn,
    charge: memoryQuota(10),
  }).position({
    provider_id: "x",
    callsign: "SJX12",
    registration: "B-17010",
  });
  assertEquals(p?.position_lat, 37.320464);
  assertEquals(f.calls.map((c) => c.url.href), [
    "https://opendata.adsb.fi/api/v2/callsign/SJX12",
    "https://opendata.adsb.fi/api/v2/registration/B-17010",
  ]);
});

Deno.test("an aircraft on the ground has no altitude, and one without a fix no position", async () => {
  const at = (ac: unknown) =>
    new Readsb("adsblol", {
      fetchFn: fakeFetch(() =>
        new Response(JSON.stringify({ ac: [ac], now: 1797993376000 }))
      ).fetchFn,
      charge: memoryQuota(10),
    }).position({ provider_id: "x", callsign: "SAS1" });
  const ground = await at({
    hex: "a",
    alt_baro: "ground",
    lat: 1,
    lon: 2,
    seen_pos: 0,
  });
  assertEquals(ground?.position_altitude_ft, null);
  assertEquals(await at({ hex: "a", alt_baro: 100 }), null);
});

Deno.test("nothing to search with asks nothing; a spent quota sends nothing", async () => {
  const f = fakeFetch(() => new Response(EMPTY));
  const none = new Readsb("adsblol", {
    fetchFn: f.fetchFn,
    charge: memoryQuota(0),
  });
  assertEquals(await none.position({ provider_id: "x", callsign: null }), null);
  await assertRejects(
    () => none.position({ provider_id: "x", callsign: "SAS1" }),
    ApiError,
    "quota",
  );
  assertEquals(f.calls.length, 0);
});

Deno.test("the adsb.lol key travels in a header", async () => {
  const f = fakeFetch(() => new Response(EMPTY));
  await new Readsb("adsblol", {
    key: "k1",
    fetchFn: f.fetchFn,
    charge: memoryQuota(10),
  }).position({ provider_id: "x", callsign: "SAS1" });
  assertEquals(f.calls[0].headers.get("x-api-key"), "k1");
  assertEquals(f.calls[0].url.search, "");
});

Deno.test("searchArea answers the radar's shape, only inside the box", async () => {
  const body = await fixture("adsblol_callsign_sjx012_20261222.json");
  const f = fakeFetch(() => new Response(body));
  const r = new Readsb("adsblol", {
    fetchFn: f.fetchFn,
    charge: memoryQuota(10),
  });
  const got = await r.searchArea({
    south: 37,
    west: -123,
    north: 38,
    east: -122,
  });
  assertEquals(got.more, false);
  assertEquals(
    got.flights.map((
      x,
    ) => [x.fa_flight_id, x.ident, x.aircraft_type, x.last_position?.altitude]),
    [
      ["adsblol:899145", "SJX012", "AT76", 89.25], // AeroAPI counts hundreds of feet
    ],
  );
  const away = await r.searchArea({
    south: 38,
    west: -123,
    north: 39,
    east: -122,
  });
  assertEquals(away.flights, []);
});

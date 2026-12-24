// The free chain: order, failover, one id per flight, and what the hosted project refuses. No network.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError } from "../errors.ts";
import { mergeRows } from "./avinor.ts";
import { blankRow } from "./common.ts";
import { FreeChain } from "./free.ts";
import { memoryQuota, quotaRule, unitsPerPoll } from "./quota.ts";
import { chosen, selectProviders } from "./select.ts";
import { directory } from "./test_support.ts";
import type {
  FlightRef,
  PositionProvider,
  ProviderFlight,
  ProviderName,
  StatusProvider,
} from "./types.ts";

const NOW = new Date("2026-12-22T15:00:00Z");
const envOf = (vars: Record<string, string>) => (n: string) => vars[n];

function row(id: string, o: Partial<ProviderFlight> = {}): ProviderFlight {
  return {
    ...blankRow(id, "SK1461", NOW),
    origin_icao: "ENGM",
    origin_iata: "OSL",
    destination_icao: "EKCH",
    scheduled_out: "2026-12-22T13:00:00.000Z",
    status: "scheduled",
    ...o,
  };
}
const quota = () =>
  Promise.reject(
    new ApiError("provider_unavailable", 503, "Monthly provider quota reached"),
  );

function source(
  name: ProviderName,
  answer: () => Promise<ProviderFlight[]>,
  log: string[] = [],
): StatusProvider {
  const list = () => {
    log.push(name);
    return answer();
  };
  return {
    name,
    flightsByIdent: list,
    searchRouteWindow: list,
    flightStatus: async () => (await list())[0] ?? null,
  };
}
const chain = (
  o: Partial<ConstructorParameters<typeof FreeChain>[0]>,
) =>
  new FreeChain({
    status: [],
    boards: [],
    positions: [],
    directory,
    now: () => NOW,
    ...o,
  });
const REF: FlightRef = {
  provider_id: "x",
  ident: "SK1461",
  operator: "SK",
  origin_icao: "ENGM",
  origin_iata: "OSL",
  destination_icao: "EKCH",
  scheduled_out: "2026-12-22T13:00:00.000Z",
};

Deno.test("a spent quota or an empty answer passes to the next source, the first hit stops", async () => {
  const log: string[] = [];
  const c = chain({
    status: [
      source("aerodatabox", quota, log),
      source("flightlabs", () => Promise.resolve([]), log),
      source("aviationstack", () => Promise.resolve([row("a")]), log),
      source("avinor", () => Promise.resolve([row("b")]), log),
    ],
  });
  assertEquals((await c.flightsByIdent("SK1461", NOW, NOW)).length, 1);
  assertEquals(log, ["aerodatabox", "flightlabs", "aviationstack"]);
});

Deno.test("one real flight has one id whichever source answered", async () => {
  const from = async (r: ProviderFlight) =>
    (await chain({
      status: [source("aerodatabox", () => Promise.resolve([r]))],
    }).flightsByIdent("SK1461", NOW, NOW))[0].provider_id;
  const want = "free:SAS1461:ENGM:2026-12-22";
  assertEquals(await from(row("avinor:SAS1461:ENGM:2026-12-22")), want);
  assertEquals(await from(row("aviationstack:SK1461:OSL:2026-12-22")), want);
  // 23:30 UTC is already the next day in Oslo.
  assertEquals(
    await from(row("x", { scheduled_out: "2026-12-22T23:30:00.000Z" })),
    "free:SAS1461:ENGM:2026-12-23",
  );
});

Deno.test("every source failing is an outage; one honest empty answer is not", async () => {
  await assertRejects(
    () =>
      chain({ status: [source("aerodatabox", quota)] }).flightsByIdent(
        "SK1",
        NOW,
        NOW,
      ),
    ApiError,
    "quota",
  );
  await assertRejects(
    () => chain({}).flightsByIdent("SK1", NOW, NOW),
    ApiError,
    "No flight data provider",
  );
  assertEquals(
    await chain({
      status: [
        source("aerodatabox", quota),
        source("avinor", () => Promise.resolve([])),
      ],
    }).flightsByIdent("SK1", NOW, NOW),
    [],
  );
});

Deno.test("polling: Avinor alone before departure, another source for the far end later", async () => {
  const run = async (avinor: ProviderFlight, now: Date) => {
    const log: string[] = [];
    const c = chain({
      now: () => now,
      avinor: source("avinor", () => Promise.resolve([avinor]), log),
      status: [
        source(
          "aerodatabox",
          () =>
            Promise.resolve([
              row("b", {
                gate_origin: "Z9",
                actual_in: "2026-12-22T14:20:00.000Z",
                status: "arrived",
              }),
            ]),
          log,
        ),
      ],
    });
    return { got: await c.flightStatus(REF), log };
  };
  const waiting = await run(
    row("a", { gate_origin: "E2" }),
    new Date("2026-12-22T11:00:00Z"),
  );
  assertEquals(waiting.log, ["avinor"]);
  const left = row("a", {
    gate_origin: "E2",
    actual_out: "2026-12-22T13:05:00.000Z",
    status: "departed",
  });
  assertEquals((await run(left, new Date("2026-12-22T13:15:00Z"))).log, [
    "avinor",
  ]);
  const later = await run(left, NOW);
  assertEquals(later.log, ["avinor", "aerodatabox"]);
  assertEquals(
    [later.got?.gate_origin, later.got?.actual_in, later.got?.status],
    ["E2", "2026-12-22T14:20:00.000Z", "arrived"],
  );
});

Deno.test("merging keeps the status that is further along", () => {
  const got = mergeRows(
    row("a", { status: "departed" }),
    row("b", { status: "arrived" }),
  );
  assertEquals(got.status, "arrived");
});

Deno.test("positions fail over and an unseen aircraft is null", async () => {
  const p = (
    name: ProviderName,
    position: PositionProvider["position"],
  ): PositionProvider => ({ name, position });
  const at = { position_lat: 1, position_lon: 2 } as never;
  const q = { provider_id: "x", callsign: "SAS1461" };
  assertEquals(
    await chain({
      positions: [p("adsblol", quota), p("adsbfi", () => Promise.resolve(at))],
    }).position(q),
    at,
  );
  assertEquals(
    await chain({ positions: [p("adsblol", () => Promise.resolve(null))] })
      .position(q),
    null,
  );
});

Deno.test("the hosted project refuses non-commercial sources until told it is not commercial", () => {
  const hosted = { SUPABASE_URL: "https://x.supabase.co" };
  const local = { SUPABASE_URL: "http://127.0.0.1:58321" };
  const status = { STATUS_PROVIDER: "free" };
  assertEquals(chosen("status", envOf({ ...hosted, ...status })), "none");
  assertEquals(
    chosen("position", envOf({ ...hosted, POSITION_PROVIDER: "adsbfi" })),
    "none",
  );
  assertEquals(chosen("status", envOf({ ...local, ...status })), "free");
  assertEquals(
    chosen(
      "status",
      envOf({ ...hosted, ...status, FREE_SOURCES_NONCOMMERCIAL: "true" }),
    ),
    "free",
  );
  assertEquals(
    chosen("board", envOf({ ...hosted, BOARD_PROVIDER: "avinor" })),
    "avinor",
  );
});

Deno.test("free tiers of the new sources", () => {
  const rule = (
    p: Parameters<typeof quotaRule>[0],
    vars: Record<string, string> = {},
  ) => quotaRule(p, envOf(vars));
  assertEquals(rule("aerodatabox"), { period: "month", limit: 400 });
  assertEquals(rule("adsblol"), { period: "day", limit: 500 });
  assertEquals(rule("adsblol", { ADSBLOL_KEY: "k" }).limit, 1000);
  assertEquals(
    rule("aerodatabox", { AERODATABOX_MONTHLY_UNITS: "5000" }).limit,
    5000,
  );
});

Deno.test("selected free: keyless sources work alone, a set key adds its source", async () => {
  const run = async (vars: Record<string, string>) => {
    const hosts: string[] = [];
    const p = selectProviders({} as SupabaseClient, {
      env: envOf({
        SUPABASE_URL: "http://127.0.0.1:58321",
        STATUS_PROVIDER: "free",
        BOARD_PROVIDER: "free",
        POSITION_PROVIDER: "free",
        ...vars,
      }),
      directory,
      now: () => NOW,
      fetchFn: ((u: string) => {
        hosts.push(new URL(u).host);
        return Promise.resolve(
          new Response(u.includes("avinor") ? "<airport/>" : "{}"),
        );
      }) as unknown as typeof fetch,
      charge: () => memoryQuota(100),
    });
    await p.status.flightsByIdent("SK1461", NOW, NOW, "2026-12-22");
    await p.position.position({ provider_id: "x", callsign: "SAS1" });
    return hosts;
  };
  assertEquals(await run({}), [
    "asrv.avinor.no",
    "api.adsb.lol",
    "opendata.adsb.fi",
  ]);
  assertEquals(
    await run({ AERODATABOX_KEY: "k", AVIATIONSTACK_KEY: "k" }),
    [
      "prod.api.market",
      "api.aviationstack.com",
      "asrv.avinor.no",
      "api.adsb.lol",
      "opendata.adsb.fi",
    ],
  );
});

Deno.test("licensed: the hosted project takes it, with only the sources the owner vouched for", async () => {
  const run = async (vars: Record<string, string>) => {
    const hosts: string[] = [];
    const p = selectProviders({} as SupabaseClient, {
      env: envOf({
        SUPABASE_URL: "https://x.supabase.co",
        STATUS_PROVIDER: "licensed",
        BOARD_PROVIDER: "licensed",
        POSITION_PROVIDER: "licensed",
        AERODATABOX_KEY: "k",
        AVIATIONSTACK_KEY: "k",
        ...vars,
      }),
      directory,
      now: () => NOW,
      fetchFn: ((u: string) => {
        hosts.push(new URL(u).host);
        return Promise.resolve(
          new Response(u.includes("avinor") ? "<airport/>" : "{}"),
        );
      }) as unknown as typeof fetch,
      charge: () => memoryQuota(100),
    });
    assertEquals(p.names.status, "licensed");
    await p.status.flightsByIdent("SK1461", NOW, NOW, "2026-12-22");
    const at = await p.position.position({
      provider_id: "x",
      callsign: "SAS1",
    });
    assertEquals(at, null);
    return hosts;
  };
  // A key alone proves nothing: it may be the free plan's.
  assertEquals(await run({}), ["asrv.avinor.no"]);
  assertEquals(await run({ AERODATABOX_COMMERCIAL: "yes" }), [
    "asrv.avinor.no",
  ]);
  assertEquals(await run({ AERODATABOX_COMMERCIAL: "true" }), [
    "prod.api.market",
    "asrv.avinor.no",
  ]);
  // adsb.fi is personal use only: no secret lets it in, the non-commercial one included.
  assertEquals(
    await run({
      AVIATIONSTACK_COMMERCIAL: "true",
      ADSBLOL_COMMERCIAL: "true",
      ADSBFI_COMMERCIAL: "true",
      FREE_SOURCES_NONCOMMERCIAL: "true",
    }),
    ["api.aviationstack.com", "asrv.avinor.no", "api.adsb.lol"],
  );
});

Deno.test("polling free sources is paced by the day, boards keep to their share", async () => {
  const calls: [string, number][] = [];
  const db = {
    rpc(_n: string, a: { p_provider: string; p_limit: number }) {
      calls.push([a.p_provider, a.p_limit]);
      return Promise.resolve({ data: true, error: null });
    },
  } as unknown as SupabaseClient;
  const make = (forPoll: boolean) =>
    selectProviders(db, {
      env: envOf({
        SUPABASE_URL: "http://127.0.0.1:58321",
        STATUS_PROVIDER: "free",
        BOARD_PROVIDER: "free",
        AERODATABOX_KEY: "k",
      }),
      directory,
      forPoll,
      now: () => NOW,
      fetchFn: (() =>
        Promise.resolve(new Response("[]"))) as unknown as typeof fetch,
    });
  await make(true).status.flightStatus({
    ...REF,
    origin_icao: "EHAM",
    destination_icao: "EGLL",
  });
  assertEquals(calls, [["aerodatabox.poll", 9], ["aerodatabox", 280]]);
  calls.length = 0;
  await make(false).board.boardFlights("EHAM", "departures");
  assertEquals(calls, [["aerodatabox", 120]]);
});

Deno.test("a poll of AeroDataBox paces the two units it costs", () => {
  assertEquals(
    [unitsPerPoll("aerodatabox"), unitsPerPoll("aviationstack")],
    [2, 1],
  );
});

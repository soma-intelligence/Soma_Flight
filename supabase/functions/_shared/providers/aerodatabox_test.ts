// AeroDataBox against fixtures built from its OpenAPI file (read 2026-12-22): no key exists yet, so
// replace them with real answers once one does. No network.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { ApiError } from "../errors.ts";
import { AeroDataBox } from "./aerodatabox.ts";
import { memoryQuota } from "./quota.ts";
import { directory, fakeFetch, fixture } from "./test_support.ts";

const flight = await fixture("aerodatabox_flight_kl1395_built.json");
const board = await fixture("aerodatabox_board_eham_built.json");

function make(answer: () => Response, gateway?: "apimarket" | "rapidapi") {
  const f = fakeFetch(answer);
  const charge = memoryQuota(400);
  const a = new AeroDataBox({
    key: "k1",
    gateway,
    fetchFn: f.fetchFn,
    charge,
    directory,
    now: () => new Date("2026-12-22T12:00:00Z"),
  });
  return { a, f, charge };
}
const FROM = new Date("2026-12-20T00:00:00Z"),
  TO = new Date("2026-12-24T12:00:00Z");

Deno.test("a flight in the air: departure times are actual, arrival times estimated", async () => {
  const { a, f, charge } = make(() => new Response(flight));
  const rows = await a.flightsByIdent("KL1395", FROM, TO, "2026-12-22");
  assertEquals(rows.length, 1); // the codeshare listing is dropped
  const r = rows[0];
  assertEquals({
    id: r.provider_id,
    ident: r.ident,
    op: r.operator,
    out: [r.scheduled_out, r.estimated_out, r.actual_out, r.actual_off],
    in: [r.scheduled_in, r.estimated_in, r.actual_in],
    gate: r.gate_origin,
    terms: [r.terminal_origin, r.terminal_destination],
    belt: r.baggage_belt,
    reg: r.registration,
    type: r.aircraft_type,
    status: r.status,
  }, {
    id: "aerodatabox:KLM1395:EHAM:2026-12-22",
    ident: "KL1395",
    op: "KL",
    out: [
      "2026-12-22T11:05:00.000Z",
      null,
      "2026-12-22T11:20:00.000Z",
      "2026-12-22T11:32:00.000Z",
    ],
    in: ["2026-12-22T13:00:00.000Z", "2026-12-22T13:10:00.000Z", null],
    gate: "D14",
    terms: ["2", "A"],
    belt: "4",
    reg: "PH-BXA",
    type: null, // only a marketing name is given, never an ICAO type
    status: "en_route",
  });
  assertEquals(
    f.calls[0].url.pathname,
    "/api/v1/aedbx/aerodatabox/flights/Number/KL1395/2026-12-22",
  );
  assertEquals(f.calls[0].headers.get("x-api-market-key"), "k1");
  assertEquals(charge.used(), 2);
});

Deno.test("204 No Content is no flight, not a failure", async () => {
  const { a } = make(() => new Response(null, { status: 204 }));
  assertEquals(await a.flightsByIdent("KL1395", FROM, TO, "2026-12-22"), []);
});

Deno.test("a refused key is an outage", async () => {
  const { a } = make(() => new Response('{"message":"no"}', { status: 401 }));
  await assertRejects(
    () => a.flightsByIdent("KL1395", FROM, TO, "2026-12-22"),
    ApiError,
    "Provider error 401",
  );
});

Deno.test("the RapidAPI gateway has its own host and headers", async () => {
  const { a, f } = make(() => new Response("[]"), "rapidapi");
  await a.flightsByIdent("KL1395", FROM, TO, "2026-12-22");
  assertEquals(f.calls[0].url.host, "aerodatabox.p.rapidapi.com");
  assertEquals(f.calls[0].url.pathname, "/flights/Number/KL1395/2026-12-22");
  assertEquals([
    f.calls[0].headers.get("x-rapidapi-key"),
    f.calls[0].headers.get("x-rapidapi-host"),
  ], ["k1", "aerodatabox.p.rapidapi.com"]);
});

Deno.test("a board fills in the airport it was asked for", async () => {
  const { a, f, charge } = make(() => new Response(board));
  const rows = await a.boardFlights("EHAM", "departures");
  assertEquals(
    rows.map((
      r,
    ) => [
      r.ident,
      r.origin_icao,
      r.origin_iata,
      r.destination_icao,
      r.estimated_out,
      r.gate_origin,
      r.status,
    ]),
    [
      [
        "KL1239",
        "EHAM",
        "AMS",
        "LFPG",
        "2026-12-22T14:25:00.000Z",
        "B20",
        "scheduled",
      ],
      ["BA431", "EHAM", "AMS", "EGLL", null, null, "canceled"],
    ],
  );
  assertEquals(f.calls[0].url.searchParams.get("direction"), "Departure");
  assertEquals(charge.used(), 2);
});

Deno.test("a status poll asks for the origin's local date", async () => {
  const { a, f } = make(() => new Response("[]"));
  await a.flightStatus({
    provider_id: "x",
    ident: "QF1",
    operator: null,
    origin_icao: "YSSY",
    origin_iata: "SYD",
    destination_icao: null,
    scheduled_out: "2026-12-21T19:00:00.000Z", // 06:00 on the 22nd in Sydney
  });
  assertEquals(f.calls[0].url.pathname.endsWith("/QF1/2026-12-22"), true);
});

Deno.test("a route search reads the day in two 12 hour halves and keeps the destination", async () => {
  const { a, f, charge } = make(() => new Response(board));
  const rows = await a.searchRouteWindow(
    "EHAM",
    "LFPG",
    new Date("2026-12-21T23:00:00Z"),
    new Date("2026-12-22T23:00:00Z"),
  );
  assertEquals(rows.map((r) => r.ident), ["KL1239"]);
  assertEquals(f.calls.map((c) => c.url.pathname.split("/").slice(-2)), [
    ["2026-12-22T00:00", "2026-12-22T12:00"],
    ["2026-12-22T12:00", "2026-12-23T00:00"],
  ]);
  assertEquals(charge.used(), 4);
});

// Avinor's flight feed against real Oslo answers (2026-12-22, trimmed). No network.
import { assertEquals } from "jsr:@std/assert@1";
import { Avinor } from "./avinor.ts";
import { memoryQuota } from "./quota.ts";
import { directory, fakeFetch, fixture } from "./test_support.ts";
import type { FlightRef } from "./types.ts";

const dep = await fixture("avinor_osl_departures_20261222.xml");
const arr = await fixture("avinor_osl_arrivals_20261222.xml");

function make(now = "2026-12-22T15:00:00Z") {
  const f = fakeFetch((u) =>
    new Response(u.searchParams.get("direction") === "A" ? arr : dep)
  );
  const charge = memoryQuota(100);
  const a = new Avinor({
    fetchFn: f.fetchFn,
    charge,
    directory,
    now: () => new Date(now),
  });
  return { a, f, charge };
}

const ref = (o: Partial<FlightRef>): FlightRef => ({
  provider_id: "x",
  ident: "IB954",
  operator: null,
  origin_icao: "ENGM",
  origin_iata: "OSL",
  destination_icao: "LEMD",
  scheduled_out: "2026-12-22T13:55:00.000Z",
  ...o,
});

Deno.test("a departure board has gates, real departure times and no guessed arrival", async () => {
  const { a, f } = make();
  const rows = await a.boardFlights("ENGM", "departures");
  const ib = rows.find((r) => r.ident === "IB954")!;
  assertEquals({
    id: ib.provider_id,
    from: ib.origin_icao,
    to: ib.destination_icao,
    out: ib.scheduled_out,
    actual: ib.actual_out,
    in: ib.scheduled_in,
    gate: ib.gate_origin,
    status: ib.status,
    tz: ib.origin_tz,
  }, {
    id: "avinor:IBE954:ENGM:2026-12-22",
    from: "ENGM",
    to: "LEMD",
    out: "2026-12-22T13:55:00.000Z",
    actual: "2026-12-22T14:30:11.000Z",
    in: null,
    gate: "D9",
    status: "departed",
    tz: "Europe/Oslo",
  });
  assertEquals(f.calls[0].url.searchParams.get("airport"), "OSL");
});

Deno.test("an arrival has its landing time and belt", async () => {
  const { a } = make();
  const rows = await a.boardFlights("ENGM", "arrivals");
  const sk = rows.find((r) => r.ident === "SK828")!;
  assertEquals(
    [
      sk.origin_iata,
      sk.destination_iata,
      sk.scheduled_out,
      sk.scheduled_in,
      sk.actual_on,
      sk.baggage_belt,
      sk.status,
    ],
    [
      "AMS",
      "OSL",
      null,
      "2026-12-22T19:55:00.000Z",
      "2026-12-22T19:57:00.000Z",
      "5",
      "landed",
    ],
  );
});

Deno.test("airports outside Norway are never asked", async () => {
  const { a, f, charge } = make();
  assertEquals(await a.boardFlights("LEMD", "departures"), []);
  assertEquals(
    await a.flightStatus(
      ref({ origin_icao: "LEMD", destination_icao: "EGLL" }),
    ),
    null,
  );
  assertEquals(
    await a.searchRouteWindow("LEMD", "EGLL", new Date(0), new Date()),
    [],
  );
  assertEquals([f.calls.length, charge.used()], [0, 0]);
});

Deno.test("flightStatus reads the departure side by ident, IATA or ICAO", async () => {
  const { a } = make();
  assertEquals((await a.flightStatus(ref({})))?.gate_origin, "D9");
  assertEquals(
    (await a.flightStatus(ref({ ident: "IBE954" })))?.gate_origin,
    "D9",
  );
  assertEquals(await a.flightStatus(ref({ ident: "IB999" })), null);
});

Deno.test("flightStatus reads the arrival side for a flight into Norway", async () => {
  const { a } = make("2026-12-22T20:10:00Z");
  const got = await a.flightStatus(ref({
    ident: "SK828",
    origin_icao: "EHAM",
    origin_iata: "AMS",
    destination_icao: "ENGM",
    scheduled_out: "2026-12-22T18:00:00.000Z",
  }));
  assertEquals([got?.baggage_belt, got?.status], ["5", "landed"]);
});

Deno.test("a route search filters the destination and the window", async () => {
  const { a } = make();
  const find = (from: string, to: string) =>
    a.searchRouteWindow("ENGM", "EKCH", new Date(from), new Date(to));
  const rows = await find("2026-12-22T00:00:00Z", "2026-12-22T23:00:00Z");
  assertEquals(rows.map((r) => r.ident), ["SK1471"]);
  assertEquals(await find("2026-12-22T15:00:00Z", "2026-12-22T23:00:00Z"), []);
});

Deno.test("cancelled and new-time codes, and the same feed is reused for 3 minutes", async () => {
  const xml = (code: string, time: string) =>
    `<airport name="OSL"><flights><flight uniqueID="1"><airline>SK</airline><flight_id>SK1</flight_id><schedule_time>2026-12-22T16:00:00Z</schedule_time><arr_dep>D</arr_dep><airport>LHR</airport><status code="${code}"${time}/></flight></flights></airport>`;
  const read = async (body: string) => {
    const f = fakeFetch(() => new Response(body));
    const a = new Avinor({
      fetchFn: f.fetchFn,
      charge: memoryQuota(9),
      directory,
      now: () => new Date("2026-12-22T15:00:00Z"),
    });
    await a.boardFlights("ENGM", "departures");
    const [row] = await a.boardFlights("ENGM", "departures");
    assertEquals(f.calls.length, 1);
    return [row.status, row.estimated_out];
  };
  assertEquals(await read(xml("C", "")), ["canceled", null]);
  assertEquals(await read(xml("E", ' time="2026-12-22T16:40:00Z"')), [
    "scheduled",
    "2026-12-22T16:40:00.000Z",
  ]);
});

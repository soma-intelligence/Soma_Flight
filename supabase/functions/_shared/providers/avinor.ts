// Avinor's public flight feed: departures and arrivals of Norwegian airports, no key. XML from
// GET asrv.avinor.no/XmlFeed/v1.0?airport=OSL&TimeFrom=<h back>&TimeTo=<h ahead>&direction=D|A.
// Checked 2026-12-22 against real answers and partner.avinor.no/en/services/flight-data.
//
// Terms: any lawful use, with the text "Flight data from Avinor" and a link to avinor.no wherever
// the data shows. They ask callers to cache and to poll about every 3 minutes, hence FEED_TTL_MS.
//
// Each feed knows one end of a flight. The other end's times stay null, never guessed.
import {
  blankRow,
  cleanIdent,
  deriveStatus,
  ofIdent,
  syntheticId,
} from "./common.ts";
import { type Directory, icaoIdent, type Place } from "./directory.ts";
import { code, type Fetch, fetchText, localDay, text, utcIso } from "./http.ts";
import type { QuotaCharge } from "./quota.ts";
import type {
  BoardProvider,
  FlightRef,
  ProviderFlight,
  StatusProvider,
} from "./types.ts";

export const AVINOR_FEED = "https://asrv.avinor.no/XmlFeed/v1.0";
export const FEED_TTL_MS = 3 * 60_000;
const HOUR_MS = 3_600_000;
/** A flight reaches Norway within this long of leaving. */
const LONGEST_MS = 20 * HOUR_MS;
/** The hub searched when only an ident is known. */
const HUB = "ENGM";

export const isNorwegian = (icao: string | null | undefined): icao is string =>
  !!icao && icao.startsWith("EN");

type Direction = "D" | "A";

export interface AvinorOptions {
  fetchFn?: Fetch;
  charge: QuotaCharge;
  directory: Directory;
  now?: () => Date;
}

interface Item {
  flightId: string;
  airline: string | null;
  scheduled: string | null;
  other: string | null;
  gate: string | null;
  belt: string | null;
  statusCode: string | null;
  statusTime: string | null;
}

/** The feed is flat and machine written: each field is one element without children. */
export function parseFeed(xml: string): Item[] {
  const out: Item[] = [];
  for (const [, body] of xml.matchAll(/<flight\s[^>]*>([\s\S]*?)<\/flight>/g)) {
    const el = (tag: string) =>
      text(new RegExp(`<${tag}>([^<]*)</${tag}>`).exec(body)?.[1]);
    const status = /<status\s([^>]*)>/.exec(body)?.[1] ?? "";
    const flightId = el("flight_id");
    if (!flightId) continue;
    out.push({
      flightId: cleanIdent(flightId),
      airline: code(el("airline"), 2),
      scheduled: utcIso(el("schedule_time")),
      other: code(el("airport"), 3),
      gate: el("gate"),
      belt: el("belt"),
      statusCode: /code="(\w+)"/.exec(status)?.[1] ?? null,
      statusTime: utcIso(/time="([^"]+)"/.exec(status)?.[1]),
    });
  }
  return out;
}

export class Avinor implements StatusProvider, BoardProvider {
  readonly name = "avinor" as const;
  private readonly now: () => Date;
  private readonly cache = new Map<
    string,
    { at: number; rows: ProviderFlight[] }
  >();

  constructor(private readonly opts: AvinorOptions) {
    this.now = opts.now ?? (() => new Date());
  }

  private async toRow(
    f: Item,
    dir: Direction,
    here: Place,
    others: Map<string, Place>,
  ): Promise<ProviderFlight | null> {
    if (!f.scheduled) return null;
    const there = f.other ? others.get(f.other) ?? null : null;
    const [from, to] = dir === "D" ? [here, there] : [there, here];
    const fromIata = dir === "D" ? here.iata : f.other;
    const origin = from?.icao ?? fromIata;
    if (!origin) return null;
    // An arrival's departure day is unknown: its id says so rather than claim one.
    const day = dir === "D"
      ? localDay(f.scheduled, here.tz)
      : `arr-${localDay(f.scheduled, here.tz)}`;
    const row = blankRow(
      syntheticId(
        "avinor",
        await icaoIdent(this.opts.directory, f.flightId),
        origin,
        day,
      ),
      f.flightId,
      this.now(),
    );
    row.operator = f.airline;
    row.origin_icao = from?.icao ?? null;
    row.origin_iata = fromIata;
    row.destination_icao = to?.icao ?? null;
    row.destination_iata = dir === "D" ? f.other : here.iata;
    if (dir === "D") {
      row.scheduled_out = f.scheduled;
      row.gate_origin = f.gate;
      if (f.statusCode === "E") row.estimated_out = f.statusTime;
      if (f.statusCode === "D") row.actual_out = f.statusTime;
    } else {
      row.scheduled_in = f.scheduled;
      row.gate_destination = f.gate;
      row.baggage_belt = f.belt;
      if (f.statusCode === "E") row.estimated_in = f.statusTime;
      // Code A reads "Landet" (landed) in Avinor's own list: a runway time, not a gate time.
      if (f.statusCode === "A") row.actual_on = f.statusTime;
    }
    row.status = deriveStatus(
      row,
      f.statusCode === "C"
        ? "canceled"
        : f.statusCode === "D"
        ? "departed"
        : f.statusCode === "A"
        ? "landed"
        : "scheduled",
    );
    return { ...row, origin_tz: from?.tz ?? null };
  }

  /** One airport's flights in one direction, `back` hours ago to `ahead` hours from now. */
  private async feed(
    icao: string,
    dir: Direction,
    back: number,
    ahead: number,
  ): Promise<ProviderFlight[]> {
    const here = await this.opts.directory.byIcao(icao);
    if (!here?.iata) return [];
    const q = new URLSearchParams({
      airport: here.iata,
      TimeFrom: String(Math.max(1, Math.ceil(back))),
      TimeTo: String(Math.max(1, Math.ceil(ahead))),
      direction: dir,
    });
    const key = q.toString(), t = this.now().getTime();
    const hit = this.cache.get(key);
    if (hit && t - hit.at < FEED_TTL_MS) return hit.rows;
    await this.opts.charge(1);
    const items = parseFeed(
      await fetchText(
        this.opts.fetchFn ?? fetch,
        "avinor",
        `${AVINOR_FEED}?${q}`,
        { headers: { accept: "application/xml" } },
      ),
    );
    const others = await this.opts.directory.byIata(
      [...new Set(items.flatMap((i) => i.other ?? []))],
    );
    const rows: ProviderFlight[] = [];
    for (const i of items) {
      const r = await this.toRow(i, dir, here, others);
      if (r) rows.push(r);
    }
    for (const [k, v] of this.cache) {
      if (t - v.at >= FEED_TTL_MS) this.cache.delete(k);
    }
    this.cache.set(key, { at: t, rows });
    return rows;
  }

  /** The feed over [from, to), as hours around now. */
  private between(icao: string, dir: Direction, from: number, to: number) {
    const t = this.now().getTime();
    return this.feed(icao, dir, (t - from) / HOUR_MS, (to - t) / HOUR_MS);
  }

  async boardFlights(icao: string, kind: "departures" | "arrivals") {
    if (!isNorwegian(icao)) return [];
    return await this.feed(icao, kind === "departures" ? "D" : "A", 2, 12);
  }

  /** Departures from Oslo only: the feed has no search by ident across airports. */
  async flightsByIdent(ident: string, from: Date, to: Date) {
    const rows = await this.between(HUB, "D", from.getTime(), to.getTime());
    return ofIdent(rows, ident).filter((r) => within(r, from, to));
  }

  /** From a Norwegian airport only: an arrival feed does not say when a flight leaves. */
  async searchRouteWindow(
    origin: string,
    destination: string,
    start: Date,
    end: Date,
  ) {
    if (!isNorwegian(origin)) return [];
    const rows = await this.between(
      origin,
      "D",
      start.getTime(),
      end.getTime(),
    );
    return rows.filter((r) =>
      r.destination_icao === destination && within(r, start, end)
    );
  }

  /** The Norwegian end or ends of a flight: departure side, arrival side, or both merged. */
  async flightStatus(ref: FlightRef): Promise<ProviderFlight | null> {
    if (!ref.scheduled_out) return null;
    const out = Date.parse(ref.scheduled_out);
    let row: ProviderFlight | null = null;
    if (isNorwegian(ref.origin_icao)) {
      const rows = await this.between(
        ref.origin_icao,
        "D",
        out - HOUR_MS,
        out + HOUR_MS,
      );
      row = ofIdent(rows, ref.ident).find((r) =>
        Math.abs(Date.parse(r.scheduled_out!) - out) <= HOUR_MS
      ) ?? null;
    }
    if (isNorwegian(ref.destination_icao)) {
      const rows = await this.between(
        ref.destination_icao,
        "A",
        out,
        out + LONGEST_MS,
      );
      const arrival = ofIdent(rows, ref.ident).find((r) => {
        const gap = Date.parse(r.scheduled_in!) - out;
        return gap > 0 && gap <= LONGEST_MS &&
          (!ref.origin_iata || r.origin_iata === ref.origin_iata);
      });
      if (arrival) row = row ? mergeRows(row, arrival) : arrival;
    }
    return row;
  }
}

function within(r: ProviderFlight, from: Date, to: Date): boolean {
  const t = r.scheduled_out ? Date.parse(r.scheduled_out) : NaN;
  return t >= from.getTime() && t < to.getTime();
}

const PROGRESS: readonly string[] = [
  "unknown",
  "scheduled",
  "departed",
  "en_route",
  "landed",
  "arrived",
];

/** `a` with its unknown fields filled from `b`, and the status recomputed from the actual times. */
export function mergeRows(
  a: ProviderFlight,
  b: ProviderFlight,
): ProviderFlight {
  const out = { ...a } as Record<string, unknown>;
  for (const [k, v] of Object.entries(b)) out[k] ??= v;
  const row = out as unknown as ProviderFlight;
  const ended = [a.status, b.status].find((s) =>
    s === "canceled" || s === "diverted"
  );
  const further = PROGRESS.indexOf(b.status) > PROGRESS.indexOf(a.status)
    ? b.status
    : a.status;
  row.status = deriveStatus(row, ended ?? further);
  return row;
}

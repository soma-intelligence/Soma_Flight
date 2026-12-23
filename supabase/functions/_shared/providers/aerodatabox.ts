// AeroDataBox: flight status by number and airport boards, worldwide. Shapes from its OpenAPI file
// (doc.aerodatabox.com, read 2026-12-22); no real answer has been seen yet.
//
// Free Basic plan: 400 units a month, 1 request a second, no commercial use. Status and boards are
// "tier 2" calls, 2 units each. The paid plans allow commercial use with the same key and code.
// Times come as UTC and local pairs; `revisedTime` is actual once the movement happened, an
// estimate before, and the flight's status says which.
import { ApiError } from "../errors.ts";
import {
  blankRow,
  cleanIdent,
  deriveStatus,
  nearest,
  ofIdent,
  syntheticId,
} from "./common.ts";
import { type Directory, icaoIdent, type Place } from "./directory.ts";
import { code, type Fetch, fetchJson, localDay, text, utcIso } from "./http.ts";
import type { QuotaCharge } from "./quota.ts";
import type {
  BoardProvider,
  FlightRef,
  ProviderFlight,
  StatusProvider,
} from "./types.ts";

export type Gateway = "apimarket" | "rapidapi";
const BASE: Record<Gateway, string> = {
  apimarket: "https://prod.api.market/api/v1/aedbx/aerodatabox",
  rapidapi: "https://aerodatabox.p.rapidapi.com",
};
/** Units of a tier 2 call. */
export const UNITS = 2;
const HALF_DAY_MS = 12 * 3_600_000;

interface Movement {
  airport?: {
    icao?: string | null;
    iata?: string | null;
    timeZone?: string | null;
  } | null;
  scheduledTime?: { utc?: string } | null;
  revisedTime?: { utc?: string } | null;
  runwayTime?: { utc?: string } | null;
  terminal?: string | null;
  gate?: string | null;
  baggageBelt?: string | null;
}

interface AdbFlight {
  departure?: Movement | null;
  arrival?: Movement | null;
  number?: string | null;
  status?: string | null;
  codeshareStatus?: string | null;
  aircraft?: { reg?: string | null } | null;
  airline?: { iata?: string | null; icao?: string | null } | null;
}

export interface AeroDataBoxOptions {
  key: string;
  gateway?: Gateway;
  fetchFn?: Fetch;
  charge: QuotaCharge;
  directory: Directory;
  now?: () => Date;
}

const STATUS: Record<string, ProviderFlight["status"]> = {
  Expected: "scheduled",
  CheckIn: "scheduled",
  Boarding: "scheduled",
  GateClosed: "scheduled",
  Delayed: "scheduled",
  Departed: "departed",
  EnRoute: "en_route",
  Approaching: "en_route",
  Arrived: "arrived",
  Canceled: "canceled",
  Diverted: "diverted",
  // Unknown and CanceledUncertain say nothing we can show.
};
const LEFT = new Set([
  "Departed",
  "EnRoute",
  "Approaching",
  "Arrived",
  "Diverted",
]);

export class AeroDataBox implements StatusProvider, BoardProvider {
  readonly name = "aerodatabox" as const;
  private readonly gateway: Gateway;
  private readonly now: () => Date;

  constructor(private readonly opts: AeroDataBoxOptions) {
    this.gateway = opts.gateway ?? "apimarket";
    this.now = opts.now ?? (() => new Date());
  }

  /** One charged GET. Null when the provider has nothing (204 or 404). */
  private async get<T>(path: string): Promise<T | null> {
    await this.opts.charge(UNITS);
    const headers: Record<string, string> = this.gateway === "rapidapi"
      ? {
        "x-rapidapi-key": this.opts.key,
        "x-rapidapi-host": new URL(BASE.rapidapi).host,
      }
      : { "x-api-market-key": this.opts.key };
    try {
      return await fetchJson<T>(
        this.opts.fetchFn ?? fetch,
        "aerodatabox",
        `${BASE[this.gateway]}${path}`,
        { headers },
      );
    } catch (e) {
      if (e instanceof ApiError && e.code === "not_found") return null;
      throw e;
    }
  }

  /** `here` stands in for the airport a board leaves out: the one that was asked. */
  private async toRow(
    f: AdbFlight,
    here: { departure?: Place | null; arrival?: Place | null } = {},
  ): Promise<ProviderFlight | null> {
    if (f.codeshareStatus === "IsCodeshared") return null;
    const ident = text(f.number);
    if (!ident) return null;
    const dep = f.departure ?? {}, arr = f.arrival ?? {};
    const originIcao = code(dep.airport?.icao, 4) ??
      here.departure?.icao ?? null;
    const originIata = code(dep.airport?.iata, 3) ??
      here.departure?.iata ?? null;
    const origin = originIcao ?? originIata;
    const out = utcIso(dep.scheduledTime?.utc);
    const into = utcIso(arr.scheduledTime?.utc);
    if (!origin || !(out ?? into)) return null;
    const tz = text(dep.airport?.timeZone, 64) ?? here.departure?.tz ??
      (originIcao
        ? (await this.opts.directory.byIcao(originIcao))?.tz
        : null) ??
      null;
    const row = blankRow(
      syntheticId(
        "aerodatabox",
        await icaoIdent(this.opts.directory, ident),
        origin,
        out ? localDay(out, tz) : `arr-${localDay(into!, here.arrival?.tz)}`,
      ),
      cleanIdent(ident),
      this.now(),
    );
    const status = f.status ?? "";
    const left = LEFT.has(status), arrived = status === "Arrived";
    row.operator = code(f.airline?.iata, 2) ?? code(f.airline?.icao, 3);
    row.origin_icao = originIcao;
    row.origin_iata = originIata;
    row.destination_icao = code(arr.airport?.icao, 4) ??
      here.arrival?.icao ?? null;
    row.destination_iata = code(arr.airport?.iata, 3) ??
      here.arrival?.iata ?? null;
    row.scheduled_out = out;
    row.scheduled_in = into;
    row[left ? "actual_out" : "estimated_out"] = utcIso(dep.revisedTime?.utc);
    row[left ? "actual_off" : "estimated_off"] = utcIso(dep.runwayTime?.utc);
    row[arrived ? "actual_in" : "estimated_in"] = utcIso(arr.revisedTime?.utc);
    row[arrived ? "actual_on" : "estimated_on"] = utcIso(arr.runwayTime?.utc);
    row.terminal_origin = text(dep.terminal);
    row.terminal_destination = text(arr.terminal);
    row.gate_origin = text(dep.gate);
    row.gate_destination = text(arr.gate);
    row.baggage_belt = text(arr.baggageBelt);
    row.registration = text(f.aircraft?.reg, 16);
    row.status = deriveStatus(row, STATUS[status] ?? null);
    return { ...row, origin_tz: tz };
  }

  private async rows(
    list: AdbFlight[],
    here?: { departure?: Place | null; arrival?: Place | null },
  ): Promise<ProviderFlight[]> {
    const byId = new Map<string, ProviderFlight>();
    for (const f of list) {
      const r = await this.toRow(f, here);
      if (r && !byId.has(r.provider_id)) byId.set(r.provider_id, r);
    }
    return [...byId.values()];
  }

  private async byNumber(ident: string, day: string) {
    const list = await this.get<AdbFlight[]>(
      `/flights/Number/${encodeURIComponent(cleanIdent(ident))}/${day}`,
    );
    return ofIdent(await this.rows(Array.isArray(list) ? list : []), ident);
  }

  /** One day per search, `day` or the first of the window: a range costs a dearer call. */
  async flightsByIdent(ident: string, from: Date, to: Date, day?: string) {
    const rows = await this.byNumber(
      ident,
      day ?? from.toISOString().slice(0, 10),
    );
    return rows.filter((r) => {
      const t = r.scheduled_out ? Date.parse(r.scheduled_out) : NaN;
      return t >= from.getTime() && t < to.getTime();
    });
  }

  async flightStatus(ref: FlightRef): Promise<ProviderFlight | null> {
    if (!ref.scheduled_out) return null;
    const tz = ref.origin_icao
      ? (await this.opts.directory.byIcao(ref.origin_icao))?.tz
      : null;
    return nearest(
      await this.byNumber(ref.ident, localDay(ref.scheduled_out, tz)),
      ref.scheduled_out,
    );
  }

  private async board(
    icao: string,
    range: string,
    kind: "departures" | "arrivals",
    more: Record<string, string> = {},
  ) {
    const q = new URLSearchParams({
      ...more,
      direction: kind === "departures" ? "Departure" : "Arrival",
      withLeg: "true",
      withCancelled: "true",
      withCodeshared: "false",
      withCargo: "false",
      withPrivate: "false",
    });
    const body = await this.get<Record<string, AdbFlight[] | null>>(
      `/flights/airports/Icao/${encodeURIComponent(icao)}${range}?${q}`,
    );
    const here = await this.opts.directory.byIcao(icao);
    return await this.rows(
      body?.[kind] ?? [],
      kind === "departures" ? { departure: here } : { arrival: here },
    );
  }

  async boardFlights(icao: string, kind: "departures" | "arrivals") {
    return await this.board(icao, "", kind, {
      offsetMinutes: "-120",
      durationMinutes: "720",
    });
  }

  /** The origin's departures, 12 hours a call (the API's limit), kept for the destination. */
  async searchRouteWindow(
    origin: string,
    destination: string,
    start: Date,
    end: Date,
  ) {
    const tz = (await this.opts.directory.byIcao(origin))?.tz ?? "UTC";
    const out = new Map<string, ProviderFlight>();
    for (let t = start.getTime(); t < end.getTime(); t += HALF_DAY_MS) {
      const to = Math.min(t + HALF_DAY_MS, end.getTime());
      const rows = await this.board(
        origin,
        `/${localMinute(t, tz)}/${localMinute(to, tz)}`,
        "departures",
      );
      for (const r of rows) {
        const at = r.scheduled_out ? Date.parse(r.scheduled_out) : NaN;
        if (
          r.destination_icao === destination && at >= start.getTime() &&
          at < end.getTime()
        ) out.set(r.provider_id, r);
      }
    }
    return [...out.values()];
  }
}

/** YYYY-MM-DDTHH:mm on an airport's clock. */
function localMinute(t: number, tz: string): string {
  const hm = new Intl.DateTimeFormat("en-GB", {
    timeZone: tz,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(t);
  return `${localDay(new Date(t).toISOString(), tz)}T${hm}`;
}

// adsb.lol and adsb.fi: live positions from volunteer ADS-B receivers. Both serve the same readsb
// JSON, so one adapter covers them. Checked 2026-12-22 against real answers and
// api.adsb.lol/api/openapi.json, github.com/adsbfi/opendata.
//
// Terms: adsb.lol data is ODbL 1.0 (attribution, share-alike on derived databases). adsb.fi is for
// personal, non-commercial use only, so select.ts refuses it on the hosted project unless
// FREE_SOURCES_NONCOMMERCIAL says the project is not commercial.
import type { AeroSearchFlight } from "../aeroapi_types.ts";
import { cleanIdent } from "./common.ts";
import { type Fetch, fetchJson, text } from "./http.ts";
import type { QuotaCharge } from "./quota.ts";
import type {
  AircraftInfo,
  AircraftProvider,
  PositionProvider,
  PositionQuery,
  PositionRow,
} from "./types.ts";

export type ReadsbSource = "adsblol" | "adsbfi";

const LOOKUP: Record<ReadsbSource, string> = {
  adsblol: "https://api.adsb.lol/v2",
  adsbfi: "https://opendata.adsb.fi/api/v2",
};
const AREA: Record<ReadsbSource, string> = {
  adsblol: "https://api.adsb.lol/v2",
  adsbfi: "https://opendata.adsb.fi/api/v3",
};
const MAX_RADIUS_NM = 250;

interface Aircraft {
  hex: string;
  flight?: string;
  r?: string; // registration
  t?: string; // ICAO type
  alt_baro?: number | "ground"; // feet
  gs?: number; // knots
  track?: number;
  lat?: number;
  lon?: number;
  seen_pos?: number; // seconds before `now`
}

interface Answer {
  ac?: Aircraft[] | null;
  now?: number; // ms
}

export interface ReadsbOptions {
  /** adsb.lol only: raises its daily allowance. */
  key?: string;
  fetchFn?: Fetch;
  charge: QuotaCharge;
}

const num = (v: unknown): number | null =>
  typeof v === "number" && Number.isFinite(v) ? v : null;

function toPosition(a: Aircraft, now: number): PositionRow | null {
  const lat = num(a.lat), lon = num(a.lon);
  if (lat === null || lon === null) return null;
  const alt = num(a.alt_baro), gs = num(a.gs), track = num(a.track);
  return {
    position_lat: lat,
    position_lon: lon,
    position_altitude_ft: alt === null ? null : Math.round(alt),
    position_ground_speed_kt: gs === null ? null : Math.round(gs),
    position_heading: track === null ? null : Math.round(track),
    position_at: new Date(Math.round(now - (num(a.seen_pos) ?? 0) * 1000))
      .toISOString(),
  };
}

export class Readsb implements PositionProvider, AircraftProvider {
  constructor(
    readonly name: ReadsbSource,
    private readonly opts: ReadsbOptions,
  ) {}

  private async get(url: string): Promise<{ ac: Aircraft[]; now: number }> {
    await this.opts.charge(1);
    const body = await fetchJson<Answer>(
      this.opts.fetchFn ?? fetch,
      this.name,
      url,
      this.opts.key ? { headers: { "x-api-key": this.opts.key } } : {},
    );
    return {
      ac: Array.isArray(body.ac) ? body.ac : [],
      now: num(body.now) ?? Date.now(),
    };
  }

  /** By address, else callsign, else registration: the first that finds an aircraft. */
  private async find(
    q: {
      icao24?: string | null;
      callsign?: string | null;
      registration?: string | null;
    },
  ): Promise<{ a: Aircraft; now: number } | null> {
    const keys: [string, string | null][] = [
      ["hex", q.icao24?.toLowerCase() ?? null],
      ["callsign", q.callsign ? cleanIdent(q.callsign) : null],
      ["registration", q.registration ? cleanIdent(q.registration) : null],
    ];
    for (const [by, value] of keys) {
      if (!value) continue;
      const { ac, now } = await this.get(
        `${LOOKUP[this.name]}/${by}/${encodeURIComponent(value)}`,
      );
      if (ac.length > 0) return { a: ac[0], now };
    }
    return null;
  }

  async position(q: PositionQuery): Promise<PositionRow | null> {
    const hit = await this.find(q);
    return hit ? toPosition(hit.a, hit.now) : null;
  }

  async aircraft(
    q: {
      registration?: string | null;
      icao24?: string | null;
      callsign?: string | null;
    },
  ): Promise<AircraftInfo | null> {
    const hit = await this.find(q);
    if (!hit) return null;
    return {
      icao24: hit.a.hex,
      registration: text(hit.a.r, 16),
      aircraft_type: text(hit.a.t, 8),
      operator: null,
      country: null,
    };
  }

  /**
   * Aircraft inside a box, in the shape of AeroApi.searchArea so the radar takes either. The
   * sources know no route: origin and destination stay unset.
   */
  async searchArea(
    box: { south: number; west: number; north: number; east: number },
  ): Promise<{ flights: AeroSearchFlight[]; more: boolean }> {
    const lat = (box.south + box.north) / 2, lon = (box.west + box.east) / 2;
    const halfLat = (box.north - box.south) / 2 * 60;
    const halfLon = (box.east - box.west) / 2 * 60 *
      Math.cos(lat * Math.PI / 180);
    const nm = Math.min(
      MAX_RADIUS_NM,
      Math.max(1, Math.ceil(Math.hypot(halfLat, halfLon))),
    );
    const { ac, now } = await this.get(
      `${AREA[this.name]}/lat/${lat.toFixed(4)}/lon/${
        lon.toFixed(4)
      }/dist/${nm}`,
    );
    const flights: AeroSearchFlight[] = [];
    for (const a of ac) {
      const p = toPosition(a, now);
      if (
        !p || p.position_lat! < box.south || p.position_lat! > box.north ||
        p.position_lon! < box.west || p.position_lon! > box.east
      ) continue;
      flights.push({
        fa_flight_id: `${this.name}:${a.hex}`,
        ident: text(a.flight) ?? text(a.r),
        aircraft_type: text(a.t, 8),
        last_position: {
          latitude: p.position_lat,
          longitude: p.position_lon,
          // AeroAPI counts hundreds of feet.
          altitude: p.position_altitude_ft === null
            ? null
            : p.position_altitude_ft / 100,
          groundspeed: p.position_ground_speed_kt,
          heading: p.position_heading,
          timestamp: p.position_at,
        } as AeroSearchFlight["last_position"],
      });
    }
    return { flights, more: false };
  }
}

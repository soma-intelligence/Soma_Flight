// "free" as a provider: every free source behind one name, asked in order until one answers. A spent
// quota, an outage or an empty answer passes to the next. select.ts decides which sources are in.
//
// The same flight must be one row whichever source answered, so ids are rewritten to
// free:<ICAO ident>:<origin ICAO>:<origin-local day>.
//
// Polling asks Avinor first for a flight touching Norway: it costs nothing against the monthly
// allowances. The others are asked only for what Avinor cannot know, the far end once airborne.
import { ApiError } from "../errors.ts";
import { mergeRows } from "./avinor.ts";
import { syntheticId } from "./common.ts";
import { type Directory, icaoIdent } from "./directory.ts";
import { localDay } from "./http.ts";
import type {
  AircraftInfo,
  AircraftProvider,
  BoardProvider,
  FlightRef,
  PositionProvider,
  PositionQuery,
  PositionRow,
  ProviderFlight,
  StatusProvider,
} from "./types.ts";

/** A departure Avinor confirmed is news enough for this long; then the arrival matters. */
const DEPARTURE_NEWS_MS = 3_600_000;

export interface FreeSources {
  status: StatusProvider[];
  boards: BoardProvider[];
  positions: (PositionProvider & Partial<AircraftProvider>)[];
  /** Asked first when polling. */
  avinor?: StatusProvider;
  directory: Directory;
  now?: () => Date;
}

export class FreeChain
  implements StatusProvider, BoardProvider, PositionProvider, AircraftProvider {
  readonly name = "free" as const;
  private readonly now: () => Date;

  constructor(private readonly s: FreeSources) {
    this.now = s.now ?? (() => new Date());
  }

  /**
   * The first answer that is not empty. When none has one: `empty` if a source did answer, else the
   * last failure, so "no such flight" and "nobody could say" stay apart.
   */
  private async first<S extends { name: string }, T>(
    sources: S[],
    ask: (s: S) => Promise<T>,
    isEmpty: (t: T) => boolean,
    empty: T,
  ): Promise<T> {
    let answered = false;
    let failure: unknown = new ApiError(
      "provider_unavailable",
      503,
      "No flight data provider is configured",
    );
    for (const s of sources) {
      try {
        const got = await ask(s);
        if (!isEmpty(got)) return got;
        answered = true;
      } catch (e) {
        failure = e;
        console.warn(`free source ${s.name} failed`, (e as Error).message);
      }
    }
    if (answered) return empty;
    throw failure;
  }

  private async canonical(r: ProviderFlight): Promise<ProviderFlight> {
    const origin = r.origin_icao ?? r.origin_iata;
    if (!origin || !r.scheduled_out) {
      return {
        ...r,
        provider_id: `free:${r.provider_id.split(":").slice(1).join(":")}`,
      };
    }
    const tz = r.origin_tz ??
      (r.origin_icao
        ? (await this.s.directory.byIcao(r.origin_icao))?.tz
        : null);
    return {
      ...r,
      provider_id: syntheticId(
        "free",
        await icaoIdent(this.s.directory, r.ident),
        origin,
        localDay(r.scheduled_out, tz),
      ),
    };
  }

  private async flights<S extends { name: string }>(
    sources: S[],
    ask: (s: S) => Promise<ProviderFlight[]>,
  ): Promise<ProviderFlight[]> {
    const rows = await this.first(sources, ask, (r) => r.length === 0, []);
    return await Promise.all(rows.map((r) => this.canonical(r)));
  }

  flightsByIdent(ident: string, from: Date, to: Date, day?: string) {
    return this.flights(
      this.s.status,
      (s) => s.flightsByIdent(ident, from, to, day),
    );
  }

  searchRouteWindow(
    origin: string,
    destination: string,
    start: Date,
    end: Date,
  ) {
    return this.flights(
      this.s.status,
      (s) => s.searchRouteWindow(origin, destination, start, end),
    );
  }

  boardFlights(icao: string, kind: "departures" | "arrivals") {
    return this.flights(this.s.boards, (s) => s.boardFlights(icao, kind));
  }

  async flightStatus(ref: FlightRef): Promise<ProviderFlight | null> {
    let near: ProviderFlight | null = null;
    try {
      near = await this.s.avinor?.flightStatus(ref) ?? null;
    } catch (e) {
      console.warn("free source avinor failed", (e as Error).message);
    }
    if (near && this.enough(near)) return await this.canonical(near);
    const others = this.s.status.filter((s) => s.name !== "avinor");
    let far: ProviderFlight | null = null;
    try {
      far = await this.first<StatusProvider, ProviderFlight | null>(
        others,
        (s) => s.flightStatus(ref),
        (r) => r === null,
        null,
      );
    } catch (e) {
      if (!near) throw e; // half an answer beats none
    }
    const got = near && far ? mergeRows(near, far) : near ?? far;
    return got && await this.canonical(got);
  }

  /** True when no other source could add news: not gone yet, just gone, landed or canceled. */
  private enough(r: ProviderFlight): boolean {
    if (["canceled", "landed", "arrived"].includes(r.status)) return true;
    if (!r.actual_out && !r.actual_off) return r.scheduled_out !== null;
    const left = Date.parse((r.actual_out ?? r.actual_off)!);
    return this.now().getTime() - left < DEPARTURE_NEWS_MS;
  }

  position(q: PositionQuery): Promise<PositionRow | null> {
    // No position source at all is "unknown", as with none: a flight page must not fail over it.
    if (this.s.positions.length === 0) return Promise.resolve(null);
    return this.first<PositionProvider, PositionRow | null>(
      this.s.positions,
      (s) => s.position(q),
      (p) => p === null,
      null,
    );
  }

  aircraft(
    q: Parameters<AircraftProvider["aircraft"]>[0],
  ): Promise<AircraftInfo | null> {
    if (this.s.positions.length === 0) return Promise.resolve(null);
    return this.first<
      PositionProvider & Partial<AircraftProvider>,
      AircraftInfo | null
    >(
      this.s.positions,
      (s) => s.aircraft?.(q) ?? Promise.resolve(null),
      (a) => a === null,
      null,
    );
  }
}

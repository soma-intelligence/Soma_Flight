// Which provider answers each capability, from function secrets:
//   STATUS_PROVIDER    aeroapi (default) | aviationstack | flightlabs | aerodatabox | avinor | free | licensed | none
//   BOARD_PROVIDER     aeroapi (default) | aviationstack | flightlabs | aerodatabox | avinor | free | licensed | none
//   POSITION_PROVIDER  aeroapi (default) | aviationstack | flightlabs | opensky | adsblol | adsbfi | free | licensed | none
// Keys: AEROAPI_KEY, AVIATIONSTACK_KEY, FLIGHTLABS_KEY, AERODATABOX_KEY, OPENSKY_CLIENT_ID +
// OPENSKY_CLIENT_SECRET and ADSBLOL_KEY (both optional). Avinor and adsb.fi take none.
// "free" chains every free source that is ready (free.ts). It and adsbfi are for non-commercial use:
// the hosted project refuses them unless FREE_SOURCES_NONCOMMERCIAL=true.
// "licensed" is the same chain for the public app, with only the sources whose terms allow commercial
// use: Avinor, and each keyed source once its secret says the plan behind the key is a paid one
// (LICENSED_ENV below). Flight ids stay "free:...", so switching from one to the other keeps every row.
// Unset selection secrets keep today's AeroAPI behaviour.
// A value a capability does not support (opensky for status, a typo) fails closed: it selects none
// and logs, so no request goes to a provider nobody chose.
//
// Providers are built on first use, so a function starts and serves its other paths without keys; a
// call to a selected provider whose key is missing throws provider_unavailable (503).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError } from "../errors.ts";
import { lazyAeroApi } from "../limits.ts";
import { AeroApiProvider } from "./aeroapi.ts";
import { AeroDataBox } from "./aerodatabox.ts";
import { Aviationstack } from "./aviationstack.ts";
import { Avinor } from "./avinor.ts";
import { dbDirectory, type Directory } from "./directory.ts";
import { FlightLabs } from "./flightlabs.ts";
import { FreeChain } from "./free.ts";
import type { Fetch } from "./http.ts";
import { OpenSky } from "./opensky.ts";
import { paceCounter } from "./poll.ts";
import {
  type CountedProvider,
  FREE_BOARD_SHARE,
  pollShare,
  type QuotaCharge,
  quotaCounter,
  quotaRule,
} from "./quota.ts";
import { Readsb } from "./readsb.ts";
import type {
  AircraftProvider,
  BoardProvider,
  PositionProvider,
  ProviderName,
  StatusProvider,
} from "./types.ts";

export type Env = (name: string) => string | undefined;
export type Capability = "status" | "board" | "position";

export const SELECTION_ENV: Record<Capability, string> = {
  status: "STATUS_PROVIDER",
  board: "BOARD_PROVIDER",
  position: "POSITION_PROVIDER",
};

/** What each capability accepts. OpenSky has no schedules, gates or live boards: position only. */
export const SUPPORTED: Record<Capability, readonly ProviderName[]> = {
  status: [
    "aeroapi",
    "aviationstack",
    "flightlabs",
    "aerodatabox",
    "avinor",
    "free",
    "licensed",
    "none",
  ],
  board: [
    "aeroapi",
    "aviationstack",
    "flightlabs",
    "aerodatabox",
    "avinor",
    "free",
    "licensed",
    "none",
  ],
  position: [
    "aeroapi",
    "aviationstack",
    "flightlabs",
    "opensky",
    "adsblol",
    "adsbfi",
    "free",
    "licensed",
    "none",
  ],
};

/** Personal, non-commercial terms: never on the hosted project by accident. */
const NONCOMMERCIAL: readonly string[] = ["free", "adsbfi"];

/**
 * The secret that vouches for a source's commercial terms in the "licensed" chain, "true" once the
 * owner holds a plan (or a written yes) that allows a public app. Avinor's open terms need none.
 */
export const LICENSED_ENV: Partial<Record<ProviderName, string>> = {
  aerodatabox: "AERODATABOX_COMMERCIAL",
  aviationstack: "AVIATIONSTACK_COMMERCIAL",
  adsblol: "ADSBLOL_COMMERCIAL",
};

/** True when the owner vouched for this source's commercial use. adsb.fi never can be: personal use only. */
export function licensed(name: ProviderName, env: Env): boolean {
  if (name === "avinor") return true;
  const secret = LICENSED_ENV[name];
  return secret !== undefined && env(secret) === "true";
}

/** False for a non-commercial source on the hosted project, unless a secret vouches for the use. */
export function allowedHere(name: string, env: Env): boolean {
  return !NONCOMMERCIAL.includes(name) || !isProduction(env) ||
    env("FREE_SOURCES_NONCOMMERCIAL") === "true";
}

/** The provider chosen for a capability: aeroapi when unset, none (logged) when unsupported. */
export function chosen(cap: Capability, env: Env): ProviderName {
  const raw = (env(SELECTION_ENV[cap]) ?? "").trim().toLowerCase();
  if (raw === "") return "aeroapi";
  if ((SUPPORTED[cap] as readonly string[]).includes(raw)) {
    if (allowedHere(raw, env)) return raw as ProviderName;
    console.error(
      `${SELECTION_ENV[cap]}=${raw} is for non-commercial use, using none`,
    );
    return "none";
  }
  console.error(
    `${SELECTION_ENV[cap]}=${raw.slice(0, 20)} is not supported, using none`,
  );
  return "none";
}

/** True unless SUPABASE_URL points at a local stack. Unknown counts as production (fail closed). */
export function isProduction(env: Env): boolean {
  const url = env("SUPABASE_URL");
  if (!url) return true;
  try {
    const host = new URL(url).hostname;
    return ![
      "localhost",
      "127.0.0.1",
      "::1",
      "[::1]",
      "kong",
      "host.docker.internal",
    ]
      .includes(host) && !host.endsWith(".localhost");
  } catch {
    return true;
  }
}

/** Answers "nothing configured": status and board refuse, position and aircraft know nothing. */
export class NoProvider
  implements StatusProvider, BoardProvider, PositionProvider, AircraftProvider {
  readonly name = "none" as const;
  private refusal() {
    return Promise.reject(
      new ApiError(
        "provider_unavailable",
        503,
        "No flight data provider is configured",
      ),
    );
  }
  flightsByIdent(): Promise<never> {
    return this.refusal();
  }
  searchRouteWindow(): Promise<never> {
    return this.refusal();
  }
  /** The poller treats none as "nothing to poll", never as a failure. */
  flightStatus() {
    return Promise.resolve(null);
  }
  boardFlights(): Promise<never> {
    return this.refusal();
  }
  position() {
    return Promise.resolve(null);
  }
  aircraft() {
    return Promise.resolve(null);
  }
}

export interface SelectOptions {
  env?: Env;
  fetchFn?: Fetch;
  now?: () => Date;
  /** The polling refresh: quota ceilings shrink to POLL_QUOTA_SHARE of each allowance. */
  forPoll?: boolean;
  /** Replaces the database quota counter (tests). */
  charge?: (provider: CountedProvider, limit: number) => QuotaCharge;
  /** Replaces the airports and airlines tables (tests). */
  directory?: Directory;
}

export interface Providers {
  names: Record<Capability, ProviderName>;
  status: StatusProvider;
  board: BoardProvider;
  position: PositionProvider;
  /** Registration lookup, from the position provider (the one that sees airframes). */
  aircraft: AircraftProvider;
  /** Builds (or returns) the adapter for one provider, whatever is selected. */
  get(
    name: ProviderName,
  ): StatusProvider & BoardProvider & PositionProvider & AircraftProvider;
}

type Any = StatusProvider & BoardProvider & PositionProvider & AircraftProvider;

/**
 * Wraps a factory so the adapter is built on the first method call. When it cannot be built (a
 * missing key, a refused base URL), every method returns a rejected promise with a 503, so callers
 * handle it like any provider outage.
 */
function lazy(name: ProviderName, build: () => Any): Any {
  let inst: Any | undefined;
  return new Proxy({ name } as Any, {
    get(_t, prop) {
      if (prop === "name") return name;
      if (typeof prop === "symbol" || prop === "then") return undefined;
      if (!inst) {
        try {
          inst = build();
        } catch (e) {
          console.error(`${name} provider unavailable`, (e as Error).message);
          const err = e instanceof ApiError ? e : new ApiError(
            "provider_unavailable",
            503,
            `${name} is not configured`,
          );
          return () => Promise.reject(err);
        }
      }
      const v = Reflect.get(inst, prop);
      return typeof v === "function" ? v.bind(inst) : v;
    },
  });
}

/** ICAO to IATA from the airports table, for FlightLabs' timetable. */
function iataResolver(db: SupabaseClient) {
  return async (icao: string): Promise<string | null> => {
    const { data, error } = await db.from("airports").select("iata").eq(
      "icao",
      icao,
    )
      .maybeSingle();
    if (error) throw new Error(`airport lookup failed: ${error.message}`);
    return (data?.iata as string | null) ?? null;
  };
}

export function selectProviders(
  db: SupabaseClient,
  opts: SelectOptions = {},
): Providers {
  const env: Env = opts.env ?? ((n) => Deno.env.get(n));
  const fetchFn = opts.fetchFn ?? fetch;
  const now = opts.now ?? (() => new Date());
  const fullShare = opts.forPoll ? pollShare(env) : 1;
  const directory = opts.directory ?? dbDirectory(db);
  const counter = (p: CountedProvider, share: number): QuotaCharge => {
    const rule = quotaRule(p, env);
    const limit = Math.floor(rule.limit * share);
    return opts.charge
      ? opts.charge(p, limit)
      : quotaCounter(db, p, rule, now, limit);
  };
  const key = (n: string) => {
    const v = env(n);
    if (!v) throw new Error(`missing env ${n}`);
    return v;
  };

  const none = new NoProvider();
  /** A source without some capability refuses it, as "none" does, so the type stays uniform. */
  const complete = (part: object): Any =>
    new Proxy(part, {
      get(t, prop) {
        const from = prop in t ? t : none;
        const v = Reflect.get(from, prop);
        return typeof v === "function" ? v.bind(from) : v;
      },
    }) as unknown as Any;

  const build = (
    name: ProviderName,
    charge: (p: CountedProvider) => QuotaCharge,
  ): Any => {
    let made: Any;
    switch (name) {
      case "aeroapi":
        made = new AeroApiProvider(lazyAeroApi(db), now) as Any;
        break;
      case "aviationstack":
        made = lazy(name, () =>
          new Aviationstack({
            key: key("AVIATIONSTACK_KEY"),
            baseUrl: env("AVIATIONSTACK_BASE_URL") || undefined,
            allowHttp: env("AVIATIONSTACK_ALLOW_HTTP") === "true",
            production: isProduction(env),
            times: env("AVIATIONSTACK_TIMES") === "utc" ? "utc" : "local",
            fetchFn,
            charge: charge("aviationstack"),
            now,
          }));
        break;
      case "flightlabs":
        made = lazy(name, () =>
          new FlightLabs({
            key: key("FLIGHTLABS_KEY"),
            baseUrl: env("FLIGHTLABS_BASE_URL") || undefined,
            fetchFn,
            charge: charge("flightlabs"),
            now,
            iataOf: iataResolver(db),
          }));
        break;
      case "opensky":
        made = lazy(name, () => {
          return complete(
            new OpenSky({
              clientId: env("OPENSKY_CLIENT_ID") || undefined,
              clientSecret: env("OPENSKY_CLIENT_SECRET") || undefined,
              fetchFn,
              charge: charge("opensky"),
              now,
            }),
          );
        });
        break;
      case "aerodatabox":
        made = lazy(name, () =>
          complete(
            new AeroDataBox({
              key: key("AERODATABOX_KEY"),
              gateway: env("AERODATABOX_GATEWAY") === "rapidapi"
                ? "rapidapi"
                : "apimarket",
              fetchFn,
              charge: charge("aerodatabox"),
              directory,
              now,
            }),
          ));
        break;
      case "avinor":
        made = lazy(name, () =>
          complete(
            new Avinor({ fetchFn, charge: charge("avinor"), directory, now }),
          ));
        break;
      case "adsblol":
      case "adsbfi":
        made = lazy(name, () =>
          complete(
            new Readsb(name, {
              key: name === "adsblol"
                ? env("ADSBLOL_KEY") || undefined
                : undefined,
              fetchFn,
              charge: charge(name),
            }),
          ));
        break;
      case "free":
        made = chain(() => true);
        break;
      case "licensed":
        made = chain((source) => licensed(source, env));
        break;
      default:
        made = none;
    }
    return made;
  };

  /**
   * Every free source that is ready: keyless ones always, the others once their key is set. OpenSky
   * is left out (any for-profit entity needs its written licence) and so is FlightLabs (a 7 day trial).
   * `allows` narrows it to the sources this selection may use.
   */
  const chain = (allows: (source: ProviderName) => boolean): Any => {
    // The poller spreads each allowance over the month here, per source: maintenance paces one
    // provider by name and "free" is several.
    const charge = (share: number) => (p: CountedProvider): QuotaCharge => {
      const count = counter(p, share);
      if (!opts.forPoll || opts.charge) return count;
      const pace = paceCounter(db, p, quotaRule(p, env), fullShare, now);
      return async (units) => {
        await pace(units);
        await count(units);
      };
    };
    const ready = (names: ProviderName[], share: number) =>
      names.filter(allows).map((n) => build(n, charge(share)));
    const keyed: ProviderName[] = [];
    if (env("AERODATABOX_KEY")) keyed.push("aerodatabox");
    if (env("AVIATIONSTACK_KEY")) keyed.push("aviationstack");
    const [avinor] = ready(["avinor"], fullShare);
    return new FreeChain({
      status: [...ready(keyed, fullShare), avinor],
      avinor,
      boards: [avinor, ...ready(keyed, Math.min(fullShare, FREE_BOARD_SHARE))],
      positions: ready(["adsblol", "adsbfi"], fullShare),
      directory,
      now,
    });
  };

  const cache = new Map<ProviderName, Any>();
  const get = (name: ProviderName): Any => {
    let made = cache.get(name);
    if (!made) {
      made = build(name, (p) => counter(p, fullShare));
      cache.set(name, made);
    }
    return made;
  };

  const names = {
    status: chosen("status", env),
    board: chosen("board", env),
    position: chosen("position", env),
  };
  return {
    names,
    status: get(names.status),
    board: get(names.board),
    position: get(names.position),
    aircraft: get(names.position),
    get,
  };
}

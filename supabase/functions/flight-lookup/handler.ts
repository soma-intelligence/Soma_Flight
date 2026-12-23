// POST /flight-lookup { ident? | origin+destination, date } -> { flights }
// An ident search answers the flights departing the day before, the day and the day after `date`
// (origin-local dates); a route search answers the origin-local `date` only (docs/api-contract.md).
// The flights come from the status provider (STATUS_PROVIDER, _shared/providers/select.ts).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import type { AeroApi } from "../_shared/aeroapi.ts";
import { AeroApiProvider } from "../_shared/providers/aeroapi.ts";
import {
  type ProviderFlight,
  rowOf,
  type StatusProvider,
} from "../_shared/providers/types.ts";
import { requireUser, type TokenVerifier } from "../_shared/auth.ts";
import { resolveAirport } from "../_shared/airports.ts";
import { ApiError, errorResponse, json } from "../_shared/errors.ts";
import { checkRate } from "../_shared/limits.ts";

export const ROUTE_CACHE_MINUTES = 10;
export const LOOKUP_MAX_PER_HOUR = 30;

export interface Deps {
  db: SupabaseClient;
  /** The status provider. Defaults to AeroAPI through `aero`. */
  status?: Pick<StatusProvider, "flightsByIdent" | "searchRouteWindow">;
  /** An AeroAPI client, used when `status` is not given (tests, and the default selection). */
  aero?: Pick<AeroApi, "flightsByIdent" | "searchRouteWindow">;
  verifier?: TokenVerifier;
  now?: () => Date;
}

const DAY_MS = 86_400_000;

/**
 * Stores provider flights through upsert_provider_flights: new ones as given, known ones merged with
 * the webhook's rules (merge_flight), so a lagging snapshot never moves status, actual times or gates
 * backwards. Rows without an ICAO origin or destination (airports known only by a local id) are
 * dropped, as boards drop them: the app needs both.
 */
async function upsertFlights(
  db: SupabaseClient,
  flights: ProviderFlight[],
) {
  const seen = new Set<string>();
  const rows = flights.map(rowOf).filter((r) => {
    if (!r.origin_icao || !r.destination_icao || seen.has(r.provider_id)) {
      return false;
    }
    seen.add(r.provider_id);
    return true;
  });
  if (rows.length === 0) return [];
  const { data, error } = await db.rpc("upsert_provider_flights", {
    p_rows: rows,
  });
  if (error) throw new Error(`flights upsert failed: ${error.message}`);
  return (data ?? []) as {
    provider_id: string;
    scheduled_out: string | null;
  }[];
}

/** YYYY-MM-DD of an instant in a timezone. */
export function localDate(tz: string, iso: string): string {
  const at = new Date(iso);
  try {
    return new Intl.DateTimeFormat("en-CA", {
      timeZone: tz,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).format(at);
  } catch {
    return at.toISOString().slice(0, 10);
  }
}

function prevDate(date: string): string {
  return new Date(Date.parse(`${date}T00:00:00Z`) - DAY_MS).toISOString()
    .slice(0, 10);
}

function nextDate(date: string): string {
  return new Date(Date.parse(`${date}T00:00:00Z`) + DAY_MS).toISOString()
    .slice(0, 10);
}

/** Offset of a timezone from UTC at an instant, in ms (local minus UTC). */
function zoneOffset(tz: string, at: Date): number {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat("en-US", {
      timeZone: tz,
      hourCycle: "h23",
      year: "numeric",
      month: "numeric",
      day: "numeric",
      hour: "numeric",
      minute: "numeric",
      second: "numeric",
    }).formatToParts(at).map((x) => [x.type, Number(x.value)]),
  );
  const asUtc = Date.UTC(
    p.year,
    p.month - 1,
    p.day,
    p.hour,
    p.minute,
    p.second,
  );
  return asUtc - Math.floor(at.getTime() / 1000) * 1000;
}

/** The UTC instant at which local date `date` starts in `tz`. */
export function zonedDayStart(tz: string, date: string): Date {
  const local = Date.parse(`${date}T00:00:00Z`);
  let guess = local - zoneOffset(tz, new Date(local));
  guess = local - zoneOffset(tz, new Date(guess)); // settle across a DST change
  return new Date(guess);
}

/** ICAO to timezone: the provider's own value first, the airports table for the rest. */
async function originTimezones(
  db: SupabaseClient,
  flights: ProviderFlight[],
  extra: string[] = [],
): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  const missing = new Set<string>(extra);
  for (const f of flights) {
    const icao = f.origin_icao;
    if (!icao) continue;
    if (f.origin_tz) out.set(icao, f.origin_tz);
    else missing.add(icao);
  }
  for (const e of extra) out.delete(e);
  if (missing.size > 0) {
    const { data, error } = await db.from("airports").select("icao, tz")
      .in("icao", [...missing]);
    if (error) throw new Error(`airports read failed: ${error.message}`);
    for (const r of data ?? []) if (r.tz) out.set(r.icao, r.tz);
  }
  return out;
}

function sortFlights<T extends { scheduled_out: string | null }>(
  rows: T[],
): T[] {
  return [...rows].sort((a, b) =>
    (a.scheduled_out ?? "").localeCompare(b.scheduled_out ?? "")
  );
}

export async function handler(req: Request, deps: Deps): Promise<Response> {
  try {
    if (req.method !== "POST") {
      throw new ApiError("invalid_request", 405, "POST only");
    }
    const { userId } = await requireUser(req, deps.verifier);
    const { db } = deps;
    const now = (deps.now ?? (() => new Date()))();
    const status = deps.status ??
      new AeroApiProvider(
        deps.aero ?? {},
        () => now,
      );
    await checkRate(userId, "flight-lookup", LOOKUP_MAX_PER_HOUR, 60, db);

    const body = await req.json().catch(() => null) as
      | Record<string, unknown>
      | null;
    if (!body || typeof body !== "object") {
      throw new ApiError("invalid_request", 400, "Invalid JSON body");
    }
    const date = body.date;
    if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
      throw new ApiError("invalid_request", 400, "date must be YYYY-MM-DD");
    }
    const start = new Date(`${date}T00:00:00Z`);
    if (
      Number.isNaN(start.getTime()) || start.toISOString().slice(0, 10) !== date
    ) {
      throw new ApiError("invalid_request", 400, "Invalid date");
    }
    // The provider serves 10 days back and 2 days ahead only: never spend a call outside.
    // The date is the local date at the origin airport, so a whole UTC day is the loose bound.
    const dayEnd = new Date(start.getTime() + DAY_MS);
    if (
      dayEnd.getTime() <= now.getTime() - 10 * DAY_MS ||
      start.getTime() > now.getTime() + 2 * DAY_MS
    ) {
      throw new ApiError(
        "out_of_window",
        400,
        "Date must be within 10 days back and 2 days ahead",
      );
    }

    const hasIdent = typeof body.ident === "string" && body.ident.trim() !== "";
    const hasRoute = body.origin !== undefined ||
      body.destination !== undefined;
    if (hasIdent === hasRoute) {
      throw new ApiError(
        "invalid_request",
        400,
        "Provide ident, or origin and destination",
      );
    }

    if (hasIdent) {
      const ident = (body.ident as string).replace(/\s+/g, "").toUpperCase();
      if (!/^[A-Z0-9]{2,8}$/.test(ident)) {
        throw new ApiError("invalid_request", 400, "Invalid ident");
      }
      // Ruling F4: the flights whose origin-local departure date is the day before, the day or the
      // day after `date`, all of them, sorted by departure. A user whose own date differs from the
      // origin's (a flight still in the air from yesterday, over there) still finds it. Origin-local
      // dates sit up to 14 h either side of UTC: two days back and three ahead cover them, clipped
      // to the provider window.
      const from = new Date(Math.max(
        start.getTime() - 2 * DAY_MS,
        now.getTime() - 10 * DAY_MS,
      ));
      const to = new Date(Math.min(
        start.getTime() + 3 * DAY_MS,
        now.getTime() + 2 * DAY_MS,
      ));
      if (from.getTime() >= to.getTime()) return json({ flights: [] });
      const found = await status.flightsByIdent(ident, from, to, date);
      const days = new Set([prevDate(date), date, nextDate(date)]);
      const tzs = await originTimezones(db, found);
      const near = found.filter((f) =>
        f.scheduled_out != null &&
        days.has(
          localDate(
            tzs.get(f.origin_icao ?? "") ?? "UTC",
            f.scheduled_out,
          ),
        )
      );
      return json({
        flights: sortFlights(await upsertFlights(db, near)),
      });
    }

    const [origin, destination] = await Promise.all([
      resolveAirport(db, body.origin),
      resolveAirport(db, body.destination),
    ]);
    if (origin === destination) {
      throw new ApiError(
        "invalid_request",
        400,
        "Origin and destination are the same",
      );
    }

    // A route search is billed per page (about $0.02 to $0.05): share results for a few minutes.
    const cached = await db.from("route_cache").select(
      "provider_ids, fetched_at",
    )
      .eq("origin_icao", origin).eq("destination_icao", destination)
      .eq("date", date).maybeSingle();
    if (cached.error) {
      throw new Error(`route_cache read failed: ${cached.error.message}`);
    }
    if (
      cached.data &&
      now.getTime() - Date.parse(cached.data.fetched_at) <
        ROUTE_CACHE_MINUTES * 60_000
    ) {
      const ids = cached.data.provider_ids as string[];
      if (ids.length === 0) return json({ flights: [] });
      const rows = await db.from("flights").select().in("provider_id", ids);
      if (rows.error) {
        throw new Error(`flights read failed: ${rows.error.message}`);
      }
      return json({ flights: sortFlights(rows.data ?? []) });
    }

    // One provider call covering the origin's local day, converted to UTC.
    let tz = (await originTimezones(db, [], [origin])).get(origin);
    if (!tz) {
      console.warn(`airport ${origin} has no timezone, using UTC`);
      tz = "UTC";
    }
    const found = await status.searchRouteWindow(
      origin,
      destination,
      zonedDayStart(tz, date),
      zonedDayStart(tz, nextDate(date)),
    );
    const onDay = found.filter((f) =>
      f.scheduled_out != null && localDate(tz, f.scheduled_out) === date
    );
    const rows = await upsertFlights(db, onDay);
    const put = await db.from("route_cache").upsert({
      origin_icao: origin,
      destination_icao: destination,
      date,
      provider_ids: rows.map((r) => r.provider_id),
      fetched_at: now.toISOString(),
    }, { onConflict: "origin_icao,destination_icao,date" });
    if (put.error) console.error("route_cache write failed", put.error.message);
    return json({ flights: sortFlights(rows) });
  } catch (e) {
    return errorResponse(e);
  }
}

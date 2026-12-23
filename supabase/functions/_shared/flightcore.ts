// Typed wrapper over the flightcore WASM package (core/flightcore-wasm).
// Rebuild the package with core/scripts/build-wasm.sh. Shapes mirror the serde JSON.
import * as wasm from "./flightcore/pkg/flightcore_wasm.js";

export interface Coord {
  lat: number;
  lon: number;
}

export type FlightStatus =
  | "scheduled"
  | "departed"
  | "en_route"
  | "landed"
  | "arrived"
  | "canceled"
  | "diverted"
  | "unknown";

/** One row of an airport board. Input keys are snake_case. */
export interface BoardFlight {
  ident: string;
  operator: string | null;
  /** Destination for departures, origin for arrivals. */
  other_icao: string;
  status: FlightStatus;
  /** Unix seconds. */
  scheduled: number | null;
  estimated: number | null;
  actual: number | null;
}

export interface HourBucket {
  hour: number;
  onTime: number;
  late15: number;
  late45: number;
  canceled: number;
  diverted: number;
}

export interface RouteStat {
  icao: string;
  delayed: number;
  canceled: number;
}

export interface AirlineStat {
  operator: string;
  delayed: number;
  canceled: number;
}

export type Severity = "normal" | "moderate" | "major";

export interface DelayStats {
  total: number;
  onTime: number;
  delayed15: number;
  canceled: number;
  avgDelayMinutes: number;
  perHour: HourBucket[];
  worstRoutes: RouteStat[];
  worstAirlines: AirlineStat[];
  severity: Severity;
}

export type FlightCategory = "VFR" | "MVFR" | "IFR" | "LIFR";

const MAX_SEGMENTS = 100_000;
const I32_MIN = -2_147_483_648;
const I32_MAX = 2_147_483_647;

function isI32(n: number): boolean {
  return Number.isInteger(n) && n >= I32_MIN && n <= I32_MAX;
}

function fail(e: unknown): never {
  throw new Error(e instanceof Error ? e.message : String(e));
}

/** Parse a wasm JSON reply; `{"error":"..."}` becomes a thrown Error. */
function unwrap<T>(json: string): T {
  const v = JSON.parse(json);
  if (
    v !== null && typeof v === "object" && !Array.isArray(v) &&
    typeof v.error === "string"
  ) {
    throw new Error(v.error);
  }
  return v as T;
}

function stringify(v: unknown, what: string): string {
  const s = JSON.stringify(v);
  if (s === undefined) throw new Error(`invalid ${what}: not serializable`);
  return s;
}

export function distanceKm(a: Coord, b: Coord): number {
  try {
    return wasm.distanceKm(stringify(a, "coord a"), stringify(b, "coord b"));
  } catch (e) {
    fail(e);
  }
}

export function greatCircle(a: Coord, b: Coord, segments: number): Coord[] {
  if (!Number.isInteger(segments) || segments < 0 || segments > MAX_SEGMENTS) {
    throw new Error(
      `invalid segments: ${segments} (integer 0..${MAX_SEGMENTS})`,
    );
  }
  return unwrap<Coord[]>(
    wasm.greatCircle(
      stringify(a, "coord a"),
      stringify(b, "coord b"),
      segments,
    ),
  );
}

export function computeStats(rows: BoardFlight[]): DelayStats {
  return unwrap<DelayStats>(wasm.computeStats(stringify(rows, "rows")));
}

export function flightCategory(
  ceilingFt: number | null,
  visibilitySm: number,
): FlightCategory {
  if (ceilingFt !== null && !isI32(ceilingFt)) {
    throw new Error(`invalid ceilingFt: ${ceilingFt} (i32 integer or null)`);
  }
  if (!Number.isFinite(visibilitySm)) {
    throw new Error(`invalid visibilitySm: ${visibilitySm} (finite number)`);
  }
  return unwrap<FlightCategory>(wasm.flightCategory(ceilingFt, visibilitySm));
}

/** What the weather impact reads (camelCase). Null values are unknown. */
export interface WeatherConditions {
  ceilingFt: number | null;
  visibilitySm: number | null;
  windKt: number | null;
  gustKt: number | null;
  /** Present weather groups ("-RA BR"); a whole METAR body works too. */
  wx: string;
}

export type ImpactLevel = "none" | "minor" | "moderate" | "severe";
export type Affects = "arrivals" | "departures" | "both";
export type HazardKind =
  | "thunderstorm"
  | "freezingPrecip"
  | "snow"
  | "lowCeiling"
  | "fog"
  | "lowVisibility"
  | "wind"
  | "heavyRain";

export interface Hazard {
  kind: HazardKind;
  level: ImpactLevel;
  affects: Affects;
  label: string;
}

export interface WeatherImpact {
  level: ImpactLevel;
  /** True from "moderate" up: the weather is likely slowing the airport. */
  slows: boolean;
  affects: Affects | null;
  hazards: Hazard[];
  /** "Low clouds and fog: arrivals likely slowed". */
  reason: string;
}

/** Whether the weather is likely slowing the airport (core `impact::weather_impact`). */
export function weatherImpact(conditions: WeatherConditions): WeatherImpact {
  return unwrap<WeatherImpact>(
    wasm.weatherImpact(stringify(conditions, "conditions")),
  );
}

/** Plain English for present weather groups: "-RA BR" is "light rain and mist". */
export function describeWeather(wx: string): string {
  return wasm.describeWeather(wx);
}

/** The present weather groups of a METAR body, without trend groups or remarks. */
export function presentWeather(report: string): string {
  return wasm.presentWeather(report);
}

// MARK: Predictions (core predict.rs)

/** Inputs of the delay prediction (camelCase). Times are unix seconds. */
export interface DelayInput {
  status: FlightStatus;
  scheduledOut: number;
  estimatedOut: number | null;
  now: number;
  aircraftType: string | null;
  /** Codes the reason names ("SFO"): IATA where known. */
  originCode: string;
  destinationCode: string;
  /** The plane on its way in: best known arrival at our origin, and whether it has left its gate. */
  inbound: { arrival: number; departed: boolean } | null;
  /** How the flight number arrived lately (forecast_cache). */
  history:
    | { observed: number; latePercent: number; averageLateMinutes: number }
    | null;
  /** The origin's departures board (stats snapshot). */
  board: { total: number; delayed15: number; avgDelayMinutes: number } | null;
  originWeather: { level: ImpactLevel; affects: Affects | null } | null;
  destinationWeather: { level: ImpactLevel; affects: Affects | null } | null;
}

export type DelayReason =
  | "lateInbound"
  | "originWeather"
  | "destinationWeather"
  | "congestion"
  | "history";
export type Confidence = "low" | "medium" | "high";

export interface DelayPrediction {
  /** Rounded to 5 minutes, at least 15. */
  minutes: number;
  reason: DelayReason;
  confidence: Confidence;
  /** "Late inbound aircraft", "Weather at SFO", "Airport congestion", "Often late". */
  reasonTitle: string;
  /** "Likely 25 min late: inbound aircraft running late". */
  summary: string;
}

/** The likely departure delay before the airline moves its estimate; null when the signals are weak. */
export function predictDelay(input: DelayInput): DelayPrediction | null {
  return unwrap<DelayPrediction | null>(
    wasm.predictDelay(stringify(input, "input")),
  );
}

export interface GateDay {
  /** "YYYY-MM-DD", local at the origin. */
  day: string;
  gate: string;
  terminal: string | null;
}

export interface GateCount {
  gate: string;
  terminal: string | null;
  flights: number;
}

export interface GatePrediction {
  guess: "gate" | "concourse" | "terminal";
  gate: string | null;
  concourse: string | null;
  terminal: string | null;
  used: number;
  of: number;
  fromAirline: boolean;
  /** "B22", "Concourse B", "Terminal 2". */
  label: string;
  /** "Used 6 of the last 7 days", "Where AF usually departs". */
  detail: string;
}

/** The likely departure gate, concourse or terminal; null without a clear majority. */
export function predictGate(
  days: GateDay[],
  airline: GateCount[],
  airlineCode: string | null,
): GatePrediction | null {
  return unwrap<GatePrediction | null>(
    wasm.predictGate(
      stringify(days, "days"),
      stringify(airline, "airline"),
      airlineCode ?? undefined,
    ),
  );
}

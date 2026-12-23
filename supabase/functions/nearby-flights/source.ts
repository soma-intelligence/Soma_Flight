// RADAR_PROVIDER picks who feeds the radar: aeroapi (default, paid, needs AEROAPI_KEY), adsblol or
// adsbfi (free, positions only, no route). adsbfi is for non-commercial use (select.ts).
import { allowedHere, type Env } from "../_shared/providers/select.ts";

export type RadarProvider = "aeroapi" | "adsblol" | "adsbfi";

/** The provider that can answer, or null: a missing key, a refused source or an unknown value. */
export function radarProvider(env: Env): RadarProvider | null {
  const raw = (env("RADAR_PROVIDER") ?? "").trim().toLowerCase() || "aeroapi";
  if (raw === "aeroapi") return env("AEROAPI_KEY") ? raw : null;
  if (raw !== "adsblol" && raw !== "adsbfi") return null;
  return allowedHere(raw, env) ? raw : null;
}

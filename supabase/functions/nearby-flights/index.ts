import { serviceClient } from "../_shared/auth.ts";
import { lazyAeroApi } from "../_shared/limits.ts";
import { quotaCounter, quotaRule } from "../_shared/providers/quota.ts";
import { Readsb } from "../_shared/providers/readsb.ts";
import { dbCache, handler } from "./handler.ts";
import { radarProvider } from "./source.ts";

const env = (n: string) => Deno.env.get(n);
const db = serviceClient();
const provider = radarProvider(env);
const source = provider === "adsblol" || provider === "adsbfi"
  ? new Readsb(provider, {
    key: provider === "adsblol" ? env("ADSBLOL_KEY") || undefined : undefined,
    charge: quotaCounter(db, provider, quotaRule(provider, env)),
  })
  : lazyAeroApi(db); // built on the first AeroAPI call
const cache = dbCache(db);
Deno.serve((req) =>
  handler(req, {
    db,
    aero: source,
    cache,
    enabled: () => env("RADAR_ENABLED") === "true",
    hasKey: () => provider !== null,
  })
);

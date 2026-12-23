// Which source feeds the radar. No network.
import { assertEquals } from "jsr:@std/assert@1";
import { radarProvider } from "./source.ts";

const pick = (vars: Record<string, string>) => radarProvider((n) => vars[n]);

Deno.test("the radar stays on AeroAPI and needs its key by default", () => {
  assertEquals(pick({}), null);
  assertEquals(pick({ AEROAPI_KEY: "k" }), "aeroapi");
});

Deno.test("adsb.lol feeds the radar without any key", () => {
  assertEquals(pick({ RADAR_PROVIDER: "adsblol" }), "adsblol");
});

Deno.test("adsb.fi is refused on the hosted project, and a typo selects nothing", () => {
  const hosted = { SUPABASE_URL: "https://x.supabase.co" };
  assertEquals(pick({ ...hosted, RADAR_PROVIDER: "adsbfi" }), null);
  assertEquals(
    pick({ SUPABASE_URL: "http://127.0.0.1:1", RADAR_PROVIDER: "adsbfi" }),
    "adsbfi",
  );
  assertEquals(pick({ AEROAPI_KEY: "k", RADAR_PROVIDER: "adsb" }), null);
});

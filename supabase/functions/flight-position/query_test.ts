// What a position provider is asked with. No database: the last position is fresh.
import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { positionQuery } from "./handler.ts";

Deno.test("the tail number goes along, for flights whose callsign is not their number", async () => {
  const q = await positionQuery({} as SupabaseClient, {
    provider_id: "free:SAS1461:ENGM:2026-12-22",
    ident: "SK1461",
    registration: "SE-ROM",
    position_lat: 1,
    position_lon: 2,
    position_at: new Date().toISOString(),
  });
  assertEquals([q.callsign, q.registration], ["SAS1461", "SE-ROM"]);
});

// Code lookups the free sources need: they answer in IATA codes, our rows also carry ICAO ones.
// Read from the airports and airlines tables.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { cleanIdent, isIcaoIdent } from "./common.ts";

export interface Place {
  icao: string;
  iata: string | null;
  tz: string | null;
}

export interface Directory {
  /** The known airports among these IATA codes, by IATA code. */
  byIata(codes: string[]): Promise<Map<string, Place>>;
  byIcao(icao: string): Promise<Place | null>;
  /** An airline's ICAO code from its IATA code. */
  airlineIcao(iata: string): Promise<string | null>;
}

/** The ICAO form of an ident (SK1461 is SAS1461), or the ident itself when the airline is unknown. */
export async function icaoIdent(dir: Directory, ident: string) {
  const id = cleanIdent(ident);
  if (isIcaoIdent(id)) return id;
  const m = /^([A-Z0-9]{2})([0-9]{1,4}[A-Z]?)$/.exec(id);
  const airline = m ? await dir.airlineIcao(m[1]) : null;
  return airline ? `${airline}${m![2]}` : id;
}

/** The tables, remembered for the life of the function instance (they change with a migration only). */
export function dbDirectory(db: SupabaseClient): Directory {
  const iata = new Map<string, Place | null>();
  const icao = new Map<string, Place | null>();
  const airlines = new Map<string, string | null>();
  return {
    async byIata(codes) {
      const ask = [...new Set(codes)].filter((c) => !iata.has(c));
      if (ask.length > 0) {
        const { data, error } = await db.from("airports")
          .select("icao, iata, tz").in("iata", ask);
        if (error) throw new Error(`airports read failed: ${error.message}`);
        for (const c of ask) iata.set(c, null);
        for (const p of (data ?? []) as Place[]) iata.set(p.iata!, p);
      }
      const out = new Map<string, Place>();
      for (const c of codes) {
        const p = iata.get(c);
        if (p) out.set(c, p);
      }
      return out;
    },
    async byIcao(code) {
      if (!icao.has(code)) {
        const { data, error } = await db.from("airports")
          .select("icao, iata, tz").eq("icao", code).maybeSingle();
        if (error) throw new Error(`airport read failed: ${error.message}`);
        icao.set(code, data as Place | null);
      }
      return icao.get(code) ?? null;
    },
    async airlineIcao(code) {
      if (!airlines.has(code)) {
        // Two airlines may share an IATA code: then neither is certain.
        const { data, error } = await db.from("airlines").select("icao")
          .eq("iata", code).limit(2);
        if (error) throw new Error(`airlines read failed: ${error.message}`);
        airlines.set(code, data?.length === 1 ? data[0].icao : null);
      }
      return airlines.get(code) ?? null;
    },
  };
}

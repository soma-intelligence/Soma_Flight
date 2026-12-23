// Shared by the free source tests: fixtures, a recording fetch and an in-memory directory.
import type { Directory, Place } from "./directory.ts";

export const fixture = (name: string) =>
  Deno.readTextFile(new URL(`../fixtures/providers/${name}`, import.meta.url));

export function fakeFetch(answer: (url: URL) => Response) {
  const calls: { url: URL; headers: Headers }[] = [];
  const fetchFn = ((input: string | URL | Request, init?: RequestInit) => {
    const url = new URL(String(input));
    calls.push({ url, headers: new Headers(init?.headers) });
    return Promise.resolve(answer(url));
  }) as typeof fetch;
  return { calls, fetchFn };
}

const PLACES: Place[] = [
  { icao: "ENGM", iata: "OSL", tz: "Europe/Oslo" },
  { icao: "ENSR", iata: "SOJ", tz: "Europe/Oslo" },
  { icao: "ENEV", iata: "EVE", tz: "Europe/Oslo" },
  { icao: "LEMD", iata: "MAD", tz: "Europe/Madrid" },
  { icao: "EGLL", iata: "LHR", tz: "Europe/London" },
  { icao: "EKCH", iata: "CPH", tz: "Europe/Copenhagen" },
  { icao: "EHAM", iata: "AMS", tz: "Europe/Amsterdam" },
  { icao: "EPWA", iata: "WAW", tz: "Europe/Warsaw" },
  { icao: "YSSY", iata: "SYD", tz: "Australia/Sydney" },
];
const AIRLINES: Record<string, string> = {
  SK: "SAS",
  IB: "IBE",
  DY: "NOZ",
  KL: "KLM",
};

export const directory: Directory = {
  byIata: (codes) =>
    Promise.resolve(
      new Map(
        PLACES.filter((p) => codes.includes(p.iata!)).map((p) => [p.iata!, p]),
      ),
    ),
  byIcao: (icao) =>
    Promise.resolve(PLACES.find((p) => p.icao === icao) ?? null),
  airlineIcao: (iata) => Promise.resolve(AIRLINES[iata] ?? null),
};

import type { ReactNode } from "react";
import type { Flight } from "@/data/types";

function Out({ href, children }: { href: string; children: ReactNode }) {
  return (
    <a href={href} target="_blank" rel="noreferrer" className="text-[var(--sf-accent-text)]">
      {children}
    </a>
  );
}

const norwegian = (f: Flight) => f.originIcao.startsWith("EN") || f.destinationIcao.startsWith("EN");

/**
 * The credits the free sources ask for, next to their data (FlightSource on iOS). The provider id says
 * where a flight came from: "free:..." and "avinor:...", else a paid source that needs no line here.
 * Avinor's words and link are the ones its terms give; adsb.lol is under the ODbL.
 */
export function SourceCredit({ flight }: { flight: Flight }) {
  const source = flight.providerId.split(":")[0];
  const avinor = source === "avinor" || (source === "free" && norwegian(flight));
  const position = source === "free" && flight.position !== null;
  if (!avinor && !position) return null;
  return (
    <div data-testid="source-credit" className="flex flex-col items-center gap-2 text-center text-[12px] font-medium text-[var(--sf-secondary)]">
      {avinor && <Out href="https://www.avinor.no">Flight data from Avinor</Out>}
      {position && (
        <p>
          Position from <Out href="https://www.adsb.lol">adsb.lol</Out> (
          <Out href="https://opendatacommons.org/licenses/odbl/1-0/">ODbL</Out>) or <Out href="https://adsb.fi">adsb.fi</Out>
        </p>
      )}
    </div>
  );
}

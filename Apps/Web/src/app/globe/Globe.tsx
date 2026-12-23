import { Tag, TowerControl } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { initCore } from "@/core/flightcore";
import { callFunction } from "@/data/api";
import { useFakes } from "@/data/flights";
import type { Flight } from "@/data/types";
import { loadAirportInfo } from "@/ui/airports";
import { RoundButton } from "@/ui/RoundButton";
import { useShellNav } from "../nav";
import { PANEL_INSET, PANEL_WIDTH } from "../Panel";
import { useWide } from "../useWide";
import { globeContent, positions } from "./content";
import { loadMapKit, resetMapKit, type MapKit } from "./loadMapKit";

/** The camera's left padding when the panel stands over the globe (its width plus its inset). */
export const GLOBE_PADDING_WIDE = PANEL_WIDTH + PANEL_INSET;
/** The dark `--sf-background`: the globe is dark in both themes, so the fallback is too. */
export const GLOBE_FILL = "#18181A";
const NO_FLIGHTS: Flight[] = [];

async function fetchToken(): Promise<string> {
  const a = await callFunction<{ token: string; expiresAt: string }>("mapkit-token", { method: "GET" });
  return a.token;
}

type Phase = "loading" | "ready" | "failed";

/**
 * The satellite globe across the window, behind the panel. When the token or MapKit JS is not available
 * (always so in fakes mode, where the function is not called) it stays a calm dark fill with a quiet Retry,
 * and the controls, the control tower button included, stay where they are.
 */
export function Globe({ flights = NO_FLIGHTS, onFailure }: { flights?: Flight[]; onFailure?: (failed: boolean) => void }) {
  const wide = useWide();
  const nav = useShellNav();
  const fakes = useFakes();
  const host = useRef<HTMLDivElement>(null);
  const [phase, setPhase] = useState<Phase>("loading");
  useEffect(() => onFailure?.(phase === "failed"), [phase, onFailure]);
  const [attempt, setAttempt] = useState(0);
  const [mapkit, setMapkit] = useState<MapKit | null>(null);
  const [labels, setLabels] = useState(true);
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const map = useRef<any>(null);

  // Loads MapKit, then builds the map in the host element.
  useEffect(() => {
    if (fakes) {
      setPhase("failed");
      return;
    }
    let cancelled = false;
    let onError: (() => void) | null = null;
    let loaded: MapKit | null = null;
    setPhase("loading");
    loadMapKit(fetchToken).then(
      (mk) => {
        if (cancelled || !host.current) return;
        const m = new mk.Map(host.current, {
          mapType: mk.Map.MapTypes.Hybrid,
          showsMapTypeControl: false,
          showsZoomControl: false,
          showsCompass: mk.FeatureVisibility?.Hidden ?? "hidden",
        });
        // A bad or revoked token surfaces as MapKit's `error` event: same fallback, and a retry starts clean.
        onError = () => {
          resetMapKit();
          if (!cancelled) setPhase("failed");
        };
        mk.addEventListener("error", onError);
        loaded = mk;
        map.current = m;
        setMapkit(mk);
        setPhase("ready");
      },
      () => {
        if (!cancelled) setPhase("failed");
      },
    );
    return () => {
      cancelled = true;
      if (onError) loaded?.removeEventListener?.("error", onError);
      map.current?.destroy?.();
      map.current = null;
      setMapkit(null);
    };
  }, [attempt, fakes]);

  // The camera frames the area beside the panel.
  useEffect(() => {
    if (!mapkit || !map.current) return;
    map.current.padding = new mapkit.Padding(0, 0, 0, wide ? GLOBE_PADDING_WIDE : 0);
  }, [mapkit, wide]);

  useEffect(() => {
    if (!mapkit || !map.current) return;
    map.current.mapType = labels ? mapkit.Map.MapTypes.Hybrid : mapkit.Map.MapTypes.Satellite;
  }, [mapkit, labels]);

  // What the routes need loads next to MapKit, not after it.
  const hasFlights = flights.length > 0;
  useEffect(() => {
    if (fakes || !hasFlights) return;
    Promise.all([loadAirportInfo(), initCore()]).catch(() => {}); // drawing asks again
  }, [fakes, hasFlights]);

  // Routes, planes and airports for the flights.
  useEffect(() => {
    if (!mapkit || !map.current || flights.length === 0) return;
    let cancelled = false;
    const m = map.current;
    const added: { overlays: unknown[]; annotations: unknown[] } = { overlays: [], annotations: [] };
    void (async () => {
      try {
        const [dir] = await Promise.all([loadAirportInfo(), initCore()]);
        if (cancelled) return;
        const c = globeContent(flights, new Date(), positions(dir));
        const coord = (p: { lat: number; lon: number }) => new mapkit.Coordinate(p.lat, p.lon);
        for (const r of c.routes) {
          added.overlays.push(
            new mapkit.PolylineOverlay(r.map(coord), {
              style: new mapkit.Style({ lineWidth: 2, strokeColor: "#FFFFFF", strokeOpacity: 0.85 }),
            }),
          );
        }
        for (const a of c.airports) {
          added.annotations.push(
            new mapkit.Annotation(coord(a.at), () => dot(a.code), { calloutEnabled: false }),
          );
        }
        for (const p of c.planes) {
          added.annotations.push(
            new mapkit.Annotation(coord(p.at), () => plane(p.heading), { calloutEnabled: false }),
          );
        }
        m.addOverlays(added.overlays);
        m.addAnnotations(added.annotations);
      } catch {
        // the map stays as it is; the panel does not depend on it
      }
    })();
    return () => {
      cancelled = true;
      m.removeOverlays?.(added.overlays);
      m.removeAnnotations?.(added.annotations);
    };
  }, [mapkit, flights]);

  return (
    <div data-globe className="absolute inset-0" style={{ background: GLOBE_FILL }}>
      <div ref={host} className="absolute inset-0" />
      {phase === "failed" && (
        <div className="absolute inset-x-0 top-3 flex items-center gap-2 px-3 text-sm text-white min-[768px]:inset-y-0 min-[768px]:justify-center" style={{ paddingLeft: wide ? GLOBE_PADDING_WIDE : undefined }}>
          <span role="status">Map unavailable</span>
          <button
            type="button"
            onClick={() => setAttempt((n) => n + 1)}
            className="min-h-11 rounded-full bg-white/15 px-4 font-semibold hover:bg-white/25 focus-visible:outline-2"
          >
            Retry
          </button>
        </div>
      )}
      <div className="absolute right-3 top-3 flex gap-2 min-[768px]:right-4 min-[768px]:top-4">
        {phase === "ready" && <Switch label="Labels" pressed={labels} onClick={() => setLabels((v) => !v)} icon={Tag} />}
        <RoundButton icon={TowerControl} label="Airports" onClick={() => nav.open("/airports")} />
      </div>
    </div>
  );
}

function Switch({
  label,
  pressed,
  onClick,
  icon: Icon,
}: {
  label: string;
  pressed: boolean;
  onClick: () => void;
  icon: typeof Tag;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      onClick={onClick}
      className={`sf-glass flex h-11 w-11 items-center justify-center rounded-full ${
        pressed ? "text-[var(--sf-accent)]" : "text-[var(--sf-secondary)]"
      }`}
    >
      <Icon size={18} strokeWidth={2.2} aria-hidden />
    </button>
  );
}

function dot(code: string): HTMLElement {
  const el = document.createElement("div");
  el.setAttribute("aria-label", code);
  el.style.cssText = "width:8px;height:8px;border-radius:50%;background:#fff;box-shadow:0 0 0 2px rgb(0 0 0 / .35)";
  return el;
}

function plane(heading: number): HTMLElement {
  const el = document.createElement("div");
  el.style.cssText = `width:22px;height:22px;transform:rotate(${heading}deg)`;
  el.innerHTML =
    '<svg viewBox="0 0 24 24" width="22" height="22" fill="#fff"><path d="M12 2l2.2 7.5L22 14v2l-7.8-2.2L13 20l2.5 1.5V23L12 22l-3.5 1v-1.5L11 20l-1.2-6.2L2 16v-2l7.8-4.5z"/></svg>';
  return el;
}

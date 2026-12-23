import path from "node:path";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { loadEnv, type Plugin } from "vite";
import { defineConfig } from "vitest/config";

// The reference tables the iOS app bundles (airports.tsv for the globe), shared rather than copied.
const flightkit = path.resolve(import.meta.dirname, "../../Packages/FlightKit/Sources/FlightKit/Resources");

/** The airline table with the three fields the web reads: 19 kB on the wire instead of 48. */
function slimAirlines(): Plugin {
  return {
    name: "sf-slim-airlines",
    enforce: "pre",
    transform(code, id) {
      if (!id.endsWith("/Reference/airlines.json")) return;
      const rows = JSON.parse(code) as Record<string, unknown>[];
      return { code: JSON.stringify(rows.map(({ icao, iata, name }) => ({ icao, iata, name }))), map: null };
    },
  };
}

/** Opens the connection to the server while the script still downloads, so the first request does not wait for it. */
function preconnect(): Plugin {
  let url = "";
  return {
    name: "sf-preconnect",
    configResolved(c) {
      url = loadEnv(c.mode, c.envDir || c.root, "VITE_").VITE_SUPABASE_URL?.trim() ?? "";
    },
    transformIndexHtml: () =>
      url.startsWith("https://")
        ? [{ tag: "link", attrs: { rel: "preconnect", href: new URL(url).origin, crossorigin: "" }, injectTo: "head-prepend" }]
        : [],
  };
}

/** Fetches the airport table with the page: without it, rows show codes and "--:--" for their times. */
function preloadAirports(): Plugin {
  return {
    name: "sf-preload-airports",
    transformIndexHtml: {
      order: "post",
      handler: (_html, { bundle }) => {
        const chunk = Object.values(bundle ?? {}).find((f) => f.type === "chunk" && f.name === "airports");
        return chunk
          ? [{ tag: "link", attrs: { rel: "modulepreload", href: `/${chunk.fileName}`, crossorigin: "", fetchpriority: "low" }, injectTo: "head" }]
          : [];
      },
    },
  };
}

export default defineConfig({
  plugins: [slimAirlines(), preconnect(), preloadAirports(), react(), tailwindcss()],
  resolve: { alias: { "@": path.resolve(import.meta.dirname, "src"), "@flightkit": flightkit } },
  server: {
    fs: { allow: [import.meta.dirname, flightkit] },
    proxy: {
      // Development only: the edge functions send no CORS headers yet, so the
      // browser talks to Supabase through this same-origin proxy.
      "/sb": {
        target: "https://qhzglupzzrnixfvkepze.supabase.co",
        changeOrigin: true,
        ws: true,
        rewrite: (p) => p.replace(/^\/sb/, ""),
      },
    },
  },
  test: {
    environment: "node",
    include: ["src/**/*.test.{ts,tsx}"],
  },
});

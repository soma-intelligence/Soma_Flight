import { describe, expect, it } from "vitest";
import { errorCopy } from "./errorCopy";

describe("errorCopy", () => {
  it("promises the last update only when there is one on screen", () => {
    expect(errorCopy("provider_unavailable", true)).toBe(
      "Flight data is temporarily unavailable. Showing the last update.",
    );
    expect(errorCopy("provider_unavailable", false)).toBe(
      "Flight data is temporarily unavailable. Try again in a moment.",
    );
    expect(errorCopy(undefined, false)).not.toContain("last update");
  });

  it("does not blame a search for a rate limit met on another screen", () => {
    expect(errorCopy("rate_limited", true)).toBe("Too many requests. Try again in a few minutes.");
  });
});

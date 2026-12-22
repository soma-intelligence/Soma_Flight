import type { ApiErrorCode } from "@/data/api";

/**
 * The app's banner copy for an API error (APIError.message(hasContent:) in FlightKit). Without content on
 * screen (a search, a refused save, an empty tab) it never promises "Showing the last update".
 */
export function errorCopy(code: ApiErrorCode | undefined, hasContent: boolean): string {
  switch (code) {
    case "not_found":
      return "No flight found. Check the number and date.";
    case "out_of_window":
      return "Flights can be searched from 10 days back to 2 days ahead. Pick another date.";
    case "rate_limited":
      return "Too many requests. Try again in a few minutes.";
    case "plan_limit":
      return "You already follow 3 flights, the most at a time. Remove one to follow another.";
    case "unauthorized":
      return "Please sign in again.";
    default:
      return hasContent
        ? "Flight data is temporarily unavailable. Showing the last update."
        : "Flight data is temporarily unavailable. Try again in a moment.";
  }
}

/** The code of an ApiError-like value, if any. */
export function errorCode(e: unknown): ApiErrorCode | undefined {
  const c = (e as { code?: unknown } | null)?.code;
  return typeof c === "string" ? (c as ApiErrorCode) : undefined;
}

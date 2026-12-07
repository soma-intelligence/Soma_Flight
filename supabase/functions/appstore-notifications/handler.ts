// POST /appstore-notifications { signedPayload }: App Store Server Notifications v2, posted by Apple
// (no Supabase JWT; the signature is the authentication). Set this URL for both Production and Sandbox
// in App Store Connect.
//
// The signedPayload, then its data.signedTransactionInfo and data.signedRenewalInfo, are verified
// against Apple Root CA - G3 like appstore-sync's transactions. A bad signature or unreadable body
// answers 400. Every verified payload answers 200, so Apple stops retrying: one for another bundle or
// environment, one with no transaction (TEST, summaries), an unknown product, or an original transaction
// id no account has posted yet (the app's next sync records it) changes nothing. Otherwise the purchase
// row is updated from the transaction (period end, revocation) and the renewal info (billing grace end,
// cleared once the grace is over), and the owner's plan is recomputed. This covers SUBSCRIBED,
// DID_RENEW, DID_FAIL_TO_RENEW (subtype GRACE_PERIOD carries gracePeriodExpiresDate), EXPIRED,
// GRACE_PERIOD_EXPIRED, REFUND, REVOKE and REFUND_REVERSED alike, since the signed transaction carries
// the state. Database failures answer 500 so Apple retries. No id is logged.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError, errorResponse, json } from "../_shared/errors.ts";
import {
  AppStoreError,
  parseRenewalInfo,
  parseTransaction,
  type StoreTransaction,
  verifyAppleJws,
} from "../_shared/appstore.ts";
import { applyEntitlement, recordTransaction } from "../_shared/appstore_db.ts";

export const MAX_BODY_BYTES = 64 * 1024;

export interface Deps {
  db: SupabaseClient;
  /** Apple Root CA - G3 in production; a local test root in tests. */
  trustedRoot: Uint8Array<ArrayBuffer>;
  bundleId: string;
}

const ignored = (why: string) => {
  console.log(`appstore notification ignored reason=${why}`);
  return json({ ok: true });
};

export async function handler(req: Request, deps: Deps): Promise<Response> {
  try {
    if (req.method !== "POST") {
      throw new ApiError("invalid_request", 405, "Use POST");
    }
    const text = await req.text();
    if (text.length > MAX_BODY_BYTES) {
      throw new ApiError("invalid_request", 400, "Body too large");
    }
    let signedPayload: unknown;
    try {
      signedPayload = JSON.parse(text)?.signedPayload;
    } catch {
      throw new ApiError("invalid_request", 400, "Invalid JSON");
    }
    if (typeof signedPayload !== "string") {
      throw new ApiError("invalid_request", 400, "signedPayload is required");
    }

    let payload: Record<string, unknown>;
    try {
      payload = await verifyAppleJws(signedPayload, deps.trustedRoot);
    } catch (e) {
      if (e instanceof AppStoreError) {
        console.log(`appstore notification rejected reason=${e.reason}`);
        throw new ApiError("invalid_transaction", 400, "Invalid signature");
      }
      throw e;
    }
    const type = String(payload.notificationType ?? "");
    const subtype = String(payload.subtype ?? "");
    const data = payload.data as Record<string, unknown> | undefined;
    if (!data || typeof data !== "object") {
      return ignored(`no_data type=${type}`);
    }
    if (data.bundleId !== deps.bundleId) return ignored("wrong_bundle");
    if (data.environment !== "Production" && data.environment !== "Sandbox") {
      return ignored("wrong_environment");
    }
    if (typeof data.signedTransactionInfo !== "string") {
      return ignored(`no_transaction type=${type}`);
    }

    let tx: StoreTransaction;
    let grace: { graceExpiresAt: Date | null } | undefined;
    try {
      tx = parseTransaction(
        await verifyAppleJws(data.signedTransactionInfo, deps.trustedRoot),
        deps.bundleId,
      );
      if (typeof data.signedRenewalInfo === "string") {
        grace = parseRenewalInfo(
          await verifyAppleJws(data.signedRenewalInfo, deps.trustedRoot),
          tx.originalTransactionId,
        );
      }
    } catch (e) {
      if (e instanceof AppStoreError) {
        // The outer payload is Apple's, so a retry would bring the same inner data: answer 200.
        return ignored(`inner_${e.reason} type=${type}`);
      }
      throw e;
    }
    if (type === "EXPIRED" || type === "GRACE_PERIOD_EXPIRED") {
      grace = { graceExpiresAt: null };
    }
    if (
      (type === "REFUND" || type === "REVOKE") && tx.revokedAt === null &&
      typeof payload.signedDate === "number"
    ) {
      tx = { ...tx, revokedAt: new Date(payload.signedDate) };
    }
    if (tx.isUpgraded) return ignored(`upgraded type=${type}`);

    const r = await recordTransaction(deps.db, null, tx, grace);
    if (r.status !== "ok" || !r.owner) {
      return ignored(`unknown_purchase type=${type}`);
    }
    const ent = await applyEntitlement(deps.db, r.owner);
    console.log(
      `appstore notification applied type=${type} subtype=${subtype} env=${tx.environment} plan=${ent.plan}`,
    );
    return json({ ok: true });
  } catch (e) {
    return errorResponse(e);
  }
}

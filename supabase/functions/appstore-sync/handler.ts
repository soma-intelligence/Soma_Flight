// POST /appstore-sync { signedTransactions: [JWS] } -> { plan, expiresAt }
// The signed-in app posts the jwsRepresentation of each of its current StoreKit 2 entitlements
// (Transaction.currentEntitlements), 0 to 20 of them; an empty list means "I have nothing" and only
// recomputes the plan. Every JWS is verified against Apple Root CA - G3 and checked (bundle id, one of
// the three Pro products, Production or Sandbox) before anything is written: one bad item fails the
// whole request with invalid_transaction (400). Each purchase is then recorded for the caller, unless
// its original transaction id belongs to another account: those are skipped, the plan is still
// recomputed from the caller's own purchases, and the answer is purchase_owned_elsewhere (409).
// The plan is recomputed from all the caller's purchases (apply_app_store_entitlement): `expiresAt` is
// when Pro ends (null for lifetime and for free). A caller with no purchase row keeps the plan they
// have (Pro granted by hand). No JWS and no transaction id is ever logged.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { requireUser, type TokenVerifier } from "../_shared/auth.ts";
import { ApiError, errorResponse, json } from "../_shared/errors.ts";
import { checkRate } from "../_shared/limits.ts";
import {
  AppStoreError,
  parseTransaction,
  type StoreTransaction,
  verifyAppleJws,
} from "../_shared/appstore.ts";
import { applyEntitlement, recordTransaction } from "../_shared/appstore_db.ts";

export const SYNC_MAX_PER_WINDOW = 30;
export const SYNC_WINDOW_MINUTES = 10;
export const MAX_TRANSACTIONS = 20;

export interface Deps {
  db: SupabaseClient;
  verifier?: TokenVerifier;
  /** Apple Root CA - G3 in production; a local test root in tests. */
  trustedRoot: Uint8Array<ArrayBuffer>;
  /** APPSTORE_BUNDLE_ID, default me.somalabs.flight. */
  bundleId: string;
}

export async function handler(req: Request, deps: Deps): Promise<Response> {
  try {
    if (req.method !== "POST") {
      throw new ApiError("invalid_request", 405, "Use POST");
    }
    const { userId } = await requireUser(req, deps.verifier);
    let body: Record<string, unknown>;
    try {
      body = await req.json();
    } catch {
      throw new ApiError("invalid_request", 400, "Invalid JSON");
    }
    const list = body?.signedTransactions;
    if (
      !Array.isArray(list) || list.length > MAX_TRANSACTIONS ||
      !list.every((s) => typeof s === "string")
    ) {
      throw new ApiError(
        "invalid_request",
        400,
        `signedTransactions must be a list of up to ${MAX_TRANSACTIONS} strings`,
      );
    }
    await checkRate(
      userId,
      "appstore-sync",
      SYNC_MAX_PER_WINDOW,
      SYNC_WINDOW_MINUTES,
      deps.db,
    );

    const txs: StoreTransaction[] = [];
    for (const jws of list as string[]) {
      try {
        const payload = await verifyAppleJws(jws, deps.trustedRoot);
        txs.push(parseTransaction(payload, deps.bundleId));
      } catch (e) {
        if (e instanceof AppStoreError) {
          console.log(
            `appstore-sync rejected a transaction reason=${e.reason}`,
          );
          throw new ApiError(
            "invalid_transaction",
            400,
            "A transaction failed verification",
          );
        }
        throw e;
      }
    }

    let elsewhere = 0;
    for (const tx of txs) {
      // An upgraded transaction is superseded by the newer one of the same line; StoreKit leaves it
      // out of current entitlements, so one here is stale.
      if (tx.isUpgraded) continue;
      const r = await recordTransaction(deps.db, userId, tx);
      if (r.status === "owned_elsewhere") elsewhere++;
    }
    const ent = await applyEntitlement(deps.db, userId);
    if (elsewhere > 0) {
      console.log(
        `appstore-sync purchase owned by another account count=${elsewhere}`,
      );
      throw new ApiError(
        "purchase_owned_elsewhere",
        409,
        "This purchase is linked to another Soma Flight account",
      );
    }
    return json({
      plan: ent.plan,
      expiresAt: ent.expiresAt?.toISOString() ?? null,
    });
  } catch (e) {
    return errorResponse(e);
  }
}

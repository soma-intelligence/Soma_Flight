// Database side of App Store purchases: the two SQL functions of migration 20261206000001.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import type { Entitlement, StoreTransaction } from "./appstore.ts";

export type RecordStatus = "ok" | "owned_elsewhere" | "unknown";

/**
 * Records a verified transaction for `userId` (null: a server notification, which only updates a known
 * row). `grace` given (null included) writes the billing grace end. Returns the status and the owner.
 */
export async function recordTransaction(
  db: SupabaseClient,
  userId: string | null,
  tx: StoreTransaction,
  grace?: { graceExpiresAt: Date | null },
): Promise<{ status: RecordStatus; owner: string | null }> {
  const { data, error } = await db.rpc("record_app_store_transaction", {
    p_user: userId,
    p_original: tx.originalTransactionId,
    p_product: tx.productId,
    p_environment: tx.environment,
    p_transaction: tx.transactionId,
    p_purchased_at: tx.purchasedAt.toISOString(),
    p_expires_at: tx.expiresAt?.toISOString() ?? null,
    p_revoked_at: tx.revokedAt?.toISOString() ?? null,
    p_set_grace: grace !== undefined,
    p_grace_expires_at: grace?.graceExpiresAt?.toISOString() ?? null,
  });
  if (error) {
    throw new Error(`record_app_store_transaction failed: ${error.message}`);
  }
  const row = (Array.isArray(data) ? data[0] : data) as
    | { status: RecordStatus; owner: string | null }
    | undefined;
  if (!row) throw new Error("record_app_store_transaction returned no row");
  return row;
}

/** Recomputes and writes the user's plan from their purchases; returns it. */
export async function applyEntitlement(
  db: SupabaseClient,
  userId: string,
): Promise<Entitlement> {
  const { data, error } = await db.rpc("apply_app_store_entitlement", {
    p_user: userId,
  });
  if (error) {
    throw new Error(`apply_app_store_entitlement failed: ${error.message}`);
  }
  const row = (Array.isArray(data) ? data[0] : data) as
    | { plan: "pro" | "free"; plan_expires_at: string | null }
    | undefined;
  if (!row) return { plan: "free", expiresAt: null };
  return {
    plan: row.plan === "pro" ? "pro" : "free",
    expiresAt: row.plan_expires_at ? new Date(row.plan_expires_at) : null,
  };
}

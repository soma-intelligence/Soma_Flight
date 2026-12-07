// App Store signed data: JWS verification against Apple's chain, StoreKit 2 transaction and renewal info
// parsing, and the Pro entitlement rules. Used by appstore-sync (the app posts its current entitlements)
// and appstore-notifications (App Store Server Notifications v2).
//
// Verification follows Apple's App Store Server Library (SignedDataVerifier): header alg ES256, an x5c
// chain of exactly three certificates whose root is byte for byte the trusted root, the intermediate
// signed by that root and the leaf by the intermediate, each valid at the payload's signedDate, the
// intermediate a CA carrying OID 1.2.840.113635.100.6.2.1, the leaf carrying 1.2.840.113635.100.6.11.1,
// and the JWS signature (raw r||s) checked with the leaf's P-256 key. The trusted root is a parameter so
// tests can sign with a local chain; production passes APPLE_ROOT_CA_G3.
import * as x509 from "npm:@peculiar/x509@1.14.3";

export const PRO_MONTHLY = "me.somalabs.flight.pro.monthly";
export const PRO_ANNUAL = "me.somalabs.flight.pro.annual";
export const PRO_LIFETIME = "me.somalabs.flight.pro.lifetime";
export const SUBSCRIPTION_PRODUCTS = [PRO_MONTHLY, PRO_ANNUAL];
export const KNOWN_PRODUCTS = [...SUBSCRIPTION_PRODUCTS, PRO_LIFETIME];
export const DEFAULT_BUNDLE_ID = "me.somalabs.flight";

/**
 * Pro stays on this long past a subscription's end. Apple charges a renewal in the 24 hours before the
 * period ends, so a renewal nearly always lands before expiry; the hour absorbs clock skew and a late
 * DID_RENEW or app sync, so a renewing subscriber never drops to free for a moment. A failed charge is
 * covered by Apple's billing grace period instead, which the renewal info reports explicitly.
 * Mirrored in SQL by apply_app_store_entitlement's default p_leeway (migration 20261206000001).
 */
export const RENEWAL_LEEWAY_MS = 60 * 60 * 1000;

const LEAF_OID = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_OID = "1.2.840.113635.100.6.2.1";
/** A StoreKit JWS is about 4 KB; anything much larger is not one. */
export const MAX_JWS_LENGTH = 16 * 1024;

/** A JWS that fails verification or a payload that fails the rules. The reason is for logs and tests. */
export class AppStoreError extends Error {
  constructor(readonly reason: string) {
    super(reason);
    this.name = "AppStoreError";
  }
}

function b64ToBytes(s: string): Uint8Array<ArrayBuffer> {
  const std = s.replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(std.padEnd(Math.ceil(std.length / 4) * 4, "="));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

function decodeJson(part: string): Record<string, unknown> {
  const v = JSON.parse(new TextDecoder().decode(b64ToBytes(part)));
  if (typeof v !== "object" || v === null || Array.isArray(v)) {
    throw new Error("not an object");
  }
  return v as Record<string, unknown>;
}

function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
  return true;
}

function validAt(c: x509.X509Certificate, at: Date): boolean {
  return c.notBefore.getTime() <= at.getTime() &&
    at.getTime() <= c.notAfter.getTime();
}

/**
 * Verifies an App Store JWS and returns its payload. Throws AppStoreError on any failure. Certificates
 * are checked at the payload's signedDate (as Apple's library does without online checks), so a
 * transaction signed while the leaf was valid stays verifiable after the leaf expires.
 */
export async function verifyAppleJws(
  jws: string,
  trustedRoot: Uint8Array<ArrayBuffer>,
): Promise<Record<string, unknown>> {
  if (typeof jws !== "string" || jws.length > MAX_JWS_LENGTH) {
    throw new AppStoreError("malformed");
  }
  const parts = jws.split(".");
  if (parts.length !== 3 || parts.some((p) => !/^[A-Za-z0-9_-]+$/.test(p))) {
    throw new AppStoreError("malformed");
  }
  let header: Record<string, unknown>;
  let payload: Record<string, unknown>;
  try {
    header = decodeJson(parts[0]);
    payload = decodeJson(parts[1]);
  } catch {
    throw new AppStoreError("malformed");
  }
  if (header.alg !== "ES256") throw new AppStoreError("wrong_alg");
  const x5c = header.x5c;
  if (
    !Array.isArray(x5c) || x5c.length !== 3 ||
    !x5c.every((c) => typeof c === "string" && c.length > 0)
  ) {
    throw new AppStoreError("bad_x5c");
  }
  let leaf: x509.X509Certificate;
  let intermediate: x509.X509Certificate;
  let rootDer: Uint8Array<ArrayBuffer>;
  try {
    leaf = new x509.X509Certificate(b64ToBytes(x5c[0]));
    intermediate = new x509.X509Certificate(b64ToBytes(x5c[1]));
    rootDer = b64ToBytes(x5c[2]);
  } catch {
    throw new AppStoreError("bad_x5c");
  }
  if (!sameBytes(rootDer, trustedRoot)) {
    throw new AppStoreError("untrusted_root");
  }
  const root = new x509.X509Certificate(trustedRoot);

  const signedDate = payload.signedDate;
  if (typeof signedDate !== "number" || !Number.isFinite(signedDate)) {
    throw new AppStoreError("no_signed_date");
  }
  const at = new Date(signedDate);
  if (![root, intermediate, leaf].every((c) => validAt(c, at))) {
    throw new AppStoreError("cert_expired");
  }
  if (
    intermediate.issuer !== root.subject || leaf.issuer !== intermediate.subject
  ) {
    throw new AppStoreError("broken_chain");
  }
  const basic = intermediate.getExtension(x509.BasicConstraintsExtension);
  if (!basic?.ca) throw new AppStoreError("broken_chain");
  if (!intermediate.getExtension(INTERMEDIATE_OID)) {
    throw new AppStoreError("missing_oid");
  }
  if (!leaf.getExtension(LEAF_OID)) throw new AppStoreError("missing_oid");
  let chainOk: boolean;
  try {
    chainOk = await intermediate.verify({
      publicKey: root.publicKey,
      signatureOnly: true,
    }) &&
      await leaf.verify({
        publicKey: intermediate.publicKey,
        signatureOnly: true,
      });
  } catch {
    chainOk = false;
  }
  if (!chainOk) throw new AppStoreError("broken_chain");

  const alg = leaf.publicKey.algorithm as EcKeyAlgorithm;
  if (alg.name !== "ECDSA" || alg.namedCurve !== "P-256") {
    throw new AppStoreError("wrong_key");
  }
  const sig = b64ToBytes(parts[2]);
  if (sig.length !== 64) throw new AppStoreError("bad_signature");
  let ok: boolean;
  try {
    const key = await leaf.publicKey.export(
      { name: "ECDSA", namedCurve: "P-256" },
      ["verify"],
    );
    ok = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      sig,
      new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
    );
  } catch {
    ok = false;
  }
  if (!ok) throw new AppStoreError("bad_signature");
  return payload;
}

/** The fields of a verified StoreKit 2 transaction (JWSTransactionDecodedPayload) the server keeps. */
export interface StoreTransaction {
  originalTransactionId: string;
  transactionId: string;
  productId: string;
  environment: "Production" | "Sandbox";
  purchasedAt: Date;
  /** Subscription period end; null for the lifetime purchase. */
  expiresAt: Date | null;
  /** Set when Apple refunded or revoked it (Family Sharing removal, chargeback). */
  revokedAt: Date | null;
  /** Superseded by an upgrade within the subscription group: the newer transaction carries the access. */
  isUpgraded: boolean;
}

const TX_ID = /^[A-Za-z0-9._-]{1,64}$/;

function millis(v: unknown): Date | null {
  return typeof v === "number" && Number.isFinite(v) ? new Date(v) : null;
}

/**
 * Checks a verified transaction payload against the app: bundle id, one of the three Pro products,
 * an environment of Production or Sandbox (TestFlight and App Review buy in Sandbox). Xcode and
 * LocalTesting transactions are refused: they are signed by Xcode's local certificate, never Apple's
 * chain, so local StoreKit testing unlocks Pro in the app only, never on the server.
 */
export function parseTransaction(
  p: Record<string, unknown>,
  bundleId: string,
): StoreTransaction {
  if (p.bundleId !== bundleId) throw new AppStoreError("wrong_bundle");
  const productId = p.productId;
  if (typeof productId !== "string" || !KNOWN_PRODUCTS.includes(productId)) {
    throw new AppStoreError("unknown_product");
  }
  const environment = p.environment;
  if (environment !== "Production" && environment !== "Sandbox") {
    throw new AppStoreError("wrong_environment");
  }
  const original = p.originalTransactionId;
  const transaction = p.transactionId;
  if (
    typeof original !== "string" || !TX_ID.test(original) ||
    typeof transaction !== "string" || !TX_ID.test(transaction)
  ) {
    throw new AppStoreError("bad_ids");
  }
  const purchasedAt = millis(p.purchaseDate);
  if (!purchasedAt) throw new AppStoreError("no_purchase_date");
  const isSub = SUBSCRIPTION_PRODUCTS.includes(productId);
  const expectedType = isSub ? "Auto-Renewable Subscription" : "Non-Consumable";
  if (p.type !== undefined && p.type !== expectedType) {
    throw new AppStoreError("wrong_type");
  }
  const expiresAt = isSub ? millis(p.expiresDate) : null;
  if (isSub && !expiresAt) throw new AppStoreError("no_expires_date");
  return {
    originalTransactionId: original,
    transactionId: transaction,
    productId,
    environment,
    purchasedAt,
    expiresAt,
    revokedAt: millis(p.revocationDate),
    isUpgraded: p.isUpgraded === true,
  };
}

/** The billing grace end from a verified renewal info payload (JWSRenewalInfoDecodedPayload), if any. */
export function parseRenewalInfo(
  p: Record<string, unknown>,
  originalTransactionId: string,
): { graceExpiresAt: Date | null } {
  if (p.originalTransactionId !== originalTransactionId) {
    throw new AppStoreError("renewal_mismatch");
  }
  return { graceExpiresAt: millis(p.gracePeriodExpiresDate) };
}

/** One app_store_purchases row as the entitlement rules read it (ISO strings or null, as from the DB). */
export interface PurchaseRow {
  product_id: string;
  expires_at: string | null;
  grace_expires_at: string | null;
  revoked_at: string | null;
}

export interface Entitlement {
  plan: "pro" | "free";
  /** When Pro ends (period or grace end plus RENEWAL_LEEWAY_MS); null for lifetime and for free. */
  expiresAt: Date | null;
}

/**
 * The plan a user's purchases give at `now`. Revoked purchases count for nothing. A lifetime purchase is
 * Pro with no end. A subscription is Pro until the later of its period end and its billing grace end,
 * plus RENEWAL_LEEWAY_MS. Several subscriptions: the latest end wins. Same rules as the SQL function
 * apply_app_store_entitlement, which is what writes profiles (this is its tested mirror).
 */
export function entitlementFrom(
  purchases: PurchaseRow[],
  now: Date,
): Entitlement {
  let end: number | null = null;
  for (const p of purchases) {
    if (p.revoked_at !== null) continue;
    if (p.product_id === PRO_LIFETIME) return { plan: "pro", expiresAt: null };
    const ends = [p.expires_at, p.grace_expires_at]
      .filter((v): v is string => v !== null)
      .map((v) => Date.parse(v));
    if (ends.length === 0) continue;
    const e = Math.max(...ends) + RENEWAL_LEEWAY_MS;
    if (end === null || e > end) end = e;
  }
  if (end !== null && end > now.getTime()) {
    return { plan: "pro", expiresAt: new Date(end) };
  }
  return { plan: "free", expiresAt: null };
}

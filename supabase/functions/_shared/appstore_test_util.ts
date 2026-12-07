// Test helpers for App Store signed data: a local three certificate chain shaped like Apple's (P-384
// root and intermediate, P-256 leaf, Apple's OIDs), a JWS signer, and an in-memory stand-in for the two
// SQL functions of migration 20261206000001 (same rules, for handler tests without the local stack).
import * as x509 from "npm:@peculiar/x509@1.14.3";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { entitlementFrom, type PurchaseRow } from "./appstore.ts";

const P384 = { name: "ECDSA", namedCurve: "P-384", hash: "SHA-384" };
const P256 = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const NULL_VALUE = new Uint8Array([5, 0]);
export const LEAF_OID = "1.2.840.113635.100.6.11.1";
export const INTERMEDIATE_OID = "1.2.840.113635.100.6.2.1";

export interface TestChain {
  rootDer: Uint8Array<ArrayBuffer>;
  /** x5c: leaf, intermediate, root (standard base64 DER). */
  x5c: string[];
  leafKey: CryptoKey;
}

const b64 = (bytes: ArrayBuffer | Uint8Array) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes)));
export const b64url = (bytes: ArrayBuffer | Uint8Array) =>
  b64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const b64urlJson = (v: unknown) =>
  b64url(new TextEncoder().encode(JSON.stringify(v)));

export interface ChainOptions {
  leafOid?: boolean;
  intermediateOid?: boolean;
  leafNotAfter?: Date;
}

/** A fresh chain: root (self-signed CA), intermediate (CA, OID), leaf (OID, P-256). */
export async function makeChain(o: ChainOptions = {}): Promise<TestChain> {
  const from = new Date("2020-01-01T00:00:00Z");
  const to = new Date("2040-01-01T00:00:00Z");
  const rk = await crypto.subtle.generateKey(P384, true, ["sign", "verify"]);
  const root = await x509.X509CertificateGenerator.createSelfSigned({
    serialNumber: "01",
    name: "CN=Test Root CA, O=Test",
    notBefore: from,
    notAfter: to,
    keys: rk,
    signingAlgorithm: P384,
    extensions: [new x509.BasicConstraintsExtension(true, undefined, true)],
  });
  const ik = await crypto.subtle.generateKey(P384, true, ["sign", "verify"]);
  const intermediate = await x509.X509CertificateGenerator.create({
    serialNumber: "02",
    subject: "CN=Test Intermediate, O=Test",
    issuer: root.subject,
    notBefore: from,
    notAfter: to,
    publicKey: ik.publicKey,
    signingKey: rk.privateKey,
    signingAlgorithm: P384,
    extensions: [
      new x509.BasicConstraintsExtension(true, 0, true),
      ...(o.intermediateOid === false
        ? []
        : [new x509.Extension(INTERMEDIATE_OID, false, NULL_VALUE)]),
    ],
  });
  const lk = await crypto.subtle.generateKey(P256, true, ["sign", "verify"]);
  const leaf = await x509.X509CertificateGenerator.create({
    serialNumber: "03",
    subject: "CN=Test Leaf, O=Test",
    issuer: intermediate.subject,
    notBefore: from,
    notAfter: o.leafNotAfter ?? to,
    publicKey: lk.publicKey,
    signingKey: ik.privateKey,
    signingAlgorithm: P384,
    extensions: o.leafOid === false
      ? []
      : [new x509.Extension(LEAF_OID, false, NULL_VALUE)],
  });
  return {
    rootDer: new Uint8Array(root.rawData),
    x5c: [leaf, intermediate, root].map((c) => b64(c.rawData)),
    leafKey: lk.privateKey,
  };
}

/** Signs `payload` as an App Store JWS with the chain's leaf. `header` overrides header fields. */
export async function signJws(
  chain: TestChain,
  payload: Record<string, unknown>,
  header: Record<string, unknown> = {},
): Promise<string> {
  const h = b64urlJson({ alg: "ES256", x5c: chain.x5c, ...header });
  const p = b64urlJson(payload);
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    chain.leafKey,
    new TextEncoder().encode(`${h}.${p}`),
  );
  return `${h}.${p}.${b64url(sig)}`;
}

export const DAY = 24 * 60 * 60 * 1000;

/** A transaction payload with sensible defaults (an active monthly subscription in Sandbox). */
export function txPayload(
  over: Record<string, unknown> = {},
): Record<string, unknown> {
  const now = Date.now();
  return {
    transactionId: "2000000111111111",
    originalTransactionId: "2000000100000001",
    bundleId: "me.somalabs.flight",
    productId: "me.somalabs.flight.pro.monthly",
    type: "Auto-Renewable Subscription",
    purchaseDate: now - DAY,
    originalPurchaseDate: now - DAY,
    expiresDate: now + 29 * DAY,
    environment: "Sandbox",
    inAppOwnershipType: "PURCHASED",
    signedDate: now,
    ...over,
  };
}

interface Row extends PurchaseRow {
  original_transaction_id: string;
  user_id: string;
  last_purchase_at: string | null;
}

/**
 * In-memory db with rpc() for check_rate, record_app_store_transaction and apply_app_store_entitlement,
 * following the SQL. `rows` and `profiles` are open for assertions; `deleted` marks deleted accounts.
 */
export function fakeStoreDb() {
  const rows = new Map<string, Row>();
  const profiles = new Map<
    string,
    { plan: "free" | "pro"; plan_expires_at: string | null }
  >();
  const deleted = new Set<string>();
  const calls: string[] = [];
  // deno-lint-ignore no-explicit-any
  const rpc = (name: string, a: any) => {
    calls.push(name);
    if (name === "check_rate") {
      return Promise.resolve({ data: true, error: null });
    }
    if (name === "record_app_store_transaction") {
      const r = rows.get(a.p_original);
      if (!r) {
        if (a.p_user === null) {
          return Promise.resolve({
            data: [{ status: "unknown", owner: null }],
            error: null,
          });
        }
        rows.set(a.p_original, {
          original_transaction_id: a.p_original,
          user_id: a.p_user,
          product_id: a.p_product,
          expires_at: a.p_expires_at,
          grace_expires_at: a.p_set_grace ? a.p_grace_expires_at : null,
          revoked_at: a.p_revoked_at,
          last_purchase_at: a.p_purchased_at,
        });
        return Promise.resolve({
          data: [{ status: "ok", owner: a.p_user }],
          error: null,
        });
      }
      if (a.p_user !== null && r.user_id !== a.p_user) {
        if (!deleted.has(r.user_id)) {
          return Promise.resolve({
            data: [{ status: "owned_elsewhere", owner: r.user_id }],
            error: null,
          });
        }
        r.user_id = a.p_user;
      }
      if (
        r.last_purchase_at === null ||
        Date.parse(a.p_purchased_at) >= Date.parse(r.last_purchase_at)
      ) {
        r.product_id = a.p_product;
        r.expires_at = a.p_expires_at;
        r.revoked_at = a.p_revoked_at;
        r.last_purchase_at = a.p_purchased_at;
      }
      if (a.p_set_grace) r.grace_expires_at = a.p_grace_expires_at;
      return Promise.resolve({
        data: [{ status: "ok", owner: r.user_id }],
        error: null,
      });
    }
    if (name === "apply_app_store_entitlement") {
      const mine = [...rows.values()].filter((r) => r.user_id === a.p_user);
      const current = profiles.get(a.p_user) ??
        { plan: "free" as const, plan_expires_at: null };
      if (mine.length === 0) {
        return Promise.resolve({ data: [current], error: null });
      }
      const e = entitlementFrom(mine, new Date());
      const next = {
        plan: e.plan,
        plan_expires_at: e.expiresAt?.toISOString() ?? null,
      };
      profiles.set(a.p_user, next);
      return Promise.resolve({ data: [next], error: null });
    }
    return Promise.resolve({
      data: null,
      error: { message: `unexpected rpc ${name}` },
    });
  };
  return {
    db: { rpc } as unknown as SupabaseClient,
    rows,
    profiles,
    deleted,
    calls,
  };
}

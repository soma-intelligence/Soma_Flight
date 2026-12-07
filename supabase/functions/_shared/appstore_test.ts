import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import {
  AppStoreError,
  entitlementFrom,
  parseRenewalInfo,
  parseTransaction,
  PRO_ANNUAL,
  PRO_LIFETIME,
  PRO_MONTHLY,
  type PurchaseRow,
  RENEWAL_LEEWAY_MS,
  verifyAppleJws,
} from "./appstore.ts";
import { APPLE_ROOT_CA_G3, APPLE_ROOT_CA_G3_SHA256 } from "./appstore_root.ts";
import {
  b64url,
  DAY,
  makeChain,
  signJws,
  txPayload,
} from "./appstore_test_util.ts";

const BUNDLE = "me.somalabs.flight";
const chain = await makeChain();

async function rejects(jws: string, reason: string, root = chain.rootDer) {
  const e = await assertRejects(
    () => verifyAppleJws(jws, root),
    AppStoreError,
  );
  assertEquals(e.reason, reason);
}

Deno.test("the embedded Apple Root CA - G3 has Apple's published fingerprint", async () => {
  const hash = new Uint8Array(
    await crypto.subtle.digest("SHA-256", APPLE_ROOT_CA_G3),
  );
  const hex = [...hash].map((b) => b.toString(16).padStart(2, "0")).join("");
  assertEquals(hex, APPLE_ROOT_CA_G3_SHA256);
});

Deno.test("a JWS signed by a chain under the trusted root verifies", async () => {
  const p = txPayload();
  const got = await verifyAppleJws(await signJws(chain, p), chain.rootDer);
  assertEquals(got.originalTransactionId, p.originalTransactionId);
});

Deno.test("garbage and malformed JWS are rejected", async () => {
  await rejects("garbage", "malformed");
  await rejects("a.b", "malformed");
  await rejects("a.b.c.d", "malformed");
  await rejects("@@.@@.@@", "malformed");
  await rejects(
    `${b64url(new TextEncoder().encode("[1]"))}.e30.AA`,
    "malformed",
  );
  await rejects("x".repeat(20_000), "malformed");
});

Deno.test("a JWS with another alg is rejected", async () => {
  await rejects(
    await signJws(chain, txPayload(), { alg: "HS256" }),
    "wrong_alg",
  );
  await rejects(
    await signJws(chain, txPayload(), { alg: "none" }),
    "wrong_alg",
  );
});

Deno.test("a JWS without a three certificate x5c is rejected", async () => {
  await rejects(
    await signJws(chain, txPayload(), { x5c: undefined }),
    "bad_x5c",
  );
  await rejects(
    await signJws(chain, txPayload(), { x5c: chain.x5c.slice(0, 2) }),
    "bad_x5c",
  );
  await rejects(
    await signJws(chain, txPayload(), { x5c: ["AAAA", "AAAA", chain.x5c[2]] }),
    "bad_x5c",
  );
});

Deno.test("a self-signed chain is rejected against Apple's root", async () => {
  // A valid chain made by anyone else: everything checks out except the root.
  await rejects(
    await signJws(chain, txPayload()),
    "untrusted_root",
    APPLE_ROOT_CA_G3,
  );
  // Another local chain presented with our root bytes in x5c[2]: its intermediate does not chain to it.
  const other = await makeChain();
  await rejects(
    await signJws(other, txPayload(), {
      x5c: [other.x5c[0], other.x5c[1], chain.x5c[2]],
    }),
    "broken_chain",
  );
});

Deno.test("a chain missing Apple's OIDs is rejected", async () => {
  const noLeaf = await makeChain({ leafOid: false });
  await rejects(
    await signJws(noLeaf, txPayload()),
    "missing_oid",
    noLeaf.rootDer,
  );
  const noInter = await makeChain({ intermediateOid: false });
  await rejects(
    await signJws(noInter, txPayload()),
    "missing_oid",
    noInter.rootDer,
  );
});

Deno.test("certificates are checked at signedDate", async () => {
  const short = await makeChain({
    leafNotAfter: new Date("2025-01-01T00:00:00Z"),
  });
  // Signed while the leaf was valid: still fine today.
  const old = txPayload({ signedDate: Date.parse("2024-06-01T00:00:00Z") });
  await verifyAppleJws(await signJws(short, old), short.rootDer);
  // Signed after the leaf expired.
  await rejects(
    await signJws(short, txPayload()),
    "cert_expired",
    short.rootDer,
  );
  await rejects(
    await signJws(chain, txPayload({ signedDate: undefined })),
    "no_signed_date",
  );
});

Deno.test("a tampered payload or signature is rejected", async () => {
  const jws = await signJws(chain, txPayload());
  const [h, , s] = jws.split(".");
  const forged = b64url(
    new TextEncoder().encode(
      JSON.stringify(txPayload({ productId: PRO_LIFETIME })),
    ),
  );
  await rejects(`${h}.${forged}.${s}`, "bad_signature");
  await rejects(`${h}.${jws.split(".")[1]}.${s.slice(0, 20)}`, "bad_signature");
  // Signed by another leaf key, presented with this chain's certificates.
  const other = await makeChain();
  const byOther = await signJws({ ...other, x5c: chain.x5c }, txPayload());
  await rejects(byOther, "bad_signature");
});

Deno.test("parseTransaction maps an active subscription", () => {
  const p = txPayload();
  const t = parseTransaction(p, BUNDLE);
  assertEquals(t.productId, PRO_MONTHLY);
  assertEquals(t.environment, "Sandbox");
  assertEquals(t.expiresAt?.getTime(), p.expiresDate);
  assertEquals(t.purchasedAt.getTime(), p.purchaseDate);
  assertEquals(t.revokedAt, null);
  assertEquals(t.isUpgraded, false);
});

Deno.test("parseTransaction keeps expired and revoked transactions with their dates", () => {
  const expired = parseTransaction(
    txPayload({ productId: PRO_ANNUAL, expiresDate: Date.now() - DAY }),
    BUNDLE,
  );
  assertEquals(expired.expiresAt!.getTime() < Date.now(), true);
  const at = Date.now() - 1000;
  const revoked = parseTransaction(
    txPayload({
      revocationDate: at,
      revocationReason: 0,
      environment: "Production",
    }),
    BUNDLE,
  );
  assertEquals(revoked.revokedAt?.getTime(), at);
  assertEquals(revoked.environment, "Production");
});

Deno.test("parseTransaction maps the lifetime purchase with no expiry", () => {
  const t = parseTransaction(
    txPayload({
      productId: PRO_LIFETIME,
      type: "Non-Consumable",
      expiresDate: undefined,
    }),
    BUNDLE,
  );
  assertEquals(t.expiresAt, null);
});

Deno.test("parseTransaction refuses another app, product, environment or a bad shape", () => {
  const cases: [Record<string, unknown>, string][] = [
    [{ bundleId: "me.somalabs.other" }, "wrong_bundle"],
    [{ bundleId: undefined }, "wrong_bundle"],
    [{ productId: "me.somalabs.flight.coins" }, "unknown_product"],
    [{ environment: "Xcode" }, "wrong_environment"],
    [{ environment: "LocalTesting" }, "wrong_environment"],
    [{ environment: undefined }, "wrong_environment"],
    [{ originalTransactionId: "" }, "bad_ids"],
    [{ originalTransactionId: 12 }, "bad_ids"],
    [{ transactionId: "a b" }, "bad_ids"],
    [{ purchaseDate: "yesterday" }, "no_purchase_date"],
    [{ type: "Non-Consumable" }, "wrong_type"],
    [{ productId: PRO_LIFETIME }, "wrong_type"],
    [{ expiresDate: undefined }, "no_expires_date"],
  ];
  for (const [over, reason] of cases) {
    const e = assertThrows(
      () => parseTransaction(txPayload(over), BUNDLE),
      AppStoreError,
    );
    assertEquals(e.reason, reason, JSON.stringify(over));
  }
});

Deno.test("parseRenewalInfo reads the grace end and checks the line", () => {
  const g = Date.now() + 3 * DAY;
  assertEquals(
    parseRenewalInfo(
      { originalTransactionId: "1", gracePeriodExpiresDate: g },
      "1",
    ).graceExpiresAt?.getTime(),
    g,
  );
  assertEquals(
    parseRenewalInfo({ originalTransactionId: "1" }, "1").graceExpiresAt,
    null,
  );
  assertThrows(
    () => parseRenewalInfo({ originalTransactionId: "2" }, "1"),
    AppStoreError,
  );
});

const now = new Date("2026-12-06T12:00:00Z");
const iso = (ms: number) => new Date(now.getTime() + ms).toISOString();
const sub = (over: Partial<PurchaseRow> = {}): PurchaseRow => ({
  product_id: PRO_MONTHLY,
  expires_at: iso(10 * DAY),
  grace_expires_at: null,
  revoked_at: null,
  ...over,
});

Deno.test("entitlementFrom: no purchases is free", () => {
  assertEquals(entitlementFrom([], now), { plan: "free", expiresAt: null });
});

Deno.test("entitlementFrom: lifetime is Pro with no end", () => {
  assertEquals(
    entitlementFrom(
      [sub({ expires_at: iso(-DAY) }), {
        ...sub(),
        product_id: PRO_LIFETIME,
        expires_at: null,
      }],
      now,
    ),
    { plan: "pro", expiresAt: null },
  );
});

Deno.test("entitlementFrom: an active subscription is Pro until its end plus the leeway", () => {
  assertEquals(entitlementFrom([sub()], now), {
    plan: "pro",
    expiresAt: new Date(now.getTime() + 10 * DAY + RENEWAL_LEEWAY_MS),
  });
  // Two lines: the latest end wins.
  const e = entitlementFrom([
    sub(),
    sub({ product_id: PRO_ANNUAL, expires_at: iso(300 * DAY) }),
  ], now);
  assertEquals(
    e.expiresAt?.getTime(),
    now.getTime() + 300 * DAY + RENEWAL_LEEWAY_MS,
  );
});

Deno.test("entitlementFrom: an expired subscription is free, inside the leeway still Pro", () => {
  assertEquals(
    entitlementFrom([sub({ expires_at: iso(-DAY) })], now).plan,
    "free",
  );
  assertEquals(
    entitlementFrom([sub({ expires_at: iso(-RENEWAL_LEEWAY_MS / 2) })], now)
      .plan,
    "pro",
  );
  assertEquals(
    entitlementFrom([sub({ expires_at: iso(-RENEWAL_LEEWAY_MS) })], now).plan,
    "free",
  );
});

Deno.test("entitlementFrom: revoked purchases count for nothing", () => {
  assertEquals(
    entitlementFrom([
      sub({ revoked_at: iso(-1000) }),
      {
        ...sub(),
        product_id: PRO_LIFETIME,
        expires_at: null,
        revoked_at: iso(-1000),
      },
    ], now),
    { plan: "free", expiresAt: null },
  );
});

Deno.test("entitlementFrom: billing grace extends an expired subscription", () => {
  const e = entitlementFrom(
    [sub({ expires_at: iso(-2 * DAY), grace_expires_at: iso(4 * DAY) })],
    now,
  );
  assertEquals(e, {
    plan: "pro",
    expiresAt: new Date(now.getTime() + 4 * DAY + RENEWAL_LEEWAY_MS),
  });
  assertEquals(
    entitlementFrom(
      [sub({ expires_at: iso(-20 * DAY), grace_expires_at: iso(-4 * DAY) })],
      now,
    ).plan,
    "free",
  );
});

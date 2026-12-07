// Runs without the local stack: the database is fakeStoreDb, which follows the SQL functions.
import { assertEquals } from "jsr:@std/assert@1";
import { fakeVerifier } from "../_shared/test_util.ts";
import { PRO_LIFETIME, RENEWAL_LEEWAY_MS } from "../_shared/appstore.ts";
import {
  DAY,
  fakeStoreDb,
  makeChain,
  signJws,
  txPayload,
} from "../_shared/appstore_test_util.ts";
import { handler, MAX_TRANSACTIONS } from "./handler.ts";

const chain = await makeChain();
const BUNDLE = "me.somalabs.flight";

function setup() {
  const store = fakeStoreDb();
  const post = async (user: string | null, body: unknown, method = "POST") => {
    const res = await handler(
      new Request("http://localhost/appstore-sync", {
        method,
        headers: user ? { authorization: `Bearer ${user}` } : {},
        body: method === "GET" ? undefined : JSON.stringify(body),
      }),
      {
        db: store.db,
        verifier: fakeVerifier,
        trustedRoot: chain.rootDer,
        bundleId: BUNDLE,
      },
    );
    return { status: res.status, body: await res.json() };
  };
  return { store, post };
}

const sign = (over: Record<string, unknown> = {}) =>
  signJws(chain, txPayload(over));

Deno.test("appstore-sync needs a user and POST", async () => {
  const { post } = setup();
  assertEquals((await post(null, { signedTransactions: [] })).status, 401);
  assertEquals((await post("bad", { signedTransactions: [] })).status, 401);
  assertEquals((await post("u1", {}, "GET")).status, 405);
});

Deno.test("appstore-sync validates the body", async () => {
  const { post, store } = setup();
  for (
    const b of [
      {},
      { signedTransactions: "x" },
      { signedTransactions: [1] },
      { signedTransactions: Array(MAX_TRANSACTIONS + 1).fill("a.b.c") },
    ]
  ) {
    const r = await post("u1", b);
    assertEquals(r.status, 400, JSON.stringify(b).slice(0, 80));
    assertEquals(r.body.error.code, "invalid_request");
  }
  assertEquals(store.rows.size, 0);
});

Deno.test("appstore-sync records an active subscription and answers Pro", async () => {
  const { post, store } = setup();
  const p = txPayload();
  const r = await post("u1", { signedTransactions: [await signJws(chain, p)] });
  assertEquals(r.status, 200);
  assertEquals(r.body.plan, "pro");
  assertEquals(
    r.body.expiresAt,
    new Date((p.expiresDate as number) + RENEWAL_LEEWAY_MS).toISOString(),
  );
  assertEquals(
    store.rows.get(p.originalTransactionId as string)?.user_id,
    "u1",
  );
  assertEquals(store.calls[0], "check_rate");
});

Deno.test("appstore-sync: lifetime is Pro with no end", async () => {
  const { post } = setup();
  const r = await post("u1", {
    signedTransactions: [
      await sign({
        productId: PRO_LIFETIME,
        type: "Non-Consumable",
        expiresDate: undefined,
        originalTransactionId: "9",
      }),
    ],
  });
  assertEquals(r.body, { plan: "pro", expiresAt: null });
});

Deno.test("appstore-sync: expired and revoked purchases give free", async () => {
  const { post } = setup();
  const r = await post("u1", {
    signedTransactions: [
      await sign({ originalTransactionId: "1", expiresDate: Date.now() - DAY }),
      await sign({
        originalTransactionId: "2",
        revocationDate: Date.now() - 1000,
      }),
    ],
  });
  assertEquals(r.body, { plan: "free", expiresAt: null });
});

Deno.test("appstore-sync: an empty list recomputes from what is stored", async () => {
  const { post, store } = setup();
  await post("u1", { signedTransactions: [await sign()] });
  const r = await post("u1", { signedTransactions: [] });
  assertEquals(r.body.plan, "pro");
  // A user with no purchase keeps the plan they have (Pro granted by hand).
  store.profiles.set("u2", { plan: "pro", plan_expires_at: null });
  assertEquals((await post("u2", { signedTransactions: [] })).body, {
    plan: "pro",
    expiresAt: null,
  });
});

Deno.test("appstore-sync: one invalid transaction fails the request and writes nothing", async () => {
  const { post, store } = setup();
  const other = await makeChain();
  const cases = [
    "garbage",
    await signJws(other, txPayload()), // self-signed chain, not the trusted root
    await sign({ bundleId: "me.somalabs.other" }),
    await sign({ productId: "me.somalabs.flight.coins" }),
    await sign({ environment: "Xcode" }),
  ];
  for (const bad of cases) {
    const r = await post("u1", { signedTransactions: [await sign(), bad] });
    assertEquals(r.status, 400);
    assertEquals(r.body.error.code, "invalid_transaction");
  }
  assertEquals(store.rows.size, 0);
});

Deno.test("appstore-sync: a purchase owned by another account is not taken", async () => {
  const { post, store } = setup();
  const jws = await sign();
  assertEquals((await post("u1", { signedTransactions: [jws] })).status, 200);
  const r = await post("u2", { signedTransactions: [jws] });
  assertEquals(r.status, 409);
  assertEquals(r.body.error.code, "purchase_owned_elsewhere");
  assertEquals(store.rows.get("2000000100000001")?.user_id, "u1");
  assertEquals(store.profiles.get("u2"), undefined);
  // Once u1's account is deleted, the purchase moves.
  store.deleted.add("u1");
  const moved = await post("u2", { signedTransactions: [jws] });
  assertEquals(moved.status, 200);
  assertEquals(moved.body.plan, "pro");
  assertEquals(store.rows.get("2000000100000001")?.user_id, "u2");
});

Deno.test("appstore-sync: an older transaction does not roll a renewal back", async () => {
  const { post, store } = setup();
  const now = Date.now();
  await post("u1", {
    signedTransactions: [
      await sign({
        transactionId: "20",
        purchaseDate: now - DAY,
        expiresDate: now + 29 * DAY,
      }),
    ],
  });
  const r = await post("u1", {
    signedTransactions: [
      await sign({
        transactionId: "10",
        purchaseDate: now - 31 * DAY,
        expiresDate: now - DAY,
      }),
    ],
  });
  assertEquals(r.body.plan, "pro");
  assertEquals(
    store.rows.get("2000000100000001")?.expires_at,
    new Date(now + 29 * DAY).toISOString(),
  );
});

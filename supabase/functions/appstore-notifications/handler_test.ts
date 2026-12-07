// Runs without the local stack: the database is fakeStoreDb, which follows the SQL functions.
import { assertEquals } from "jsr:@std/assert@1";
import { RENEWAL_LEEWAY_MS } from "../_shared/appstore.ts";
import {
  DAY,
  fakeStoreDb,
  makeChain,
  signJws,
  txPayload,
} from "../_shared/appstore_test_util.ts";
import { handler } from "./handler.ts";

const chain = await makeChain();
const BUNDLE = "me.somalabs.flight";
const ORIGINAL = "2000000100000001";

function setup() {
  const store = fakeStoreDb();
  const send = async (body: unknown, method = "POST") => {
    const res = await handler(
      new Request("http://localhost/appstore-notifications", {
        method,
        body: method === "GET" ? undefined : JSON.stringify(body),
      }),
      { db: store.db, trustedRoot: chain.rootDer, bundleId: BUNDLE },
    );
    return { status: res.status, body: await res.json() };
  };
  /** A signed notification carrying a signed transaction and, when given, signed renewal info. */
  const notify = async (
    type: string,
    tx: Record<string, unknown>,
    renewal?: Record<string, unknown>,
    subtype?: string,
  ) => {
    const now = Date.now();
    const data: Record<string, unknown> = {
      bundleId: BUNDLE,
      environment: "Sandbox",
      signedTransactionInfo: await signJws(chain, txPayload(tx)),
    };
    if (renewal) {
      data.signedRenewalInfo = await signJws(chain, {
        originalTransactionId: ORIGINAL,
        signedDate: now,
        ...renewal,
      });
    }
    return send({
      signedPayload: await signJws(chain, {
        notificationType: type,
        subtype,
        notificationUUID: crypto.randomUUID(),
        version: "2.0",
        signedDate: now,
        data,
      }),
    });
  };
  /** The app's first sync: the purchase row exists for u1. */
  const seed = async (expiresDate = Date.now() + 2 * DAY) => {
    await store.db.rpc("record_app_store_transaction", {
      p_user: "u1",
      p_original: ORIGINAL,
      p_product: "me.somalabs.flight.pro.monthly",
      p_environment: "Sandbox",
      p_transaction: "1",
      p_purchased_at: new Date(Date.now() - 28 * DAY).toISOString(),
      p_expires_at: new Date(expiresDate).toISOString(),
      p_revoked_at: null,
      p_set_grace: false,
      p_grace_expires_at: null,
    });
    store.profiles.set("u1", {
      plan: "pro",
      plan_expires_at: new Date(expiresDate + RENEWAL_LEEWAY_MS).toISOString(),
    });
  };
  return { store, send, notify, seed };
}

Deno.test("appstore-notifications refuses a bad signature or body with 400", async () => {
  const { send } = setup();
  const other = await makeChain();
  const bodies = [
    { signedPayload: "garbage" },
    {
      signedPayload: await signJws(other, {
        notificationType: "TEST",
        signedDate: Date.now(),
      }),
    },
    {},
    { signedPayload: 3 },
  ];
  for (const b of bodies) assertEquals((await send(b)).status, 400);
  assertEquals((await send({}, "GET")).status, 405);
});

Deno.test("appstore-notifications answers 200 to TEST, another bundle and an unknown purchase", async () => {
  const { send, notify, store } = setup();
  const test = await send({
    signedPayload: await signJws(chain, {
      notificationType: "TEST",
      signedDate: Date.now(),
      data: { bundleId: BUNDLE, environment: "Sandbox" },
    }),
  });
  assertEquals(test.status, 200);
  const otherApp = await send({
    signedPayload: await signJws(chain, {
      notificationType: "DID_RENEW",
      signedDate: Date.now(),
      data: { bundleId: "me.somalabs.other", environment: "Production" },
    }),
  });
  assertEquals(otherApp.status, 200);
  const unknown = await notify("SUBSCRIBED", {});
  assertEquals(unknown.status, 200);
  assertEquals(store.rows.size, 0);
});

Deno.test("appstore-notifications: DID_RENEW extends Pro", async () => {
  const { notify, seed, store } = setup();
  await seed();
  const next = Date.now() + 32 * DAY;
  const r = await notify(
    "DID_RENEW",
    { transactionId: "2", expiresDate: next },
    {},
  );
  assertEquals(r.status, 200);
  assertEquals(store.profiles.get("u1"), {
    plan: "pro",
    plan_expires_at: new Date(next + RENEWAL_LEEWAY_MS).toISOString(),
  });
});

Deno.test("appstore-notifications: grace period keeps Pro, EXPIRED ends it", async () => {
  const { notify, seed, store } = setup();
  const ended = Date.now() - 2 * DAY;
  await seed(ended);
  const graceEnd = Date.now() + 4 * DAY;
  await notify(
    "DID_FAIL_TO_RENEW",
    {
      transactionId: "1",
      purchaseDate: Date.now() - 28 * DAY,
      expiresDate: ended,
    },
    { gracePeriodExpiresDate: graceEnd, isInBillingRetryPeriod: true },
    "GRACE_PERIOD",
  );
  assertEquals(store.profiles.get("u1"), {
    plan: "pro",
    plan_expires_at: new Date(graceEnd + RENEWAL_LEEWAY_MS).toISOString(),
  });
  await notify(
    "EXPIRED",
    {
      transactionId: "1",
      purchaseDate: Date.now() - 28 * DAY,
      expiresDate: ended,
    },
    { gracePeriodExpiresDate: graceEnd },
    "BILLING_RETRY",
  );
  assertEquals(store.profiles.get("u1"), {
    plan: "free",
    plan_expires_at: null,
  });
});

Deno.test("appstore-notifications: REFUND revokes, REFUND_REVERSED restores", async () => {
  const { notify, seed, store } = setup();
  await seed();
  const purchaseDate = Date.now() - 28 * DAY;
  // No revocationDate in the transaction: the notification's signedDate stands in.
  await notify("REFUND", {
    transactionId: "1",
    purchaseDate,
    expiresDate: Date.now() + 2 * DAY,
  });
  assertEquals(store.profiles.get("u1")?.plan, "free");
  assertEquals(store.rows.get(ORIGINAL)?.revoked_at !== null, true);
  await notify("REFUND_REVERSED", {
    transactionId: "1",
    purchaseDate,
    expiresDate: Date.now() + 2 * DAY,
  });
  assertEquals(store.profiles.get("u1")?.plan, "pro");
});

Deno.test("appstore-notifications: a tampered inner transaction changes nothing", async () => {
  const { send, seed, store } = setup();
  await seed();
  const other = await makeChain();
  const r = await send({
    signedPayload: await signJws(chain, {
      notificationType: "REFUND",
      signedDate: Date.now(),
      data: {
        bundleId: BUNDLE,
        environment: "Sandbox",
        signedTransactionInfo: await signJws(
          other,
          txPayload({ revocationDate: Date.now() }),
        ),
      },
    }),
  });
  assertEquals(r.status, 200);
  assertEquals(store.rows.get(ORIGINAL)?.revoked_at, null);
  assertEquals(store.profiles.get("u1")?.plan, "pro");
});

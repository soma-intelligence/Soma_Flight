import { assertEquals } from "jsr:@std/assert@1";
import { afterAnswer } from "./background.ts";

const host = globalThis as { EdgeRuntime?: unknown };

Deno.test("without the edge runtime the work is awaited", async () => {
  let done = false;
  await afterAnswer((async () => {
    await new Promise((r) => setTimeout(r, 5));
    done = true;
  })());
  assertEquals(done, true);
});

Deno.test("in the edge runtime the answer does not wait for the work", async () => {
  const kept: Promise<unknown>[] = [];
  host.EdgeRuntime = { waitUntil: (p: Promise<unknown>) => kept.push(p) };
  try {
    let done = false;
    await afterAnswer((async () => {
      await new Promise((r) => setTimeout(r, 5));
      done = true;
    })());
    assertEquals(done, false);
    assertEquals(kept.length, 1);
    await kept[0];
    assertEquals(done, true);
  } finally {
    delete host.EdgeRuntime;
  }
});

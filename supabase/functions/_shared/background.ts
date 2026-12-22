/** What the hosted edge runtime adds to Deno; absent in tests and in a plain `deno run`. */
type EdgeRuntime = { waitUntil?: (work: Promise<unknown>) => void };

/**
 * Lets the answer go out before `work` is done, where the runtime keeps the isolate alive for it. Elsewhere
 * (tests) it is awaited. For bookkeeping that never throws and that the caller does not read back.
 */
export async function afterAnswer(work: Promise<void>): Promise<void> {
  const runtime = (globalThis as { EdgeRuntime?: EdgeRuntime }).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(work);
  else await work;
}

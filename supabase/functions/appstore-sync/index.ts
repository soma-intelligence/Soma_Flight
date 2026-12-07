import { serviceClient } from "../_shared/auth.ts";
import { DEFAULT_BUNDLE_ID } from "../_shared/appstore.ts";
import { APPLE_ROOT_CA_G3 } from "../_shared/appstore_root.ts";
import { handler } from "./handler.ts";

const db = serviceClient();
Deno.serve((req) =>
  handler(req, {
    db,
    trustedRoot: APPLE_ROOT_CA_G3,
    bundleId: Deno.env.get("APPSTORE_BUNDLE_ID") || DEFAULT_BUNDLE_ID,
  })
);

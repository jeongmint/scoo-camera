// letter-photo-sweep: deletes letter photos that no letter or report refers to any more (older than a day).
// Called only by the database (sweep_letter_photos → pg_net, every day) with the shared secret in `x-cleanup-secret`.
// Storage rows cannot be deleted from SQL, so this removes the files through the Storage API.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const BATCH = 500;
// At most this many batches a run; anything left goes the next day.
const ROUNDS = 20;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const { data: secret } = await admin.rpc("cleanup_hook_secret");
  if (!secret || req.headers.get("x-cleanup-secret") !== secret) return json({ error: "forbidden" }, 403);

  let removed = 0;
  for (let round = 0; round < ROUNDS; round++) {
    const { data: names, error } = await admin.rpc("stale_letter_photos", { p_limit: BATCH });
    if (error) {
      console.error("stale_letter_photos", error.message);
      return json({ removed, error: "list failed" }, 500);
    }
    const list = (names ?? []) as string[];
    if (list.length === 0) break;
    const { data: gone, error: removeError } = await admin.storage.from("letters").remove(list);
    if (removeError) {
      console.error("remove", removeError.message);
      return json({ removed, error: "remove failed" }, 500);
    }
    removed += gone?.length ?? 0;
    // Nothing went (already gone, or refused): stop rather than ask for the same names again.
    if (!gone?.length || list.length < BATCH) break;
  }
  return json({ removed });
});

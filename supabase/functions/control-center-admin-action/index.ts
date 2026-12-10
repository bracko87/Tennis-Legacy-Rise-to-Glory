
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const CONTROL_CENTER_URL = "https://ucfnpprswwdsirvwoqzk.supabase.co";
const CONTROL_CENTER_KEY = "sb_publishable_17eBemosNQxGt21vnFX1EA_TTSwq-QU";
const ALLOWED = new Set(["aleksandarlevnajic@gmail.com","levnajic.aleksandar@gmail.com"]);

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
      "access-control-allow-origin": "*",
      "access-control-allow-headers": "authorization,content-type,x-control-center-token",
      "access-control-allow-methods": "POST,OPTIONS",
    },
  });
}

function decodePayload(token: string): Record<string, unknown> {
  try {
    const part = token.split(".")[1] ?? "";
    const normalized = part.replace(/-/g, "+").replace(/_/g, "/");
    const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
    return JSON.parse(atob(padded));
  } catch {
    return {};
  }
}


function hasStrongAuth(claims: Record<string, unknown>) {
  if (String(claims.aal ?? "") === "aal2") return true;
  const amr = claims.amr;
  if (!Array.isArray(amr)) return false;
  return amr.some((entry) => {
    if (typeof entry === "string") {
      return ["passkey","webauthn","mfa/webauthn"].includes(entry);
    }
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) return false;
    const method = String((entry as Record<string, unknown>).method ?? "");
    return ["passkey","webauthn","mfa/webauthn"].includes(method);
  });
}

async function validateControlCenterToken(token: string) {
  if (!token) return null;
  const response = await fetch(CONTROL_CENTER_URL + "/auth/v1/user", {
    headers: { apikey: CONTROL_CENTER_KEY, Authorization: "Bearer " + token },
  });
  if (!response.ok) return null;
  const user = await response.json();
  const email = String(user?.email ?? "").trim().toLowerCase();
  const claims = decodePayload(token);
  if (!ALLOWED.has(email) || !hasStrongAuth(claims)) return null;
  return { id: String(user.id ?? ""), email };
}

function cleanUuid(value: unknown) {
  const s = String(value ?? "").trim();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(s)) {
    throw new Error("Invalid record id.");
  }
  return s;
}

function decodeBase64(value: string): Uint8Array {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let i=0;i<binary.length;i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const token = req.headers.get("x-control-center-token") ?? "";
  const identity = await validateControlCenterToken(token);
  if (!identity) return json({ error: "Control Center administrator session requires passkey or AAL2." }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) return json({ error: "Source administration service unavailable." }, 503);

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession:false, autoRefreshToken:false } });

  const { data: adminRows, error: adminError } = await admin
    .from("app_admins")
    .select("user_id,email,is_active")
    .eq("is_active", true)
    .ilike("email", identity.email)
    .limit(1);
  if (adminError || !adminRows?.length) return json({ error: "Administrator is not authorized in Tennis Legacy." }, 403);

  let actorUserId = adminRows[0].user_id as string | null;
  if (!actorUserId) {
    const { data: fallback } = await admin
      .from("app_admins")
      .select("user_id")
      .eq("is_active", true)
      .not("user_id","is",null)
      .order("email")
      .limit(1);
    actorUserId = (fallback?.[0]?.user_id as string | null) ?? null;
  }

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }
  const action = String(body.action ?? "").trim().toLowerCase();
  const payload = (body.payload && typeof body.payload === "object" && !Array.isArray(body.payload))
    ? body.payload as Record<string, unknown> : {};

  try {
    if (action === "bug.update") {
      const id = cleanUuid(payload.id);
      const status = String(payload.status ?? "").toLowerCase();
      const priority = String(payload.priority ?? "").toLowerCase();
      if (!["new","open","in_progress","resolved","closed"].includes(status)) throw new Error("Invalid bug status.");
      if (!["low","medium","high","critical"].includes(priority)) throw new Error("Invalid bug priority.");
      const { error } = await admin.from("bug_reports").update({
        status, priority, updated_at:new Date().toISOString(),
        resolved_at:["resolved","closed"].includes(status) ? new Date().toISOString() : null,
      }).eq("id",id);
      if (error) throw error;
      return json({ ok:true,id,status,priority });
    }

    if (action === "bug.resolution-info" || action === "bug.send-resolution") {
      const id = cleanUuid(payload.id);
      const sending = action === "bug.send-resolution";
      const message = sending ? String(payload.message ?? "").trim() : null;
      if (sending && (!message || message.length > 4000)) throw new Error("Message must contain 1–4000 characters.");
      const { data, error } = await admin.rpc("control_center_bug_resolution_message_v1", {
        p_report_id:id, p_actor_id:actorUserId, p_body:message,
      });
      if (error) return json({error:error.message},400);
      return json({ok:true,...data});
    }

    if (action === "bug.add-note") {
      const id = cleanUuid(payload.id);
      const note = String(payload.note ?? "").trim();
      if (!actorUserId) throw new Error("No source administrator identity is available.");
      if (!note || note.length > 4000) throw new Error("Note must contain 1–4000 characters.");
      const { error } = await admin.from("bug_report_notes").insert({ bug_report_id:id, admin_user_id:actorUserId, note });
      if (error) throw error;
      return json({ ok:true });
    }

    if (action === "bug.notes") {
      const id = cleanUuid(payload.id);
      const { data, error } = await admin.from("bug_report_notes")
        .select("id,admin_user_id,note,created_at")
        .eq("bug_report_id",id)
        .order("created_at",{ascending:true});
      if (error) throw error;
      return json({ ok:true, notes:data ?? [] });
    }

    if (action === "bug.mark-read") {
      const id = cleanUuid(payload.id);
      if (actorUserId) {
        const { error } = await admin.from("bug_report_admin_reads").upsert(
          { bug_report_id:id, admin_user_id:actorUserId, read_at:new Date().toISOString() },
          { onConflict:"bug_report_id,admin_user_id" },
        );
        if (error) throw error;
      }
      return json({ ok:true });
    }

    if (action === "bug.screenshot-url") {
      const id = cleanUuid(payload.id);
      const { data: report, error } = await admin.from("bug_reports").select("screenshot_path").eq("id",id).maybeSingle();
      if (error) throw error;
      if (!report?.screenshot_path) return json({ ok:true,url:null });
      const signed = await admin.storage.from("bug-report-screenshots").createSignedUrl(report.screenshot_path,300);
      if (signed.error) throw signed.error;
      return json({ ok:true,url:signed.data.signedUrl });
    }

    if (action === "review.moderate") {
      const id = cleanUuid(payload.id);
      const status = String(payload.status ?? "").toLowerCase();
      if (!["approved","rejected"].includes(status)) throw new Error("Invalid review status.");
      const { error } = await admin.from("player_homepage_reviews").update({
        status, reviewed_at:new Date().toISOString(), reviewed_by:actorUserId, updated_at:new Date().toISOString(),
      }).eq("id",id);
      if (error) throw error;
      return json({ ok:true,id,status });
    }

    if (action === "contact.update-status") {
      const id = cleanUuid(payload.id);
      const status = String(payload.status ?? "").toLowerCase();
      if (!["new","in_progress","resolved","closed"].includes(status)) throw new Error("Invalid contact status.");
      const { error } = await admin.from("contact_requests").update({ status }).eq("id",id);
      if (error) throw error;
      return json({ ok:true,id,status });
    }

    if (action === "avatar.reference-url" || action === "avatar.review-url") {
      const id = cleanUuid(payload.id);
      const { data: requestRow, error } = await admin.from("avatar_replacement_requests")
        .select("reference_storage_path,review_image_path")
        .eq("id",id).maybeSingle();
      if (error) throw error;
      if (!requestRow) throw new Error("Avatar request not found.");
      const isReference = action === "avatar.reference-url";
      const path = isReference ? requestRow.reference_storage_path : requestRow.review_image_path;
      if (!path) return json({ ok:true,url:null });
      const bucket = isReference ? "avatar-replacement-submissions" : "player-avatars";
      const signed = await admin.storage.from(bucket).createSignedUrl(path,300);
      if (signed.error) throw signed.error;
      return json({ ok:true,url:signed.data.signedUrl });
    }

    if (action === "avatar.update-status") {
      const id = cleanUuid(payload.id);
      const status = String(payload.status ?? "").toLowerCase();
      if (!["under_review","preparing","rejected"].includes(status)) throw new Error("Invalid avatar admin status.");
      const { error } = await admin.rpc("admin_update_avatar_replacement_status_v1", {
        p_request_id:id,
        p_status:status,
        p_public_message: String(payload.publicMessage ?? "").trim() || null,
        p_internal_note: String(payload.internalNote ?? "").trim() || null,
      });
      if (error) throw error;
      return json({ ok:true,id,status });
    }

    if (action === "avatar.set-review") {
      const id = cleanUuid(payload.id);
      const base64 = String(payload.base64 ?? "");
      const mimeType = String(payload.mimeType ?? "").toLowerCase();
      if (!["image/jpeg","image/png","image/webp"].includes(mimeType)) throw new Error("Only JPEG, PNG or WEBP is supported.");
      const bytes = decodeBase64(base64);
      if (!bytes.length || bytes.length > 8 * 1024 * 1024) throw new Error("Prepared avatar must be between 1 byte and 8 MB.");
      const { data: requestRow, error: requestError } = await admin.from("avatar_replacement_requests")
        .select("user_id,status")
        .eq("id",id).maybeSingle();
      if (requestError) throw requestError;
      if (!requestRow) throw new Error("Avatar request not found.");
      if (["completed","rejected","cancelled"].includes(requestRow.status)) throw new Error("Closed avatar request cannot be changed.");
      const ext = mimeType === "image/png" ? "png" : mimeType === "image/webp" ? "webp" : "jpg";
      const objectPath = requestRow.user_id + "/approved/" + id + "-" + Date.now() + "." + ext;
      const upload = await admin.storage.from("player-avatars").upload(objectPath,bytes,{ contentType:mimeType, upsert:false });
      if (upload.error) throw upload.error;
      const rpc = await admin.rpc("admin_set_avatar_replacement_review_v1", {
        p_request_id:id,
        p_review_image_path:objectPath,
        p_public_message:String(payload.publicMessage ?? "").trim() || null,
        p_internal_note:String(payload.internalNote ?? "").trim() || null,
      });
      if (rpc.error) {
        await admin.storage.from("player-avatars").remove([objectPath]);
        throw rpc.error;
      }
      return json({ ok:true,id,status:"ready_for_review",review_image_path:objectPath });
    }

    if (action === "avatar.mark-reference-deleted") {
      const id = cleanUuid(payload.id);
      const { error } = await admin.rpc("admin_mark_avatar_reference_deleted_v1",{ p_request_id:id });
      if (error) throw error;
      return json({ ok:true,id });
    }

    return json({ error:"Unsupported action." },400);
  } catch (error) {
    return json({ error:error instanceof Error ? error.message : String(error) },400);
  }
});

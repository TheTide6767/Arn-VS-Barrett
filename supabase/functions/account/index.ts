// Sign-up, password recovery and password changes for Arn vs Barrett. It is public on purpose: people use it before they have an account.
// Logging in goes straight to Supabase Auth, which stores the passwords.
const LIST = "https://raw.githubusercontent.com/TheTide6767/Arn-VS-Barrett/main/src/blocked-words.json";
let words: string[] | null = null;
async function blocked() {
  if (!words) { const r = await fetch(LIST); if (!r.ok) throw new Error("word list " + r.status); const w = await r.json(); if (!Array.isArray(w) || !w.length) throw new Error("word list empty"); words = w; }
  return words;
}
const BASE = Deno.env.get("SUPABASE_URL")!, KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const HEAD = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS", "Content-Type": "application/json" };
const say = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: HEAD });
const call = (path: string, body: unknown, method = "POST") => fetch(BASE + path, { method, headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: JSON.stringify(body) });
const rpc = async (fn: string, args: unknown) => { const r = await call("/rest/v1/rpc/" + fn, args); const t = await r.text(); if (!r.ok) throw new Error(fn + " " + r.status); return t ? JSON.parse(t) : null; };
const hash = async (t: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode("avb|" + t))), (b) => b.toString(16).padStart(2, "0")).join("");
const code = () => Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[b & 31]).join("");
const tidy = (c: unknown) => String(c ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
async function rude(name: string) {
  const list = await blocked(), exact = new Set(list), core = list.filter((w) => w[0] === "*").map((w) => w.slice(1));
  const n = name.toLowerCase().replace(/4/g, "a").replace(/3/g, "e").replace(/1/g, "i").replace(/0/g, "o").replace(/5/g, "s").replace(/7/g, "t"), parts = n.split(/[_-]+/).filter(Boolean), all = [...parts, parts.join("")];
  return all.some((w) => { const one = w.replace(/(.)\1+/g, "$1"); return [w, one, w.replace(/s$/, ""), w.replace(/ing$/, ""), w.replace(/er?s?$/, "")].some((v) => exact.has(v)) || core.some((b) => w.includes(b) || one.includes(b)); });
}
// Only turns away the passwords people try first, and says why
function weak(name: string, pass: string) {
  const p = pass.toLowerCase(), n = name.toLowerCase();
  if (p.includes(n) && p.split(n).join("").length < 5) return "That is too close to your username. Add another word to it.";
  if (/^(.)\1+$/.test(p) || /^(password|passw0rd|1234567890?|123456789|12345678|qwertyuiop|qwertyui|iloveyou|arnvsbarrett)[0-9!.?]{0,4}$/.test(p)) return "That is one of the first passwords people guess. Try two random words and a number.";
  return "";
}
const RESERVED = /^(tomo|owner|admin|administrator|moderator|mod|player|someone|system|server|support|you|rival|cpu|ai|claude|supabase)$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: HEAD });
  if (req.method !== "POST") return say({ error: "Use POST." }, 405);
  try {
    const text = await req.text(); if (text.length > 2000) return say({ error: "Too long." }, 400);
    const b = JSON.parse(text), name = String(b.username ?? "").trim(), pass = String(b.password ?? "");
    const ip = "ip:" + (await hash((req.headers.get("x-forwarded-for") ?? "?").split(",")[0].trim() + KEY.slice(-12))).slice(0, 24);
    // Somebody who is logged in picks a new password. Who they are comes from their login, never from what they typed
    if (b.action === "change") {
      const t = /^Bearer (.+)$/.exec(req.headers.get("authorization") ?? "")?.[1]; if (!t) return say({ error: "Please log in again." }, 401);
      const w = await fetch(BASE + "/auth/v1/user", { headers: { apikey: KEY, Authorization: "Bearer " + t } }); if (!w.ok) return say({ error: "Please log in again." }, 401);
      const me = await w.json(); if (!me?.id || !me?.email) return say({ error: "Please log in again." }, 401);
      if (pass.length < 8 || pass.length > 72) return say({ error: "Passwords need 8 to 72 characters." }, 400);
      const no = weak(String(me.email).split("@")[0], pass); if (no) return say({ error: no }, 400);
      if (!(await rpc("svc_limit", { p_key: "chg:" + me.id, p_max: 6, p_secs: 3600 }))) return say({ error: "Too many changes. Wait an hour." }, 429);
      const r = await call("/auth/v1/admin/users/" + me.id, { password: pass }, "PUT");
      if (!r.ok) { console.error("change", r.status); return say({ error: "That password can't be used. Try a different one." }, 400); }
      const c = code(); let ok = false; try { ok = await rpc("svc_new_code", { p_id: me.id, p_new: await hash(c) }); } catch (e) { console.error(String(e)); }
      return say(ok ? { ok: true, code: c } : { ok: true });
    }
    if (!/^[A-Za-z0-9][A-Za-z0-9_-]{2,11}$/.test(name)) return say({ error: "Usernames are 3 to 12 letters, numbers, - or _." }, 400);
    if (pass.length < 8 || pass.length > 72) return say({ error: "Passwords need 8 to 72 characters." }, 400);
    const why = weak(name, pass); if (why) return say({ error: why }, 400);
    if (b.action === "signup") {
      if (RESERVED.test(name) || await rude(name)) return say({ error: "Please pick a different username." }, 400);
      if (await rpc("svc_taken", { p_name: name })) return say({ error: "That username is taken." }, 409);
      if (!(await rpc("svc_limit", { p_key: "new:" + ip, p_max: 6, p_secs: 3600 })) || !(await rpc("svc_limit", { p_key: "new:all", p_max: 200, p_secs: 3600 }))) return say({ error: "Too many new accounts right now. Try again in an hour." }, 429);
      const c = code(), r = await call("/auth/v1/admin/users", { email: name.toLowerCase() + "@players.invalid", password: pass, email_confirm: true }), u = await r.json();
      if (!r.ok) { console.error("create", r.status, u?.error_code ?? u?.msg); return say({ error: r.status === 422 ? "That username or password can't be used. Try another." : "Could not make the account. Try again." }, 400); }
      try { await rpc("svc_add", { p_id: u.id, p_name: name, p_recovery: await hash(c) }); } catch (e) { console.error(String(e)); await call("/auth/v1/admin/users/" + u.id, {}, "DELETE"); return say({ error: "Could not make the account. Try again." }, 409); }
      return say({ ok: true, code: c });
    }
    if (b.action === "recover") {
      if (!(await rpc("svc_limit", { p_key: "rec:" + ip, p_max: 10, p_secs: 3600 }))) return say({ error: "Too many tries. Wait an hour." }, 429);
      const c = code(), id = await rpc("svc_recover", { p_name: name, p_old: await hash(tidy(b.code)), p_new: await hash(c) });
      if (!id) return say({ error: "That username and recovery code don't match." }, 400);
      const r = await call("/auth/v1/admin/users/" + id, { password: pass }, "PUT");
      if (!r.ok) return say({ error: "Could not change the password. Try a different one, with this new recovery code.", code: c }, 400);
      return say({ ok: true, code: c });
    }
    return say({ error: "Unknown action." }, 400);
  } catch (e) { console.error(String(e)); return say({ error: "Something went wrong. Try again." }, 500); }
});

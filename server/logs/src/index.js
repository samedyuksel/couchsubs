// SPDX-License-Identifier: AGPL-3.0-only
// CouchSubs "Günlüğü gönder" (Cloudflare Worker + R2). GitHub hesabı olmayan kullanıcı günlüğünü uygulamadan tek dokunuşla
// gönderir, karşılığında kısa bir kod alır (CS-7F3K9Q); kodu X'te ya da GitHub'da yazar, biz günlüğü kodla indiririz.
//
// POST /v1/logs       : gövde gzip'li düz metin (Content-Type: application/gzip), sıkıştırılmış en çok 5 MB. Günlük
//                       uygulamada maskelenmiştir (LogShare). Ağ başına (IPv4 adresi, IPv6'da /64) saatte en çok 5, günde
//                       en çok 40 yükleme; bütün gönderenler günde en çok 600. Dolunca 429 + retry-after. Yanıt 201 {"code"}.
// GET  /v1/logs/<kod> : yalnız `Authorization: Bearer <LOGS_ADMIN_TOKEN>` ile; gzip'li gövde aynen döner. Anahtarsız,
//                       yanlış anahtarlı ya da bilinmeyen kod 404 (uç var mı yok mu belli olmaz).
// Cron (günde bir)    : 30 günden eski günlükler ve eski IP sayaçları silinir (R2 yaşam döngüsü kuralına ek olarak).
// IP adresi saklanmaz: sayaç anahtarı ağın tuzlu SHA-256 özetinin ilk 16 karakteridir ve en geç iki günde silinir.

export const MAX_BYTES = 5 * 1024 * 1024;
/** Açılmış günlüğün sınırı: gzip bombasına karşı (gerçek günlükler birkaç MB). */
export const MAX_INFLATED = 64 * 1024 * 1024;
export const HOURLY_LIMIT = 5;
/** Ağ başına günlük sınır: operatör NAT'ında aynı adresi çok kişi paylaşır, bu yüzden tek kişinin gereksinimini epey aşar. */
export const DAILY_LIMIT = 40;
/** Bütün gönderenlerin günlük toplamı: adres değiştiren biri kovayı dolduramasın (en kötü 600 × 5 MB = 3 GB/gün). */
export const DAILY_TOTAL = 600;
export const KEEP_DAYS = 30;
/** Karışmayan harfler ve rakamlar: 0/O, 1/I/L yok. */
export const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export const CODE_LENGTH = 6;
export const CODE = /^CS-[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$/;
const TYPES = new Set(["application/gzip", "application/x-gzip"]);
const PLATFORMS = new Set(["windows", "mac", "ios", "android"]);

const json = (body, status = 200, extra = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", ...extra } });
const notFound = () => json({ error: "not_found" }, 404);

/** Rastgele kod: crypto ile, alfabe uzunluğuna göre reddederek (yanlılık yok). */
export function newCode(random = (n) => crypto.getRandomValues(new Uint8Array(n))) {
  const limit = 256 - (256 % ALPHABET.length);
  let out = "";
  while (out.length < CODE_LENGTH) {
    for (const byte of random(CODE_LENGTH * 2)) {
      if (byte >= limit) continue;
      out += ALPHABET[byte % ALPHABET.length];
      if (out.length === CODE_LENGTH) break;
    }
  }
  return `CS-${out}`;
}

/** Kullanıcının yazdığı kod: boşluk ve küçük harf tolere edilir ("cs-7f3k9q", "7F3K9Q"); geçersizse null. */
export function normalizeCode(value) {
  let t = String(value ?? "").trim().toUpperCase().replace(/\s+/g, "");
  if (!t.startsWith("CS-")) t = `CS-${t}`;
  return CODE.test(t) ? t : null;
}

export const objectKey = (code) => `logs/${code}.gz`;

/** Saat dilimi (UTC, "2026112914") ve bir sonraki saate kalan saniye. */
export function hourWindow(now) {
  const d = new Date(now);
  const hour = d.toISOString().slice(0, 13).replace(/[-T]/g, "");
  const next = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), d.getUTCHours() + 1);
  return { hour, retryAfter: Math.max(1, Math.ceil((next - now) / 1000)) };
}

/** UTC günü ("20261129") ve gün sonuna kalan saniye. */
export function dayWindow(now) {
  const d = new Date(now);
  const next = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
  return { day: d.toISOString().slice(0, 10).replace(/-/g, ""), retryAfter: Math.max(1, Math.ceil((next - now) / 1000)) };
}

/** Gönderenin ağı: IPv4'te adresin kendisi, IPv6'da /64 (evdeki her cihaz kendi /64'ünde sınırsız adres üretebilir). */
export function clientNet(ip) {
  const t = String(ip ?? "").trim().toLowerCase();
  const mapped = t.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/);
  if (mapped) return mapped[1];
  if (!t.includes(":")) return t || "unknown";
  const [head, tail] = t.split("::");
  const left = head ? head.split(":") : [];
  const right = tail ? tail.split(":") : [];
  const groups = tail === undefined ? left : [...left, ...Array(Math.max(0, 8 - left.length - right.length)).fill("0"), ...right];
  return `${groups.slice(0, 4).map((g) => g.replace(/^0+(?=.)/, "")).join(":")}::/64`;
}

/** R2 sayacı: değeri ve etag'i. */
async function counter(env, key) {
  const object = await env.LOGS.get(key);
  return { used: object ? Number(await object.text()) || 0 : 0, etag: object?.etag };
}

/** Sayacı bir artırır: "ok", sınır dolduysa "full", çakışma sürüyorsa "busy". Aynı anda gelen yüklemeler birbirinin
 *  artışını ezmesin diye yazma etag koşulludur: koşul tutmazsa R2 null döner, aynı nesneye çok sık yazılırsa hata verir;
 *  ikisinde de kısa bir aradan sonra yeniden denenir. */
async function count(env, key, limit) {
  for (let attempt = 0; attempt < 4; attempt++) {
    if (attempt) await new Promise((resolve) => setTimeout(resolve, attempt * 200 + Math.random() * 200));
    const { used, etag } = await counter(env, key);
    if (used >= limit) return "full";
    try {
      if (await env.LOGS.put(key, String(used + 1), etag ? { onlyIf: { etagMatches: etag } } : undefined)) return "ok";
    } catch {}
  }
  return "busy";
}

async function ipDigest(net, salt) {
  const data = new TextEncoder().encode(`${salt}\u001f${net}`);
  const d = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(d)].slice(0, 8).map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Gövde en çok `limit` bayt okunur; aşarsa null (büyük gövde belleğe alınmaz). */
export async function readCapped(stream, limit) {
  if (!stream) return new Uint8Array(0);
  const reader = stream.getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel().catch(() => {});
      return null;
    }
    parts.push(value);
  }
  const out = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.byteLength;
  }
  return out;
}

/** Geçerli gzip mi: sihirli baytlar ve sonuna kadar açılabiliyor mu (açılmış boyut sınırla). Açılmış boyutu ya da null döner. */
export async function inflatedSize(bytes, limit = MAX_INFLATED) {
  if (bytes.length < 18 || bytes[0] !== 0x1f || bytes[1] !== 0x8b || bytes[2] !== 8) return null;
  try {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
    const reader = stream.getReader();
    let size = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) return size;
      size += value.byteLength;
      if (size > limit) {
        await reader.cancel().catch(() => {});
        return null;
      }
    }
  } catch {
    return null;
  }
}

function isAdmin(req, env) {
  const token = env.LOGS_ADMIN_TOKEN;
  if (!token) return false;
  const given = req.headers.get("authorization") || "";
  const expected = `Bearer ${token}`;
  if (given.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < given.length; i++) diff |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

const clean = (value, max) => String(value ?? "").replace(/[^\w .()+-]/g, "").slice(0, max);

async function upload(req, env, now) {
  const type = (req.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
  if (!TYPES.has(type)) return json({ error: "unsupported_type" }, 415);
  const declared = Number(req.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > MAX_BYTES) return json({ error: "too_large", max: MAX_BYTES }, 413);

  const net = await ipDigest(clientNet(req.headers.get("cf-connecting-ip")), env.RATE_SALT || "couchsubs-logs");
  const hour = hourWindow(now);
  const today = dayWindow(now);
  const limits = [
    { key: `rate/${hour.hour}/${net}`, limit: HOURLY_LIMIT, retryAfter: hour.retryAfter },
    { key: `rate-day/${today.day}/${net}`, limit: DAILY_LIMIT, retryAfter: today.retryAfter },
    { key: `rate-day/${today.day}/total`, limit: DAILY_TOTAL, retryAfter: today.retryAfter },
  ];
  const limited = ({ retryAfter }) => json({ error: "rate_limited", retryAfter }, 429, { "retry-after": String(retryAfter) });
  for (const l of limits) if ((await counter(env, l.key)).used >= l.limit) return limited(l);

  const body = await readCapped(req.body, MAX_BYTES);
  if (body === null) return json({ error: "too_large", max: MAX_BYTES }, 413);
  const inflated = await inflatedSize(body);
  if (inflated === null) return json({ error: "bad_gzip" }, 400);

  // Sayaçlar yüklemeden önce artar: aynı anda gelen istekler de sınıra sayılır.
  for (const l of limits) {
    const result = await count(env, l.key, l.limit);
    if (result !== "ok") return limited(result === "full" ? l : { retryAfter: 5 });
  }

  let code = null;
  for (let attempt = 0; attempt < 8 && !code; attempt++) {
    const candidate = newCode();
    if (!(await env.LOGS.head(objectKey(candidate)))) code = candidate;
  }
  if (!code) return json({ error: "busy" }, 503);
  const platform = clean(req.headers.get("x-couchsubs-platform"), 16).toLowerCase();
  await env.LOGS.put(objectKey(code), body, {
    httpMetadata: { contentType: "application/gzip" },
    customMetadata: {
      platform: PLATFORMS.has(platform) ? platform : "unknown",
      version: clean(req.headers.get("x-couchsubs-version"), 40),
      size: String(inflated),
      uploaded: new Date(now).toISOString(),
    },
  });
  console.log(JSON.stringify({ log: code, platform, bytes: body.length, inflated }));
  return json({ code }, 201);
}

async function download(code, req, env) {
  if (!isAdmin(req, env)) return notFound();
  const key = normalizeCode(code);
  if (!key) return notFound();
  const object = await env.LOGS.get(objectKey(key));
  if (!object) return notFound();
  const meta = object.customMetadata || {};
  return new Response(object.body, {
    headers: {
      "content-type": "application/gzip",
      "cache-control": "no-store",
      "x-couchsubs-platform": meta.platform || "",
      "x-couchsubs-version": meta.version || "",
      "x-couchsubs-uploaded": meta.uploaded || (object.uploaded ? new Date(object.uploaded).toISOString() : ""),
    },
  });
}

/** 30 günden eski günlükleri, iki saatten eski saatlik ve geçmiş günlerin günlük sayaçlarını siler. Silinen sayısını döner. */
export async function cleanup(env, now = Date.now()) {
  let removed = 0;
  const sweep = async (prefix, expired) => {
    let cursor;
    do {
      const page = await env.LOGS.list({ prefix, cursor, limit: 1000 });
      const old = page.objects.filter(expired).map((o) => o.key);
      if (old.length) {
        await env.LOGS.delete(old);
        removed += old.length;
      }
      cursor = page.truncated ? page.cursor : undefined;
    } while (cursor);
  };
  const olderThan = (ms) => (o) => now - new Date(o.uploaded).getTime() > ms;
  await sweep("logs/", olderThan(KEEP_DAYS * 24 * 3600 * 1000));
  await sweep("rate/", olderThan(2 * 3600 * 1000));
  await sweep("rate-day/", (o) => o.key.split("/")[1] < dayWindow(now).day);
  return removed;
}

export default {
  async fetch(req, env, ctx, now = Date.now()) {
    const { pathname } = new URL(req.url);
    if (pathname === "/v1/logs") {
      if (req.method !== "POST") return json({ error: "method" }, 405, { allow: "POST" });
      return upload(req, env, now);
    }
    const match = pathname.match(/^\/v1\/logs\/([^/]+)$/);
    if (match && req.method === "GET") return download(decodeURIComponent(match[1]), req, env);
    return notFound();
  },

  async scheduled(_event, env, ctx) {
    ctx.waitUntil(cleanup(env).then((removed) => console.log(JSON.stringify({ cleanup: removed }))));
  },
};

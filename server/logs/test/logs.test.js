// SPDX-License-Identifier: AGPL-3.0-only
// Ağ yok: R2 kovası bellekte taklit edilir. Çalıştırma: `npm test` (server/logs).

import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import worker, {
  ALPHABET, CODE, DAILY_LIMIT, DAILY_TOTAL, HOURLY_LIMIT, MAX_BYTES, cleanup, clientNet, dayWindow, hourWindow, inflatedSize,
  newCode, normalizeCode, objectKey,
} from "../src/index.js";

function fakeR2() {
  const objects = new Map();
  let version = 0;
  const bucket = {
    objects,
    async put(key, value, options = {}) {
      // Koşul tutmazsa R2 yazmaz ve null döner.
      const match = options.onlyIf?.etagMatches;
      if (match !== undefined && objects.get(key)?.etag !== match) return null;
      const bytes = typeof value === "string" ? new TextEncoder().encode(value) : new Uint8Array(value);
      const etag = `e${++version}`;
      objects.set(key, { bytes, etag, uploaded: options.uploaded ?? new Date(), customMetadata: options.customMetadata ?? {} });
      return { key, etag };
    },
    async head(key) {
      return objects.has(key) ? { key } : null;
    },
    async get(key) {
      const o = objects.get(key);
      if (!o) return null;
      return {
        etag: o.etag,
        customMetadata: o.customMetadata,
        uploaded: o.uploaded,
        body: new Blob([o.bytes]).stream(),
        text: async () => new TextDecoder().decode(o.bytes),
      };
    },
    async list({ prefix }) {
      return {
        objects: [...objects].filter(([k]) => k.startsWith(prefix)).map(([key, o]) => ({ key, uploaded: o.uploaded })),
        truncated: false,
      };
    },
    async delete(keys) {
      for (const k of [].concat(keys)) objects.delete(k);
    },
  };
  return bucket;
}

const NOW = Date.UTC(2026, 10, 29, 14, 20, 0);
const env = (extra = {}) => ({ LOGS: fakeR2(), LOGS_ADMIN_TOKEN: "yonetici-anahtari", ...extra });
const gz = (text) => gzipSync(Buffer.from(text, "utf8"));

function post(body, headers = {}) {
  return new Request("https://logs.example/v1/logs", {
    method: "POST",
    body,
    headers: { "content-type": "application/gzip", "cf-connecting-ip": "203.0.113.9", "x-couchsubs-platform": "ios", ...headers },
  });
}

const get = (code, token) =>
  new Request(`https://logs.example/v1/logs/${code}`, { headers: token ? { authorization: `Bearer ${token}` } : {} });

test("kod CS- ve karışmayan alfabeden 6 karakter; yanlı değil", () => {
  for (let i = 0; i < 200; i++) assert.match(newCode(), CODE);
  assert.ok(!/[01ILO]/.test(ALPHABET));
  // 255 alfabe boyunun katı değil: sınırın üstündeki baytlar atlanır.
  const seq = [255, 250, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
  assert.equal(newCode(() => Uint8Array.from(seq)), `CS-${ALPHABET.slice(0, 6)}`);
});

test("kullanıcının yazdığı kod düzeltilir", () => {
  assert.equal(normalizeCode(" cs-7f3k9q "), "CS-7F3K9Q");
  assert.equal(normalizeCode("7F3K9Q"), "CS-7F3K9Q");
  assert.equal(normalizeCode("CS-7F3K0Q"), null);
  assert.equal(normalizeCode("../x"), null);
});

test("saat dilimi ve kalan süre", () => {
  assert.deepEqual(hourWindow(NOW), { hour: "2026112914", retryAfter: 40 * 60 });
});

test("gzip doğrulama: bozuk ve gzip olmayan gövde reddedilir", async () => {
  assert.equal(await inflatedSize(new Uint8Array(gz("merhaba günlük"))), Buffer.byteLength("merhaba günlük"));
  assert.equal(await inflatedSize(new TextEncoder().encode("düz metin, gzip değil, yeterince uzun")), null);
  const broken = new Uint8Array(gz("x".repeat(5000)));
  broken[20] ^= 0xff;
  assert.equal(await inflatedSize(broken), null);
  assert.equal(await inflatedSize(new Uint8Array(gz("a".repeat(2000))), 1000), null, "açılmış boyut sınırı");
});

test("yükleme kod döner, günlük anahtarla aynen indirilir", async () => {
  const e = env();
  const res = await worker.fetch(post(gz("[10:00] PS5 bağlandı\n"), { "x-couchsubs-version": "1.0.15" }), e, {}, NOW);
  assert.equal(res.status, 201);
  const { code } = await res.json();
  assert.match(code, CODE);
  const stored = e.LOGS.objects.get(objectKey(code));
  assert.equal(stored.customMetadata.platform, "ios");
  assert.equal(stored.customMetadata.version, "1.0.15");

  const down = await worker.fetch(get(code.toLowerCase(), "yonetici-anahtari"), e, {}, NOW);
  assert.equal(down.status, 200);
  assert.equal(down.headers.get("content-type"), "application/gzip");
  const { gunzipSync } = await import("node:zlib");
  assert.equal(gunzipSync(Buffer.from(await down.arrayBuffer())).toString("utf8"), "[10:00] PS5 bağlandı\n");
});

test("anahtarsız, yanlış anahtarlı ya da anahtarı kurulmamış indirme 404", async () => {
  const e = env();
  const { code } = await (await worker.fetch(post(gz("günlük")), e, {}, NOW)).json();
  assert.equal((await worker.fetch(get(code), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get(code, "yanlis"), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get(code, "yonetici-anahtari"), { ...e, LOGS_ADMIN_TOKEN: "" }, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get("CS-AAAAAA", "yonetici-anahtari"), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(new Request("https://logs.example/v1/other"), e, {}, NOW)).status, 404);
});

test("içerik türü, boyut ve gövde denetimi", async () => {
  const e = env();
  assert.equal((await worker.fetch(post(gz("x"), { "content-type": "text/plain" }), e, {}, NOW)).status, 415);
  assert.equal((await worker.fetch(post(new Uint8Array(MAX_BYTES + 1)), e, {}, NOW)).status, 413);
  assert.equal((await worker.fetch(post(new TextEncoder().encode("gzip olmayan bir gövde burada")), e, {}, NOW)).status, 400);
  assert.equal((await worker.fetch(new Request("https://logs.example/v1/logs"), e, {}, NOW)).status, 405);
  assert.equal([...e.LOGS.objects.keys()].filter((k) => k.startsWith("logs/")).length, 0);
});

test("IP başına saatte 5 yükleme; sonraki saatte yeniden açılır; IP açık yazılmaz", async () => {
  const e = env();
  for (let i = 0; i < HOURLY_LIMIT; i++) assert.equal((await worker.fetch(post(gz(`g${i}`)), e, {}, NOW)).status, 201);
  const limited = await worker.fetch(post(gz("fazla")), e, {}, NOW);
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get("retry-after"), String(40 * 60));
  assert.equal((await worker.fetch(post(gz("başka ip"), { "cf-connecting-ip": "198.51.100.7" }), e, {}, NOW)).status, 201);
  assert.equal((await worker.fetch(post(gz("yeni saat")), e, {}, NOW + 3600 * 1000)).status, 201);
  for (const key of e.LOGS.objects.keys()) assert.ok(!key.includes("203.0.113.9"), key);
});

test("IPv6'da /64 tek gönderen sayılır; IPv4 adresi olduğu gibi", () => {
  assert.equal(clientNet("203.0.113.9"), "203.0.113.9");
  assert.equal(clientNet("::ffff:203.0.113.9"), "203.0.113.9");
  assert.equal(clientNet("2A02:0E0:12:3400:aaaa:bbbb:cccc:1"), "2a02:e0:12:3400::/64");
  assert.equal(clientNet("2a02:e0:12:3400::1"), "2a02:e0:12:3400::/64");
  assert.equal(clientNet("2a02:e0::1"), "2a02:e0:0:0::/64");
  assert.equal(clientNet("::1"), "0:0:0:0::/64");
  assert.equal(clientNet(null), "unknown");
});

test("aynı /64'teki değişen IPv6 adresleri saatlik sınırı paylaşır, başka /64 paylaşmaz", async () => {
  const e = env();
  const from = (ip) => worker.fetch(post(gz("g"), { "cf-connecting-ip": ip }), e, {}, NOW);
  for (let i = 1; i <= HOURLY_LIMIT; i++) assert.equal((await from(`2a02:e0:12:3400::${i}`)).status, 201);
  assert.equal((await from("2a02:e0:12:3400::99")).status, 429);
  assert.equal((await from("2a02:e0:12:3401::1")).status, 201);
});

test("ağ başına günlük sınır gün sonuna kadar; ertesi gün açılır", async () => {
  const e = env();
  assert.deepEqual(dayWindow(NOW), { day: "20261129", retryAfter: 9 * 3600 + 40 * 60 });
  const start = Date.UTC(2026, 10, 29);
  let sent = 0;
  for (let hour = 0; hour < 23; hour++) for (let i = 0; i < HOURLY_LIMIT; i++) {
    const res = await worker.fetch(post(gz("g")), e, {}, start + hour * 3600 * 1000);
    if (res.status === 201) sent++;
    else assert.equal(res.headers.get("retry-after"), String((24 - hour) * 3600));
  }
  assert.equal(sent, DAILY_LIMIT);
  assert.equal((await worker.fetch(post(gz("başka ev"), { "cf-connecting-ip": "198.51.100.7" }), e, {}, start + 22 * 3600 * 1000)).status, 201);
  assert.equal((await worker.fetch(post(gz("ertesi gün")), e, {}, start + 24 * 3600 * 1000)).status, 201);
});

test("bütün gönderenlerin günlük toplamı dolunca yükleme durur", async () => {
  const e = env();
  await e.LOGS.put("rate-day/20261129/total", String(DAILY_TOTAL - 1));
  assert.equal((await worker.fetch(post(gz("son")), e, {}, NOW)).status, 201);
  const full = await worker.fetch(post(gz("fazla"), { "cf-connecting-ip": "198.51.100.7" }), e, {}, NOW);
  assert.equal(full.status, 429);
  assert.equal(full.headers.get("retry-after"), String(dayWindow(NOW).retryAfter));
  assert.equal([...e.LOGS.objects.keys()].filter((k) => k.startsWith("logs/")).length, 1);
});

test("aynı anda gelen yüklemeler sınırı aşamaz (koşullu sayaç)", async () => {
  const e = env();
  await e.LOGS.put("rate-day/20261129/total", String(DAILY_TOTAL - 2));
  const replies = await Promise.all(Array.from({ length: 6 }, (_, i) =>
    worker.fetch(post(gz(`g${i}`), { "cf-connecting-ip": `198.51.100.${i + 1}` }), e, {}, NOW)));
  assert.ok(replies.filter((r) => r.status === 201).length <= 2);
  assert.ok(Number(await (await e.LOGS.get("rate-day/20261129/total")).text()) <= DAILY_TOTAL);
});

test("sayaç yazımı sürekli çakışırsa yükleme gün sonuna değil birkaç saniye sonraya bırakılır", async () => {
  const e = env();
  const put = e.LOGS.put;
  let failures = 1;
  e.LOGS.put = async (key, ...rest) => {
    if (key.endsWith("/total") && failures-- > 0) throw new Error("put: too many requests");
    return put(key, ...rest);
  };
  assert.equal((await worker.fetch(post(gz("bir kez çakıştı")), e, {}, NOW)).status, 201);
  failures = Infinity;
  const busy = await worker.fetch(post(gz("hep çakışıyor")), e, {}, NOW);
  assert.equal(busy.status, 429);
  assert.equal(busy.headers.get("retry-after"), "5");
});

test("temizlik geçmiş günlerin günlük sayaçlarını siler, bugününkini bırakır", async () => {
  const e = env();
  for (const key of ["rate-day/20261128/abc", "rate-day/20261128/total", "rate-day/20261129/abc", "rate-day/20261129/total"]) {
    await e.LOGS.put(key, "1", { uploaded: new Date(NOW - 10 * 3600 * 1000) });
  }
  assert.equal(await cleanup(e, NOW), 2);
  assert.deepEqual([...e.LOGS.objects.keys()].sort(), ["rate-day/20261129/abc", "rate-day/20261129/total"]);
});

test("temizlik 30 günden eski günlükleri ve eski sayaçları siler", async () => {
  const e = env();
  const day = 24 * 3600 * 1000;
  await e.LOGS.put("logs/CS-AAAAAA.gz", "x", { uploaded: new Date(NOW - 31 * day) });
  await e.LOGS.put("logs/CS-BBBBBB.gz", "x", { uploaded: new Date(NOW - 29 * day) });
  await e.LOGS.put("rate/2026112910/abc", "3", { uploaded: new Date(NOW - 4 * 3600 * 1000) });
  await e.LOGS.put("rate/2026112914/abc", "1", { uploaded: new Date(NOW - 60 * 1000) });
  assert.equal(await cleanup(e, NOW), 2);
  assert.deepEqual([...e.LOGS.objects.keys()].sort(), ["logs/CS-BBBBBB.gz", "rate/2026112914/abc"]);
});

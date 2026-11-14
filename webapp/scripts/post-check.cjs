"use strict";

// src/services/backend.ts
var RAW_BASE = "";
var BASE = (RAW_BASE ?? "").replace(/\/$/, "");
async function call(path, init) {
  const res = await fetch(`${BASE}${path}`, {
    credentials: "include",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    ...init
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new Error(`\u63A5\u53E3\u8FD4\u56DE\u975E JSON\uFF08HTTP ${res.status}\uFF09`);
  }
  if (res.status === 401) {
    const hook = globalThis.__studioOn401;
    if (typeof hook === "function") hook();
  }
  if (!json.ok) throw new Error(json.error?.message ?? `\u8BF7\u6C42\u5931\u8D25\uFF08HTTP ${res.status}\uFF09`);
  return json.data;
}
var post = (path, form) => call(path, {
  method: "POST",
  body: new URLSearchParams(
    // undefined / null 必须直接丢掉：
    // 否则会被 String() 变成字面量 "undefined"，后端会当成一个真实的 id 去查。
    // 空字符串要保留，它表示"清空这个字段"。
    Object.entries(form).filter(([, v]) => v !== void 0 && v !== null).map(([k, v]) => [k, String(v)])
  ).toString()
});
var backendMembers = {
  plans: () => call("/api/v1/recharge-plans"),
  selfRecharge: (f) => post("/api/v1/public/recharge", f),
  recharge: (id, f) => post(
    `/api/v1/members/${id}/recharge`,
    f
  ),
  adjust: (id, delta, reason) => post(`/api/v1/members/${id}/adjust`, { delta, reason }),
  remove: (id) => post(`/api/v1/members/${id}/delete`, {}),
  setStatus: (id, status) => post(
    `/api/v1/members/${id}/status`,
    { status }
  ),
  create: (f) => post("/api/v1/members", f),
  setPin: (id, pin) => post(`/api/v1/members/${id}/pin`, { pin }),
  list: (q = {}) => {
    const p = new URLSearchParams();
    if (q.keyword) p.set("keyword", q.keyword);
    p.set("page", String(q.page ?? 1));
    p.set("pageSize", String(q.pageSize ?? 10));
    return call(`/api/v1/members?${p}`);
  },
  detail: (id) => call(`/api/v1/members/${id}`)
};
var backendPhotographers = {
  all: () => call("/api/v1/track2/photographers/all"),
  save: (f) => post("/api/v1/admin/photographers", f),
  toggle: (id) => post(`/api/v1/admin/photographers/${id}/toggle`, {}),
  remove: (id) => post(`/api/v1/admin/photographers/${id}/delete`, {})
};
var backendEvents = {
  all: () => call("/api/v1/track2/events/all"),
  save: (f) => post("/api/v1/admin/events", {
    id: f.id ?? "",
    name: f.name,
    date: f.date,
    venue: f.venue ?? "",
    city: f.city ?? ""
  }),
  toggle: (id) => post(`/api/v1/admin/events/${id}/toggle`, {}),
  remove: (id) => post(`/api/v1/admin/events/${id}/delete`, {}),
  addSlot: (eventId, f) => post(`/api/v1/admin/events/${eventId}/slots`, f),
  updateSlot: (slotId, f) => post(`/api/v1/admin/slots/${slotId}`, f),
  removeSlot: (slotId) => post(`/api/v1/admin/slots/${slotId}/delete`, {})
};

// scripts/post-check.ts
var captured = [];
globalThis.fetch = async (url, init) => {
  captured.push({ url: String(url), body: init?.body ? String(init.body) : "" });
  return { ok: true, status: 200, text: async () => JSON.stringify({ ok: true, data: { id: "x" } }) };
};
async function main() {
  await backendEvents.save({ name: "\u6D4B\u8BD5\u5C55\u4F1A", date: "2026-09-20", city: "\u6B66\u6C49" });
  await backendMembers.create({ name: "\u5F20\u4E09", phone: "13800001234" });
  await backendPhotographers.save({ name: "\u674E\u56DB", styles: "\u4EBA\u50CF" });
  let bad = 0;
  captured.forEach((c) => {
    const hasUndef = c.body.includes("undefined") || c.body.includes("null");
    if (hasUndef) bad++;
    console.log(`  ${hasUndef ? "\u274C" : "\u2705"} ${c.url.replace("https://x", "")}`);
    console.log(`     ${c.body}`);
  });
  console.log(bad === 0 ? "\n\u5168\u90E8\u5E72\u51C0\uFF1A\u6CA1\u6709 undefined / null \u6CC4\u6F0F" : `
\u53D1\u73B0 ${bad} \u4E2A\u95EE\u9898`);
  if (bad > 0) process.exit(1);
}
main();

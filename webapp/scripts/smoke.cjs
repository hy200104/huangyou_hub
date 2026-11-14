"use strict";

// scripts/domShim.ts
var store = /* @__PURE__ */ new Map();
globalThis.localStorage = {
  getItem: (k) => store.has(k) ? store.get(k) : null,
  setItem: (k, v) => {
    store.set(k, v);
  },
  removeItem: (k) => {
    store.delete(k);
  },
  clear: () => {
    store.clear();
  }
};

// src/data/seed.ts
var pad = (n) => String(n).padStart(2, "0");
var ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
var addDays = (n, base = /* @__PURE__ */ new Date()) => {
  const d = new Date(base);
  d.setDate(d.getDate() + n);
  return d;
};
var iso = (d) => d.toISOString();
var seedStudios = [
  {
    id: "st1",
    name: "\u767D\u663C \xB7 \u65E0\u5F71\u68DA",
    coverFrom: "#E8EDF5",
    coverTo: "#9FB2CC",
    area: 120,
    styles: ["\u767D\u68DA", "\u6781\u7B80"],
    capacity: 6,
    pricePerHour: 280,
    rating: 4.9,
    description: "\u5168\u767D\u65E0\u7F1D\u80CC\u666F\uFF0C360\xB0 \u73AF\u5F62\u67D4\u5149\uFF0C\u9002\u5408\u65F6\u5C1A\u4E0E\u4EBA\u50CF\u3002",
    online: true
  },
  {
    id: "st2",
    name: "\u65E7\u5DF7 \xB7 \u5B9E\u666F\u68DA",
    coverFrom: "#7B5B43",
    coverTo: "#3A2A20",
    area: 180,
    styles: ["\u5B9E\u666F\u68DA", "\u590D\u53E4"],
    capacity: 8,
    pricePerHour: 360,
    rating: 4.8,
    description: "\u590D\u523B\u4E5D\u5341\u5E74\u4EE3\u8857\u5DF7\u4E0E\u8001\u5F0F\u5BB6\u5177\uFF0C\u80F6\u7247\u8D28\u611F\u9996\u9009\u3002",
    online: true
  },
  {
    id: "st3",
    name: "\u58A8\u6C60 \xB7 \u6697\u9ED1\u68DA",
    coverFrom: "#2B2F3A",
    coverTo: "#0E1014",
    area: 96,
    styles: ["\u6697\u9ED1\u98CE", "\u786C\u5149"],
    capacity: 4,
    pricePerHour: 320,
    rating: 4.7,
    description: "\u7EAF\u9ED1\u5438\u5149\u5899\u9762\uFF0C\u786C\u5149\u9020\u578B\uFF0C\u620F\u5267\u51B2\u7A81\u611F\u5F3A\u70C8\u3002",
    online: true
  },
  {
    id: "st4",
    name: "\u4E91\u95F4 \xB7 \u81EA\u7136\u5149\u68DA",
    coverFrom: "#CFE3DA",
    coverTo: "#7FA694",
    area: 150,
    styles: ["\u81EA\u7136\u5149", "\u65E5\u7CFB"],
    capacity: 10,
    pricePerHour: 300,
    rating: 4.9,
    description: "\u6574\u9762\u843D\u5730\u7A97\uFF0C\u5168\u5929\u81EA\u7136\u5149\uFF0C\u5348\u95F4\u5149\u7EBF\u6700\u4F73\u3002",
    online: true
  },
  {
    id: "st5",
    name: "\u8D64\u971E \xB7 \u8272\u5F69\u68DA",
    coverFrom: "#F0A08C",
    coverTo: "#B24E3C",
    area: 110,
    styles: ["\u8272\u7247", "\u6F6E\u6D41"],
    capacity: 5,
    pricePerHour: 260,
    rating: 4.6,
    description: "\u53EF\u6362\u8272\u7247\u80CC\u666F\u5899\uFF0C\u9AD8\u9971\u548C\u6F6E\u6D41\u5927\u7247\u3002",
    online: true
  },
  {
    id: "st6",
    name: "\u6C89\u6728 \xB7 \u4E2D\u5F0F\u68DA",
    coverFrom: "#8C7250",
    coverTo: "#4A3B28",
    area: 200,
    styles: ["\u4E2D\u5F0F", "\u5B9E\u666F\u68DA"],
    capacity: 12,
    pricePerHour: 420,
    rating: 4.8,
    description: "\u69AB\u536F\u7ED3\u6784\u5B9E\u666F\u4E0E\u6728\u8D28\u9648\u8BBE\uFF0C\u9002\u5408\u56FD\u98CE\u4E0E\u5A5A\u7EB1\u3002",
    online: false
  }
];
var seedPhotographers = [
  {
    id: "ph1",
    name: "\u6C88\u9752",
    avatarFrom: "#E0B060",
    avatarTo: "#A97B2F",
    styles: ["\u4EBA\u50CF", "\u80F6\u7247"],
    portfolio: ["#4A3B28", "#7B5B43", "#C9AE86"],
    price: 880,
    available: true,
    bio: "\u516B\u5E74\u4EBA\u50CF\u7ECF\u9A8C\uFF0C\u64C5\u957F\u81EA\u7136\u5149\u4E0E\u80F6\u7247\u8D28\u611F\u3002"
  },
  {
    id: "ph2",
    name: "\u9646\u79BB",
    avatarFrom: "#9FB2CC",
    avatarTo: "#4B5D77",
    styles: ["\u65F6\u5C1A", "\u786C\u5149"],
    portfolio: ["#2B2F3A", "#5B6170", "#98A2B3"],
    price: 980,
    available: true,
    bio: "\u5546\u4E1A\u65F6\u5C1A\u65B9\u5411\uFF0C\u786C\u5149\u9020\u578B\u4E0E\u8272\u5F69\u63A7\u5236\u3002"
  },
  {
    id: "ph3",
    name: "\u6797\u5468",
    avatarFrom: "#CFE3DA",
    avatarTo: "#5E8474",
    styles: ["\u65E5\u7CFB", "\u6E05\u65B0"],
    portfolio: ["#CFE3DA", "#9CC0B0", "#E6F0EA"],
    price: 760,
    available: true,
    bio: "\u65E5\u7CFB\u900F\u660E\u611F\uFF0C\u64C5\u957F\u5916\u666F\u4E0E\u751F\u6D3B\u5316\u8868\u8FBE\u3002"
  },
  {
    id: "ph4",
    name: "\u5357\u5DDD",
    avatarFrom: "#F0A08C",
    avatarTo: "#B24E3C",
    styles: ["\u56FD\u98CE", "\u620F\u66F2"],
    portfolio: ["#8C7250", "#B24E3C", "#E0B060"],
    price: 1180,
    available: false,
    bio: "\u56FD\u98CE\u4E0E\u620F\u66F2\u9020\u578B\uFF0C\u6863\u671F\u8F83\u6EE1\u3002"
  }
];
var seedEvents = [
  {
    id: "ev1",
    name: "\u6C5F\u57CE\u6B21\u5143\u796D 2026",
    date: ymd(addDays(12)),
    venue: "\u6B66\u6C49\u56FD\u9645\u535A\u89C8\u4E2D\u5FC3 B2 \u9986",
    city: "\u6B66\u6C49",
    coverFrom: "#3B4C8C",
    coverTo: "#1B2340",
    open: true,
    slots: [
      { id: "ev1s1", time: "10:00-12:00", total: 8, left: 3, photographerId: "ph1" },
      { id: "ev1s2", time: "13:00-15:00", total: 8, left: 0, photographerId: "ph1" },
      { id: "ev1s3", time: "15:00-17:00", total: 6, left: 6, photographerId: "ph3" }
    ]
  },
  {
    id: "ev2",
    name: "\u661F\u6D77\u6F2B\u6E38\u796D",
    date: ymd(addDays(26)),
    venue: "\u6B66\u6C49\u4F53\u80B2\u4E2D\u5FC3 \u4E00\u53F7\u9986",
    city: "\u6B66\u6C49",
    coverFrom: "#7A3B8C",
    coverTo: "#2A1440",
    open: true,
    slots: [
      { id: "ev2s1", time: "09:30-11:30", total: 10, left: 10, photographerId: "ph2" },
      { id: "ev2s2", time: "14:00-16:00", total: 10, left: 7, photographerId: "ph2" }
    ]
  },
  {
    id: "ev3",
    name: "\u590F\u591C\u8424\u706B\u796D",
    date: ymd(addDays(45)),
    venue: "\u6C49\u53E3\u91CC \xB7 \u4E2D\u592E\u5E7F\u573A",
    city: "\u6B66\u6C49",
    coverFrom: "#2E6B5E",
    coverTo: "#12312A",
    open: false,
    slots: [{ id: "ev3s1", time: "18:00-20:00", total: 6, left: 6 }]
  }
];
var seedPackages = [
  { id: "rp1", name: "\u5165\u95E8\u50A8\u503C", amount: 500, bonus: 50, tag: "", recommended: false, online: true },
  { id: "rp2", name: "\u5E38\u7528\u50A8\u503C", amount: 1e3, bonus: 120, tag: "\u63A8\u8350", recommended: true, online: true },
  { id: "rp3", name: "\u8FDB\u9636\u50A8\u503C", amount: 2e3, bonus: 300, tag: "\u8D85\u503C", recommended: false, online: true },
  { id: "rp4", name: "\u5E74\u5EA6\u50A8\u503C", amount: 5e3, bonus: 900, tag: "\u5C0A\u4EAB", recommended: false, online: true }
];
var seedUsers = [
  {
    id: "u1",
    nickname: "\u6797\u5C0F\u6EE1",
    phone: "13800001234",
    avatarColor: "#E0B060",
    balance: 1360,
    totalRecharge: 2300,
    status: "active",
    createdAt: iso(addDays(-190))
  },
  {
    id: "u2",
    nickname: "\u9648\u5C7F",
    phone: "13900002222",
    avatarColor: "#9FB2CC",
    balance: 260,
    totalRecharge: 1e3,
    status: "active",
    createdAt: iso(addDays(-120))
  },
  {
    id: "u3",
    nickname: "\u82CF\u79BE",
    phone: "13700003333",
    avatarColor: "#CFE3DA",
    balance: 0,
    totalRecharge: 0,
    status: "active",
    createdAt: iso(addDays(-60))
  },
  {
    id: "u4",
    nickname: "\u6C88\u77E5\u767D",
    phone: "13600004444",
    avatarColor: "#FF6B5B",
    balance: 8200,
    totalRecharge: 8600,
    status: "active",
    createdAt: iso(addDays(-320))
  },
  {
    id: "u5",
    nickname: "\u987E\u4E00",
    phone: "13500005555",
    avatarColor: "#8BA3C7",
    balance: 0,
    totalRecharge: 0,
    status: "disabled",
    createdAt: iso(addDays(-30))
  }
];
var CURRENT_USER_ID = "u1";
var slotAt = (h) => [`${pad(h)}:00`, `${pad(h + 1)}:00`];
var seedStudioBookings = [
  {
    id: "sb1",
    orderNo: "ST20260301001",
    studioId: "st1",
    studioName: "\u767D\u663C \xB7 \u65E0\u5F71\u68DA",
    userId: "u1",
    contactName: "\u6797\u5C0F\u6EE1",
    phone: "13800001234",
    date: ymd(addDays(2)),
    slots: slotAt(10),
    hours: 2,
    people: 3,
    purpose: "\u4E2A\u4EBA\u5199\u771F",
    remark: "\u9700\u8981\u4E00\u76CF\u67D4\u5149\u7BB1",
    amount: 560,
    payMethod: "balance",
    balanceUsed: 560,
    cashPaid: 0,
    status: "confirmed",
    adminRemark: "",
    createdAt: iso(addDays(-1))
  },
  {
    id: "sb2",
    orderNo: "ST20260301002",
    studioId: "st3",
    studioName: "\u58A8\u6C60 \xB7 \u6697\u9ED1\u68DA",
    userId: "u2",
    contactName: "\u9648\u5C7F",
    phone: "13900002222",
    date: ymd(addDays(1)),
    slots: [...slotAt(14), ...slotAt(15)],
    hours: 3,
    people: 2,
    purpose: "\u6F6E\u6D41\u6742\u5FD7\u8BD5\u62CD",
    remark: "",
    amount: 960,
    payMethod: "online",
    balanceUsed: 0,
    cashPaid: 960,
    status: "pending",
    adminRemark: "",
    createdAt: iso(addDays(-1))
  },
  {
    id: "sb3",
    orderNo: "ST20260228003",
    studioId: "st4",
    studioName: "\u4E91\u95F4 \xB7 \u81EA\u7136\u5149\u68DA",
    userId: "u4",
    contactName: "\u6C88\u77E5\u767D",
    phone: "13600004444",
    date: ymd(addDays(-3)),
    slots: slotAt(13),
    hours: 2,
    people: 5,
    purpose: "\u5A5A\u7EB1\u5BA2\u7247",
    remark: "",
    amount: 600,
    payMethod: "balance",
    balanceUsed: 300,
    cashPaid: 300,
    status: "completed",
    adminRemark: "\u5DF2\u5B8C\u6210\uFF0C\u5BA2\u6237\u6EE1\u610F",
    createdAt: iso(addDays(-5))
  },
  {
    id: "sb4",
    orderNo: "ST20260228004",
    studioId: "st5",
    studioName: "\u8D64\u971E \xB7 \u8272\u5F69\u68DA",
    userId: "u3",
    contactName: "\u82CF\u79BE",
    phone: "13700003333",
    date: ymd(addDays(-1)),
    slots: slotAt(16),
    hours: 1,
    people: 2,
    purpose: "\u8BC1\u4EF6\u7167",
    remark: "",
    amount: 260,
    payMethod: "online",
    balanceUsed: 0,
    cashPaid: 260,
    status: "cancelled",
    adminRemark: "\u5BA2\u6237\u4E34\u65F6\u6709\u4E8B",
    createdAt: iso(addDays(-2))
  }
];
var seedPhotoBookings = [
  {
    id: "pb1",
    orderNo: "PH20260301001",
    photographerId: "ph1",
    photographerName: "\u6C88\u9752",
    userId: "u1",
    contactName: "\u6797\u5C0F\u6EE1",
    phone: "13800001234",
    wechat: "linxm",
    theme: "\u79CB\u65E5\u80F6\u7247\u5199\u771F",
    scene: "outdoor",
    date: ymd(addDays(9)),
    period: "afternoon",
    costume: "\u7C73\u8272\u98CE\u8863 + \u9488\u7EC7\u5E3D",
    referenceUrl: "https://example.com/ref1",
    amount: 1480,
    payMethod: "online",
    status: "pending",
    adminRemark: "",
    createdAt: iso(addDays(-1))
  },
  {
    id: "pb2",
    orderNo: "PH20260227002",
    photographerId: "ph3",
    photographerName: "\u6797\u5468",
    userId: "u2",
    contactName: "\u9648\u5C7F",
    phone: "13900002222",
    wechat: "chenyu",
    theme: "\u65E5\u7CFB\u5C45\u5BB6\u4EBA\u50CF",
    scene: "indoor",
    date: ymd(addDays(4)),
    period: "morning",
    costume: "\u767D\u8272\u886C\u886B",
    referenceUrl: "",
    amount: 760,
    payMethod: "online",
    status: "scheduled",
    adminRemark: "\u5DF2\u6392\u671F\uFF0C\u6444\u5F71\u68DA A",
    createdAt: iso(addDays(-3))
  }
];
var seedEventBookings = [
  {
    id: "eb1",
    orderNo: "EV20260301001",
    voucherCode: "EV8K3M",
    eventId: "ev1",
    eventName: "\u6C5F\u57CE\u6B21\u5143\u796D 2026",
    slotId: "ev1s1",
    slotTime: "10:00-12:00",
    userId: "u1",
    contactName: "\u6797\u5C0F\u6EE1",
    phone: "13800001234",
    cosName: "\u5C0F\u6EE1",
    series: "\u300A\u660E\u65E5\u65B9\u821F\u300B",
    expectedShots: 20,
    remark: "\u5E0C\u671B\u591A\u62CD\u4E00\u4E9B\u7279\u5199",
    amount: 299,
    payMethod: "online",
    status: "confirmed",
    adminRemark: "",
    createdAt: iso(addDays(-2))
  },
  {
    id: "eb2",
    orderNo: "EV20260301002",
    voucherCode: "EVQ7P2",
    eventId: "ev2",
    eventName: "\u661F\u6D77\u6F2B\u6E38\u796D",
    slotId: "ev2s2",
    slotTime: "14:00-16:00",
    userId: "u3",
    contactName: "\u82CF\u79BE",
    phone: "13700003333",
    cosName: "\u79BE\u79BE",
    series: "\u300A\u539F\u795E\u300B",
    expectedShots: 15,
    remark: "",
    amount: 259,
    payMethod: "online",
    status: "pending",
    adminRemark: "",
    createdAt: iso(addDays(-1))
  }
];
var seedRechargeRecords = [
  {
    id: "rr1",
    orderNo: "RC20260301001",
    userId: "u1",
    userName: "\u6797\u5C0F\u6EE1",
    amount: 1e3,
    bonus: 120,
    credited: 1120,
    channel: "wechat",
    status: "paid",
    remark: "\u5E38\u7528\u50A8\u503C",
    createdAt: iso(addDays(-18))
  },
  {
    id: "rr2",
    orderNo: "RC20260301002",
    userId: "u4",
    userName: "\u6C88\u77E5\u767D",
    amount: 5e3,
    bonus: 900,
    credited: 5900,
    channel: "alipay",
    status: "paid",
    remark: "\u5E74\u5EA6\u50A8\u503C",
    createdAt: iso(addDays(-6))
  },
  {
    id: "rr3",
    orderNo: "RC20260301003",
    userId: "u2",
    userName: "\u9648\u5C7F",
    amount: 1e3,
    bonus: 120,
    credited: 1120,
    channel: "wechat",
    status: "paid",
    remark: "",
    createdAt: iso(addDays(-3))
  },
  {
    id: "rr4",
    orderNo: "RC20260301004",
    userId: "u1",
    userName: "\u6797\u5C0F\u6EE1",
    amount: 500,
    bonus: 50,
    credited: 550,
    channel: "card",
    status: "pending",
    remark: "\u5145\u503C\u5361\u5F85\u6838\u9500",
    createdAt: iso(addDays(-1))
  }
];

// src/services/storage.ts
var KEY = "photo_booking_db_v1";
var VERSION = 1;
function loadRaw() {
  try {
    const s = localStorage.getItem(KEY);
    if (!s) return null;
    const db2 = JSON.parse(s);
    if (!db2 || db2.version !== VERSION) return null;
    return db2;
  } catch {
    return null;
  }
}
function saveRaw(db2) {
  try {
    localStorage.setItem(KEY, JSON.stringify(db2));
  } catch (e) {
    console.warn("\u6301\u4E45\u5316\u5931\u8D25\uFF08\u53EF\u80FD\u662F\u9690\u79C1\u6A21\u5F0F\uFF09", e);
  }
}
function clearAll() {
  localStorage.removeItem(KEY);
}
function uid(prefix) {
  return `${prefix}${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
}
function orderNo(prefix) {
  const d = /* @__PURE__ */ new Date();
  const p = (n) => String(n).padStart(2, "0");
  const stamp = `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}`;
  const seq = String(Math.floor(Math.random() * 900) + 100);
  return `${prefix}${stamp}${seq}`;
}
function delay(data, ms = 260) {
  return new Promise((resolve) => setTimeout(() => resolve(data), ms));
}

// src/services/api.ts
function freshDB() {
  return {
    version: 1,
    users: seedUsers,
    studios: seedStudios,
    studioBookings: seedStudioBookings,
    photographers: seedPhotographers,
    photoBookings: seedPhotoBookings,
    events: seedEvents,
    eventBookings: seedEventBookings,
    rechargePackages: seedPackages,
    rechargeRecords: seedRechargeRecords,
    session: { userId: CURRENT_USER_ID },
    adminSession: null
  };
}
var db = loadRaw() ?? freshDB();
if (!loadRaw()) saveRaw(db);
function persist() {
  saveRaw(db);
}
function resetAllData() {
  clearAll();
  db = freshDB();
  persist();
}
function paginate(items, page = 1, pageSize = 10) {
  const total = items.length;
  const start = (page - 1) * pageSize;
  return { items: items.slice(start, start + pageSize), total, page, pageSize };
}
var byDateDesc = (k) => (a, b) => new Date(b[k]).getTime() - new Date(a[k]).getTime();
var auth = {
  async currentUser() {
    const id = db.session?.userId ?? CURRENT_USER_ID;
    const u = db.users.find((x) => x.id === id) ?? db.users[0];
    return delay({ ...u });
  },
  async switchUser(userId) {
    db.session = { userId };
    persist();
    return delay(true, 120);
  },
  async adminLogin(username, password) {
    if (username === "admin" && password === "admin888") {
      db.adminSession = { name: "\u7BA1\u7406\u5458" };
      persist();
      return delay({ name: "\u7BA1\u7406\u5458" });
    }
    await delay(null, 350);
    throw new Error("\u8D26\u53F7\u6216\u5BC6\u7801\u4E0D\u6B63\u786E\uFF08\u63D0\u793A\uFF1Aadmin / admin888\uFF09");
  },
  async adminLogout() {
    db.adminSession = null;
    persist();
    return delay(true, 80);
  },
  isAdmin() {
    return !!db.adminSession;
  }
};
var studioApi = {
  async list(filters) {
    let list = db.studios.filter((s) => s.online);
    const f = filters ?? {};
    if (f.keyword) {
      const k = f.keyword.trim().toLowerCase();
      list = list.filter(
        (s) => s.name.toLowerCase().includes(k) || s.styles.join("").toLowerCase().includes(k)
      );
    }
    if (f.style) list = list.filter((s) => s.styles.includes(f.style));
    if (typeof f.min === "number") list = list.filter((s) => s.pricePerHour >= f.min);
    if (typeof f.max === "number") list = list.filter((s) => s.pricePerHour <= f.max);
    if (f.capacity) list = list.filter((s) => s.capacity >= f.capacity);
    return delay(list);
  },
  async allForAdmin() {
    return delay([...db.studios]);
  },
  async get(id) {
    return delay(db.studios.find((s) => s.id === id));
  },
  async save(input) {
    if (input.id) {
      const idx = db.studios.findIndex((s) => s.id === input.id);
      db.studios[idx] = { ...db.studios[idx], ...input };
      persist();
      return delay(db.studios[idx]);
    }
    const created = {
      id: uid("st"),
      name: input.name ?? "\u65B0\u5F71\u68DA",
      coverFrom: input.coverFrom ?? "#3B4C8C",
      coverTo: input.coverTo ?? "#1B2340",
      area: input.area ?? 100,
      styles: input.styles ?? ["\u767D\u68DA"],
      capacity: input.capacity ?? 4,
      pricePerHour: input.pricePerHour ?? 280,
      rating: input.rating ?? 5,
      description: input.description ?? "",
      online: input.online ?? true
    };
    db.studios.push(created);
    persist();
    return delay(created);
  },
  async remove(id) {
    db.studios = db.studios.filter((s) => s.id !== id);
    persist();
    return delay(true);
  },
  async toggleOnline(id) {
    const s = db.studios.find((x) => x.id === id);
    if (s) s.online = !s.online;
    persist();
    return delay(s);
  },
  styles() {
    return Array.from(new Set(db.studios.flatMap((s) => s.styles)));
  }
};
var SLOT_HOURS = Array.from({ length: 13 }, (_, i) => 9 + i);
var studioBookingApi = {
  /** 某棚某天已被占用的时段（含起始小时） */
  async takenSlots(studioId, date) {
    const taken = db.studioBookings.filter((b) => b.studioId === studioId && b.date === date && b.status !== "cancelled").flatMap((b) => b.slots);
    return delay(Array.from(new Set(taken)), 120);
  },
  /** 全部棚某天的占用（日历用） */
  async occupancy(date) {
    const map = {};
    for (const s of db.studios) map[s.id] = [];
    for (const b of db.studioBookings) {
      if (b.date !== date || b.status === "cancelled") continue;
      map[b.studioId] = [...map[b.studioId] ?? [], ...b.slots];
    }
    return delay(map);
  },
  async create(input) {
    const studio = db.studios.find((s) => s.id === input.studioId);
    if (!studio) throw new Error("\u5F71\u68DA\u4E0D\u5B58\u5728");
    if (input.slots.length === 0) throw new Error("\u8BF7\u81F3\u5C11\u9009\u62E9\u4E00\u4E2A\u65F6\u6BB5");
    const taken = db.studioBookings.filter((b) => b.studioId === input.studioId && b.date === input.date && b.status !== "cancelled").flatMap((b) => b.slots);
    const conflict = input.slots.filter((s) => taken.includes(s));
    if (conflict.length) throw new Error(`\u65F6\u6BB5 ${conflict.join("\u3001")} \u5DF2\u88AB\u5360\u7528\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9`);
    const user = db.users.find((u) => u.id === (db.session?.userId ?? CURRENT_USER_ID));
    if (!user) throw new Error("\u7528\u6237\u4E0D\u5B58\u5728");
    const hours = input.slots.length;
    const amount = hours * studio.pricePerHour;
    let balanceUsed = 0;
    let cashPaid = amount;
    if (input.payMethod === "balance") {
      if (user.balance < amount) throw new Error("\u4F59\u989D\u4E0D\u8DB3\uFF0C\u8BF7\u9009\u62E9\u5176\u4ED6\u652F\u4ED8\u65B9\u5F0F");
      balanceUsed = amount;
      cashPaid = 0;
    } else if (input.payMethod === "balance_partial") {
      balanceUsed = Math.min(Math.max(0, Math.floor(input.balanceUsed)), user.balance, amount);
      cashPaid = amount - balanceUsed;
      if (balanceUsed <= 0) throw new Error("\u62B5\u6263\u91D1\u989D\u9700\u5927\u4E8E 0");
      if (cashPaid <= 0) throw new Error("\u62B5\u6263\u91D1\u989D\u7B49\u4E8E\u5168\u6B3E\uFF0C\u8BF7\u9009\u62E9\u300C\u4F59\u989D\u652F\u4ED8\u300D");
    }
    if (balanceUsed > 0) {
      user.balance = Number((user.balance - balanceUsed).toFixed(2));
    }
    const booking = {
      id: uid("sb"),
      orderNo: orderNo("ST"),
      studioId: studio.id,
      studioName: studio.name,
      userId: user.id,
      contactName: input.contactName,
      phone: input.phone,
      date: input.date,
      slots: input.slots,
      hours,
      people: input.people,
      purpose: input.purpose,
      remark: input.remark,
      amount,
      payMethod: input.payMethod,
      balanceUsed,
      cashPaid,
      status: "pending",
      adminRemark: "",
      createdAt: (/* @__PURE__ */ new Date()).toISOString()
    };
    db.studioBookings.unshift(booking);
    persist();
    return delay(booking, 520);
  },
  async myBookings() {
    const uidCur = db.session?.userId ?? CURRENT_USER_ID;
    return delay(
      db.studioBookings.filter((b) => b.userId === uidCur).sort(byDateDesc("createdAt"))
    );
  },
  async adminList(q) {
    let list = [...db.studioBookings].sort(byDateDesc("createdAt"));
    if (q.keyword) {
      const k = q.keyword.trim().toLowerCase();
      list = list.filter(
        (b) => b.orderNo.toLowerCase().includes(k) || b.contactName.toLowerCase().includes(k) || b.phone.includes(k) || b.studioName.toLowerCase().includes(k)
      );
    }
    if (q.status) list = list.filter((b) => b.status === q.status);
    if (q.from) list = list.filter((b) => b.date >= q.from);
    if (q.to) list = list.filter((b) => b.date <= q.to);
    return delay(paginate(list, q.page, q.pageSize));
  },
  async adminUpdate(id, patch) {
    const b = db.studioBookings.find((x) => x.id === id);
    if (!b) throw new Error("\u8BA2\u5355\u4E0D\u5B58\u5728");
    Object.assign(b, patch);
    persist();
    return delay(b);
  },
  async adminAll() {
    return delay([...db.studioBookings]);
  }
};
var eventApi = {
  async list() {
    return delay(db.events.filter((e) => e.open));
  },
  async allForAdmin() {
    return delay([...db.events]);
  },
  async saveEvent(input) {
    if (input.id) {
      const i = db.events.findIndex((e2) => e2.id === input.id);
      db.events[i] = { ...db.events[i], ...input };
      persist();
      return delay(db.events[i]);
    }
    const e = {
      id: uid("ev"),
      name: input.name ?? "\u65B0\u5C55\u4F1A",
      date: input.date ?? ymd(addDays(30)),
      venue: input.venue ?? "",
      city: input.city ?? "\u6B66\u6C49",
      coverFrom: input.coverFrom ?? "#3B4C8C",
      coverTo: input.coverTo ?? "#1B2340",
      slots: input.slots ?? [{ id: uid("evs"), time: "10:00-12:00", total: 8, left: 8 }],
      open: input.open ?? true
    };
    db.events.push(e);
    persist();
    return delay(e);
  },
  async removeEvent(id) {
    db.events = db.events.filter((e) => e.id !== id);
    persist();
    return delay(true);
  },
  async toggleEvent(id) {
    const e = db.events.find((x) => x.id === id);
    if (e) e.open = !e.open;
    persist();
    return delay(e);
  },
  async adjustSlot(eventId, slotId, left) {
    const e = db.events.find((x) => x.id === eventId);
    const s = e?.slots.find((x) => x.id === slotId);
    if (!e || !s) throw new Error("\u65F6\u6BB5\u4E0D\u5B58\u5728");
    s.left = Math.max(0, Math.min(s.total, left));
    persist();
    return delay(s);
  },
  async createBooking(input) {
    const ev = db.events.find((e) => e.id === input.eventId);
    if (!ev) throw new Error("\u5C55\u4F1A\u4E0D\u5B58\u5728");
    const slot = ev.slots.find((s) => s.id === input.slotId);
    if (!slot) throw new Error("\u65F6\u6BB5\u4E0D\u5B58\u5728");
    if (slot.left <= 0) throw new Error("\u8BE5\u65F6\u6BB5\u540D\u989D\u5DF2\u6EE1");
    slot.left -= 1;
    const user = db.users.find((u) => u.id === (db.session?.userId ?? CURRENT_USER_ID));
    const amount = 259 + (input.expectedShots > 15 ? 40 : 0);
    const booking = {
      id: uid("eb"),
      orderNo: orderNo("EV"),
      voucherCode: `EV${Math.random().toString(36).slice(2, 7).toUpperCase()}`,
      eventId: ev.id,
      eventName: ev.name,
      slotId: slot.id,
      slotTime: slot.time,
      userId: user.id,
      contactName: input.contactName,
      phone: input.phone,
      cosName: input.cosName,
      series: input.series,
      expectedShots: input.expectedShots,
      remark: input.remark,
      amount,
      payMethod: "online",
      status: "pending",
      adminRemark: "",
      createdAt: (/* @__PURE__ */ new Date()).toISOString()
    };
    db.eventBookings.unshift(booking);
    persist();
    return delay(booking, 480);
  },
  async myBookings() {
    const cur = db.session?.userId ?? CURRENT_USER_ID;
    return delay(db.eventBookings.filter((b) => b.userId === cur).sort(byDateDesc("createdAt")));
  },
  async adminList(q) {
    let list = [...db.eventBookings].sort(byDateDesc("createdAt"));
    if (q.keyword) {
      const k = q.keyword.trim().toLowerCase();
      list = list.filter(
        (b) => b.orderNo.toLowerCase().includes(k) || b.contactName.toLowerCase().includes(k) || b.cosName.toLowerCase().includes(k) || b.phone.includes(k) || b.eventName.toLowerCase().includes(k)
      );
    }
    if (q.status) list = list.filter((b) => b.status === q.status);
    return delay(paginate(list, q.page, q.pageSize));
  },
  async adminUpdate(id, patch) {
    const b = db.eventBookings.find((x) => x.id === id);
    if (!b) throw new Error("\u8BA2\u5355\u4E0D\u5B58\u5728");
    Object.assign(b, patch);
    persist();
    return delay(b);
  },
  async adminAll() {
    return delay([...db.eventBookings]);
  }
};
var memberApi = {
  async profile() {
    const u = db.users.find((x) => x.id === (db.session?.userId ?? CURRENT_USER_ID));
    return delay({ user: { ...u } });
  },
  async packages() {
    return delay(db.rechargePackages.filter((p) => p.online));
  },
  async allPackages() {
    return delay([...db.rechargePackages]);
  },
  async savePackage(input) {
    if (input.id) {
      const i = db.rechargePackages.findIndex((p2) => p2.id === input.id);
      db.rechargePackages[i] = { ...db.rechargePackages[i], ...input };
      persist();
      return delay(db.rechargePackages[i]);
    }
    const p = {
      id: uid("rp"),
      name: input.name ?? "\u65B0\u5957\u9910",
      amount: input.amount ?? 500,
      bonus: input.bonus ?? 0,
      tag: input.tag ?? "",
      recommended: input.recommended ?? false,
      online: input.online ?? true
    };
    db.rechargePackages.push(p);
    persist();
    return delay(p);
  },
  async removePackage(id) {
    db.rechargePackages = db.rechargePackages.filter((p) => p.id !== id);
    persist();
    return delay(true);
  },
  /** 发起充值：先建待支付记录，1 秒后确认到账（mock 支付） */
  async recharge(input) {
    const user = db.users.find((u) => u.id === (db.session?.userId ?? CURRENT_USER_ID));
    const credited = input.amount + input.bonus;
    const record = {
      id: uid("rr"),
      orderNo: orderNo("RC"),
      userId: user.id,
      userName: user.nickname,
      amount: input.amount,
      bonus: input.bonus,
      credited,
      channel: input.channel,
      status: "pending",
      remark: input.remark ?? "",
      createdAt: (/* @__PURE__ */ new Date()).toISOString()
    };
    db.rechargeRecords.unshift(record);
    persist();
    await delay(null, 1e3);
    record.status = "paid";
    user.balance = Number((user.balance + credited).toFixed(2));
    user.totalRecharge = Number((user.totalRecharge + input.amount).toFixed(2));
    persist();
    return record;
  },
  async myRecords(q = {}) {
    const cur = db.session?.userId ?? CURRENT_USER_ID;
    let list = db.rechargeRecords.filter((r) => r.userId === cur).sort(byDateDesc("createdAt"));
    if (q.from) list = list.filter((r) => r.createdAt >= q.from);
    if (q.to) list = list.filter((r) => r.createdAt <= q.to + "T23:59:59");
    return delay(paginate(list, q.page, q.pageSize ?? 5));
  },
  // ---------- 后台 ----------
  async adminMembers(q) {
    let list = [...db.users].sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    if (q.keyword) {
      const k = q.keyword.trim().toLowerCase();
      list = list.filter(
        (u) => u.nickname.toLowerCase().includes(k) || u.phone.includes(k) || u.id.includes(k)
      );
    }
    return delay(paginate(list, q.page, q.pageSize));
  },
  async adminRecords(q) {
    let list = [...db.rechargeRecords].sort(byDateDesc("createdAt"));
    if (q.keyword) {
      const k = q.keyword.trim().toLowerCase();
      list = list.filter(
        (r) => r.orderNo.toLowerCase().includes(k) || r.userName.toLowerCase().includes(k)
      );
    }
    if (q.from) list = list.filter((r) => r.createdAt >= q.from);
    if (q.to) list = list.filter((r) => r.createdAt <= q.to + "T23:59:59");
    if (q.channel) list = list.filter((r) => r.channel === q.channel);
    if (q.status) list = list.filter((r) => r.status === q.status);
    return delay(paginate(list, q.page, q.pageSize));
  },
  async adminRecordDetail(id) {
    return delay(db.rechargeRecords.find((r) => r.id === id));
  },
  async adminAdjustBalance(userId, delta, reason) {
    const u = db.users.find((x) => x.id === userId);
    if (!u) throw new Error("\u7528\u6237\u4E0D\u5B58\u5728");
    if (!Number.isFinite(delta) || delta === 0) throw new Error("\u8C03\u6574\u91D1\u989D\u9700\u4E3A\u4E0D\u4E3A 0 \u7684\u6570\u5B57");
    const next = Number((u.balance + delta).toFixed(2));
    if (next < 0) throw new Error("\u8C03\u6574\u540E\u4F59\u989D\u4E0D\u80FD\u4E3A\u8D1F\u6570");
    u.balance = next;
    db.rechargeRecords.unshift({
      id: uid("rr"),
      orderNo: orderNo("AD"),
      userId: u.id,
      userName: u.nickname,
      amount: delta,
      bonus: 0,
      credited: delta,
      channel: "card",
      status: "paid",
      remark: `\u3010\u4EBA\u5DE5\u8C03\u6574\u3011${reason}`,
      createdAt: (/* @__PURE__ */ new Date()).toISOString()
    });
    persist();
    return delay(u);
  },
  async adminToggleUser(userId) {
    const u = db.users.find((x) => x.id === userId);
    if (!u) throw new Error("\u7528\u6237\u4E0D\u5B58\u5728");
    u.status = u.status === "active" ? "disabled" : "active";
    persist();
    return delay(u);
  },
  async adminStats() {
    const todayStr = ymd(/* @__PURE__ */ new Date());
    const monthStr = todayStr.slice(0, 7);
    const paid = db.rechargeRecords.filter((r) => r.status === "paid");
    const todayAmount = paid.filter((r) => r.createdAt.slice(0, 10) === todayStr).reduce((s, r) => s + r.amount, 0);
    const monthAmount = paid.filter((r) => r.createdAt.slice(0, 7) === monthStr).reduce((s, r) => s + r.amount, 0);
    const totalAmount = paid.reduce((s, r) => s + r.amount, 0);
    const paidMembers = db.users.filter((u) => u.totalRecharge > 0).length;
    return delay({ todayAmount, monthAmount, totalAmount, paidMembers });
  }
};

// scripts/smoke.ts
var pass = 0;
var fail = 0;
var ok = (name, cond, extra) => {
  if (cond) {
    pass++;
    console.log(`  \u2705 ${name}`);
  } else {
    fail++;
    console.log(`  \u274C ${name}`, extra ?? "");
  }
};
async function main() {
  resetAllData();
  console.log("\n\u30102\u3011\u5145\u503C\u6D41\u7A0B");
  const before = await auth.currentUser();
  const rec = await memberApi.recharge({ amount: 2e3, bonus: 300, channel: "wechat" });
  const after = await auth.currentUser();
  ok("\u8BB0\u5F55\u72B6\u6001 \u2192 \u5DF2\u652F\u4ED8", rec.status === "paid");
  ok("\u5230\u8D26 = 2000 + 300", rec.credited === 2300);
  ok("\u4F59\u989D +2300", after.balance === before.balance + 2300, `${before.balance}\u2192${after.balance}`);
  ok("\u7D2F\u8BA1\u5145\u503C +2000", after.totalRecharge === before.totalRecharge + 2e3, `${before.totalRecharge}\u2192${after.totalRecharge}`);
  console.log("\n\u30102\u3011\u6444\u5F71\u68DA\u9884\u7EA6");
  const st = (await studioApi.list())[0];
  const date = ymd(addDays(3));
  const b1 = await studioBookingApi.create({
    studioId: st.id,
    date,
    slots: ["10:00", "11:00"],
    people: 2,
    purpose: "\u6D4B\u8BD5",
    remark: "",
    contactName: "\u6D4B\u8BD5\u7528\u6237",
    phone: "13800009999",
    payMethod: "balance",
    balanceUsed: 0
  });
  ok("\u8BA2\u5355\u53F7\u751F\u6210", /^ST\d{8}\d{3}$/.test(b1.orderNo), b1.orderNo);
  ok("\u91D1\u989D = \u5355\u4EF7 \xD7 2 \u5C0F\u65F6", b1.amount === st.pricePerHour * 2, `${b1.amount}`);
  ok("\u4F59\u989D\u652F\u4ED8\uFF1A\u5168\u989D\u62B5\u6263\u3001\u73B0\u91D1 0", b1.balanceUsed === b1.amount && b1.cashPaid === 0);
  const taken = await studioBookingApi.takenSlots(st.id, date);
  ok("\u5DF2\u5360\u7528\u65F6\u6BB5\u53EF\u67E5", taken.includes("10:00") && taken.includes("11:00"), taken);
  let conflictCaught = false;
  try {
    await studioBookingApi.create({
      studioId: st.id,
      date,
      slots: ["11:00"],
      people: 1,
      purpose: "\u51B2\u7A81",
      remark: "",
      contactName: "x",
      phone: "13800009999",
      payMethod: "online",
      balanceUsed: 0
    });
  } catch (e) {
    conflictCaught = e.message.includes("\u5DF2\u88AB\u5360\u7528");
  }
  ok("\u91CD\u590D\u65F6\u6BB5\u88AB\u62D2\u7EDD\uFF08\u670D\u52A1\u7AEF\u4E8C\u6B21\u6821\u9A8C\uFF09", conflictCaught);
  const balBefore = (await auth.currentUser()).balance;
  const partial = await studioBookingApi.create({
    studioId: st.id,
    date,
    slots: ["14:00"],
    people: 1,
    purpose: "\u90E8\u5206\u62B5\u6263",
    remark: "",
    contactName: "\u6D4B\u8BD5\u7528\u6237",
    phone: "13800009999",
    payMethod: "balance_partial",
    balanceUsed: 100
  });
  ok("\u90E8\u5206\u62B5\u6263\uFF1A\u4F59\u989D 100", partial.balanceUsed === 100);
  ok("\u90E8\u5206\u62B5\u6263\uFF1A\u73B0\u91D1 = \u603B\u989D - 100", partial.cashPaid === partial.amount - 100);
  const balAfter = (await auth.currentUser()).balance;
  ok("\u8D26\u6237\u4F59\u989D\u540C\u6B65\u6263\u51CF 100", balAfter === balBefore - 100, `${balBefore}\u2192${balAfter}`);
  console.log("\n\u30103\u3011\u573A\u7167\u540D\u989D");
  const ev1 = (await eventApi.list())[0];
  const slot = ev1.slots.find((s) => s.left > 0);
  const leftBefore = slot.left;
  const bk = await eventApi.createBooking({
    eventId: ev1.id,
    slotId: slot.id,
    cosName: "\u6D4B\u8BD5CN",
    series: "\u6D4B\u8BD5\u4F5C\u54C1",
    contactName: "\u6D4B\u8BD5\u7528\u6237",
    phone: "13800009999",
    expectedShots: 20,
    remark: ""
  });
  ok("\u51ED\u8BC1\u7801\u683C\u5F0F", /^EV[A-Z0-9]{5}$/.test(bk.voucherCode), bk.voucherCode);
  const slot2 = (await eventApi.list())[0].slots.find((s) => s.id === slot.id);
  ok("\u540D\u989D -1", slot2.left === leftBefore - 1, `${leftBefore}\u2192${slot2.left}`);
  console.log("\n\u30104\u3011\u7EDF\u8BA1");
  const stats = await memberApi.adminStats();
  ok("\u7D2F\u8BA1\u5145\u503C\u7EDF\u8BA1 > 0", stats.totalAmount > 0, stats.totalAmount);
  ok("\u4ED8\u8D39\u4F1A\u5458\u6570 > 0", stats.paidMembers > 0, stats.paidMembers);
  console.log(`
\u7ED3\u679C\uFF1A${pass} \u901A\u8FC7 / ${fail} \u5931\u8D25`);
  if (fail > 0) process.exit(1);
}
main().catch((e) => {
  console.error(e);
  process.exit(1);
});

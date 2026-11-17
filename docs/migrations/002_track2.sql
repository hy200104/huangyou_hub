-- ============================================================
-- 轨道二：正片 / 场照（独立结算，与影棚的次卡体系互不相通）
-- 迁移文件必须幂等
-- ============================================================

CREATE TABLE IF NOT EXISTS photographer (
    id            TEXT PRIMARY KEY,
    store_id      TEXT NOT NULL REFERENCES store(id),
    name          TEXT NOT NULL,
    styles        TEXT NOT NULL DEFAULT '',   -- 逗号分隔
    bio           TEXT,
    avatar_from   TEXT NOT NULL DEFAULT '#E0B060',
    avatar_to     TEXT NOT NULL DEFAULT '#A97B2F',
    available     INTEGER NOT NULL DEFAULT 1,
    created_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS photo_package (
    id             TEXT PRIMARY KEY,
    photographer_id TEXT NOT NULL REFERENCES photographer(id) ON DELETE CASCADE,
    name           TEXT NOT NULL,
    hours          INTEGER NOT NULL DEFAULT 2,
    retouched      INTEGER NOT NULL DEFAULT 8,
    delivery       TEXT NOT NULL DEFAULT '7 个工作日',
    price_cents    INTEGER NOT NULL,
    sort_no        INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_pkg_ph ON photo_package(photographer_id, sort_no);

CREATE TABLE IF NOT EXISTS photo_order (
    id             TEXT PRIMARY KEY,
    order_no       TEXT NOT NULL UNIQUE,
    store_id       TEXT NOT NULL REFERENCES store(id),
    photographer_id TEXT NOT NULL REFERENCES photographer(id),
    package_id     TEXT REFERENCES photo_package(id),
    package_name   TEXT NOT NULL,
    customer_name  TEXT NOT NULL,
    phone          TEXT NOT NULL,
    wechat         TEXT,
    theme          TEXT,
    scene          TEXT CHECK (scene IN ('indoor','outdoor','both')),
    shoot_date     TEXT,
    period         TEXT CHECK (period IN ('morning','afternoon','evening')),
    costume        TEXT,
    hours          INTEGER NOT NULL DEFAULT 2,
    reference_url  TEXT,
    amount_cents   INTEGER NOT NULL,
    status         TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','scheduled','completed','cancelled')),
    admin_remark   TEXT,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_photo_order ON photo_order(store_id, status, created_at);

CREATE TABLE IF NOT EXISTS show_event (
    id          TEXT PRIMARY KEY,
    store_id    TEXT NOT NULL REFERENCES store(id),
    name        TEXT NOT NULL,
    event_date  TEXT NOT NULL,
    venue       TEXT,
    city        TEXT,
    open        INTEGER NOT NULL DEFAULT 1,
    created_at  TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS show_slot (
    id         TEXT PRIMARY KEY,
    event_id   TEXT NOT NULL REFERENCES show_event(id) ON DELETE CASCADE,
    time_range TEXT NOT NULL,
    total      INTEGER NOT NULL DEFAULT 8,
    left_count INTEGER NOT NULL DEFAULT 8,
    sort_no    INTEGER NOT NULL DEFAULT 0,
    CHECK (left_count >= 0)
);
CREATE INDEX IF NOT EXISTS idx_slot_event ON show_slot(event_id, sort_no);

CREATE TABLE IF NOT EXISTS event_order (
    id             TEXT PRIMARY KEY,
    order_no       TEXT NOT NULL UNIQUE,
    voucher_code   TEXT NOT NULL,
    store_id       TEXT NOT NULL REFERENCES store(id),
    event_id       TEXT NOT NULL REFERENCES show_event(id),
    slot_id        TEXT NOT NULL REFERENCES show_slot(id),
    customer_name  TEXT NOT NULL,
    phone          TEXT NOT NULL,
    cos_name       TEXT,
    series         TEXT,
    expected_shots INTEGER NOT NULL DEFAULT 10,
    remark         TEXT,
    amount_cents   INTEGER NOT NULL,
    is_mutual      INTEGER NOT NULL DEFAULT 0,   -- 1=互勉合作（0 元）
    status         TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','confirmed','completed','cancelled')),
    admin_remark   TEXT,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_event_order ON event_order(store_id, status, created_at);

-- 轨道二独立收款流水（与影棚的 payment_record 完全分开）
CREATE TABLE IF NOT EXISTS track2_payment (
    id           TEXT PRIMARY KEY,
    store_id     TEXT NOT NULL REFERENCES store(id),
    order_kind   TEXT NOT NULL CHECK (order_kind IN ('photo','event')),
    order_id     TEXT NOT NULL,
    amount_cents INTEGER NOT NULL,
    channel      TEXT NOT NULL DEFAULT 'mock'
                 CHECK (channel IN ('wechat','alipay','mock')),
    status       TEXT NOT NULL DEFAULT 'paid' CHECK (status IN ('paid','refunded')),
    created_at   TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_track2_pay ON track2_payment(store_id, order_kind, created_at);

-- ---------- 种子：两个摄影师 + 三个套餐 + 两个展会 ----------
INSERT OR IGNORE INTO photographer (id, store_id, name, styles, bio, available, created_at)
VALUES
 ('ph1','store-1','沈青','人像,胶片','八年人像经验，擅长自然光与胶片质感。',1,'2026-01-01 00:00:00'),
 ('ph2','store-1','陆离','时尚,硬光','商业时尚方向，硬光造型与色彩控制。',1,'2026-01-01 00:00:00');

INSERT OR IGNORE INTO photo_package (id, photographer_id, name, hours, retouched, delivery, price_cents, sort_no)
VALUES
 ('pk1','ph1','基础套餐',2,8,'7 个工作日',88000,1),
 ('pk2','ph1','精修套餐',3,16,'10 个工作日',148000,2),
 ('pk3','ph2','基础套餐',2,6,'7 个工作日',98000,1),
 ('pk4','ph2','全套（含服装妆造）',6,36,'18 个工作日',328000,2);

INSERT OR IGNORE INTO show_event (id, store_id, name, event_date, venue, city, open, created_at)
VALUES
 ('ev1','store-1','江城次元祭 2026','2026-04-18','武汉国际博览中心 B2 馆','武汉',1,'2026-01-01 00:00:00'),
 ('ev2','store-1','星海漫游祭','2026-05-02','武汉体育中心 一号馆','武汉',1,'2026-01-01 00:00:00');

INSERT OR IGNORE INTO show_slot (id, event_id, time_range, total, left_count, sort_no)
VALUES
 ('ev1s1','ev1','10:00-12:00',8,8,1),
 ('ev1s2','ev1','13:00-15:00',8,8,2),
 ('ev2s1','ev2','09:30-11:30',10,10,1),
 ('ev2s2','ev2','14:00-16:00',10,10,2);

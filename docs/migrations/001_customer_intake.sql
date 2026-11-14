-- 客户自助登记表（v1.1 新增）
-- 迁移文件必须幂等：每次启动都会执行一遍。
CREATE TABLE IF NOT EXISTS customer_intake (
    id             TEXT PRIMARY KEY,
    store_id       TEXT NOT NULL REFERENCES store(id),
    code           TEXT NOT NULL,
    name           TEXT NOT NULL,
    phone          TEXT NOT NULL,
    wechat         TEXT,
    gender         TEXT,
    service_item_id TEXT REFERENCES service_item(id),
    prefer_date    TEXT,
    note           TEXT,
    consent_at     TEXT NOT NULL,
    consent_version TEXT NOT NULL,
    status         TEXT NOT NULL DEFAULT 'pending',
    member_id      TEXT REFERENCES member(id),
    ip             TEXT,
    user_agent     TEXT,
    created_at     TEXT NOT NULL,
    handled_at     TEXT,
    handled_by     TEXT REFERENCES staff(id)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_intake_code ON customer_intake(store_id, code);
CREATE INDEX IF NOT EXISTS idx_intake_phone ON customer_intake(store_id, phone, created_at);
CREATE INDEX IF NOT EXISTS idx_intake_status ON customer_intake(store_id, status, created_at);

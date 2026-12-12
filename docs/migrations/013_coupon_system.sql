-- 兑换码模板表 (可自定义规则：影棚种类/次数/单次时长，场照次数/每单张数，正片次数/单次时长)
CREATE TABLE IF NOT EXISTS coupon_template (
    id                TEXT PRIMARY KEY,
    name              TEXT NOT NULL,
    description       TEXT,
    kind              TEXT NOT NULL CHECK (kind IN ('studio', 'event', 'photo', 'universal')),
    
    -- 权益配置 (JSON 格式，也可以散列为字段存储)
    -- studio: { studio_id: "...", times: 5, slot_hours: 2 }
    -- event: { times: 3, shots_per_time: 4 }
    -- photo: { times: 2, hours_per_time: 3 }
    rights_json       TEXT NOT NULL,
    
    valid_days        INTEGER NOT NULL DEFAULT 365, -- 兑换后生成的批次有效期天数
    expiry_at         TEXT,                         -- 模板本身过期时间，NULL 表示永不过期
    total_quantity    INTEGER NOT NULL DEFAULT 0,   -- 总发码量
    redeemed_count    INTEGER NOT NULL DEFAULT 0,   -- 已兑换量
    created_at        TEXT NOT NULL
);

-- 兑换码表 (绑定会员与状态)
CREATE TABLE IF NOT EXISTS coupon_code (
    id                TEXT PRIMARY KEY,
    code              TEXT NOT NULL UNIQUE,          -- 兑换码文本 (例如: C8K2-M9X4-P7Q1)
    template_id       TEXT NOT NULL REFERENCES coupon_template(id),
    status            TEXT NOT NULL DEFAULT 'active'
                      CHECK (status IN ('active', 'redeemed', 'expired', 'disabled')),
    
    member_id         TEXT REFERENCES member(id),     -- 兑换后绑定的会员 ID
    batch_id          TEXT REFERENCES times_batch(id), -- 兑换后生成的批次 ID
    redeemed_at       TEXT,                           -- 兑换时间
    created_at        TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_coupon_code ON coupon_code(code);
CREATE INDEX IF NOT EXISTS idx_coupon_template ON coupon_code(template_id);
CREATE INDEX IF NOT EXISTS idx_coupon_member ON coupon_code(member_id);

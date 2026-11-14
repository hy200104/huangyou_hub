-- 首页「充值活动」内容由后台维护
CREATE TABLE IF NOT EXISTS promotion (
    id         TEXT PRIMARY KEY,
    store_id   TEXT NOT NULL REFERENCES store(id),
    title      TEXT NOT NULL,
    subtitle   TEXT,
    detail     TEXT,
    badge      TEXT,                     -- 角标，如「限时」「新客」
    cta_label  TEXT,                     -- 按钮文字
    cta_link   TEXT,                     -- 按钮跳转，默认 /member
    active     INTEGER NOT NULL DEFAULT 1,
    sort_no    INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_promotion ON promotion(store_id, active, sort_no);

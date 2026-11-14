-- 公开接口的频率限制（防重复提交与刷单）
CREATE TABLE IF NOT EXISTS rate_limit (
    bucket       TEXT PRIMARY KEY,
    hits         INTEGER NOT NULL DEFAULT 0,
    window_start TEXT NOT NULL
);

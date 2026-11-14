-- 会员自助查询凭证：手机号 + 4 位取件码
CREATE TABLE IF NOT EXISTS member_session (
    token      TEXT PRIMARY KEY,
    member_id  TEXT NOT NULL REFERENCES member(id) ON DELETE CASCADE,
    ip         TEXT,
    created_at TEXT NOT NULL,
    expires_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_member_session ON member_session(expires_at);

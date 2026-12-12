-- 管理后台「确认充值」防重复点击：同一个 requestId 只落一单
--
-- 注意：本文件不写 ALTER TABLE。基线 schema.sql 已包含 idempotency_key 列，
-- 而 SQLite 的 ADD COLUMN 没有 IF NOT EXISTS —— 在新库上执行必然报
-- "duplicate column name"，导致整个迁移被跳过、台账缺失、每次启动刷错误日志。
-- 列的存在性由 db.dart 的 _ensureColumn 兜底（对老库同样生效），
-- 这里只负责把唯一索引建出来；索引本身走 IF NOT EXISTS，重复执行无害。
CREATE UNIQUE INDEX IF NOT EXISTS uq_recharge_idem
    ON recharge_order(store_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

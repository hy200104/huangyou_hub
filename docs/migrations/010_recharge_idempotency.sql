-- 管理后台「确认充值」防重复点击：同一个 requestId 只落一单
-- 老数据没有 idempotency_key，走唯一索引的 NULL 豁免（NULL 不参与唯一性）
ALTER TABLE recharge_order ADD COLUMN idempotency_key TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS uq_recharge_idem
    ON recharge_order(store_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

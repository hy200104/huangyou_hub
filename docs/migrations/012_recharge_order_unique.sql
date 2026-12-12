-- 充值订单号全局唯一索引
CREATE UNIQUE INDEX IF NOT EXISTS idx_recharge_order_no ON recharge_order(order_no);

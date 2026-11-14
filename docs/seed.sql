-- =============================================================
-- 初始化数据 seed.sql（单店首次安装时执行一次）
-- 执行：sqlite3 studio.db < seed.sql
-- =============================================================

-- 门店（单店，只有这一行）
INSERT INTO store (id, name, phone, address, created_at)
VALUES ('store-1', '尘光映画摄影工作室', '000-00000000', '', '2025-01-01 00:00:00');

-- 默认管理员
INSERT INTO staff (id, store_id, name, phone, role, status, created_at)
VALUES ('staff-owner', 'store-1', '老板', '', 'owner', 'active', '2025-01-01 00:00:00');

-- 影棚
-- 影棚：price_per_hour_cents 是「每档价」（一档 2 小时），默认 150 元
INSERT INTO studio (id, store_id, name, capacity, status, sort_no, price_per_hour_cents,
                    styles, area_sqm, description) VALUES
  ('studio-a', 'store-1', 'A 棚', 6, 'active', 1, 15000, '白棚,极简', 120, '纯白无影墙，带化妆间'),
  ('studio-b', 'store-1', 'B 棚', 6, 'active', 2, 15000, '实景,复古', 90, '实木复古场景，适合胶片');

-- 充值档次（自定义，可随时增删；单价 = pay/times）
INSERT INTO recharge_plan
  (id, store_id, name, pay_cents, total_times, expiry_months, active, sort_no, created_at)
VALUES
  ('plan-trial',   'store-1', '体验卡 600元/3次',   60000,  3, 12, 1, 1, '2025-01-01 00:00:00'),
  ('plan-normal',  'store-1', '标准卡 2000元/10次', 200000, 10, 12, 1, 2, '2025-01-01 00:00:00'),
  ('plan-premium', 'store-1', '尊享卡 3600元/20次', 360000, 20, 12, 1, 3, '2025-01-01 00:00:00');

-- -------------------------------------------------------------
-- 业务规则配置（改这些不用改代码）
-- -------------------------------------------------------------
INSERT INTO app_config (key, value, updated_at) VALUES
  -- 定金规则
  ('deposit_refund_days',            '7',  '2025-01-01 00:00:00'),  -- 拍摄日前 N 天
  ('deposit_refund_boundary_inclusive','1','2025-01-01 00:00:00'),  -- 1=第 N 天当天仍可退（含边界）
  ('refund_fee_percent',             '0',  '2025-01-01 00:00:00'),  -- 退款手续费百分比，0=全额退

  -- 次卡规则
  ('card_expiry_months',             '12', '2025-01-01 00:00:00'),  -- 默认有效期
  ('card_expiry_warn_days',          '30', '2025-01-01 00:00:00'),  -- 到期前提醒天数
  ('card_expire_action',             'void','2025-01-01 00:00:00'), -- void=过期作废 / extend=自动延期

  -- 结算规则
  ('allow_split_payment',            '1',  '2025-01-01 00:00:00'),  -- 1=允许次数+现金补差
  ('allow_multi_times_per_order',    '1',  '2025-01-01 00:00:00'),  -- 1=一单可扣多次
  ('discount_max_percent',           '100','2025-01-01 00:00:00'),  -- 店员最大折扣权限

  -- 运营
  ('backup_keep_days',               '30', '2025-01-01 00:00:00'),

  -- 部署（店内主机模式）
  ('server_bind',                    '0.0.0.0:8080', '2025-01-01 00:00:00'),
  ('backup_dir',                     '',   '2025-01-01 00:00:00'),  -- 留空=数据库同级 /backup

  -- 客户自助登记
  ('intake_enabled',                 '1',  '2025-01-01 00:00:00'),
  ('intake_notice_version',          'v1', '2025-01-01 00:00:00'),
  ('intake_rate_limit_per_hour',     '5',  '2025-01-01 00:00:00'),  -- 同 IP 每小时上限

  -- 安全（放到公网时把 auth_required 保持为 1）
  ('auth_required',                  '1',  '2025-01-01 00:00:00'),
  ('session_hours',                  '12', '2025-01-01 00:00:00'),
  ('cookie_secure',                  '0',  '2025-01-01 00:00:00'),  -- 上了 HTTPS 改成 1

  -- 腾讯文档（只写不读的报表层；默认关闭，P2 再开）
  ('tdoc_sync_enabled',              '0',  '2025-01-01 00:00:00'),  -- 1=日结后自动推送
  ('tdoc_spreadsheet_id',            '',   '2025-01-01 00:00:00'),  -- 目标智能表格 ID
  ('tdoc_sync_on_close',             '1',  '2025-01-01 00:00:00'),  -- 1=日结时推 / 0=仅手动
  ('tdoc_last_sync_date',            '',   '2025-01-01 00:00:00');

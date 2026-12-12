-- =============================================================
-- 影棚预约营业登记系统 · SQLite Schema v1.1
-- 业务定稿：
--   * 单店经营（store 表保留一行，便于日后扩展）
--   * 会员卡 = 次卡：充值金额全额换算成次数，可自定义档次，有效期 1 年
--   * 无赠送金额、无余额账户
--   * 结算模式二选一：定尾（定金+尾款） / 全款
--   * 允许「次数 + 现金补差」混用
--   * 定金：拍摄日前 7 天（含）以上可全额退
-- 约定：
--   * 金额 INTEGER，单位「分」；次数 INTEGER，单位「次」
--   * 时间 TEXT 'YYYY-MM-DD HH:MM:SS'；日期 TEXT 'YYYY-MM-DD'
-- 执行：sqlite3 studio.db < schema.sql
-- =============================================================

PRAGMA foreign_keys = ON;

-- -------------------------------------------------------------
-- 1. 组织与资源
-- -------------------------------------------------------------
CREATE TABLE store (
    id            TEXT PRIMARY KEY,
    name          TEXT NOT NULL,
    phone         TEXT,
    address       TEXT,
    created_at    TEXT NOT NULL
);

CREATE TABLE staff (
    id            TEXT PRIMARY KEY,
    store_id      TEXT NOT NULL REFERENCES store(id),
    name          TEXT NOT NULL,
    phone         TEXT,
    role          TEXT NOT NULL CHECK (role IN ('clerk','manager','owner','accountant')),
    login_name    TEXT,                          -- 后台登录账号，NULL = 不可登录
    pin_hash      TEXT,                          -- 密码哈希（PBKDF2）
    status        TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','disabled')),
    created_at    TEXT NOT NULL
);
CREATE INDEX idx_staff_store ON staff(store_id, status);

CREATE TABLE studio (
    id            TEXT PRIMARY KEY,
    store_id      TEXT NOT NULL REFERENCES store(id),
    name          TEXT NOT NULL,
    capacity      INTEGER NOT NULL DEFAULT 1,
    status        TEXT NOT NULL DEFAULT 'active'
                  CHECK (status IN ('active','maintenance','disabled')),
    sort_no       INTEGER NOT NULL DEFAULT 0,
    styles        TEXT,                                    -- 逗号分隔，如 白棚,极简
    area_sqm      INTEGER NOT NULL DEFAULT 0,
    description   TEXT,
    cover_from    TEXT NOT NULL DEFAULT '#2A2F3A',
    cover_to      TEXT NOT NULL DEFAULT '#12151C',
    cover_image   TEXT,                                    -- 相对路径，如 studio/xxx.jpg
    price_per_hour_cents INTEGER NOT NULL DEFAULT 15000   -- 每档价（一档 2 小时）
);

-- 服务项目/套餐；times_cost = 核销这个套餐要扣几次

-- -------------------------------------------------------------
-- 2. 会员（次卡模型）
-- -------------------------------------------------------------
CREATE TABLE member (
    id            TEXT PRIMARY KEY,
    store_id      TEXT NOT NULL REFERENCES store(id),
    name          TEXT NOT NULL,
    phone         TEXT NOT NULL,
    birthday      TEXT,
    wechat        TEXT,
    level         TEXT NOT NULL DEFAULT 'normal',
    pin_hash      TEXT,
    pin_plain     TEXT,                        -- 明文取件码，供店员告知顾客
    status        TEXT NOT NULL DEFAULT 'normal'
                  CHECK (status IN ('normal','frozen','closed')),
    note          TEXT,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);
CREATE UNIQUE INDEX uq_member_phone ON member(store_id, phone);
CREATE INDEX idx_member_name ON member(store_id, name);

-- 会员卡汇总（权威仍是 times_batch + card_txn，这里是事务内同步的缓存值）
CREATE TABLE member_card (
    member_id               TEXT PRIMARY KEY REFERENCES member(id),
    times_balance           INTEGER NOT NULL DEFAULT 0 CHECK (times_balance >= 0),
    lifetime_recharge_cents INTEGER NOT NULL DEFAULT 0,   -- 累计充值（GMV，非收入）
    version                 INTEGER NOT NULL DEFAULT 0,   -- 乐观锁
    updated_at              TEXT NOT NULL
);

-- 次数批次：一次充值产生一批，带独立有效期与适用范围，核销按「先到期先用」
CREATE TABLE times_batch (
    id                TEXT PRIMARY KEY,
    member_id         TEXT NOT NULL REFERENCES member(id),
    recharge_order_id TEXT REFERENCES recharge_order(id),
    total_times       INTEGER NOT NULL CHECK (total_times > 0),
    remaining_times   INTEGER NOT NULL CHECK (remaining_times >= 0),
    held_times     INTEGER NOT NULL DEFAULT 0,   -- 被预约冻结、暂不可用的次数
    unit_value_cents  INTEGER NOT NULL DEFAULT 0,   -- 单次折算金额，收入口径
    expiry_date       TEXT NOT NULL,                -- 充值日 + 12 个月
    scope_json        TEXT,                         -- NULL = 通用；否则限定范围
    status            TEXT NOT NULL DEFAULT 'active'
                      CHECK (status IN ('active','exhausted','expired','void')),
    created_at        TEXT NOT NULL,
    CHECK (remaining_times <= total_times)
);
CREATE INDEX idx_batch_member ON times_batch(member_id, status, expiry_date);

-- 次卡流水（权威账）
CREATE TABLE card_txn (
    id            TEXT PRIMARY KEY,
    member_id     TEXT NOT NULL REFERENCES member(id),
    change_times  INTEGER NOT NULL,          -- 正入负出
    times_after   INTEGER NOT NULL,
    value_cents   INTEGER NOT NULL DEFAULT 0,-- 本次变动对应金额（收入/退款口径）
    biz_type      TEXT NOT NULL CHECK (biz_type IN
                    ('recharge','consume','revoke','refund','expire','adjust')),
    biz_id        TEXT,                      -- recharge_order / settlement
    batch_id      TEXT REFERENCES times_batch(id),
    operator_id   TEXT REFERENCES staff(id),
    note          TEXT,
    created_at    TEXT NOT NULL
);
CREATE INDEX idx_txn_member ON card_txn(member_id, created_at);
CREATE INDEX idx_txn_biz ON card_txn(biz_type, biz_id);

-- -------------------------------------------------------------
-- 3. 充值（金额 → 次数）
-- -------------------------------------------------------------
-- 自定义档次：前台可自由增删，不写死枚举
CREATE TABLE recharge_plan (
    id             TEXT PRIMARY KEY,
    store_id       TEXT NOT NULL REFERENCES store(id),
    name           TEXT NOT NULL,
    pay_cents      INTEGER NOT NULL CHECK (pay_cents > 0),
    total_times    INTEGER NOT NULL CHECK (total_times > 0),
    expiry_months  INTEGER NOT NULL DEFAULT 12 CHECK (expiry_months > 0),
    scope_json     TEXT,
    active         INTEGER NOT NULL DEFAULT 1,
    sort_no        INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT NOT NULL
);

CREATE TABLE recharge_order (
    id               TEXT PRIMARY KEY,
    order_no         TEXT NOT NULL UNIQUE,
    store_id         TEXT NOT NULL REFERENCES store(id),
    member_id        TEXT REFERENCES member(id),           -- NULL = 待确认，确认到账时才建会员
    plan_id          TEXT REFERENCES recharge_plan(id),  -- NULL = 手工临时档次
    pay_cents        INTEGER NOT NULL CHECK (pay_cents > 0),
    total_times      INTEGER NOT NULL CHECK (total_times > 0),
    unit_value_cents INTEGER NOT NULL,     -- = round(pay / times)，收入分摊单价
    expiry_date      TEXT NOT NULL,
    pay_channel      TEXT NOT NULL CHECK (pay_channel IN
                       ('cash','wechat','alipay','pos','transfer')),
    status           TEXT NOT NULL DEFAULT 'paid'
                     CHECK (status IN ('pending','paid','revoked')),
    phone            TEXT,                                -- 下单手机号（确认到账前就要能联系）
    idempotency_key  TEXT,                                -- 幂等键：同一 requestId 只落一单
    contact_name     TEXT,
    confirm_code     TEXT,                                -- 顾客付款备注用的短码
    paid_at          TEXT,
    confirmed_by     TEXT REFERENCES staff(id),
    operator_id      TEXT REFERENCES staff(id),
    remark           TEXT,
    created_at       TEXT NOT NULL,
    revoked_at       TEXT,
    revoked_by       TEXT REFERENCES staff(id),
    revoke_reason    TEXT
);
CREATE INDEX idx_recharge_member ON recharge_order(member_id, created_at);
CREATE UNIQUE INDEX idx_recharge_order_no ON recharge_order(order_no);

-- 兑换码模板表
CREATE TABLE coupon_template (
    id                TEXT PRIMARY KEY,
    name              TEXT NOT NULL,
    description       TEXT,
    kind              TEXT NOT NULL CHECK (kind IN ('studio', 'event', 'photo', 'universal')),
    rights_json       TEXT NOT NULL,
    valid_days        INTEGER NOT NULL DEFAULT 365,
    expiry_at         TEXT,
    total_quantity    INTEGER NOT NULL DEFAULT 0,
    redeemed_count    INTEGER NOT NULL DEFAULT 0,
    created_at        TEXT NOT NULL
);

-- 兑换码表
CREATE TABLE coupon_code (
    id                TEXT PRIMARY KEY,
    code              TEXT NOT NULL UNIQUE,
    template_id       TEXT NOT NULL REFERENCES coupon_template(id),
    status            TEXT NOT NULL DEFAULT 'active'
                      CHECK (status IN ('active', 'redeemed', 'expired', 'disabled')),
    member_id         TEXT REFERENCES member(id),
    batch_id          TEXT REFERENCES times_batch(id),
    redeemed_at       TEXT,
    created_at        TEXT NOT NULL
);

CREATE UNIQUE INDEX uq_coupon_code ON coupon_code(code);
CREATE INDEX idx_coupon_template ON coupon_code(template_id);
CREATE INDEX idx_coupon_member ON coupon_code(member_id);

-- -------------------------------------------------------------
-- 4. 预约
-- -------------------------------------------------------------
CREATE TABLE booking (
    id                      TEXT PRIMARY KEY,
    order_no                TEXT NOT NULL UNIQUE,
    store_id                TEXT NOT NULL REFERENCES store(id),
    studio_id               TEXT NOT NULL REFERENCES studio(id),
    member_id               TEXT REFERENCES member(id),   -- NULL = 非会员散客
    service_item_id         TEXT,                         -- 历史字段：服务项目已退役，恒为 NULL
    customer_name           TEXT NOT NULL,
    customer_phone          TEXT,
    start_at                TEXT NOT NULL,
    end_at                  TEXT NOT NULL,

    pay_method              TEXT NOT NULL DEFAULT 'online',
    times_held              INTEGER NOT NULL DEFAULT 0,   -- 该单冻结的次数

    settle_mode             TEXT NOT NULL
                            CHECK (settle_mode IN ('deposit_balance','full')),

    list_amount_cents       INTEGER NOT NULL DEFAULT 0,
    discount_cents          INTEGER NOT NULL DEFAULT 0,
    total_amount_cents      INTEGER NOT NULL DEFAULT 0,   -- 应收 = 原价 - 折扣

    deposit_required_cents  INTEGER NOT NULL DEFAULT 0,
    deposit_paid_cents      INTEGER NOT NULL DEFAULT 0,
    deposit_refunded_cents  INTEGER NOT NULL DEFAULT 0,
    deposit_forfeited_cents INTEGER NOT NULL DEFAULT 0,
    deposit_refund_deadline TEXT,        -- = 拍摄日期 - 7 天，创建时算好

    status                  TEXT NOT NULL DEFAULT 'draft'
                            CHECK (status IN ('draft','pending_deposit','confirmed',
                                              'arrived','served','completed',
                                              'cancelled','no_show','expired')),
    source                  TEXT NOT NULL DEFAULT 'walk_in'
                            CHECK (source IN ('walk_in','phone','wechat','referral')),
    operator_id             TEXT REFERENCES staff(id),
    cancel_reason           TEXT,
    remark                  TEXT,
    created_at              TEXT NOT NULL,
    updated_at              TEXT NOT NULL,

    CHECK (end_at > start_at),
    -- 全款模式不允许有定金
    CHECK (settle_mode <> 'full' OR deposit_required_cents = 0)
);
CREATE INDEX idx_booking_studio_time ON booking(studio_id, start_at, end_at);
CREATE INDEX idx_booking_member ON booking(member_id, start_at);
CREATE INDEX idx_booking_status ON booking(store_id, status, start_at);

CREATE TABLE booking_status_log (
    id          TEXT PRIMARY KEY,
    booking_id  TEXT NOT NULL REFERENCES booking(id),
    from_status TEXT,
    to_status   TEXT NOT NULL,
    operator_id TEXT REFERENCES staff(id),
    note        TEXT,
    created_at  TEXT NOT NULL
);
CREATE INDEX idx_bsl_booking ON booking_status_log(booking_id, created_at);

-- -------------------------------------------------------------
-- 5. 核销结算
-- -------------------------------------------------------------
CREATE TABLE settlement (
    id                    TEXT PRIMARY KEY,
    order_no              TEXT NOT NULL UNIQUE,
    store_id              TEXT NOT NULL REFERENCES store(id),
    booking_id            TEXT REFERENCES booking(id),   -- NULL = 散客直接到店
    member_id             TEXT REFERENCES member(id),
    customer_name         TEXT,
    customer_phone        TEXT,

    settle_mode           TEXT NOT NULL
                          CHECK (settle_mode IN ('deposit_balance','full')),

    list_amount_cents     INTEGER NOT NULL DEFAULT 0,
    discount_cents        INTEGER NOT NULL DEFAULT 0,
    total_amount_cents    INTEGER NOT NULL DEFAULT 0,   -- 营业收入 = 原价 - 折扣
    deposit_applied_cents INTEGER NOT NULL DEFAULT 0,   -- 定金抵扣

    times_used            INTEGER NOT NULL DEFAULT 0,   -- 扣了几次
    times_value_cents     INTEGER NOT NULL DEFAULT 0,   -- 次数折算金额
    cash_amount_cents     INTEGER NOT NULL DEFAULT 0,   -- 现金/微信等补差
    due_amount_cents      INTEGER NOT NULL DEFAULT 0,   -- 本次应收 = total - deposit
    paid_amount_cents     INTEGER NOT NULL DEFAULT 0,   -- 本次实收 = times_value + cash

    status                TEXT NOT NULL DEFAULT 'pending'
                          CHECK (status IN ('pending','settled','refunded','cancelled')),
    discount_by           TEXT REFERENCES staff(id),
    remark                TEXT,
    settled_at            TEXT,
    created_at            TEXT NOT NULL,
    operator_id           TEXT REFERENCES staff(id),

    CHECK (times_value_cents + cash_amount_cents = paid_amount_cents)
);
-- 幂等兜底：一张预约只能核销一次
CREATE UNIQUE INDEX uq_settlement_booking ON settlement(booking_id)
    WHERE booking_id IS NOT NULL;
CREATE INDEX idx_settlement_date ON settlement(store_id, settled_at);

CREATE TABLE settlement_item (
    id               TEXT PRIMARY KEY,
    settlement_id    TEXT NOT NULL REFERENCES settlement(id) ON DELETE CASCADE,
    service_item_id  TEXT,                          -- 历史字段：恒为 NULL
    name_snapshot    TEXT NOT NULL,
    qty              INTEGER NOT NULL DEFAULT 1 CHECK (qty > 0),
    times_cost       INTEGER NOT NULL DEFAULT 0,   -- 本行扣了几次
    unit_price_cents INTEGER NOT NULL DEFAULT 0,
    amount_cents     INTEGER NOT NULL DEFAULT 0,
    sort_no          INTEGER NOT NULL DEFAULT 0
);

-- -------------------------------------------------------------
-- 6. 资金流水 / 记账
-- -------------------------------------------------------------
CREATE TABLE payment_record (
    id           TEXT PRIMARY KEY,
    store_id     TEXT NOT NULL REFERENCES store(id),

    -- 业务类型
    biz_type     TEXT NOT NULL CHECK (biz_type IN
                   ('recharge',          -- 会员充值
                    'booking_deposit',   -- 预约定金
                    'settlement',        -- 结算收款（尾款/全款/现金补差）
                    'deposit_refund',    -- 退定金
                    'deposit_forfeit',   -- 定金没收
                    'other_income')),    -- 加卖/其他收入
    biz_id       TEXT NOT NULL,          -- 关联单据 ID（recharge_order / booking / settlement）

    -- 收款阶段：定金 / 尾款 / 全款 / 退款 / 没收 / 充值预收
    stage        TEXT NOT NULL CHECK (stage IN
                   ('deposit','balance','full','refund','forfeit','prepaid')),

    channel      TEXT NOT NULL CHECK (channel IN
                   ('cash','wechat','alipay','pos','transfer','member_times')),

    amount_cents INTEGER NOT NULL,      -- 正入账，负流出
    is_external  INTEGER NOT NULL DEFAULT 1,  -- 1=外部资金（进现金流报表）；0=次数折抵
    txn_id       TEXT REFERENCES card_txn(id),

    operator_id  TEXT REFERENCES staff(id),
    terminal     TEXT,
    remark       TEXT,
    created_at   TEXT NOT NULL
);
CREATE INDEX idx_pay_date ON payment_record(store_id, created_at);
CREATE INDEX idx_pay_biz ON payment_record(biz_type, biz_id);
CREATE INDEX idx_pay_stage ON payment_record(store_id, stage, created_at);

CREATE TABLE expense (
    id           TEXT PRIMARY KEY,
    store_id     TEXT NOT NULL REFERENCES store(id),
    expense_date TEXT NOT NULL,
    category     TEXT NOT NULL CHECK (category IN
                   ('rent','salary','supplies','marketing','utility','other')),
    amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
    pay_channel  TEXT NOT NULL CHECK (pay_channel IN
                   ('cash','wechat','alipay','pos','transfer')),
    voucher_path TEXT,
    note         TEXT,
    operator_id  TEXT REFERENCES staff(id),
    created_at   TEXT NOT NULL
);
CREATE INDEX idx_expense_date ON expense(store_id, expense_date);

-- 日结：生成即锁定
CREATE TABLE day_close (
    id                   TEXT PRIMARY KEY,
    store_id             TEXT NOT NULL REFERENCES store(id),
    biz_date             TEXT NOT NULL,

    cash_cents           INTEGER NOT NULL DEFAULT 0,
    wechat_cents         INTEGER NOT NULL DEFAULT 0,
    alipay_cents         INTEGER NOT NULL DEFAULT 0,
    pos_cents            INTEGER NOT NULL DEFAULT 0,
    transfer_cents       INTEGER NOT NULL DEFAULT 0,

    recharge_cents       INTEGER NOT NULL DEFAULT 0,   -- 充值实收（预收，非收入）
    deposit_cents        INTEGER NOT NULL DEFAULT 0,   -- 定金
    balance_cents        INTEGER NOT NULL DEFAULT 0,   -- 尾款
    full_cents           INTEGER NOT NULL DEFAULT 0,   -- 全款
    refund_cents         INTEGER NOT NULL DEFAULT 0,   -- 退款（含退定金）
    forfeit_cents        INTEGER NOT NULL DEFAULT 0,   -- 没收定金

    revenue_cents        INTEGER NOT NULL DEFAULT 0,   -- 营业收入（核销口径）
    times_used           INTEGER NOT NULL DEFAULT 0,
    order_count          INTEGER NOT NULL DEFAULT 0,

    liability_times      INTEGER NOT NULL DEFAULT 0,   -- 期末未消耗次数
    liability_cents      INTEGER NOT NULL DEFAULT 0,   -- 期末储值负债
    deposit_liability_cents INTEGER NOT NULL DEFAULT 0,-- 期末未核销定金

    closed_by            TEXT REFERENCES staff(id),
    closed_at            TEXT NOT NULL,
    is_locked            INTEGER NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX uq_day_close ON day_close(store_id, biz_date);

CREATE TABLE audit_log (
    id           TEXT PRIMARY KEY,
    store_id     TEXT,
    operator_id  TEXT,
    action       TEXT NOT NULL,
    entity_type  TEXT NOT NULL,
    entity_id    TEXT NOT NULL,
    before_json  TEXT,
    after_json   TEXT,
    terminal     TEXT,
    created_at   TEXT NOT NULL
);
CREATE INDEX idx_audit_entity ON audit_log(entity_type, entity_id, created_at);

CREATE TABLE app_config (
    key        TEXT PRIMARY KEY,
    value      TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

-- 客户自助登记（公开表单提交，前台审核后转会员/预约）
-- 设计要点：客户只能写、不能读；一律先落这张表，不直接进 member，
-- 避免未核实的记录污染会员库，也避免客户之间互相看到资料。
CREATE TABLE customer_intake (
    id             TEXT PRIMARY KEY,
    store_id       TEXT NOT NULL REFERENCES store(id),
    code           TEXT NOT NULL,                 -- 4 位短码，给客户口头核对
    name           TEXT NOT NULL,
    phone          TEXT NOT NULL,
    wechat         TEXT,
    gender         TEXT CHECK (gender IN ('female','male','other') OR gender IS NULL),
    prefer_date    TEXT,                          -- 期望拍摄日期
    note           TEXT,                          -- 特殊要求
    consent_at     TEXT NOT NULL,                 -- 同意收集个人信息的时间
    consent_version TEXT NOT NULL,                -- 隐私条款版本
    status         TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','converted','ignored')),
    member_id      TEXT REFERENCES member(id),    -- 转成会员后回填
    ip             TEXT,
    user_agent     TEXT,
    created_at     TEXT NOT NULL,
    handled_at     TEXT,
    handled_by     TEXT REFERENCES staff(id)
);
CREATE UNIQUE INDEX uq_intake_code ON customer_intake(store_id, code);
CREATE INDEX idx_intake_phone ON customer_intake(store_id, phone, created_at);
CREATE INDEX idx_intake_status ON customer_intake(store_id, status, created_at);

-- 登录会话（放到公网后必需）
CREATE TABLE app_session (
    token       TEXT PRIMARY KEY,          -- 随机 32 字节，base64url
    staff_id    TEXT NOT NULL REFERENCES staff(id),
    ip          TEXT,
    user_agent  TEXT,
    created_at  TEXT NOT NULL,
    expires_at  TEXT NOT NULL
);
CREATE INDEX idx_session_expiry ON app_session(expires_at);

-- 腾讯文档推送日志：保证同一日期不重复推送（单向，只写不读）
CREATE TABLE report_push_log (
    id           TEXT PRIMARY KEY,
    store_id     TEXT NOT NULL REFERENCES store(id),
    biz_date     TEXT NOT NULL,
    target       TEXT NOT NULL DEFAULT 'tencent_doc'
                 CHECK (target IN ('tencent_doc','xlsx_export')),
    dataset      TEXT NOT NULL CHECK (dataset IN ('payment','consume','liability')),
    row_count    INTEGER NOT NULL DEFAULT 0,
    status       TEXT NOT NULL DEFAULT 'pending'
                 CHECK (status IN ('pending','success','failed')),
    error_msg    TEXT,
    operator_id  TEXT REFERENCES staff(id),
    created_at   TEXT NOT NULL,
    finished_at  TEXT
);
CREATE UNIQUE INDEX uq_push_log ON report_push_log(biz_date, target, dataset);

-- -------------------------------------------------------------
-- 7. 报表视图
-- -------------------------------------------------------------

-- 现金流：只含外部资金，按通道 × 阶段 × 业务类型
CREATE VIEW v_daily_payment AS
SELECT store_id,
       substr(created_at, 1, 10) AS biz_date,
       channel,
       stage,
       biz_type,
       SUM(amount_cents) AS amount_cents,
       COUNT(*)          AS cnt
FROM payment_record
WHERE is_external = 1
GROUP BY store_id, biz_date, channel, stage, biz_type;

-- 营业收入：核销口径（权责发生制）
CREATE VIEW v_daily_revenue AS
SELECT store_id,
       substr(settled_at, 1, 10) AS biz_date,
       SUM(total_amount_cents)   AS revenue_cents,
       SUM(times_used)           AS times_used,
       SUM(cash_amount_cents)    AS cash_part_cents,
       SUM(times_value_cents)    AS times_part_cents,
       COUNT(*)                  AS order_count
FROM settlement
WHERE status = 'settled'
GROUP BY store_id, biz_date;

-- 储值负债：未消耗的次数及其折算金额
CREATE VIEW v_member_liability AS
SELECT m.store_id,
       COUNT(DISTINCT b.member_id)                   AS member_cnt,
       SUM(b.remaining_times)                         AS times_left,
       SUM(b.remaining_times * b.unit_value_cents)    AS liability_cents
FROM times_batch b
JOIN member m ON m.id = b.member_id
WHERE b.status = 'active' AND b.remaining_times > 0
GROUP BY m.store_id;

-- 定金负债：已收但尚未核销/未退/未没收的定金（核销后定金已转收入，不再计入）
CREATE VIEW v_deposit_liability AS
SELECT store_id,
       COUNT(*) AS booking_cnt,
       SUM(deposit_paid_cents - deposit_refunded_cents - deposit_forfeited_cents)
           AS deposit_cents
FROM booking
WHERE status IN ('pending_deposit','confirmed','arrived')
GROUP BY store_id;

-- -------------------------------------------------------------
-- 次数冻结：下单占次数（可用 = remaining_times - held_times）
-- -------------------------------------------------------------
CREATE TABLE IF NOT EXISTS times_hold (
    id          TEXT PRIMARY KEY,
    store_id    TEXT NOT NULL REFERENCES store(id),
    booking_id  TEXT NOT NULL REFERENCES booking(id),
    member_id   TEXT NOT NULL REFERENCES member(id),
    batch_id    TEXT NOT NULL REFERENCES times_batch(id),
    times       INTEGER NOT NULL CHECK (times > 0),
    status      TEXT NOT NULL DEFAULT 'held'
                CHECK (status IN ('held','released','consumed')),
    created_at  TEXT NOT NULL,
    closed_at   TEXT
);
CREATE INDEX IF NOT EXISTS idx_hold_booking ON times_hold(booking_id, status);
CREATE INDEX IF NOT EXISTS idx_hold_batch ON times_hold(batch_id, status);

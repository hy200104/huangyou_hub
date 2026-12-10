-- 1) 每日常角色 + 2) 登录日志设备信息 + 3) 会员注册通道

-- 场照：每一天的角色
ALTER TABLE event_order_item ADD COLUMN series TEXT;
UPDATE event_order_item
   SET series = (SELECT o.series FROM event_order o WHERE o.id = event_order_item.order_id)
 WHERE series IS NULL;

-- 登录日志：设备名 / 操作系统 / 机型
ALTER TABLE audit_log ADD COLUMN device_name TEXT;
ALTER TABLE audit_log ADD COLUMN os_name TEXT;
ALTER TABLE audit_log ADD COLUMN device_model TEXT;

-- 会员注册通道：track2=场照/正片，studio=预约影棚；其余留空表示未知
ALTER TABLE member ADD COLUMN source TEXT;

-- 旧会员按已有单据回填来源
UPDATE member
   SET source = 'studio'
 WHERE source IS NULL
   AND EXISTS (SELECT 1 FROM booking b WHERE b.member_id = member.id OR b.customer_phone = member.phone);

UPDATE member
   SET source = 'track2'
 WHERE source IS NULL
   AND (
     EXISTS (SELECT 1 FROM photo_order p WHERE p.phone = member.phone)
     OR EXISTS (SELECT 1 FROM event_order e WHERE e.phone = member.phone)
   );

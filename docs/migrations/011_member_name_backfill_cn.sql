-- 场照注册的会员昵称回填：把仍是「下单时 QQ」的昵称改成 CN
UPDATE member
SET name = (
  SELECT e.cos_name FROM event_order e
  WHERE e.phone = member.phone AND e.cos_name IS NOT NULL AND e.cos_name != ''
  ORDER BY e.created_at DESC LIMIT 1
)
WHERE source = 'track2'
  AND EXISTS (
    SELECT 1 FROM event_order e
    WHERE e.phone = member.phone
      AND e.customer_name = member.name
      AND e.cos_name IS NOT NULL AND e.cos_name != ''
  );

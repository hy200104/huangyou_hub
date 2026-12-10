-- 补写历史展会里没有日期的时段（多天展会改造前创建的数据）
UPDATE show_slot
   SET slot_date = (SELECT event_date FROM show_event WHERE id = show_slot.event_id)
 WHERE slot_date IS NULL
   AND EXISTS (SELECT 1 FROM show_event WHERE id = show_slot.event_id);

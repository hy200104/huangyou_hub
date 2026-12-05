-- 场照支持多天：时段归属到具体日期，订单可包含多个时段
ALTER TABLE show_slot ADD COLUMN slot_date TEXT;

UPDATE show_slot
   SET slot_date = (SELECT event_date FROM show_event WHERE id = show_slot.event_id)
 WHERE slot_date IS NULL;

CREATE TABLE IF NOT EXISTS event_order_item (
    id             TEXT PRIMARY KEY,
    order_id       TEXT NOT NULL REFERENCES event_order(id) ON DELETE CASCADE,
    slot_id        TEXT NOT NULL REFERENCES show_slot(id),
    slot_date      TEXT NOT NULL,
    time_range     TEXT NOT NULL,
    expected_shots INTEGER NOT NULL DEFAULT 1,
    amount_cents   INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_eoi_order ON event_order_item(order_id);
CREATE INDEX IF NOT EXISTS idx_slot_date ON show_slot(event_id, slot_date, sort_no);

-- 历史订单补一条明细，保证老单也能显示日期时段
INSERT INTO event_order_item (id, order_id, slot_id, slot_date, time_range, expected_shots, amount_cents, created_at)
SELECT 'eoi' || substr(o.id, 3), o.id, o.slot_id,
       COALESCE(s.slot_date, e.event_date, ''), COALESCE(s.time_range, ''),
       o.expected_shots, o.amount_cents, o.created_at
  FROM event_order o
  LEFT JOIN show_slot s ON s.id = o.slot_id
  LEFT JOIN show_event e ON e.id = o.event_id
 WHERE NOT EXISTS (SELECT 1 FROM event_order_item i WHERE i.order_id = o.id);

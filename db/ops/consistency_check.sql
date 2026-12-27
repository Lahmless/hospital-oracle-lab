-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 따로 저장한 합계가 원래 기록과 맞는지 확인한다. HOSP 계정으로 실행한다. 모두 0이어야 정상이다.
SET FEEDBACK OFF PAGESIZE 100 LINESIZE 120
COLUMN item FORMAT A46
SELECT '예약 인원과 방문 수가 다른 진료 시간' item, COUNT(*) cnt
FROM   clinic_slot s LEFT JOIN (SELECT slot_id, COUNT(*) n FROM visit WHERE status <> 'X' GROUP BY slot_id) v ON v.slot_id = s.slot_id
WHERE  s.booked_cnt <> NVL(v.n, 0)
UNION ALL
SELECT '낸 금액과 수납 합계가 다른 청구', COUNT(*)
FROM   bill b LEFT JOIN (SELECT bill_id, SUM(DECODE(pay_type, 'P', amount, -amount)) n FROM payment GROUP BY bill_id) p ON p.bill_id = b.bill_id
WHERE  b.paid_amt <> NVL(p.n, 0)
UNION ALL
SELECT '청구 금액과 항목 합계가 다른 청구', COUNT(*)
FROM   bill b JOIN (SELECT bill_id, SUM(amount) n FROM bill_item GROUP BY bill_id) i ON i.bill_id = b.bill_id
WHERE  b.covered_amt + b.uncovered_amt <> i.n
UNION ALL
SELECT '완료했는데 청구가 없는 방문', COUNT(*)
FROM   visit v WHERE v.status = 'C' AND NOT EXISTS (SELECT 1 FROM bill b WHERE b.visit_id = v.visit_id)
UNION ALL
SELECT '마감 금액과 수납 합계가 다른 날', COUNT(*)
FROM   daily_close c LEFT JOIN (SELECT pay_date, SUM(DECODE(pay_type, 'P', amount, -amount)) n FROM payment GROUP BY pay_date) p ON p.pay_date = c.close_date
WHERE  c.status = 'C' AND c.net_amt <> NVL(p.n, 0);
EXIT

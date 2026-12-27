-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 가상 데이터: 환자 10만 명, 방문 약 100만 건과 처방·청구·수납. HOSP 계정으로 실행한다.
-- 난수 대신 ORA_HASH를 써서 언제 실행해도 같은 데이터가 나온다. 진료는 평일에만 있다.
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET FEEDBACK OFF SERVEROUTPUT ON TIMING OFF DEFINE OFF
ALTER SESSION SET WORKAREA_SIZE_POLICY = AUTO;

DECLARE n NUMBER; BEGIN
  SELECT COUNT(*) INTO n FROM patient WHERE ROWNUM = 1;
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20099, '이미 환자 데이터가 있습니다. 빈 상태에서만 실행합니다.'); END IF;
END;
/

-- 수납 약 90만 행마다 날짜 잠금을 잡지 않도록 트리거를 잠시 끈다. 끝나면 다시 켠다
ALTER TRIGGER trg_payment_guard DISABLE;

PROMPT 환자 100,000명
INSERT /*+ APPEND */ INTO patient (patient_id, patient_no, patient_name, birth_date, sex, phone)
SELECT id, TO_CHAR(id, 'FM00000000'), '가상환자' || TO_CHAR(id, 'FM000000'),
       DATE '2026-06-30' - TRUNC(ORA_HASH(id, 999999, 1) / 1000000 * 32850),
       CASE WHEN ORA_HASH(id, 1, 2) = 0 THEN 'M' ELSE 'F' END,
       '010-0000-' || TO_CHAR(ORA_HASH(id, 9999, 3), 'FM0000')
FROM  (SELECT LEVEL id FROM dual CONNECT BY LEVEL <= 100000);
COMMIT;

PROMPT 진료 시간 (의사 40명, 평일마다 16번, 정원 3명)
INSERT INTO clinic_slot (slot_id, doctor_id, slot_start, capacity, booked_cnt)
SELECT ROW_NUMBER() OVER (ORDER BY d.day, t.no, r.doctor_id), r.doctor_id,
       d.day + CASE WHEN t.no <= 6 THEN 9/24 + (t.no - 1)/48 ELSE 13/24 + (t.no - 7)/48 END, 3, 0
FROM  (SELECT DATE '2024-01-01' + LEVEL - 1 day FROM dual CONNECT BY LEVEL <= DATE '2027-01-15' - DATE '2024-01-01' + 1) d
CROSS JOIN (SELECT LEVEL no FROM dual CONNECT BY LEVEL <= 16) t
CROSS JOIN doctor r
WHERE  TRUNC(d.day) - TRUNC(d.day, 'IW') < 5;
COMMIT;

PROMPT 방문
-- 진료 시간마다 세 자리를 놓고 약 3분의 2를 채운다. 자주 오는 환자가 있도록 번호가 작은 쪽에 몰아 준다
INSERT INTO visit (visit_id, visit_date, patient_id, slot_id, dept_code, copay_type, status, created_at)
SELECT ROW_NUMBER() OVER (ORDER BY x.slot_id, x.seat), x.day, p.patient_id, x.slot_id, x.dept_code,
       CASE WHEN x.day < ADD_MONTHS(p.birth_date, 12) THEN 'INFANT'
            WHEN p.sex = 'F' AND x.dept_code = 'OG' AND MONTHS_BETWEEN(x.day, p.birth_date) BETWEEN 240 AND 540 AND x.r2 < 0.4 THEN 'PREGNANT'
            WHEN x.r2 > 0.99 THEN 'SELF' ELSE 'GENERAL' END,
       CASE WHEN x.r3 < 0.08 THEN 'X' WHEN x.day >= DATE '2026-12-26' THEN 'R' ELSE 'C' END,
       x.slot_start - 1 - TRUNC(x.r2 * 14)
FROM  (SELECT s.slot_id, s.slot_start, TRUNC(s.slot_start) day, r.dept_code, k.seat,
              ORA_HASH(s.slot_id * 10 + k.seat, 999999, 12) / 1000000 r2,
              ORA_HASH(s.slot_id * 10 + k.seat, 999999, 13) / 1000000 r3,
              -- 같은 진료 시간 안에서는 환자가 겹치지 않는다
              1 + MOD(TRUNC(100000 * POWER(ORA_HASH(s.slot_id, 999999, 14) / 1000000, 1.6)) + k.seat * 7919, 100000) patient_id
       FROM   clinic_slot s
       JOIN   doctor r ON r.doctor_id = s.doctor_id
       CROSS  JOIN (SELECT LEVEL seat FROM dual CONNECT BY LEVEL <= 3) k
       WHERE  ORA_HASH(s.slot_id * 10 + k.seat, 999999, 11) < 670000) x
JOIN   patient p ON p.patient_id = x.patient_id
WHERE  p.birth_date <= x.day;
COMMIT;

MERGE INTO clinic_slot s
USING (SELECT slot_id, COUNT(*) n FROM visit WHERE status <> 'X' GROUP BY slot_id) v
ON    (s.slot_id = v.slot_id)
WHEN  MATCHED THEN UPDATE SET s.booked_cnt = v.n;
COMMIT;

PROMPT 처방
INSERT INTO visit_order (visit_id, line_no, item_code, qty)
SELECT visit_id, ROW_NUMBER() OVER (PARTITION BY visit_id ORDER BY ord, item_code), item_code, 1
FROM  (
  SELECT visit_id, 99 ord,
         CASE ROW_NUMBER() OVER (PARTITION BY patient_id, dept_code ORDER BY visit_date, visit_id) WHEN 1 THEN 'C001' ELSE 'C002' END item_code
  FROM   visit WHERE status = 'C'
  UNION ALL
  SELECT v.visit_id, 1, i.item_code
  FROM   visit v JOIN service_item i ON i.item_type <> 'CONSULT'
  WHERE  v.status = 'C'
  AND    ORA_HASH(v.visit_id, 999, ORA_HASH(i.item_code)) < CASE WHEN i.covered_yn = 'N' THEN 40 WHEN i.item_type = 'DRUG' THEN 220 ELSE 130 END
);
COMMIT;

PROMPT 청구
INSERT INTO bill (bill_id, visit_id, bill_date, covered_amt, uncovered_amt, copay_amt, insurer_amt, patient_amt, paid_amt)
SELECT ROW_NUMBER() OVER (ORDER BY visit_id), visit_id, visit_date, cov, unc, copay, cov - copay, copay + unc, 0
FROM  (SELECT z.*, CASE WHEN copay_type = 'SELF' THEN cov ELSE TRUNC(cov * rate_pct / 100, -2) END copay
       FROM  (SELECT v.visit_id, v.visit_date, v.copay_type, c.rate_pct,
                     NVL(SUM(CASE i.covered_yn WHEN 'Y' THEN o.qty * p.unit_price END), 0) cov,
                     NVL(SUM(CASE i.covered_yn WHEN 'N' THEN o.qty * p.unit_price END), 0) unc
              FROM   visit v
              JOIN   visit_order o   ON o.visit_id = v.visit_id
              JOIN   service_item i  ON i.item_code = o.item_code AND i.item_type <> 'DRUG'
              JOIN   service_price p ON p.item_code = o.item_code AND v.visit_date BETWEEN p.valid_from AND p.valid_to
              JOIN   copay_rate c    ON c.copay_type = v.copay_type AND v.visit_date BETWEEN c.valid_from AND c.valid_to
              GROUP  BY v.visit_id, v.visit_date, v.copay_type, c.rate_pct) z);
COMMIT;

INSERT INTO bill_item (bill_id, line_no, item_code, covered_yn, qty, unit_price, amount)
SELECT b.bill_id, ROW_NUMBER() OVER (PARTITION BY b.bill_id ORDER BY o.line_no), o.item_code, i.covered_yn, o.qty, p.unit_price, o.qty * p.unit_price
FROM   bill b
JOIN   visit_order o   ON o.visit_id = b.visit_id
JOIN   service_item i  ON i.item_code = o.item_code AND i.item_type <> 'DRUG'
JOIN   service_price p ON p.item_code = o.item_code AND b.bill_date BETWEEN p.valid_from AND p.valid_to;
COMMIT;

PROMPT 수납과 환불
-- 97%는 당일 전액, 1.5%는 일부만, 1.5%는 미수
INSERT INTO payment (payment_id, bill_id, pay_date, pay_type, method, amount, created_by, created_at)
SELECT ROW_NUMBER() OVER (ORDER BY bill_id), bill_id, bill_date, 'P',
       CASE WHEN ORA_HASH(bill_id, 99, 21) < 85 THEN 'CARD' ELSE 'CASH' END, amt, 'SEED', bill_date + 17/24
FROM  (SELECT bill_id, bill_date,
              CASE WHEN ORA_HASH(bill_id, 999, 22) < 970 THEN patient_amt
                   WHEN ORA_HASH(bill_id, 999, 22) < 985 THEN TRUNC(patient_amt / 2, -2) ELSE 0 END amt
       FROM bill)
WHERE amt > 0;
COMMIT;
INSERT INTO payment (payment_id, bill_id, pay_date, pay_type, method, amount, orig_payment_id, created_by, created_at)
SELECT (SELECT MAX(payment_id) FROM payment) + ROW_NUMBER() OVER (ORDER BY payment_id), bill_id, pay_date, 'R', method,
       TRUNC(amount / 2) + 1, payment_id, 'SEED', pay_date + 17.5/24
FROM   payment WHERE ORA_HASH(payment_id, 999, 23) < 5;
COMMIT;
MERGE INTO bill b
USING (SELECT bill_id, SUM(DECODE(pay_type, 'P', amount, -amount)) paid FROM payment GROUP BY bill_id) p
ON    (b.bill_id = p.bill_id)
WHEN  MATCHED THEN UPDATE SET b.paid_amt = p.paid;
COMMIT;

ALTER TRIGGER trg_payment_guard ENABLE;

PROMPT 지난 날짜 마감 (2026-12-24까지)
BEGIN
  FOR d IN (SELECT DISTINCT pay_date FROM payment WHERE pay_date <= DATE '2026-12-24' ORDER BY pay_date) LOOP
    pkg_close.close_day(d.pay_date);
    COMMIT;
  END LOOP;
END;
/

PROMPT 시퀀스 맞추기와 통계 수집
DECLARE
  PROCEDURE restart(p_seq VARCHAR2, p_table VARCHAR2, p_col VARCHAR2) IS n NUMBER; BEGIN
    EXECUTE IMMEDIATE 'SELECT NVL(MAX(' || p_col || '), 0) + 1 FROM ' || p_table INTO n;
    EXECUTE IMMEDIATE 'ALTER SEQUENCE ' || p_seq || ' RESTART START WITH ' || n;
  END;
BEGIN
  restart('seq_patient', 'patient', 'patient_id');
  restart('seq_slot', 'clinic_slot', 'slot_id');
  restart('seq_visit', 'visit', 'visit_id');
  restart('seq_bill', 'bill', 'bill_id');
  restart('seq_payment', 'payment', 'payment_id');
  DBMS_STATS.GATHER_SCHEMA_STATS(USER);
END;
/
SET PAGESIZE 50 LINESIZE 120
COLUMN table_name FORMAT A20
SELECT table_name, num_rows, blocks FROM user_tables WHERE num_rows > 0 ORDER BY num_rows DESC;
EXIT

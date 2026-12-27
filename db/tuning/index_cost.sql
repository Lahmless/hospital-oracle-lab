-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 미수 인덱스의 유지 비용: 수납 2,000건을 처리할 때 늘어나는 리두와 시간. 결과는 롤백한다.
SET SERVEROUTPUT ON SIZE UNLIMITED FEEDBACK OFF LINESIZE 200 TRIMSPOOL ON
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
DECLARE
  TYPE t_id IS TABLE OF NUMBER;
  l_bill t_id; l_amt t_id; x NUMBER; r0 NUMBER; t0 TIMESTAMP; d INTERVAL DAY TO SECOND; l_index NUMBER;
  l_redo SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(); l_ms SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(); m1 NUMBER; m2 NUMBER;
  FUNCTION redo RETURN NUMBER IS n NUMBER; BEGIN
    SELECT s.value INTO n FROM v$mystat s JOIN v$statname m ON m.statistic# = s.statistic# WHERE m.name = 'redo size'; RETURN n; END;
BEGIN
  SELECT bill_id, patient_amt - paid_amt BULK COLLECT INTO l_bill, l_amt FROM bill WHERE patient_amt > paid_amt ORDER BY bill_id FETCH FIRST 2000 ROWS ONLY;
  SELECT COUNT(*) INTO l_index FROM user_indexes WHERE index_name = 'IX_BILL_UNPAID';
  FOR i IN 0..5 LOOP
    r0 := redo; t0 := SYSTIMESTAMP;
    FOR k IN 1..l_bill.COUNT LOOP x := pkg_bill.pay(l_bill(k), l_amt(k), 'CARD', DATE '2026-12-20'); END LOOP;
    d := SYSTIMESTAMP - t0;
    IF i > 0 THEN
      l_redo.EXTEND; l_redo(i) := redo - r0;
      l_ms.EXTEND; l_ms(i) := (EXTRACT(MINUTE FROM d) * 60 + EXTRACT(SECOND FROM d)) * 1000;
    END IF;
    ROLLBACK;
  END LOOP;
  SELECT MEDIAN(COLUMN_VALUE) INTO m1 FROM TABLE(l_ms);
  SELECT MEDIAN(COLUMN_VALUE) INTO m2 FROM TABLE(l_redo);
  DBMS_OUTPUT.PUT_LINE('| 미수 인덱스 ' || CASE l_index WHEN 0 THEN '없음' ELSE '있음' END || ' | ' || TO_CHAR(m1, 'FM999,990') || ' | ' || TO_CHAR(m2 / 1024, 'FM999,990') || ' |');
END;
/
EXIT

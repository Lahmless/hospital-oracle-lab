-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 하루 마감 비교: 한 행씩 읽어 더하는 방식과 한 번의 SQL로 더하는 방식. 결과는 롤백한다.
SET SERVEROUTPUT ON SIZE UNLIMITED FEEDBACK OFF LINESIZE 200 TRIMSPOOL ON
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
DECLARE
  l_day DATE; l_cnt NUMBER; t0 TIMESTAMP; l_loop SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(); l_set SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST();
  l_net1 NUMBER; l_net2 NUMBER; m1 NUMBER; m2 NUMBER;
  TYPE t_sum IS TABLE OF NUMBER INDEX BY VARCHAR2(4);

  FUNCTION ms(p_from TIMESTAMP) RETURN NUMBER IS d INTERVAL DAY TO SECOND := SYSTIMESTAMP - p_from;
  BEGIN RETURN (EXTRACT(MINUTE FROM d) * 60 + EXTRACT(SECOND FROM d)) * 1000; END;

  FUNCTION row_by_row RETURN NUMBER IS
    l_sum t_sum; l_visit NUMBER; l_dept visit.dept_code%TYPE; l_total NUMBER := 0; k VARCHAR2(4);
  BEGIN
    FOR p IN (SELECT bill_id, pay_type, amount FROM payment WHERE pay_date = l_day) LOOP
      SELECT visit_id INTO l_visit FROM bill WHERE bill_id = p.bill_id;
      SELECT dept_code INTO l_dept FROM visit WHERE visit_id = l_visit;
      IF NOT l_sum.EXISTS(l_dept) THEN l_sum(l_dept) := 0; END IF;
      l_sum(l_dept) := l_sum(l_dept) + CASE p.pay_type WHEN 'P' THEN p.amount ELSE -p.amount END;
    END LOOP;
    k := l_sum.FIRST;
    WHILE k IS NOT NULL LOOP l_total := l_total + l_sum(k); k := l_sum.NEXT(k); END LOOP;
    RETURN l_total;
  END;
BEGIN
  SELECT pay_date, n INTO l_day, l_cnt FROM (SELECT pay_date, COUNT(*) n FROM payment WHERE pay_date < DATE '2026-12-26' GROUP BY pay_date ORDER BY n DESC, pay_date) WHERE ROWNUM = 1;
  FOR i IN 0..5 LOOP
    t0 := SYSTIMESTAMP; l_net1 := row_by_row;
    IF i > 0 THEN l_loop.EXTEND; l_loop(i) := ms(t0); END IF;
    DELETE FROM daily_close_dept WHERE close_date = l_day; DELETE FROM daily_close WHERE close_date = l_day;
    t0 := SYSTIMESTAMP; pkg_close.close_day(l_day);
    IF i > 0 THEN l_set.EXTEND; l_set(i) := ms(t0); END IF;
    SELECT net_amt INTO l_net2 FROM daily_close WHERE close_date = l_day;
    ROLLBACK;
  END LOOP;
  SELECT MEDIAN(COLUMN_VALUE) INTO m1 FROM TABLE(l_loop);
  SELECT MEDIAN(COLUMN_VALUE) INTO m2 FROM TABLE(l_set);
  DBMS_OUTPUT.PUT_LINE('마감일 ' || TO_CHAR(l_day, 'YYYY-MM-DD') || ', 수납 ' || l_cnt || '건');
  DBMS_OUTPUT.PUT_LINE('| 방식 | 시간(ms) | 순수납액 |');
  DBMS_OUTPUT.PUT_LINE('| --- | --- | --- |');
  DBMS_OUTPUT.PUT_LINE('| 한 행씩 합산(저장 제외) | ' || TO_CHAR(m1, 'FM999,990.0') || ' | ' || TO_CHAR(l_net1, 'FM999,999,999,990') || ' |');
  DBMS_OUTPUT.PUT_LINE('| 마감 패키지 전체(합산과 저장) | ' || TO_CHAR(m2, 'FM999,990.0') || ' | ' || TO_CHAR(l_net2, 'FM999,999,999,990') || ' |');
END;
/
EXIT

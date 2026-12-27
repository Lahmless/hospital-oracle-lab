-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 튜닝 전후 측정. 한 번 미리 실행해 캐시에 올린 뒤 5번 재서 중앙값을 적는다. HOSP 계정으로 실행한다.
-- 튜닝 전 상태는 인덱스를 지우지 않고 INVISIBLE로 바꿔 만든다.
SET SERVEROUTPUT ON SIZE UNLIMITED FORMAT WRAPPED FEEDBACK OFF LINESIZE 220 PAGESIZE 0 TRIMSPOOL ON DEFINE OFF LONG 100000
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

CREATE OR REPLACE FUNCTION demo_dept_name(p_code VARCHAR2) RETURN VARCHAR2 IS
  l dept.dept_name%TYPE;
BEGIN
  SELECT dept_name INTO l FROM dept WHERE dept_code = p_code;
  RETURN l;
END;
/
DECLARE
  TYPE t_num IS TABLE OF NUMBER;
  l_patient   NUMBER;
  l_patient_no VARCHAR2(10);
  l_payment   NUMBER;
  l_bill      NUMBER;
  l_plans     CLOB;
  g_open      INTEGER;   -- 실행계획을 읽을 때까지 닫지 않는 커서

  PROCEDURE set_indexes(p_mode VARCHAR2) IS
  BEGIN
    FOR i IN (SELECT index_name FROM user_indexes WHERE index_name IN ('IX_VISIT_PATIENT', 'IX_PAYMENT_BILL', 'IX_BILL_UNPAID')) LOOP
      EXECUTE IMMEDIATE 'ALTER INDEX ' || i.index_name || ' ' || p_mode;
    END LOOP;
  END;

  FUNCTION gets RETURN NUMBER IS n NUMBER;
  BEGIN
    SELECT s.value INTO n FROM v$mystat s JOIN v$statname m ON m.statistic# = s.statistic# WHERE m.name = 'session logical reads';
    RETURN n;
  END;

  -- SQL을 끝까지 읽고 결과 행 수를 돌려준다. 업무 프로그램처럼 모든 열을 500행씩 받는다.
  -- 열을 받지 않으면 SELECT 절의 함수가 실행되지 않아 시간이 실제보다 짧게 나온다
  FUNCTION run_sql(p_sql VARCHAR2, p_keep BOOLEAN DEFAULT FALSE) RETURN NUMBER IS
    c INTEGER := DBMS_SQL.OPEN_CURSOR; r INTEGER; n NUMBER := 0; l_got INTEGER; l_cols INTEGER;
    l_desc DBMS_SQL.DESC_TAB; l_buf DBMS_SQL.VARCHAR2_TABLE;
  BEGIN
    DBMS_SQL.PARSE(c, p_sql, DBMS_SQL.NATIVE);
    DBMS_SQL.DESCRIBE_COLUMNS(c, l_cols, l_desc);
    FOR i IN 1..l_cols LOOP DBMS_SQL.DEFINE_ARRAY(c, i, l_buf, 500, 1); END LOOP;
    r := DBMS_SQL.EXECUTE(c);
    LOOP
      l_got := DBMS_SQL.FETCH_ROWS(c);
      n := n + l_got;
      FOR i IN 1..l_cols LOOP l_buf.DELETE; DBMS_SQL.COLUMN_VALUE(c, i, l_buf); END LOOP;
      EXIT WHEN l_got < 500;
    END LOOP;
    IF p_keep THEN g_open := c; ELSE DBMS_SQL.CLOSE_CURSOR(c); END IF;
    RETURN n;
  END;

  PROCEDURE measure(p_no VARCHAR2, p_label VARCHAR2, p_sql VARCHAR2) IS
    l_times t_num := t_num(); l_t0 TIMESTAMP; l_g0 NUMBER; l_gets NUMBER; l_rows NUMBER; l_med NUMBER; l_id VARCHAR2(13); l_child NUMBER; l_d INTERVAL DAY TO SECOND;
    l_tagged VARCHAR2(4000);
  BEGIN
    l_rows := run_sql(p_sql);
    FOR i IN 1..5 LOOP
      l_g0 := gets; l_t0 := SYSTIMESTAMP;
      l_rows := run_sql(p_sql);
      l_d := SYSTIMESTAMP - l_t0; l_gets := gets - l_g0;
      l_times.EXTEND; l_times(i) := (EXTRACT(MINUTE FROM l_d) * 60 + EXTRACT(SECOND FROM l_d)) * 1000;
    END LOOP;
    SELECT MEDIAN(COLUMN_VALUE) INTO l_med FROM TABLE(SYS.ODCINUMBERLIST(l_times(1), l_times(2), l_times(3), l_times(4), l_times(5)));
    DBMS_OUTPUT.PUT_LINE('| ' || p_no || ' | ' || p_label || ' | ' || TO_CHAR(l_med, 'FM999,990.0') || ' | ' || TO_CHAR(l_gets, 'FM999,999,990') || ' | ' || TO_CHAR(l_rows, 'FM999,990') || ' |');

    -- 실제 실행계획. 시간 측정에 영향을 주지 않도록 따로 한 번 더 실행한다
    l_tagged := REGEXP_REPLACE(p_sql, '^SELECT', 'SELECT /*+ GATHER_PLAN_STATISTICS */ /* ' || p_no || p_label || ' */', 1, 1);
    l_rows := run_sql(l_tagged, TRUE);
    SELECT sql_id, child_number INTO l_id, l_child
    FROM  (SELECT sql_id, child_number FROM v$sql WHERE sql_text LIKE 'SELECT /*+ GATHER_PLAN_STATISTICS */ /* ' || p_no || p_label || ' */%' ORDER BY last_active_time DESC, child_number DESC)
    WHERE ROWNUM = 1;
    l_plans := l_plans || CHR(10) || '### ' || p_no || ' ' || p_label || CHR(10);
    FOR x IN (SELECT plan_table_output line FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(l_id, l_child, 'ALLSTATS LAST +PARTITION -ALIAS'))) LOOP
      l_plans := l_plans || x.line || CHR(10);
    END LOOP;
    DBMS_SQL.CLOSE_CURSOR(g_open);
  END;
BEGIN
  -- 방문 수가 중앙값인 환자, 가장 최근에 환불한 수납
  SELECT MIN(patient_id) INTO l_patient FROM (SELECT patient_id, COUNT(*) n FROM visit GROUP BY patient_id)
  WHERE n = (SELECT TRUNC(MEDIAN(COUNT(*))) FROM visit GROUP BY patient_id);
  SELECT patient_no INTO l_patient_no FROM patient WHERE patient_id = l_patient;
  SELECT MAX(orig_payment_id) INTO l_payment FROM payment;
  SELECT bill_id INTO l_bill FROM payment WHERE payment_id = l_payment;

  DBMS_OUTPUT.PUT_LINE('| 번호 | 상태 | 시간(ms) | 읽은 블록 | 결과 행 |');
  DBMS_OUTPUT.PUT_LINE('| --- | --- | --- | --- | --- |');
  set_indexes('INVISIBLE');
  measure('T1', '전', 'SELECT visit_id, visit_date, dept_code, status FROM visit WHERE patient_id = ' || l_patient || ' ORDER BY visit_date DESC, visit_id DESC FETCH FIRST 10 ROWS ONLY');
  measure('T2', '전', 'SELECT SUM(amount) FROM payment WHERE bill_id = ' || l_bill || ' AND orig_payment_id = ' || l_payment);
  measure('T3', '전', 'SELECT bill_id, bill_date, patient_amt - paid_amt unpaid FROM bill WHERE patient_amt - paid_amt > 0 ORDER BY bill_date FETCH FIRST 50 ROWS ONLY');
  measure('T4', '전', 'SELECT v.dept_code, SUM(DECODE(p.pay_type, ''P'', p.amount, -p.amount)) net FROM payment p JOIN bill b ON b.bill_id = p.bill_id JOIN visit v ON v.visit_id = b.visit_id WHERE TO_CHAR(p.pay_date, ''YYYY-MM'') = ''2026-11'' GROUP BY v.dept_code');
  measure('T5', '전', 'SELECT patient_id, patient_name FROM patient WHERE patient_no = ' || TO_NUMBER(l_patient_no));
  measure('T6', '전', 'SELECT visit_id, demo_dept_name(dept_code) dept_name FROM visit WHERE visit_date >= DATE ''2026-11-01'' AND visit_date < DATE ''2026-12-01''');
  set_indexes('VISIBLE');
  measure('T1', '후', 'SELECT visit_id, visit_date, dept_code, status FROM visit WHERE patient_id = ' || l_patient || ' ORDER BY visit_date DESC, visit_id DESC FETCH FIRST 10 ROWS ONLY');
  measure('T2', '후', 'SELECT SUM(amount) FROM payment WHERE bill_id = ' || l_bill || ' AND orig_payment_id = ' || l_payment);
  measure('T3', '후', 'SELECT bill_id, bill_date, patient_amt - paid_amt unpaid FROM bill WHERE CASE WHEN patient_amt > paid_amt THEN bill_date END IS NOT NULL ORDER BY CASE WHEN patient_amt > paid_amt THEN bill_date END FETCH FIRST 50 ROWS ONLY');
  measure('T4', '후', 'SELECT v.dept_code, SUM(DECODE(p.pay_type, ''P'', p.amount, -p.amount)) net FROM payment p JOIN bill b ON b.bill_id = p.bill_id JOIN visit v ON v.visit_id = b.visit_id WHERE p.pay_date >= DATE ''2026-11-01'' AND p.pay_date < DATE ''2026-12-01'' GROUP BY v.dept_code');
  measure('T4', '집계표', 'SELECT dept_code, SUM(pay_amt - refund_amt) net FROM daily_close_dept WHERE close_date >= DATE ''2026-11-01'' AND close_date < DATE ''2026-12-01'' GROUP BY dept_code');
  measure('T5', '후', 'SELECT patient_id, patient_name FROM patient WHERE patient_no = ''' || l_patient_no || '''');
  measure('T6', '후', 'SELECT v.visit_id, d.dept_name FROM visit v JOIN dept d ON d.dept_code = v.dept_code WHERE v.visit_date >= DATE ''2026-11-01'' AND v.visit_date < DATE ''2026-12-01''');

  DBMS_OUTPUT.PUT_LINE('');
  DECLARE l_pos PLS_INTEGER := 1; l_end PLS_INTEGER; BEGIN
    LOOP
      l_end := DBMS_LOB.INSTR(l_plans, CHR(10), l_pos);
      EXIT WHEN NVL(l_end, 0) = 0;
      DBMS_OUTPUT.PUT_LINE(DBMS_LOB.SUBSTR(l_plans, l_end - l_pos, l_pos));
      l_pos := l_end + 1;
    END LOOP;
  END;
EXCEPTION
  WHEN OTHERS THEN set_indexes('VISIBLE'); RAISE;
END;
/
DROP FUNCTION demo_dept_name;
EXIT

-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 데이터 사전에서 테이블 정의서를 마크다운으로 뽑는다. HOSP 계정으로 실행한다.
SET PAGESIZE 0 LINESIZE 1000 TRIMSPOOL ON FEEDBACK OFF SERVEROUTPUT ON SIZE UNLIMITED FORMAT WRAPPED DEFINE OFF
DECLARE
  l_no PLS_INTEGER := 0;
  FUNCTION type_text(c user_tab_cols%ROWTYPE) RETURN VARCHAR2 IS
  BEGIN
    RETURN CASE
      WHEN c.data_type IN ('VARCHAR2','CHAR') THEN c.data_type || '(' || CASE c.char_used WHEN 'C' THEN c.char_length || ' CHAR' ELSE TO_CHAR(c.data_length) END || ')'
      WHEN c.data_type = 'NUMBER' AND c.data_precision IS NOT NULL THEN 'NUMBER(' || c.data_precision || CASE WHEN c.data_scale > 0 THEN ',' || c.data_scale END || ')'
      ELSE c.data_type END;
  END;
  FUNCTION key_text(p_table VARCHAR2, p_column VARCHAR2) RETURN VARCHAR2 IS
    l VARCHAR2(200);
  BEGIN
    SELECT LISTAGG(k, ', ') WITHIN GROUP (ORDER BY o) INTO l FROM (
      SELECT DISTINCT CASE c.constraint_type WHEN 'P' THEN 1 WHEN 'U' THEN 2 ELSE 3 END o,
             CASE c.constraint_type WHEN 'P' THEN 'PK' WHEN 'U' THEN 'UK' ELSE 'FK ' || LOWER(r.table_name) END k
      FROM   user_constraints c
      JOIN   user_cons_columns cc ON cc.constraint_name = c.constraint_name
      LEFT   JOIN user_constraints r ON r.constraint_name = c.r_constraint_name
      WHERE  c.table_name = p_table AND cc.column_name = p_column AND c.constraint_type IN ('P','U','R'));
    RETURN l;
  END;
BEGIN
  FOR t IN (SELECT m.table_name, m.comments, p.partitioning_type
            FROM   user_tab_comments m
            LEFT   JOIN user_part_tables p ON p.table_name = m.table_name
            WHERE  m.table_type = 'TABLE' AND m.comments IS NOT NULL
            ORDER  BY DECODE(m.table_name,'DEPT',1,'DOCTOR',2,'SERVICE_ITEM',3,'SERVICE_PRICE',4,'COPAY_RATE',5,'PATIENT',6,'CLINIC_SLOT',7,
                             'VISIT',8,'VISIT_ORDER',9,'BILL',10,'BILL_ITEM',11,'PAYMENT',12,'DAILY_CLOSE',13,'DAILY_CLOSE_DEPT',14,'CHANGE_LOG',15,16)) LOOP
    l_no := l_no + 1;
    DBMS_OUTPUT.PUT_LINE('## ' || l_no || '. ' || LOWER(t.table_name) || ' — ' || t.comments);
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('| 열 | 자료형 | 필수 | 키 | 설명 |');
    DBMS_OUTPUT.PUT_LINE('| --- | --- | --- | --- | --- |');
    FOR c IN (SELECT * FROM user_tab_cols WHERE table_name = t.table_name AND hidden_column = 'NO' ORDER BY column_id) LOOP
      DECLARE l_comment user_col_comments.comments%TYPE; l_col user_tab_cols%ROWTYPE := c; BEGIN
        SELECT comments INTO l_comment FROM user_col_comments WHERE table_name = t.table_name AND column_name = c.column_name;
        DBMS_OUTPUT.PUT_LINE('| `' || LOWER(c.column_name) || '` | ' || type_text(l_col) || ' | ' || CASE c.nullable WHEN 'N' THEN 'Y' END
          || ' | ' || key_text(t.table_name, c.column_name) || ' | ' || l_comment || ' |');
      END;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('');
  END LOOP;
END;
/
EXIT

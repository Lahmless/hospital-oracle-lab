-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 오류 번호, 오류 기록, 날짜 잠금처럼 여러 패키지가 함께 쓰는 기능
CREATE OR REPLACE PACKAGE pkg_common AS
  -- 업무 오류 번호. 프로그램은 이 번호로 사용자에게 보여 줄 안내를 고른다
  c_not_found  CONSTANT PLS_INTEGER := -20001;
  c_bad_state  CONSTANT PLS_INTEGER := -20002;
  c_slot_full  CONSTANT PLS_INTEGER := -20003;
  c_duplicate  CONSTANT PLS_INTEGER := -20004;
  c_bad_amount CONSTANT PLS_INTEGER := -20005;
  c_closed     CONSTANT PLS_INTEGER := -20006;
  c_bad_input  CONSTANT PLS_INTEGER := -20007;
  c_busy       CONSTANT PLS_INTEGER := -20008;

  -- 업무 프로그램이 알려 준 사용자. 없으면 DB 계정
  FUNCTION actor RETURN VARCHAR2;

  PROCEDURE fail(p_code PLS_INTEGER, p_msg VARCHAR2);

  -- 예상하지 못한 오류만 기록한다. 업무가 취소되어도 기록은 남는다
  PROCEDURE log_error(p_program VARCHAR2);

  -- 수납은 SHARED, 마감은 EXCLUSIVE로 같은 날짜를 잠근다. 커밋이나 롤백 때 풀린다
  PROCEDURE lock_day(p_date DATE, p_exclusive BOOLEAN);
END pkg_common;
/
CREATE OR REPLACE PACKAGE BODY pkg_common AS

  FUNCTION actor RETURN VARCHAR2 IS
  BEGIN
    RETURN COALESCE(SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER'), SYS_CONTEXT('USERENV', 'SESSION_USER'));
  END actor;

  PROCEDURE fail(p_code PLS_INTEGER, p_msg VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(p_code, p_msg);
  END fail;

  PROCEDURE log_error(p_program VARCHAR2) IS
    PRAGMA AUTONOMOUS_TRANSACTION;
    l_code NUMBER := SQLCODE;
    l_msg  VARCHAR2(4000) := SQLERRM || ' / ' || DBMS_UTILITY.FORMAT_ERROR_BACKTRACE;
  BEGIN
    IF l_code NOT BETWEEN -20099 AND -20000 THEN
      INSERT INTO error_log (program_name, error_code, error_msg, logged_by)
      VALUES (p_program, l_code, SUBSTR(l_msg, 1, 1000), actor);
      COMMIT;
    END IF;
  END log_error;

  PROCEDURE lock_day(p_date DATE, p_exclusive BOOLEAN) IS
    -- 다른 용도의 번호와 겹치지 않게 1억을 더한다. 예: 2026-12-27 → 120261227
    l_id     INTEGER := 100000000 + TO_NUMBER(TO_CHAR(p_date, 'YYYYMMDD'));
    l_result INTEGER;
  BEGIN
    l_result := DBMS_LOCK.REQUEST(
      id                => l_id,
      lockmode          => CASE WHEN p_exclusive THEN DBMS_LOCK.X_MODE ELSE DBMS_LOCK.S_MODE END,
      timeout           => 10,
      release_on_commit => TRUE);
    -- 0 성공, 4 이미 이 세션이 잡고 있음
    IF l_result NOT IN (0, 4) THEN
      fail(c_busy, TO_CHAR(p_date, 'YYYY-MM-DD') || ' 수납이나 마감이 진행 중입니다. 잠시 뒤 다시 하세요.');
    END IF;
  END lock_day;

END pkg_common;
/

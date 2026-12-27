-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 일마감과 마감 해제
CREATE OR REPLACE PACKAGE pkg_close AS
  PROCEDURE close_day(p_date DATE);
  PROCEDURE reopen_day(p_date DATE, p_reason VARCHAR2);
  -- 야간 작업용. 어제를 마감하고 커밋한다. 이미 마감했으면 아무것도 하지 않는다
  PROCEDURE run_nightly;
END pkg_close;
/
CREATE OR REPLACE PACKAGE BODY pkg_close AS

  FUNCTION current_status(p_date DATE) RETURN VARCHAR2 IS
    l_status daily_close.status%TYPE;
  BEGIN
    SELECT status INTO l_status FROM daily_close WHERE close_date = p_date;
    RETURN l_status;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN RETURN NULL;
  END current_status;

  PROCEDURE close_day(p_date DATE) IS
  BEGIN
    SAVEPOINT sp_close;
    IF p_date IS NULL OR p_date <> TRUNC(p_date) OR p_date > SYSDATE THEN
      pkg_common.fail(pkg_common.c_bad_input, '마감일은 오늘이나 지난 날짜로 적으세요.');
    END IF;

    -- 진행 중인 수납이 끝나기를 기다리고, 마감하는 동안 새 수납을 막는다
    pkg_common.lock_day(p_date, TRUE);
    IF current_status(p_date) = 'C' THEN
      pkg_common.fail(pkg_common.c_closed, TO_CHAR(p_date, 'YYYY-MM-DD') || '은 이미 마감했습니다.');
    END IF;

    DELETE FROM daily_close_dept WHERE close_date = p_date;

    MERGE INTO daily_close t
    USING (SELECT NVL(SUM(CASE pay_type WHEN 'P' THEN amount END), 0) pay_amt,
                  NVL(SUM(CASE pay_type WHEN 'R' THEN amount END), 0) refund_amt
           FROM   payment WHERE pay_date = p_date) s
    ON (t.close_date = p_date)
    WHEN MATCHED THEN UPDATE SET
      t.status = 'C', t.run_no = t.run_no + 1, t.pay_amt = s.pay_amt, t.refund_amt = s.refund_amt,
      t.closed_by = pkg_common.actor, t.closed_at = SYSDATE
    WHEN NOT MATCHED THEN INSERT (close_date, status, run_no, pay_amt, refund_amt, closed_by, closed_at)
      VALUES (p_date, 'C', 1, s.pay_amt, s.refund_amt, pkg_common.actor, SYSDATE);

    INSERT INTO daily_close_dept (close_date, dept_code, pay_amt, refund_amt)
    SELECT p_date, v.dept_code,
           SUM(CASE p.pay_type WHEN 'P' THEN p.amount ELSE 0 END),
           SUM(CASE p.pay_type WHEN 'R' THEN p.amount ELSE 0 END)
    FROM   payment p
    JOIN   bill b  ON b.bill_id  = p.bill_id
    JOIN   visit v ON v.visit_id = b.visit_id
    WHERE  p.pay_date = p_date
    GROUP  BY v.dept_code;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_close.close_day');
      ROLLBACK TO sp_close;
      RAISE;
  END close_day;

  PROCEDURE reopen_day(p_date DATE, p_reason VARCHAR2) IS
  BEGIN
    IF TRIM(p_reason) IS NULL THEN
      pkg_common.fail(pkg_common.c_bad_input, '마감을 푸는 사유를 적으세요.');
    END IF;
    pkg_common.lock_day(p_date, TRUE);
    UPDATE daily_close
    SET    status = 'O', reopen_reason = SUBSTR(TRIM(p_reason), 1, 200), closed_by = pkg_common.actor, closed_at = SYSDATE
    WHERE  close_date = p_date AND status = 'C';
    IF SQL%ROWCOUNT = 0 THEN
      pkg_common.fail(pkg_common.c_bad_state, '마감한 날짜가 아닙니다.');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_close.reopen_day'); RAISE;
  END reopen_day;

  PROCEDURE run_nightly IS
    l_date DATE := TRUNC(SYSDATE) - 1;
  BEGIN
    IF NVL(current_status(l_date), 'O') <> 'C' THEN
      close_day(l_date);
      COMMIT;
    END IF;
  END run_nightly;

END pkg_close;
/

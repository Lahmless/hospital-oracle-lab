-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 변경 이력과 수납 보호. 패키지를 거치지 않고 테이블을 직접 바꿔도 지켜져야 하는 규칙만 트리거에 둔다.

-- FR-14: 환자 정보 변경 이력
CREATE OR REPLACE TRIGGER trg_patient_log
AFTER UPDATE OF patient_name, birth_date, sex, phone ON patient
FOR EACH ROW
DECLARE
  PROCEDURE put(p_column VARCHAR2, p_old VARCHAR2, p_new VARCHAR2) IS
  BEGIN
    -- NULL에서 값으로, 값에서 NULL로 바뀐 경우도 남긴다
    IF p_old <> p_new OR (p_old IS NULL AND p_new IS NOT NULL) OR (p_old IS NOT NULL AND p_new IS NULL) THEN
      INSERT INTO change_log (table_name, row_key, column_name, old_value, new_value, changed_by)
      VALUES ('PATIENT', :NEW.patient_id, p_column, p_old, p_new, pkg_common.actor);
    END IF;
  END put;
BEGIN
  put('PATIENT_NAME', :OLD.patient_name, :NEW.patient_name);
  put('BIRTH_DATE', TO_CHAR(:OLD.birth_date, 'YYYY-MM-DD'), TO_CHAR(:NEW.birth_date, 'YYYY-MM-DD'));
  put('SEX', :OLD.sex, :NEW.sex);
  put('PHONE', :OLD.phone, :NEW.phone);
END;
/

-- FR-14: 청구 금액 변경 이력. 수납 때마다 바뀌는 paid_amt는 payment에 남으므로 뺀다
CREATE OR REPLACE TRIGGER trg_bill_log
AFTER UPDATE OF covered_amt, uncovered_amt, copay_amt, insurer_amt, patient_amt ON bill
FOR EACH ROW
DECLARE
  PROCEDURE put(p_column VARCHAR2, p_old NUMBER, p_new NUMBER) IS
  BEGIN
    IF p_old <> p_new THEN
      INSERT INTO change_log (table_name, row_key, column_name, old_value, new_value, changed_by)
      VALUES ('BILL', :NEW.bill_id, p_column, TO_CHAR(p_old), TO_CHAR(p_new), pkg_common.actor);
    END IF;
  END put;
BEGIN
  put('COVERED_AMT', :OLD.covered_amt, :NEW.covered_amt);
  put('UNCOVERED_AMT', :OLD.uncovered_amt, :NEW.uncovered_amt);
  put('COPAY_AMT', :OLD.copay_amt, :NEW.copay_amt);
  put('INSURER_AMT', :OLD.insurer_amt, :NEW.insurer_amt);
  put('PATIENT_AMT', :OLD.patient_amt, :NEW.patient_amt);
END;
/

-- FR-10, FR-13: 수납은 추가만 할 수 있고, 마감한 날에는 추가도 할 수 없다
CREATE OR REPLACE TRIGGER trg_payment_guard
BEFORE INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW
DECLARE
  l_closed PLS_INTEGER;
BEGIN
  IF NOT INSERTING THEN
    pkg_common.fail(pkg_common.c_bad_state, '수납 기록은 고치거나 지울 수 없습니다. 환불로 처리하세요.');
  END IF;

  -- 마감과 동시에 들어오면 마감이 끝난 뒤에 확인한다
  pkg_common.lock_day(:NEW.pay_date, FALSE);
  SELECT COUNT(*) INTO l_closed FROM daily_close WHERE close_date = :NEW.pay_date AND status = 'C';
  IF l_closed > 0 THEN
    pkg_common.fail(pkg_common.c_closed, TO_CHAR(:NEW.pay_date, 'YYYY-MM-DD') || '은 마감되어 수납할 수 없습니다.');
  END IF;
END;
/

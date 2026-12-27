-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 예약, 접수, 취소. 커밋은 부르는 쪽에서 한다.
-- 교착을 막기 위해 모든 처리는 진료 시간(clinic_slot) → 방문(visit) 순서로 잠근다.
CREATE OR REPLACE PACKAGE pkg_visit AS
  FUNCTION  reserve(p_patient_id NUMBER, p_slot_id NUMBER, p_copay_type VARCHAR2 DEFAULT 'GENERAL') RETURN NUMBER;
  PROCEDURE check_in(p_visit_id NUMBER);
  PROCEDURE cancel(p_visit_id NUMBER);
END pkg_visit;
/
CREATE OR REPLACE PACKAGE BODY pkg_visit AS

  FUNCTION reserve(p_patient_id NUMBER, p_slot_id NUMBER, p_copay_type VARCHAR2 DEFAULT 'GENERAL') RETURN NUMBER IS
    e_no_parent EXCEPTION;
    e_check     EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_no_parent, -2291);
    PRAGMA EXCEPTION_INIT(e_check, -2290);
    l_start     clinic_slot.slot_start%TYPE;
    l_capacity  clinic_slot.capacity%TYPE;
    l_booked    clinic_slot.booked_cnt%TYPE;
    l_dept      doctor.dept_code%TYPE;
    l_visit_id  visit.visit_id%TYPE;
  BEGIN
    SAVEPOINT sp_reserve;
    BEGIN
      -- 이 행을 잠그면 같은 시간의 다른 예약은 여기서 차례를 기다린다
      SELECT s.slot_start, s.capacity, s.booked_cnt, d.dept_code
      INTO   l_start, l_capacity, l_booked, l_dept
      FROM   clinic_slot s
      JOIN   doctor d ON d.doctor_id = s.doctor_id
      WHERE  s.slot_id = p_slot_id
      FOR UPDATE OF s.booked_cnt;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '진료 시간을 찾을 수 없습니다.');
    END;

    IF l_booked >= l_capacity THEN
      pkg_common.fail(pkg_common.c_slot_full, '예약이 모두 찼습니다.');
    END IF;

    INSERT INTO visit (visit_date, patient_id, slot_id, dept_code, copay_type)
    VALUES (TRUNC(l_start), p_patient_id, p_slot_id, l_dept, p_copay_type)
    RETURNING visit_id INTO l_visit_id;

    UPDATE clinic_slot SET booked_cnt = booked_cnt + 1 WHERE slot_id = p_slot_id;
    RETURN l_visit_id;
  EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
      ROLLBACK TO sp_reserve;
      pkg_common.fail(pkg_common.c_duplicate, '같은 시간에 이미 예약한 환자입니다.');
    WHEN e_no_parent THEN
      ROLLBACK TO sp_reserve;
      pkg_common.fail(pkg_common.c_not_found, '환자를 찾을 수 없습니다.');
    WHEN e_check THEN
      ROLLBACK TO sp_reserve;
      pkg_common.fail(pkg_common.c_bad_input, '환자 구분을 확인하세요.');
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_visit.reserve');
      ROLLBACK TO sp_reserve;
      RAISE;
  END reserve;

  PROCEDURE check_in(p_visit_id NUMBER) IS
  BEGIN
    -- 조건에 현재 상태를 넣어, 확인과 변경 사이에 다른 처리가 끼어들 틈을 없앤다
    UPDATE visit SET status = 'A' WHERE visit_id = p_visit_id AND status = 'R';
    IF SQL%ROWCOUNT = 0 THEN
      pkg_common.fail(pkg_common.c_bad_state, '예약 상태인 방문만 접수할 수 있습니다.');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_visit.check_in'); RAISE;
  END check_in;

  PROCEDURE cancel(p_visit_id NUMBER) IS
    l_slot_id visit.slot_id%TYPE;
  BEGIN
    SAVEPOINT sp_cancel;
    BEGIN
      SELECT slot_id INTO l_slot_id FROM visit WHERE visit_id = p_visit_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '방문을 찾을 수 없습니다.');
    END;

    -- 예약과 같은 순서로 잠근 뒤 상태를 바꾼다
    SELECT slot_id INTO l_slot_id FROM clinic_slot WHERE slot_id = l_slot_id FOR UPDATE;
    UPDATE visit SET status = 'X' WHERE visit_id = p_visit_id AND status IN ('R', 'A');
    IF SQL%ROWCOUNT = 0 THEN
      pkg_common.fail(pkg_common.c_bad_state, '예약이나 접수 상태인 방문만 취소할 수 있습니다.');
    END IF;
    UPDATE clinic_slot SET booked_cnt = booked_cnt - 1 WHERE slot_id = l_slot_id;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_visit.cancel');
      ROLLBACK TO sp_cancel;
      RAISE;
  END cancel;

END pkg_visit;
/

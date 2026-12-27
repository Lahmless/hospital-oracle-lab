-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 환자 등록과 연락처 변경
CREATE OR REPLACE PACKAGE pkg_patient AS
  FUNCTION register(p_name VARCHAR2, p_birth_date DATE, p_sex VARCHAR2, p_phone VARCHAR2) RETURN NUMBER;
  PROCEDURE change_phone(p_patient_id NUMBER, p_phone VARCHAR2);
END pkg_patient;
/
CREATE OR REPLACE PACKAGE BODY pkg_patient AS

  PROCEDURE check_phone(p_phone VARCHAR2) IS
  BEGIN
    IF p_phone IS NOT NULL AND NOT REGEXP_LIKE(p_phone, '^0\d{1,2}-\d{3,4}-\d{4}$') THEN
      pkg_common.fail(pkg_common.c_bad_input, '전화번호는 010-0000-0000 형식으로 적으세요.');
    END IF;
  END check_phone;

  FUNCTION register(p_name VARCHAR2, p_birth_date DATE, p_sex VARCHAR2, p_phone VARCHAR2) RETURN NUMBER IS
    l_id patient.patient_id%TYPE;
  BEGIN
    IF TRIM(p_name) IS NULL OR p_birth_date IS NULL OR p_birth_date > SYSDATE OR p_sex IS NULL OR p_sex NOT IN ('M', 'F') THEN
      pkg_common.fail(pkg_common.c_bad_input, '이름, 생년월일, 성별을 확인하세요.');
    END IF;
    check_phone(p_phone);
    l_id := seq_patient.NEXTVAL;
    INSERT INTO patient (patient_id, patient_no, patient_name, birth_date, sex, phone)
    VALUES (l_id, TO_CHAR(l_id, 'FM00000000'), TRIM(p_name), TRUNC(p_birth_date), p_sex, p_phone);
    RETURN l_id;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_patient.register'); RAISE;
  END register;

  PROCEDURE change_phone(p_patient_id NUMBER, p_phone VARCHAR2) IS
  BEGIN
    check_phone(p_phone);
    UPDATE patient SET phone = p_phone WHERE patient_id = p_patient_id;
    IF SQL%ROWCOUNT = 0 THEN
      pkg_common.fail(pkg_common.c_not_found, '환자를 찾을 수 없습니다.');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_patient.change_phone'); RAISE;
  END change_phone;

END pkg_patient;
/

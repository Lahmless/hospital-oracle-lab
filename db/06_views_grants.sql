-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 조회용 뷰와 권한. HOSP 계정으로 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF

-- NFR-05: 이름은 첫 글자만, 전화번호는 뒤 네 자리만, 생년월일은 연도만 보여 준다
CREATE OR REPLACE VIEW v_patient_masked AS
SELECT patient_id, patient_no,
       SUBSTR(patient_name, 1, 1) || RPAD('*', GREATEST(LENGTH(patient_name) - 1, 1), '*') AS patient_name,
       EXTRACT(YEAR FROM birth_date) AS birth_year,
       sex,
       CASE WHEN phone IS NOT NULL THEN '***-****-' || SUBSTR(phone, -4) END AS phone
FROM   patient;

CREATE OR REPLACE VIEW v_visit_list AS
SELECT v.visit_id, v.visit_date, v.patient_id, d.dept_name, r.doctor_name, s.slot_start,
       DECODE(v.status, 'R', '예약', 'A', '접수', 'C', '완료', 'X', '취소') AS status_name
FROM   visit v
JOIN   clinic_slot s ON s.slot_id = v.slot_id
JOIN   doctor r      ON r.doctor_id = s.doctor_id
JOIN   dept d        ON d.dept_code = v.dept_code;

CREATE OR REPLACE VIEW v_daily_close AS
SELECT c.close_date, DECODE(c.status, 'C', '마감', 'O', '마감 해제') AS status_name, c.run_no,
       d.dept_name, x.pay_amt, x.refund_amt, x.pay_amt - x.refund_amt AS net_amt
FROM   daily_close c
JOIN   daily_close_dept x ON x.close_date = c.close_date
JOIN   dept d ON d.dept_code = x.dept_code;

-- NFR-04: 업무 계정은 패키지만 실행한다. 테이블 권한은 주지 않는다
GRANT EXECUTE ON pkg_patient TO hosp_app_role;
GRANT EXECUTE ON pkg_visit   TO hosp_app_role;
GRANT EXECUTE ON pkg_order   TO hosp_app_role;
GRANT EXECUTE ON pkg_bill    TO hosp_app_role;
GRANT EXECUTE ON pkg_close   TO hosp_app_role;
GRANT SELECT  ON v_visit_list  TO hosp_app_role;
GRANT SELECT  ON v_daily_close TO hosp_app_role;

GRANT SELECT ON v_patient_masked TO hosp_read_role;
GRANT SELECT ON v_visit_list     TO hosp_read_role;
GRANT SELECT ON v_daily_close    TO hosp_read_role;
EXIT

-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- NFR-07: 누가 언제 환자 정보를 보거나 바꿨는지 남긴다. SYS 권한으로 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
CREATE AUDIT POLICY hosp_patient_access
  ACTIONS SELECT ON hosp.patient, UPDATE ON hosp.patient, DELETE ON hosp.patient,
          SELECT ON hosp.v_patient_masked;
AUDIT POLICY hosp_patient_access;
-- 로그인 실패
CREATE AUDIT POLICY hosp_logon_fail ACTIONS LOGON;
AUDIT POLICY hosp_logon_fail WHENEVER NOT SUCCESSFUL;
EXIT

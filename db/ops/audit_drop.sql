-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 다시 설치할 때 감사 정책을 지운다. 이미 남은 감사 기록은 지우지 않는다.
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
BEGIN
  FOR p IN (SELECT DISTINCT policy_name FROM audit_unified_policies WHERE policy_name IN ('HOSP_PATIENT_ACCESS', 'HOSP_LOGON_FAIL')) LOOP
    EXECUTE IMMEDIATE 'NOAUDIT POLICY ' || p.policy_name;
    EXECUTE IMMEDIATE 'DROP AUDIT POLICY ' || p.policy_name;
  END LOOP;
END;
/
EXIT

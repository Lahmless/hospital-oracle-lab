#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# HOSP 계정과 데이터를 모두 지운다. 되돌릴 수 없으므로 확인 문구를 받는다.
# 실행: docker compose exec db bash /work/scripts/uninstall.sh DELETE-HOSP
set -euo pipefail
if [ "${1:-}" != "DELETE-HOSP" ]; then
  echo "가상 데이터를 포함해 HOSP의 모든 자료를 지웁니다. 계속하려면 인자로 DELETE-HOSP를 적으세요." >&2
  exit 1
fi
sqlplus -s -L / as sysdba @/work/db/ops/audit_drop.sql
sqlplus -s -L / as sysdba <<'SQL'
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
SET SERVEROUTPUT ON
BEGIN
  FOR s IN (SELECT sid, serial# FROM v$session WHERE username IN ('HOSP','HOSP_APP','HOSP_READ')) LOOP
    EXECUTE IMMEDIATE 'ALTER SYSTEM KILL SESSION ''' || s.sid || ',' || s.serial# || ''' IMMEDIATE';
  END LOOP;
  FOR u IN (SELECT username FROM dba_users WHERE username IN ('HOSP','HOSP_APP','HOSP_READ')) LOOP
    EXECUTE IMMEDIATE 'DROP USER ' || u.username || ' CASCADE';
  END LOOP;
  FOR r IN (SELECT role FROM dba_roles WHERE role IN ('HOSP_APP_ROLE','HOSP_READ_ROLE')) LOOP
    EXECUTE IMMEDIATE 'DROP ROLE ' || r.role;
  END LOOP;
  FOR t IN (SELECT tablespace_name FROM dba_tablespaces WHERE tablespace_name IN ('HOSP_DATA','HOSP_IDX')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLESPACE ' || t.tablespace_name || ' INCLUDING CONTENTS AND DATAFILES';
  END LOOP;
  DBMS_OUTPUT.PUT_LINE('HOSP 자료를 모두 지웠습니다.');
END;
/
EXIT
SQL

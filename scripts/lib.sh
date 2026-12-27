# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 컨테이너 안에서 쓰는 공통 함수
DB=localhost/FREEPDB1
as_hosp() { sqlplus -s -L "hosp/${HOSP_PWD}@${DB}" "$@"; }
as_app()  { sqlplus -s -L "hosp_app/${HOSP_APP_PWD}@${DB}" "$@"; }
as_read() { sqlplus -s -L "hosp_read/${HOSP_READ_PWD}@${DB}" "$@"; }
as_sys()  { sqlplus -s -L / as sysdba "$@"; }

# 값 하나를 읽는다
value() { as_hosp <<< "SET HEADING OFF FEEDBACK OFF PAGESIZE 0 TRIMOUT ON
WHENEVER SQLERROR EXIT FAILURE
$1" | tr -d ' \t\r\n'; }

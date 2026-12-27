#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 컨테이너 안에서 계정, 테이블, 패키지, 기준 정보를 설치한다.
# 실행: docker compose exec db bash /work/scripts/install.sh
set -euo pipefail
cd /work/db
hosp() { sqlplus -s -L "hosp/${HOSP_PWD}@localhost/FREEPDB1" "@$1" "${@:2}"; }

# 패키지와 트리거는 문법이 틀려도 만들어지므로, 컴파일 오류가 있으면 보여 주고 멈춘다
compile() {
  for f in "$@"; do echo "@$f"; done | sqlplus -s -L "hosp/${HOSP_PWD}@localhost/FREEPDB1" > /dev/null
  sqlplus -s -L "hosp/${HOSP_PWD}@localhost/FREEPDB1" <<'SQL'
SET FEEDBACK OFF HEADING OFF PAGESIZE 0 LINESIZE 200
SELECT name || ' ' || line || '행: ' || text FROM user_errors WHERE attribute = 'ERROR' ORDER BY name, sequence;
WHENEVER SQLERROR EXIT FAILURE
DECLARE n NUMBER; BEGIN
  SELECT COUNT(*) INTO n FROM user_errors WHERE attribute = 'ERROR';
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20099, '컴파일 오류 ' || n || '건'); END IF;
END;
/
SQL
}

if sqlplus -s / as sysdba <<< "ALTER SESSION SET CONTAINER=FREEPDB1;
SELECT 'HOSP_EXISTS' FROM dba_users WHERE username='HOSP';" | grep -q '^HOSP_EXISTS'; then
  echo "이미 설치되어 있습니다. 다시 설치하려면 scripts/uninstall.sh를 먼저 실행하세요." >&2
  exit 1
fi

echo "[1] 복구 영역, 계정과 역할"
sqlplus -s -L / as sysdba @ops/recovery_area.sql
sqlplus -s -L / as sysdba @00_admin.sql "$HOSP_PWD" "$HOSP_APP_PWD" "$HOSP_READ_PWD"
echo "[2] 테이블";         hosp 01_tables.sql
echo "[3] 인덱스";         hosp 02_indexes.sql
echo "[4] 열 설명";        hosp 03_comments.sql
echo "[5] 기준 정보";      hosp 04_master_data.sql
echo "[6] 패키지와 트리거"
compile packages/pkg_common.sql packages/pkg_patient.sql packages/pkg_visit.sql packages/pkg_order.sql packages/pkg_bill.sql packages/pkg_close.sql 05_triggers.sql
echo "[7] 뷰와 권한";      hosp 06_views_grants.sql
echo "[8] 야간 마감 작업"; hosp 07_jobs.sql
echo "[9] 조회용 인덱스";   hosp 08_query_indexes.sql
echo "[10] 감사 정책";      sqlplus -s -L / as sysdba @ops/audit.sql
echo "설치를 마쳤습니다."

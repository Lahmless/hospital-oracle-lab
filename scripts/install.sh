#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 컨테이너 안에서 계정, 테이블, 패키지, 기준 정보를 설치한다.
# 실행: docker compose exec db bash /work/scripts/install.sh
set -euo pipefail
cd /work/db
hosp() { sqlplus -s -L "hosp/${HOSP_PWD}@localhost/FREEPDB1" "@$1" "${@:2}"; }

if sqlplus -s / as sysdba <<< "ALTER SESSION SET CONTAINER=FREEPDB1;
SELECT 'HOSP_EXISTS' FROM dba_users WHERE username='HOSP';" | grep -q '^HOSP_EXISTS'; then
  echo "이미 설치되어 있습니다. 다시 설치하려면 scripts/uninstall.sh를 먼저 실행하세요." >&2
  exit 1
fi

echo "[1] 계정과 역할";    sqlplus -s -L / as sysdba @00_admin.sql "$HOSP_PWD" "$HOSP_APP_PWD" "$HOSP_READ_PWD"
echo "[2] 테이블";         hosp 01_tables.sql
echo "[3] 인덱스";         hosp 02_indexes.sql
echo "[4] 열 설명";        hosp 03_comments.sql
echo "[5] 기준 정보";      hosp 04_master_data.sql
echo "설치를 마쳤습니다."

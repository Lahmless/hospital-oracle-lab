#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 튜닝 전후를 재고 실행계획을 보여 준다. 가상 데이터를 넣은 뒤 실행한다.
# 실행: docker compose exec db bash /work/scripts/tune.sh
set -euo pipefail
. /work/scripts/lib.sh
pdb() { as_sys > /dev/null <<< "WHENEVER SQLERROR EXIT FAILURE
ALTER SESSION SET CONTAINER = FREEPDB1;
$1"; }
# 실행계획과 읽은 블록 수를 보는 권한은 재는 동안에만 준다
pdb "GRANT SELECT_CATALOG_ROLE TO hosp;"
drop_trial() { as_hosp > /dev/null <<< "DROP INDEX IF EXISTS ix_bill_unpaid;"; }
trap 'drop_trial; pdb "REVOKE SELECT_CATALOG_ROLE FROM hosp;"' EXIT

# 쓸지 말지 정하려고 만들어 보는 인덱스. 재고 나면 지운다
as_hosp > /dev/null <<< "CREATE INDEX ix_bill_unpaid ON bill (CASE WHEN patient_amt > paid_amt THEN bill_date END) TABLESPACE hosp_idx;"
as_hosp @/work/db/tuning/measure.sql
echo
echo "| 수납 2,000건 | 시간(ms) | 리두(KB) |"
echo "| --- | --- | --- |"
as_hosp @/work/db/tuning/index_cost.sql
drop_trial
as_hosp @/work/db/tuning/index_cost.sql
echo
as_hosp @/work/db/tuning/close_compare.sql
echo
as_hosp <<< "SET PAGESIZE 100 FEEDBACK OFF LINESIZE 120
COLUMN segment FORMAT A24
SELECT segment_name segment, ROUND(SUM(bytes) / 1048576) mb FROM user_segments GROUP BY segment_name HAVING SUM(bytes) > 1048576 ORDER BY mb DESC;"

#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 잠금 장애 훈련: 커밋하지 않은 접속 때문에 다른 접속이 멈춘 상황을 만들고, 원인을 찾아 끊는다.
# 실행: docker compose exec db bash /work/scripts/drill_lock.sh
set -euo pipefail
. /work/scripts/lib.sh
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
Q="SET HEADING OFF FEEDBACK OFF PAGESIZE 0
ALTER SESSION SET CONTAINER = FREEPDB1;"
PID=$(value "SELECT MIN(patient_id) FROM patient;")

# 접속 1: 고친 뒤 커밋하지 않고 60초 머문다. 접속 2: 같은 환자를 고치려다 멈춘다
as_hosp > "$OUT/1" 2>&1 <<< "UPDATE patient SET phone = '010-0000-9999' WHERE patient_id = $PID;
EXEC DBMS_SESSION.SLEEP(60)
ROLLBACK;" &
sleep 2
as_app > "$OUT/2" 2>&1 <<< "SET SERVEROUTPUT ON FEEDBACK OFF
DECLARE t TIMESTAMP := SYSTIMESTAMP; BEGIN hosp.pkg_patient.change_phone($PID, '010-0000-1234'); ROLLBACK;
DBMS_OUTPUT.PUT_LINE('멈춘 접속이 ' || ROUND(EXTRACT(SECOND FROM (SYSTIMESTAMP - t))) || '초 만에 이어서 처리함'); END;
/" &
sleep 3
echo "[원인 찾기]"
as_sys <<< "$Q
SET LINESIZE 200
SELECT '기다리는 접속 ' || w.sid || ',' || w.serial# || ' (' || w.username || ', ' || w.event || ')' || CHR(10) ||
       '막고 있는 접속 ' || b.sid || ',' || b.serial# || ' (' || b.username || ', ' || b.status || ')'
FROM v\$session w JOIN v\$session b ON b.sid = w.blocking_session;"
B=$(as_sys <<< "$Q
SELECT b.sid || ',' || b.serial# FROM v\$session w JOIN v\$session b ON b.sid = w.blocking_session WHERE b.username = 'HOSP';" | tr -d ' \r\n')
[ -n "$B" ] || { echo "막고 있는 접속을 찾지 못했습니다." >&2; exit 1; }
echo "[조치] ALTER SYSTEM KILL SESSION '$B' IMMEDIATE"
as_sys > /dev/null <<< "$Q
ALTER SYSTEM KILL SESSION '$B' IMMEDIATE;"
wait || true
echo "[결과] $(grep '멈춘 접속' "$OUT/2")"
echo "       끊긴 접속이 받은 오류: $(grep -o 'ORA-[0-9]*' "$OUT/1" | head -1)"

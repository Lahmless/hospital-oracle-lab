#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 복구 훈련 세 가지를 실제로 해 보고, 되돌린 데이터가 원래와 같은지 확인한다.
# 테이블을 지우고 데이터 파일을 없애므로 학습용 DB에서만, 백업을 받은 뒤에 실행한다.
# 실행: docker compose exec db bash /work/scripts/drill_recovery.sh RUN-DRILL
set -euo pipefail
. /work/scripts/lib.sh
[ "${1:-}" = "RUN-DRILL" ] || { echo "테이블과 데이터 파일을 일부러 없애는 훈련입니다. 계속하려면 인자로 RUN-DRILL을 적으세요." >&2; exit 1; }
LOG=$(mktemp); FAILED=0
trap 'rc=$?; [ $rc = 0 ] || { echo "--- 실행 기록 끝부분"; tail -40 "$LOG"; } >&2; rm -f "$LOG"' EXIT
sysval() { as_sys <<< "SET HEADING OFF FEEDBACK OFF PAGESIZE 0
$1" | tr -d ' \t\r\n'; }
# 행 수와 금액, 연락처까지 묶어 한 값으로 만든다. 한 글자만 달라도 값이 바뀐다
fingerprint() { value "SELECT (SELECT COUNT(*) || ':' || SUM(ORA_HASH(patient_id || patient_name || phone)) FROM patient) || '/' ||
 (SELECT COUNT(*) || ':' || SUM(ORA_HASH(payment_id || bill_id || pay_type || amount)) FROM payment) || '/' ||
 (SELECT COUNT(*) || ':' || SUM(ORA_HASH(bill_id || paid_amt || patient_amt)) FROM bill) FROM dual;"; }
result() { # 훈련, 시작 시각, 되돌리기 전 값과 비교
  local now r="같음"; now=$(fingerprint); [ "$now" = "$BEFORE" ] || { r="**다름**"; FAILED=1; }
  echo "| $1 | $(( $3 - $2 ))초 | $r |"
}
[ "$(sysval "SELECT COUNT(*) FROM v\$rman_backup_job_details WHERE status = 'COMPLETED';")" -gt 0 ] || { echo "성공한 백업이 없습니다. backup.sh를 먼저 실행하세요." >&2; exit 1; }

BEFORE=$(fingerprint)
SCN=$(sysval "SELECT current_scn FROM v\$database;")
echo "기준 SCN $SCN"
echo
echo "| 훈련 | 복구에 걸린 시간 | 원래 데이터와 비교 |"
echo "| --- | --- | --- |"

# 1. 조건을 빠뜨린 UPDATE를 커밋함 → 바꾸기 전 시점의 값을 읽어 되돌린다
as_hosp >> "$LOG" <<< "UPDATE patient SET phone = NULL WHERE patient_id <= 5000;
COMMIT;"
[ "$(fingerprint)" != "$BEFORE" ] || { echo "사고를 만들지 못했습니다." >&2; exit 1; }
T=$(date +%s)
as_hosp >> "$LOG" <<< "WHENEVER SQLERROR EXIT FAILURE ROLLBACK
MERGE INTO patient p USING (SELECT patient_id, phone FROM patient AS OF SCN $SCN) o ON (p.patient_id = o.patient_id)
WHEN MATCHED THEN UPDATE SET p.phone = o.phone WHERE NVL(p.phone, '-') <> NVL(o.phone, '-');
COMMIT;"
result "잘못 고친 환자 5,000명 되돌리기 (Flashback Query)" "$T" "$(date +%s)"

# 2. 수납 테이블을 완전히 지움 → PDB 전체를 지우기 전 시점으로 되돌린다
as_hosp >> "$LOG" <<< "DROP TABLE payment PURGE;"
[ "$(value "SELECT COUNT(*) FROM user_tables WHERE table_name = 'PAYMENT';")" = 0 ] || { echo "사고를 만들지 못했습니다." >&2; exit 1; }
T=$(date +%s)
rman target / >> "$LOG" <<RMAN
ALTER PLUGGABLE DATABASE freepdb1 CLOSE IMMEDIATE;
RUN {
  SET UNTIL SCN $SCN;
  RESTORE PLUGGABLE DATABASE freepdb1;
  RECOVER PLUGGABLE DATABASE freepdb1;
}
ALTER PLUGGABLE DATABASE freepdb1 OPEN RESETLOGS;
RMAN
result "지운 수납 테이블 되살리기 (RMAN 시점 복구)" "$T" "$(date +%s)"

# 3. 데이터 파일이 사라짐 → 백업에서 파일을 꺼내고 이후 변경을 모두 적용한다.
#    백업 뒤에 등록한 환자까지 돌아오는지 보려고 먼저 한 명을 등록한다
FILE=/opt/oracle/oradata/FREE/FREEPDB1/hosp_data01.dbf
NEW=$(as_hosp <<< "SET FEEDBACK OFF SERVEROUTPUT ON
DECLARE x NUMBER; BEGIN x := pkg_patient.register('복구훈련환자', DATE '2000-01-01', 'M', NULL); COMMIT; DBMS_OUTPUT.PUT_LINE(x); END;
/" | tr -d ' \r\n')
BEFORE=$(fingerprint)
sqlplus -s / as sysdba >> "$LOG" <<< "ALTER PLUGGABLE DATABASE freepdb1 CLOSE ABORT;"
mv "$FILE" /opt/oracle/backup/hosp_data01.lost
sqlplus -s / as sysdba >> "$LOG" <<< "ALTER PLUGGABLE DATABASE freepdb1 OPEN;"
grep -q 'ORA-01157\|ORA-01110' "$LOG" || { echo "사고를 만들지 못했습니다." >&2; exit 1; }
T=$(date +%s)
rman target / >> "$LOG" <<RMAN
RESTORE PLUGGABLE DATABASE freepdb1;
RECOVER PLUGGABLE DATABASE freepdb1;
ALTER PLUGGABLE DATABASE freepdb1 OPEN;
RMAN
result "사라진 데이터 파일 되살리기 (RMAN 완전 복구)" "$T" "$(date +%s)"
echo
echo "백업 뒤에 등록한 환자 $NEW 번: $(value "SELECT patient_name FROM patient WHERE patient_id = $NEW;")"
[ $FAILED = 0 ] && rm -f /opt/oracle/backup/hosp_data01.lost
as_hosp >> "$LOG" <<< "DELETE FROM patient WHERE patient_id = $NEW;
COMMIT;"
exit $FAILED

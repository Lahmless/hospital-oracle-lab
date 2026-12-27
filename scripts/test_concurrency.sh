#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 여러 접속이 동시에 예약·수납·환불·마감할 때 숫자가 맞는지 시험한다.
# 여러 세션이 서로 봐야 하므로 커밋하고, 끝나면 만든 데이터만 지운다.
# 실행: docker compose exec db bash /work/scripts/test_concurrency.sh
set -euo pipefail
. /work/scripts/lib.sh
SESSIONS=30
SEATS=5
DAY="DATE '2026-12-13'"      # 가상 데이터가 없는 일요일
OUT=$(mktemp -d)
FAILED=0

cleanup() {
  as_hosp > /dev/null <<SQL
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
-- 수납은 지울 수 없게 막아 두었으므로, 시험 데이터를 지우는 동안만 트리거를 끈다
ALTER TRIGGER trg_payment_guard DISABLE;
DELETE FROM daily_close_dept WHERE close_date = $DAY;
DELETE FROM daily_close      WHERE close_date = $DAY;
DELETE FROM payment WHERE bill_id IN (SELECT b.bill_id FROM bill b JOIN visit v ON v.visit_id = b.visit_id WHERE v.visit_date = $DAY) AND pay_type = 'R';
DELETE FROM payment WHERE bill_id IN (SELECT b.bill_id FROM bill b JOIN visit v ON v.visit_id = b.visit_id WHERE v.visit_date = $DAY);
DELETE FROM bill_item WHERE bill_id IN (SELECT bill_id FROM bill WHERE bill_date = $DAY);
DELETE FROM bill WHERE bill_date = $DAY;
DELETE FROM visit_order WHERE visit_id IN (SELECT visit_id FROM visit WHERE visit_date = $DAY);
DELETE FROM visit WHERE visit_date = $DAY;
DELETE FROM clinic_slot WHERE slot_start >= $DAY AND slot_start < $DAY + 1;
DELETE FROM patient WHERE patient_name = '동시성시험환자';
COMMIT;
ALTER TRIGGER trg_payment_guard ENABLE;
BEGIN EXECUTE IMMEDIATE 'DROP PROCEDURE demo_reserve_no_lock'; EXCEPTION WHEN OTHERS THEN IF SQLCODE <> -4043 THEN RAISE; END IF; END;
/
SQL
  rm -rf "$OUT"
}
trap 'cleanup || echo "정리 실패: trg_payment_guard 상태를 확인하세요." >&2' EXIT

report() { # 요구사항, 시험, 기대, 실제
  local r="통과"; [ "$3" = "$4" ] || { r="**실패**"; FAILED=1; }
  echo "| $1 | $2 | $3 | $4 | $r |"
}

# 모든 세션이 접속을 끝낸 뒤 같은 시각에 시작하게 한다
WAIT_START="WHILE SYSTIMESTAMP < TO_TIMESTAMP_TZ('@START@', 'YYYY-MM-DD HH24:MI:SS TZH:TZM') LOOP DBMS_SESSION.SLEEP(0.01); END LOOP;"
start_at() { date -d "+$1 seconds" '+%Y-%m-%d %H:%M:%S %:z'; }

run_parallel() { # 이름, 실행 함수, 세션별 PL/SQL (#N#은 순번)
  local name=$1 who=$2 body=$3 at; at=$(start_at 6)
  for i in $(seq 1 "$SESSIONS"); do
    { echo "SET SERVEROUTPUT ON FEEDBACK OFF"
      echo "DECLARE x NUMBER; BEGIN ${WAIT_START//@START@/$at} ${body//#N#/$i} COMMIT; DBMS_OUTPUT.PUT_LINE('OK');"
      echo "EXCEPTION WHEN OTHERS THEN ROLLBACK; DBMS_OUTPUT.PUT_LINE('ERR ' || SQLCODE); END;"
      echo "/"; } | $who > "$OUT/$name.$i" 2>&1 &
  done
  wait
}
count() { cat "$OUT/$1".* | grep -c "^$2" || true; }

echo "[준비] 환자 ${SESSIONS}명, 정원 ${SEATS}명인 진료 시간 2개"
as_hosp > /dev/null <<SQL
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
DECLARE x NUMBER; BEGIN
  FOR i IN 1..$SESSIONS LOOP x := pkg_patient.register('동시성시험환자', DATE '1990-01-01', 'M', NULL); END LOOP;
  INSERT INTO clinic_slot (doctor_id, slot_start, capacity) SELECT MIN(doctor_id), $DAY + 9/24, $SEATS FROM doctor;
  INSERT INTO clinic_slot (doctor_id, slot_start, capacity) SELECT MIN(doctor_id), $DAY + 10/24, $SEATS FROM doctor;
  COMMIT;
END;
/
-- 비교용: 행을 잠그지 않는 잘못된 예약. 확인과 저장 사이에 0.05초가 걸린다고 가정한다
CREATE OR REPLACE PROCEDURE demo_reserve_no_lock(p_patient_id NUMBER, p_slot_id NUMBER) IS
  l clinic_slot%ROWTYPE;
BEGIN
  SELECT * INTO l FROM clinic_slot WHERE slot_id = p_slot_id;
  IF l.booked_cnt >= l.capacity THEN pkg_common.fail(pkg_common.c_slot_full, '예약이 모두 찼습니다.'); END IF;
  DBMS_SESSION.SLEEP(0.05);
  INSERT INTO visit (visit_date, patient_id, slot_id, dept_code, copay_type)
  SELECT TRUNC(l.slot_start), p_patient_id, p_slot_id, dept_code, 'GENERAL' FROM doctor WHERE doctor_id = l.doctor_id;
  UPDATE clinic_slot SET booked_cnt = l.booked_cnt + 1 WHERE slot_id = p_slot_id;
END;
/
SQL
FIRST_PATIENT=$(value "SELECT MIN(patient_id) FROM patient WHERE patient_name = '동시성시험환자';")
SLOT_A=$(value "SELECT MIN(slot_id) FROM clinic_slot WHERE slot_start = $DAY + 9/24;")
SLOT_B=$(value "SELECT MIN(slot_id) FROM clinic_slot WHERE slot_start = $DAY + 10/24;")

echo "[1] ${SESSIONS}개 접속이 ${SEATS}자리를 동시에 예약"
run_parallel nolock as_hosp "demo_reserve_no_lock($FIRST_PATIENT + #N# - 1, $SLOT_A);"
run_parallel lock   as_app  "x := hosp.pkg_visit.reserve($FIRST_PATIENT + #N# - 1, $SLOT_B);"
NOLOCK_ROWS=$(value "SELECT COUNT(*) FROM visit WHERE slot_id = $SLOT_A;")
NOLOCK_CNT=$(value "SELECT booked_cnt FROM clinic_slot WHERE slot_id = $SLOT_A;")

echo "[2] 청구 하나를 ${SESSIONS}개 접속이 동시에 전액 수납하고, 그 수납을 동시에 전액 환불"
as_hosp > /dev/null <<SQL
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
DECLARE v NUMBER; b NUMBER; BEGIN
  SELECT MIN(visit_id) INTO v FROM visit WHERE slot_id = $SLOT_B;
  pkg_visit.check_in(v); pkg_order.confirm(v); b := pkg_bill.create_bill(v); COMMIT;
END;
/
SQL
BILL=$(value "SELECT MAX(bill_id) FROM bill WHERE bill_date = $DAY;")
AMT=$(value "SELECT patient_amt FROM bill WHERE bill_id = $BILL;")
run_parallel pay as_app "x := hosp.pkg_bill.pay($BILL, $AMT, 'CARD', $DAY);"
PAY=$(value "SELECT MAX(payment_id) FROM payment WHERE bill_id = $BILL;")
run_parallel refund as_app "x := hosp.pkg_bill.refund($PAY, $AMT, $DAY);"

echo "[3] 수납이 커밋되기 전에 마감 시작"
# 수납 세션은 저장한 뒤 3초 동안 커밋하지 않는다. 마감은 1초 뒤에 시작한다
as_app > "$OUT/slowpay" 2>&1 <<SQL &
DECLARE x NUMBER; BEGIN x := hosp.pkg_bill.pay($BILL, 100, 'CASH', $DAY); DBMS_SESSION.SLEEP(3); COMMIT; END;
/
SQL
sleep 1
as_app > "$OUT/close" 2>&1 <<SQL
SET SERVEROUTPUT ON FEEDBACK OFF
DECLARE t TIMESTAMP := SYSTIMESTAMP; BEGIN hosp.pkg_close.close_day($DAY); COMMIT;
  DBMS_OUTPUT.PUT_LINE('WAIT ' || ROUND(EXTRACT(SECOND FROM (SYSTIMESTAMP - t)), 1)); END;
/
SQL
wait
run_parallel after as_app "x := hosp.pkg_bill.pay($BILL, 100, 'CASH', $DAY);"

echo
echo "| 요구사항 | 시험 | 기대 | 실제 | 결과 |"
echo "| --- | --- | --- | --- | --- |"
report FR-02 "행 잠금 예약: 성공한 접속 수" "$SEATS" "$(count lock OK)"
report FR-02 "행 잠금 예약: 정원 초과로 거부된 접속 수" "$((SESSIONS - SEATS))" "$(count lock 'ERR -20003')"
report FR-02 "행 잠금 예약: 저장된 방문 수" "$SEATS" "$(value "SELECT COUNT(*) FROM visit WHERE slot_id = $SLOT_B AND status <> 'X';")"
report FR-09 "동시 수납: 성공한 접속 수" 1 "$(count pay OK)"
report FR-10 "동시 환불: 성공한 접속 수" 1 "$(count refund OK)"
report FR-13 "커밋 전 수납을 기다린 마감 금액" "$(value "SELECT SUM(amount) FROM payment WHERE pay_date = $DAY AND pay_type = 'P';")" "$(value "SELECT pay_amt FROM daily_close WHERE close_date = $DAY;")"
report FR-13 "마감 뒤 들어온 수납: 거부된 접속 수" "$SESSIONS" "$(count after 'ERR -20006')"
echo
echo "비교: 잠그지 않은 예약은 정원 ${SEATS}명에 ${NOLOCK_ROWS}명이 들어갔고, 인원 칸에는 ${NOLOCK_CNT}명으로 남았다."
echo "마감이 수납을 기다린 시간: $(sed -n 's/^WAIT //p' "$OUT/close")초"
exit $FAILED

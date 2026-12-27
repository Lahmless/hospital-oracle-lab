#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 업무 계정과 조회 계정이 허락된 일만 할 수 있는지 시험한다.
set -euo pipefail
. /work/scripts/lib.sh
FAILED=0
check() { # 요구사항, 시험, 실행 함수, 기대(ok|deny), SQL
  local out r="통과" got=ok
  out=$({ echo "SET FEEDBACK OFF"; echo "$5"; echo "ROLLBACK;"; } | $3 2>&1) || true
  if grep -qE 'ORA-(00942|01031|41900|41901|06550)' <<< "$out"; then got=deny; elif grep -q 'ORA-' <<< "$out"; then got="다른 오류: $(grep -m1 -o 'ORA-[0-9]*' <<< "$out")"; fi
  [ "$got" = "$4" ] || { r="**실패** ($got)"; FAILED=1; }
  echo "| $1 | $2 | $r |"
}
echo "| 요구사항 | 시험 | 결과 |"
echo "| --- | --- | --- |"
check NFR-04 "업무 계정은 환자 테이블을 조회할 수 없다"   as_app  deny "SELECT COUNT(*) FROM hosp.patient;"
check NFR-04 "업무 계정은 수납을 직접 넣을 수 없다"       as_app  deny "INSERT INTO hosp.payment (bill_id) VALUES (1);"
check NFR-04 "업무 계정은 청구를 직접 고칠 수 없다"       as_app  deny "UPDATE hosp.bill SET paid_amt = 0;"
check NFR-04 "업무 계정은 패키지를 실행할 수 있다"        as_app  ok   "SELECT hosp.pkg_bill.calc_copay(23450, 'GENERAL', 50) FROM dual;"
check NFR-05 "조회 계정은 가린 환자 뷰를 볼 수 있다"      as_read ok   "SELECT COUNT(*) FROM hosp.v_patient_masked;"
check NFR-05 "조회 계정은 환자 원본을 볼 수 없다"         as_read deny "SELECT COUNT(*) FROM hosp.patient;"
check NFR-05 "조회 계정은 패키지를 실행할 수 없다"        as_read deny "BEGIN hosp.pkg_close.close_day(DATE '2026-12-20'); END;
/"
exit $FAILED

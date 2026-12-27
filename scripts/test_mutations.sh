#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 시험이 정말 오류를 잡는지 확인한다. 코드를 한 곳씩 일부러 망가뜨리고, 규칙 시험이 실패하는지 본다.
# 끝나면 원래 코드로 되돌린다. 실행: docker compose exec db bash /work/scripts/test_mutations.sh
set -euo pipefail
. /work/scripts/lib.sh
TMP=$(mktemp -d); MISSED=0
restore() { { for f in pkg_visit pkg_order pkg_bill pkg_close; do echo "@/work/db/packages/$f.sql"; done; echo "@/work/db/05_triggers.sql"; } | as_hosp > /dev/null; }
trap 'restore; rm -rf "$TMP"' EXIT

mutate() { # 망가뜨린 내용, 파일, 바꿀 식(sed)
  sed "$3" "/work/db/$2" > "$TMP/m.sql"
  cmp -s "/work/db/$2" "$TMP/m.sql" && { echo "바뀐 곳이 없습니다: $1" >&2; exit 1; }
  as_hosp > /dev/null <<< "@$TMP/m.sql"
  [ "$(value "SELECT COUNT(*) FROM user_errors WHERE attribute = 'ERROR';")" = 0 ] || { echo "컴파일되지 않습니다: $1" >&2; exit 1; }
  local fails; fails=$({ as_hosp @/work/db/test/test_rules.sql || true; } | grep -c '\*\*실패\*\*' || true)
  if [ "$fails" -gt 0 ]; then echo "| $1 | ${fails}건 실패 | 잡음 |"; else echo "| $1 | 모두 통과 | **놓침** |"; MISSED=1; fi
  as_hosp > /dev/null <<< "@/work/db/$2"
}
echo "| 일부러 망가뜨린 곳 | 규칙 시험 | 판정 |"
echo "| --- | --- | --- |"
mutate "정원 검사를 없앰"                    packages/pkg_visit.sql 's/IF l_booked >= l_capacity THEN/IF FALSE THEN/'
mutate "취소해도 인원을 줄이지 않음"          packages/pkg_visit.sql 's/booked_cnt = booked_cnt - 1/booked_cnt = booked_cnt/'
mutate "확정한 처방 수정을 허용"              packages/pkg_order.sql "s/IF l_visit.status <> 'A' THEN/IF l_visit.status NOT IN ('A','C') THEN/"
mutate "재진을 구분하지 않음"                packages/pkg_order.sql 's/CASE l_past WHEN 0 THEN c_first_visit ELSE c_next_visit END/c_first_visit/'
mutate "100원 미만을 버리지 않고 반올림"      packages/pkg_bill.sql  's/RETURN TRUNC(p_covered_amt/RETURN ROUND(p_covered_amt/'
mutate "진료일이 아니라 오늘 단가로 계산"      packages/pkg_bill.sql  's/AND l_visit.visit_date BETWEEN p.valid_from/AND SYSDATE BETWEEN p.valid_from/'
mutate "남은 금액 검사를 없앰"                packages/pkg_bill.sql  's/IF p_amount > l_unpaid THEN/IF FALSE THEN/'
mutate "앞선 환불을 빼지 않음"                packages/pkg_bill.sql  's/l_orig.amount - l_refunded THEN/l_orig.amount THEN/'
mutate "두 번 마감을 허용"                    packages/pkg_close.sql "s/IF current_status(p_date) = 'C' THEN/IF FALSE THEN/"
mutate "마감한 날의 수납을 허용"              05_triggers.sql        's/IF l_closed > 0 THEN/IF FALSE THEN/'
mutate "수납 행 수정을 허용"                  05_triggers.sql        's/IF NOT INSERTING THEN/IF FALSE THEN/'
exit $MISSED

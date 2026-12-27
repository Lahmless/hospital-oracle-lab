#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 모든 시험을 차례로 실행한다. 하나라도 실패하면 0이 아닌 값으로 끝난다.
# 실행: docker compose exec db bash /work/scripts/test_all.sh
set -uo pipefail
. /work/scripts/lib.sh
RC=0
echo "## 업무 규칙";      as_hosp @/work/db/test/test_rules.sql      || RC=1
echo; echo "## 권한";     bash /work/scripts/test_privileges.sh  || RC=1
echo; echo "## 동시 처리"; bash /work/scripts/test_concurrency.sh || RC=1
echo; echo "## 시험의 오류 검출력"; bash /work/scripts/test_mutations.sh || RC=1
echo; [ $RC = 0 ] && echo "모든 시험을 통과했습니다." || echo "실패한 시험이 있습니다."
exit $RC

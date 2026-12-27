-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 업무 규칙을 지키는 데 필요한 인덱스만 만든다.
-- 조회를 빠르게 하는 인덱스는 5단계에서 실행계획을 확인한 뒤 08_query_indexes.sql로 추가한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF

-- FR-03: 취소하지 않은 방문은 환자와 진료 시간의 조합이 하나뿐이어야 한다.
-- 취소하면 두 식이 모두 NULL이 되어 인덱스에서 빠지므로 다시 예약할 수 있다.
CREATE UNIQUE INDEX uk_visit_active ON visit (
  CASE WHEN status <> 'X' THEN slot_id END,
  CASE WHEN status <> 'X' THEN patient_id END
) TABLESPACE hosp_idx;
EXIT

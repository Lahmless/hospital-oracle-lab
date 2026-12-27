-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 조회용 인덱스. 5단계에서 전후를 측정하고 남긴 것만 둔다. HOSP 계정으로 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF

-- 환자 한 명의 최근 방문, 재진 여부 확인
CREATE INDEX ix_visit_patient ON visit (patient_id, visit_date, visit_id) TABLESPACE hosp_idx;

-- 청구별 수납 내역, 환불할 수 있는 금액 확인
CREATE INDEX ix_payment_bill ON payment (bill_id) TABLESPACE hosp_idx;

-- 미수 목록용 인덱스는 재 본 뒤 만들지 않기로 했다. 이유는 docs/05_튜닝보고서.md 4장에 있다
EXIT FAILURE
SET FEEDBACK OFF

-- 환자 한 명의 최근 방문, 재진 여부 확인
CREATE INDEX ix_visit_patient ON visit (patient_id, visit_date, visit_id) TABLESPACE hosp_idx;

-- 청구별 수납 내역, 환불할 수 있는 금액 확인
CREATE INDEX ix_payment_bill ON payment (bill_id) TABLESPACE hosp_idx;

-- 미수 목록. 다 낸 청구는 NULL이 되어 인덱스에 들어가지 않으므로 크기가 작다
CREATE INDEX ix_bill_unpaid ON bill (CASE WHEN patient_amt > paid_amt THEN bill_date END) TABLESPACE hosp_idx;
EXIT

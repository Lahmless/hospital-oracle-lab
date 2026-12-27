-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 테이블과 열 설명. docs/02_테이블정의서.md는 이 설명에서 만들어진다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF DEFINE OFF

COMMENT ON TABLE dept IS '진료과';
COMMENT ON COLUMN dept.dept_code IS '진료과 코드';
COMMENT ON COLUMN dept.dept_name IS '진료과 이름';
COMMENT ON COLUMN dept.use_yn IS '사용 여부';

COMMENT ON TABLE doctor IS '의사';
COMMENT ON COLUMN doctor.doctor_id IS '의사 번호';
COMMENT ON COLUMN doctor.doctor_name IS '의사 이름(가상)';
COMMENT ON COLUMN doctor.dept_code IS '현재 소속 진료과';
COMMENT ON COLUMN doctor.use_yn IS '사용 여부';

COMMENT ON TABLE service_item IS '진료 항목(진찰·검사·처치·약)';
COMMENT ON COLUMN service_item.item_code IS '항목 코드';
COMMENT ON COLUMN service_item.item_name IS '항목 이름(가상)';
COMMENT ON COLUMN service_item.item_type IS 'CONSULT 진찰료, TEST 검사, PROC 처치, DRUG 원외 약';
COMMENT ON COLUMN service_item.covered_yn IS '급여 여부. N이면 비급여';
COMMENT ON COLUMN service_item.use_yn IS '사용 여부';

COMMENT ON TABLE service_price IS '항목별 단가 이력';
COMMENT ON COLUMN service_price.item_code IS '항목 코드';
COMMENT ON COLUMN service_price.valid_from IS '적용 시작일';
COMMENT ON COLUMN service_price.valid_to IS '적용 종료일(그날 포함)';
COMMENT ON COLUMN service_price.unit_price IS '단가(원, 가상)';

COMMENT ON TABLE copay_rate IS '환자 구분별 본인부담률 이력';
COMMENT ON COLUMN copay_rate.copay_type IS 'GENERAL 일반, PREGNANT 임신부, INFANT 1세 미만, SELF 자비';
COMMENT ON COLUMN copay_rate.valid_from IS '적용 시작일';
COMMENT ON COLUMN copay_rate.valid_to IS '적용 종료일(그날 포함)';
COMMENT ON COLUMN copay_rate.rate_pct IS '본인부담률(%)';

COMMENT ON TABLE patient IS '환자. 주민등록번호는 저장하지 않는다';
COMMENT ON COLUMN patient.patient_id IS '환자 내부 번호';
COMMENT ON COLUMN patient.patient_no IS '환자 등록번호. 앞자리 0을 지키려고 문자로 둔다';
COMMENT ON COLUMN patient.patient_name IS '환자 이름(가상)';
COMMENT ON COLUMN patient.birth_date IS '생년월일(가상)';
COMMENT ON COLUMN patient.sex IS 'M 남, F 여';
COMMENT ON COLUMN patient.phone IS '전화번호(가상)';

COMMENT ON TABLE clinic_slot IS '의사별 진료 시간과 정원';
COMMENT ON COLUMN clinic_slot.slot_id IS '진료 시간 번호';
COMMENT ON COLUMN clinic_slot.doctor_id IS '의사 번호';
COMMENT ON COLUMN clinic_slot.slot_start IS '진료 시작 시각';
COMMENT ON COLUMN clinic_slot.capacity IS '정원';
COMMENT ON COLUMN clinic_slot.booked_cnt IS '예약된 인원. 예약할 때 이 행을 잠근다';

COMMENT ON TABLE visit IS '방문(예약·접수·진료). 월별 파티션';
COMMENT ON COLUMN visit.visit_id IS '방문 번호';
COMMENT ON COLUMN visit.visit_date IS '진료일. 파티션 기준';
COMMENT ON COLUMN visit.patient_id IS '환자 내부 번호';
COMMENT ON COLUMN visit.slot_id IS '진료 시간 번호';
COMMENT ON COLUMN visit.dept_code IS '진료 당시 진료과. 의사가 옮겨도 바뀌지 않는다';
COMMENT ON COLUMN visit.copay_type IS '환자 구분';
COMMENT ON COLUMN visit.status IS 'R 예약, A 접수, C 완료, X 취소';
COMMENT ON COLUMN visit.created_at IS '예약한 시각';

COMMENT ON TABLE visit_order IS '처방 항목. 방문과 같은 파티션';
COMMENT ON COLUMN visit_order.visit_id IS '방문 번호';
COMMENT ON COLUMN visit_order.line_no IS '줄 번호';
COMMENT ON COLUMN visit_order.item_code IS '항목 코드';
COMMENT ON COLUMN visit_order.qty IS '수량';

COMMENT ON TABLE bill IS '청구. 방문 하나에 하나. 월별 파티션';
COMMENT ON COLUMN bill.bill_id IS '청구 번호';
COMMENT ON COLUMN bill.visit_id IS '방문 번호';
COMMENT ON COLUMN bill.bill_date IS '청구일(진료일과 같음). 파티션 기준';
COMMENT ON COLUMN bill.covered_amt IS '급여 합계';
COMMENT ON COLUMN bill.uncovered_amt IS '비급여 합계';
COMMENT ON COLUMN bill.copay_amt IS '급여 중 환자 부담금(100원 미만 버림)';
COMMENT ON COLUMN bill.insurer_amt IS '급여 중 공단 부담금';
COMMENT ON COLUMN bill.patient_amt IS '환자가 낼 금액';
COMMENT ON COLUMN bill.paid_amt IS '낸 금액에서 환불을 뺀 값. 수납할 때 이 행을 잠근다';
COMMENT ON COLUMN bill.unpaid_amt IS '남은 금액(가상 열)';

COMMENT ON TABLE bill_item IS '청구 항목. 계산 당시 단가를 함께 남긴다';
COMMENT ON COLUMN bill_item.bill_id IS '청구 번호';
COMMENT ON COLUMN bill_item.line_no IS '줄 번호';
COMMENT ON COLUMN bill_item.item_code IS '항목 코드';
COMMENT ON COLUMN bill_item.covered_yn IS '계산 당시 급여 여부';
COMMENT ON COLUMN bill_item.qty IS '수량';
COMMENT ON COLUMN bill_item.unit_price IS '진료일 단가';
COMMENT ON COLUMN bill_item.amount IS '수량 × 단가';

COMMENT ON TABLE payment IS '수납과 환불. 고치지 않고 쌓는다. 월별 파티션';
COMMENT ON COLUMN payment.payment_id IS '수납 번호';
COMMENT ON COLUMN payment.bill_id IS '청구 번호';
COMMENT ON COLUMN payment.pay_date IS '수납일. 파티션 기준';
COMMENT ON COLUMN payment.pay_type IS 'P 수납, R 환불';
COMMENT ON COLUMN payment.method IS 'CARD 카드, CASH 현금';
COMMENT ON COLUMN payment.amount IS '금액. 환불도 양수로 적는다';
COMMENT ON COLUMN payment.orig_payment_id IS '환불일 때 원래 수납 번호';
COMMENT ON COLUMN payment.created_by IS '처리한 사람';
COMMENT ON COLUMN payment.created_at IS '처리한 시각';

COMMENT ON TABLE daily_close IS '일마감';
COMMENT ON COLUMN daily_close.close_date IS '마감일';
COMMENT ON COLUMN daily_close.status IS 'C 마감, O 마감 해제';
COMMENT ON COLUMN daily_close.run_no IS '마감 횟수';
COMMENT ON COLUMN daily_close.pay_amt IS '수납 합계';
COMMENT ON COLUMN daily_close.refund_amt IS '환불 합계';
COMMENT ON COLUMN daily_close.net_amt IS '수납 − 환불(가상 열)';
COMMENT ON COLUMN daily_close.closed_by IS '마지막으로 처리한 사람';
COMMENT ON COLUMN daily_close.closed_at IS '마지막으로 처리한 시각';
COMMENT ON COLUMN daily_close.reopen_reason IS '마감을 푼 사유';

COMMENT ON TABLE daily_close_dept IS '진료과별 일마감 금액';
COMMENT ON COLUMN daily_close_dept.close_date IS '마감일';
COMMENT ON COLUMN daily_close_dept.dept_code IS '진료과 코드';
COMMENT ON COLUMN daily_close_dept.pay_amt IS '수납 합계';
COMMENT ON COLUMN daily_close_dept.refund_amt IS '환불 합계';

COMMENT ON TABLE change_log IS '환자 정보와 청구 금액의 변경 이력';
COMMENT ON COLUMN change_log.log_id IS '이력 번호';
COMMENT ON COLUMN change_log.table_name IS '바뀐 테이블';
COMMENT ON COLUMN change_log.row_key IS '바뀐 행의 기본키 값';
COMMENT ON COLUMN change_log.column_name IS '바뀐 열';
COMMENT ON COLUMN change_log.old_value IS '바뀌기 전 값';
COMMENT ON COLUMN change_log.new_value IS '바뀐 뒤 값';
COMMENT ON COLUMN change_log.changed_by IS '바꾼 사람';
COMMENT ON COLUMN change_log.changed_at IS '바꾼 시각';

COMMENT ON TABLE error_log IS '업무 처리 오류 기록';
COMMENT ON COLUMN error_log.log_id IS '기록 번호';
COMMENT ON COLUMN error_log.program_name IS '오류가 난 프로그램';
COMMENT ON COLUMN error_log.error_code IS '오류 번호';
COMMENT ON COLUMN error_log.error_msg IS '오류 내용';
COMMENT ON COLUMN error_log.logged_by IS '실행한 사람';
COMMENT ON COLUMN error_log.logged_at IS '기록 시각';
EXIT

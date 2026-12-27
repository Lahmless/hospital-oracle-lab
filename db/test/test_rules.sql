-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 업무 규칙 시험. 시험마다 롤백하므로 데이터가 남지 않는다. HOSP 계정으로 실행한다.
-- 가상 데이터는 평일에만 있으므로, 시험은 일요일 날짜만 써서 서로 섞이지 않게 한다.
SET SERVEROUTPUT ON SIZE UNLIMITED FEEDBACK OFF LINESIZE 300 TRIMSPOOL ON DEFINE OFF
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
DECLARE
  c_day  CONSTANT DATE := DATE '2026-12-20';   -- 일요일
  g_pass PLS_INTEGER := 0;
  g_fail PLS_INTEGER := 0;
  g_doctor doctor.doctor_id%TYPE;
  p1 NUMBER; p2 NUMBER; s1 NUMBER; v1 NUMBER; v2 NUMBER; b1 NUMBER; b2 NUMBER; pay1 NUMBER; pay2 NUMBER; n NUMBER; m NUMBER;
  r_bill bill%ROWTYPE;
  r_close daily_close%ROWTYPE;
  t VARCHAR2(400);

  PROCEDURE check_that(p_req VARCHAR2, p_name VARCHAR2, p_ok BOOLEAN, p_detail VARCHAR2 DEFAULT NULL) IS
  BEGIN
    IF p_ok THEN g_pass := g_pass + 1; ELSE g_fail := g_fail + 1; END IF;
    DBMS_OUTPUT.PUT_LINE('| ' || p_req || ' | ' || p_name || ' | ' || CASE WHEN p_ok THEN '통과' ELSE '**실패** ' || p_detail END || ' |');
  END check_that;

  -- 블록이 정해진 오류 번호로 거부되는지 확인한다. 다른 오류는 실패로 센다
  PROCEDURE expect_error(p_req VARCHAR2, p_name VARCHAR2, p_code PLS_INTEGER, p_block VARCHAR2) IS
  BEGIN
    EXECUTE IMMEDIATE 'DECLARE x NUMBER; BEGIN ' || p_block || ' END;';
    check_that(p_req, p_name, FALSE, '거부되지 않음');
  EXCEPTION
    WHEN OTHERS THEN check_that(p_req, p_name, SQLCODE = p_code, SQLERRM);
  END expect_error;

  FUNCTION new_patient(p_name VARCHAR2 DEFAULT '시험환자') RETURN NUMBER IS
  BEGIN
    RETURN pkg_patient.register(p_name, DATE '1990-05-05', 'F', '010-0000-0000');
  END;

  FUNCTION new_slot(p_capacity NUMBER DEFAULT 3, p_day DATE DEFAULT c_day) RETURN NUMBER IS
    l_id NUMBER; l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM clinic_slot WHERE doctor_id = g_doctor AND slot_start >= p_day AND slot_start < p_day + 1;
    INSERT INTO clinic_slot (doctor_id, slot_start, capacity) VALUES (g_doctor, p_day + 9/24 + l_n/96, p_capacity) RETURNING slot_id INTO l_id;
    RETURN l_id;
  END;

  -- 예약, 접수, 처방, 확정까지 끝낸 방문
  FUNCTION done_visit(p_patient NUMBER, p_day DATE DEFAULT c_day, p_copay VARCHAR2 DEFAULT 'GENERAL', p_items VARCHAR2 DEFAULT 'T001') RETURN NUMBER IS
    l_visit NUMBER; l_line NUMBER;
  BEGIN
    l_visit := pkg_visit.reserve(p_patient, new_slot(3, p_day), p_copay);
    pkg_visit.check_in(l_visit);
    FOR i IN (SELECT REGEXP_SUBSTR(p_items, '[^,]+', 1, LEVEL) code FROM dual CONNECT BY REGEXP_SUBSTR(p_items, '[^,]+', 1, LEVEL) IS NOT NULL) LOOP
      l_line := pkg_order.add_item(l_visit, i.code);
    END LOOP;
    pkg_order.confirm(l_visit);
    RETURN l_visit;
  END;

  FUNCTION status_of(p_visit NUMBER) RETURN VARCHAR2 IS l visit.status%TYPE;
  BEGIN SELECT status INTO l FROM visit WHERE visit_id = p_visit; RETURN l; END;

  FUNCTION booked(p_slot NUMBER) RETURN NUMBER IS l NUMBER;
  BEGIN SELECT booked_cnt INTO l FROM clinic_slot WHERE slot_id = p_slot; RETURN l; END;
BEGIN
  SELECT MIN(doctor_id) INTO g_doctor FROM doctor;
  DBMS_SESSION.SET_IDENTIFIER('tester');
  DBMS_OUTPUT.PUT_LINE('| 요구사항 | 시험 | 결과 |');
  DBMS_OUTPUT.PUT_LINE('| --- | --- | --- |');

  ------------------------------------------------ 예약
  p1 := new_patient; p2 := new_patient; s1 := new_slot(1);
  v1 := pkg_visit.reserve(p1, s1);
  check_that('FR-01', '예약하면 인원이 1 늘고 상태가 예약이 된다', booked(s1) = 1 AND status_of(v1) = 'R');
  expect_error('FR-01', '정원이 차면 거부한다', -20003, 'x := pkg_visit.reserve(' || p2 || ',' || s1 || ');');
  check_that('FR-01', '거부된 예약은 인원을 바꾸지 않는다', booked(s1) = 1);
  expect_error('FR-01', '없는 진료 시간은 거부한다', -20001, 'x := pkg_visit.reserve(' || p1 || ', -1);');
  s1 := new_slot(3);
  expect_error('FR-01', '없는 환자는 거부한다', -20001, 'x := pkg_visit.reserve(-1,' || s1 || ');');
  expect_error('FR-01', '정하지 않은 환자 구분은 거부한다', -20007, 'x := pkg_visit.reserve(' || p1 || ',' || s1 || ', ''ETC'');');
  expect_error('FR-02', '인원을 정원보다 크게 직접 고치면 제약이 막는다', -2290, 'UPDATE clinic_slot SET booked_cnt = 4 WHERE slot_id = ' || s1 || ';');
  v1 := pkg_visit.reserve(p1, s1);
  expect_error('FR-03', '같은 시간에 두 번 예약하면 거부한다', -20004, 'x := pkg_visit.reserve(' || p1 || ',' || s1 || ');');
  pkg_visit.cancel(v1);
  check_that('FR-03', '취소하면 인원이 줄어든다', booked(s1) = 0 AND status_of(v1) = 'X');
  v2 := pkg_visit.reserve(p1, s1);
  check_that('FR-03', '취소한 뒤 같은 시간에 다시 예약할 수 있다', status_of(v2) = 'R' AND booked(s1) = 1);
  ROLLBACK;

  ------------------------------------------------ 상태
  p1 := new_patient; s1 := new_slot; v1 := pkg_visit.reserve(p1, s1);
  expect_error('FR-04', '접수하지 않고 확정하면 거부한다', -20002, 'pkg_order.confirm(' || v1 || ');');
  pkg_visit.check_in(v1);
  check_that('FR-04', '예약한 방문을 접수한다', status_of(v1) = 'A');
  expect_error('FR-04', '두 번 접수하면 거부한다', -20002, 'pkg_visit.check_in(' || v1 || ');');
  pkg_order.confirm(v1);
  expect_error('FR-04', '완료한 방문을 취소하면 거부한다', -20002, 'pkg_visit.cancel(' || v1 || ');');
  check_that('FR-04', '거부된 취소는 인원을 바꾸지 않는다', booked(s1) = 1);
  ROLLBACK;

  ------------------------------------------------ 처방
  p1 := new_patient; v1 := pkg_visit.reserve(p1, new_slot);
  expect_error('FR-05', '접수 전에는 처방을 거부한다', -20002, 'x := pkg_order.add_item(' || v1 || ', ''T001'');');
  pkg_visit.check_in(v1);
  expect_error('FR-05', '없는 항목은 거부한다', -20007, 'x := pkg_order.add_item(' || v1 || ', ''ZZZ'');');
  expect_error('FR-05', '수량 0은 거부한다', -20007, 'x := pkg_order.add_item(' || v1 || ', ''T001'', 0);');
  expect_error('FR-05', '진찰료는 직접 넣을 수 없다', -20007, 'x := pkg_order.add_item(' || v1 || ', ''C001'');');
  n := pkg_order.add_item(v1, 'T001'); pkg_order.confirm(v1);
  SELECT COUNT(*) INTO n FROM visit_order WHERE visit_id = v1 AND item_code = 'C001';
  check_that('FR-05', '첫 방문을 확정하면 초진 진찰료가 들어간다', n = 1);
  expect_error('FR-06', '확정한 뒤에는 처방을 넣을 수 없다', -20002, 'x := pkg_order.add_item(' || v1 || ', ''T002'');');
  expect_error('FR-06', '확정한 뒤에는 처방을 지울 수 없다', -20002, 'pkg_order.remove_item(' || v1 || ', 1);');
  v2 := done_visit(p1);
  SELECT COUNT(*) INTO n FROM visit_order WHERE visit_id = v2 AND item_code = 'C002';
  check_that('FR-05', '같은 과를 다시 방문하면 재진 진찰료가 들어간다', n = 1);
  v2 := pkg_visit.reserve(p1, new_slot); pkg_visit.cancel(v2);
  expect_error('FR-05', '취소한 방문에는 처방을 거부한다', -20002, 'x := pkg_order.add_item(' || v2 || ', ''T001'');');
  ROLLBACK;

  ------------------------------------------------ 진료비
  check_that('FR-08', '일반 23,450원의 환자 부담은 11,700원', pkg_bill.calc_copay(23450, 'GENERAL', 50) = 11700);
  check_that('FR-08', '임신부 23,450원의 환자 부담은 7,000원', pkg_bill.calc_copay(23450, 'PREGNANT', 30) = 7000);
  check_that('FR-08', '1세 미만 23,450원의 환자 부담은 3,500원', pkg_bill.calc_copay(23450, 'INFANT', 15) = 3500);
  check_that('FR-08', '자비는 버리지 않고 전액 부담한다', pkg_bill.calc_copay(23450, 'SELF', 100) = 23450);
  check_that('FR-08', '199원의 절반은 100원 미만이라 0원', pkg_bill.calc_copay(199, 'GENERAL', 50) = 0);

  p1 := new_patient;
  v1 := done_visit(p1, DATE '2024-12-29', 'GENERAL', 'T001');   -- 일요일, 2024년 단가
  v2 := done_visit(p1, DATE '2025-01-05', 'GENERAL', 'T001');   -- 일요일, 2025년 단가
  b1 := pkg_bill.create_bill(v1); b2 := pkg_bill.create_bill(v2);
  SELECT unit_price INTO n FROM bill_item WHERE bill_id = b1 AND item_code = 'T001';
  SELECT unit_price INTO m FROM bill_item WHERE bill_id = b2 AND item_code = 'T001';
  check_that('FR-07', '2024년 진료는 9,500원, 2025년 진료는 9,690원으로 계산한다', n = 9500 AND m = 9690, n || '/' || m);

  v1 := done_visit(new_patient, c_day, 'GENERAL', 'T001,T006,D001');
  b1 := pkg_bill.create_bill(v1);
  SELECT * INTO r_bill FROM bill WHERE bill_id = b1;
  -- 2026년: 초진 18,730 + 혈액 9,880 = 급여 28,610 → 부담 14,300. 비급여 초음파 93,640
  check_that('FR-08', '급여, 비급여, 공단 부담을 나누어 계산한다',
    r_bill.covered_amt = 28610 AND r_bill.uncovered_amt = 93640 AND r_bill.copay_amt = 14300
    AND r_bill.insurer_amt = 14310 AND r_bill.patient_amt = 107940,
    r_bill.covered_amt || '/' || r_bill.uncovered_amt || '/' || r_bill.copay_amt || '/' || r_bill.patient_amt);
  SELECT COUNT(*) INTO n FROM bill_item WHERE bill_id = b1 AND item_code = 'D001';
  check_that('FR-08', '원외 약은 병원 청구에 넣지 않는다', n = 0);
  expect_error('FR-08', '같은 방문을 두 번 계산하면 거부한다', -20004, 'x := pkg_bill.create_bill(' || v1 || ');');
  v2 := pkg_visit.reserve(new_patient, new_slot);
  expect_error('FR-08', '진료가 끝나지 않은 방문은 계산하지 않는다', -20002, 'x := pkg_bill.create_bill(' || v2 || ');');

  ------------------------------------------------ 수납과 환불
  pay1 := pkg_bill.pay(b1, 100000, 'CARD', c_day);
  SELECT unpaid_amt INTO n FROM bill WHERE bill_id = b1;
  check_that('FR-09', '나누어 내면 남은 금액이 줄어든다', n = 7940, n);
  expect_error('FR-09', '남은 금액보다 많이 받으면 거부한다', -20005, 'x := pkg_bill.pay(' || b1 || ', 7941, ''CASH'', DATE ''2026-12-20'');');
  expect_error('FR-09', '0원은 거부한다', -20005, 'x := pkg_bill.pay(' || b1 || ', 0, ''CASH'', DATE ''2026-12-20'');');
  expect_error('FR-09', '내일 날짜로 수납하면 거부한다', -20007, 'x := pkg_bill.pay(' || b1 || ', 100, ''CASH'', TRUNC(SYSDATE) + 1);');
  pay2 := pkg_bill.refund(pay1, 30000, c_day);
  SELECT COUNT(*), MAX(amount) INTO n, m FROM payment WHERE payment_id = pay1 AND pay_type = 'P';
  check_that('FR-10', '환불해도 원래 수납 행은 그대로다', n = 1 AND m = 100000);
  SELECT unpaid_amt INTO n FROM bill WHERE bill_id = b1;
  check_that('FR-10', '환불한 만큼 남은 금액이 늘어난다', n = 37940, n);
  expect_error('FR-10', '낸 금액보다 많이 환불하면 거부한다', -20005, 'x := pkg_bill.refund(' || pay1 || ', 70001, DATE ''2026-12-20'');');
  expect_error('FR-10', '환불을 다시 환불할 수 없다', -20001, 'x := pkg_bill.refund(' || pay2 || ', 100, DATE ''2026-12-20'');');
  expect_error('FR-10', '수납 행을 고치면 거부한다', -20002, 'UPDATE payment SET amount = 1 WHERE payment_id = ' || pay1 || ';');
  expect_error('FR-10', '수납 행을 지우면 거부한다', -20002, 'DELETE FROM payment WHERE payment_id = ' || pay1 || ';');

  ------------------------------------------------ 마감
  pkg_close.close_day(c_day);
  SELECT * INTO r_close FROM daily_close WHERE close_date = c_day;
  check_that('FR-11', '마감 금액이 그날 수납과 환불 합계와 같다', r_close.pay_amt = 100000 AND r_close.refund_amt = 30000 AND r_close.net_amt = 70000);
  SELECT SUM(pay_amt), SUM(refund_amt) INTO n, m FROM daily_close_dept WHERE close_date = c_day;
  check_that('FR-11', '진료과별 금액을 더하면 전체와 같다', n = r_close.pay_amt AND m = r_close.refund_amt);
  expect_error('FR-12', '두 번 마감하면 거부한다', -20006, 'pkg_close.close_day(DATE ''2026-12-20'');');
  expect_error('FR-13', '마감한 날에는 수납을 거부한다', -20006, 'x := pkg_bill.pay(' || b1 || ', 100, ''CASH'', DATE ''2026-12-20'');');
  expect_error('FR-13', '마감한 날에는 환불을 거부한다', -20006, 'x := pkg_bill.refund(' || pay1 || ', 100, DATE ''2026-12-20'');');
  expect_error('FR-13', '사유 없이 마감을 풀 수 없다', -20007, 'pkg_close.reopen_day(DATE ''2026-12-20'', '' '');');
  pkg_close.reopen_day(c_day, '카드 수납 누락');
  pay2 := pkg_bill.pay(b1, 940, 'CASH', c_day);
  pkg_close.close_day(c_day);
  SELECT * INTO r_close FROM daily_close WHERE close_date = c_day;
  check_that('FR-13', '마감을 풀고 수납한 뒤 다시 마감하면 금액이 반영된다',
    r_close.pay_amt = 100940 AND r_close.run_no = 2 AND r_close.reopen_reason = '카드 수납 누락', r_close.pay_amt || '/' || r_close.run_no);
  expect_error('FR-12', '내일을 마감할 수 없다', -20007, 'pkg_close.close_day(TRUNC(SYSDATE) + 1);');
  ROLLBACK;

  ------------------------------------------------ 이력
  p1 := new_patient; pkg_patient.change_phone(p1, '010-0000-1111');
  SELECT MAX(old_value || '>' || new_value || '>' || changed_by), COUNT(*) INTO t, n FROM change_log WHERE table_name = 'PATIENT' AND row_key = p1;
  check_that('FR-14', '전화번호를 바꾸면 전후 값과 바꾼 사람이 남는다', n = 1 AND t = '010-0000-0000>010-0000-1111>tester', t);
  pkg_patient.change_phone(p1, '010-0000-1111');
  SELECT COUNT(*) INTO n FROM change_log WHERE row_key = p1 AND table_name = 'PATIENT';
  check_that('FR-14', '같은 값으로 바꾸면 이력을 남기지 않는다', n = 1);
  pkg_patient.change_phone(p1, NULL);
  SELECT COUNT(*) INTO n FROM change_log WHERE row_key = p1 AND table_name = 'PATIENT' AND new_value IS NULL;
  check_that('FR-14', '전화번호를 비워도 이력이 남는다', n = 1);
  b1 := pkg_bill.create_bill(done_visit(p1));
  UPDATE bill SET covered_amt = covered_amt + 1000, insurer_amt = insurer_amt + 1000 WHERE bill_id = b1;
  SELECT COUNT(*) INTO n FROM change_log WHERE table_name = 'BILL' AND row_key = b1;
  check_that('FR-14', '청구 금액을 직접 고치면 바뀐 열마다 이력이 남는다', n = 2, n);
  expect_error('FR-14', '형식이 다른 전화번호는 거부한다', -20007, 'pkg_patient.change_phone(' || p1 || ', ''1234'');');
  ROLLBACK;

  ------------------------------------------------ 가리기
  p1 := new_patient('시험환자');
  SELECT patient_name || '/' || phone || '/' || birth_year INTO t FROM v_patient_masked WHERE patient_id = p1;
  check_that('NFR-05', '조회 뷰는 이름과 전화번호를 가린다', t = '시***/***-****-0000/1990', t);
  SELECT COUNT(*) INTO n FROM user_tab_columns WHERE REGEXP_LIKE(column_name, 'JUMIN|RRN|SSN|RESIDENT');
  check_that('NFR-06', '주민등록번호 열이 없다', n = 0);
  ROLLBACK;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('전체 ' || (g_pass + g_fail) || '건, 통과 ' || g_pass || '건, 실패 ' || g_fail || '건');
  IF g_fail > 0 THEN RAISE_APPLICATION_ERROR(-20099, '실패한 시험이 있습니다.'); END IF;
END;
/
EXIT

-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 진료비 계산, 수납, 환불. 커밋은 부르는 쪽에서 한다.
CREATE OR REPLACE PACKAGE pkg_bill AS
  -- 급여 합계에서 환자가 낼 금액. 100원 미만은 버리고, 자비는 전액을 낸다
  FUNCTION calc_copay(p_covered_amt NUMBER, p_copay_type VARCHAR2, p_rate_pct NUMBER) RETURN NUMBER DETERMINISTIC;

  FUNCTION create_bill(p_visit_id NUMBER) RETURN NUMBER;
  FUNCTION pay(p_bill_id NUMBER, p_amount NUMBER, p_method VARCHAR2, p_pay_date DATE DEFAULT TRUNC(SYSDATE)) RETURN NUMBER;
  FUNCTION refund(p_payment_id NUMBER, p_amount NUMBER, p_pay_date DATE DEFAULT TRUNC(SYSDATE)) RETURN NUMBER;
END pkg_bill;
/
CREATE OR REPLACE PACKAGE BODY pkg_bill AS

  FUNCTION calc_copay(p_covered_amt NUMBER, p_copay_type VARCHAR2, p_rate_pct NUMBER) RETURN NUMBER DETERMINISTIC IS
  BEGIN
    IF p_copay_type = 'SELF' THEN
      RETURN p_covered_amt;
    END IF;
    RETURN TRUNC(p_covered_amt * p_rate_pct / 100, -2);
  END calc_copay;

  PROCEDURE check_money(p_amount NUMBER, p_pay_date DATE) IS
  BEGIN
    IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> TRUNC(p_amount) THEN
      pkg_common.fail(pkg_common.c_bad_amount, '금액은 1원 이상의 정수로 적으세요.');
    END IF;
    IF p_pay_date IS NULL OR p_pay_date <> TRUNC(p_pay_date) OR p_pay_date > SYSDATE THEN
      pkg_common.fail(pkg_common.c_bad_input, '처리일은 오늘이나 지난 날짜로 적으세요.');
    END IF;
  END check_money;

  FUNCTION create_bill(p_visit_id NUMBER) RETURN NUMBER IS
    l_visit      visit%ROWTYPE;
    l_rate       copay_rate.rate_pct%TYPE;
    l_covered    bill.covered_amt%TYPE;
    l_uncovered  bill.uncovered_amt%TYPE;
    l_no_price   PLS_INTEGER;
    l_copay      bill.copay_amt%TYPE;
    l_bill_id    bill.bill_id%TYPE;
  BEGIN
    SAVEPOINT sp_create_bill;
    BEGIN
      SELECT * INTO l_visit FROM visit WHERE visit_id = p_visit_id FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '방문을 찾을 수 없습니다.');
    END;
    IF l_visit.status <> 'C' THEN
      pkg_common.fail(pkg_common.c_bad_state, '진료가 끝난 방문만 계산할 수 있습니다.');
    END IF;

    BEGIN
      SELECT rate_pct INTO l_rate FROM copay_rate
      WHERE  copay_type = l_visit.copay_type AND l_visit.visit_date BETWEEN valid_from AND valid_to;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '진료일에 적용할 본인부담률이 없습니다.');
    END;

    -- 오늘 단가가 아니라 진료일의 단가로 계산한다. 약은 원외 처방이라 뺀다
    SELECT NVL(SUM(CASE i.covered_yn WHEN 'Y' THEN o.qty * p.unit_price END), 0),
           NVL(SUM(CASE i.covered_yn WHEN 'N' THEN o.qty * p.unit_price END), 0),
           COUNT(CASE WHEN p.item_code IS NULL THEN 1 END)
    INTO   l_covered, l_uncovered, l_no_price
    FROM   visit_order o
    JOIN   service_item i ON i.item_code = o.item_code AND i.item_type <> 'DRUG'
    LEFT   JOIN service_price p ON p.item_code = o.item_code
                               AND l_visit.visit_date BETWEEN p.valid_from AND p.valid_to
    WHERE  o.visit_id = p_visit_id;

    IF l_no_price > 0 THEN
      pkg_common.fail(pkg_common.c_not_found, '진료일에 적용할 단가가 없는 항목이 있습니다.');
    END IF;

    l_copay := calc_copay(l_covered, l_visit.copay_type, l_rate);

    INSERT INTO bill (visit_id, bill_date, covered_amt, uncovered_amt, copay_amt, insurer_amt, patient_amt)
    VALUES (p_visit_id, l_visit.visit_date, l_covered, l_uncovered, l_copay, l_covered - l_copay, l_copay + l_uncovered)
    RETURNING bill_id INTO l_bill_id;

    INSERT INTO bill_item (bill_id, line_no, item_code, covered_yn, qty, unit_price, amount)
    SELECT l_bill_id, ROW_NUMBER() OVER (ORDER BY o.line_no), o.item_code, i.covered_yn, o.qty, p.unit_price, o.qty * p.unit_price
    FROM   visit_order o
    JOIN   service_item i ON i.item_code = o.item_code AND i.item_type <> 'DRUG'
    JOIN   service_price p ON p.item_code = o.item_code
                          AND l_visit.visit_date BETWEEN p.valid_from AND p.valid_to
    WHERE  o.visit_id = p_visit_id;

    RETURN l_bill_id;
  EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
      ROLLBACK TO sp_create_bill;
      pkg_common.fail(pkg_common.c_duplicate, '이미 계산한 방문입니다.');
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_bill.create_bill');
      ROLLBACK TO sp_create_bill;
      RAISE;
  END create_bill;

  FUNCTION pay(p_bill_id NUMBER, p_amount NUMBER, p_method VARCHAR2, p_pay_date DATE DEFAULT TRUNC(SYSDATE)) RETURN NUMBER IS
    l_unpaid     bill.unpaid_amt%TYPE;
    l_payment_id payment.payment_id%TYPE;
  BEGIN
    SAVEPOINT sp_pay;
    check_money(p_amount, p_pay_date);
    IF p_method IS NULL OR p_method NOT IN ('CARD', 'CASH') THEN
      pkg_common.fail(pkg_common.c_bad_input, '수납 방법은 CARD나 CASH로 적으세요.');
    END IF;

    BEGIN
      SELECT patient_amt - paid_amt INTO l_unpaid FROM bill WHERE bill_id = p_bill_id FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '청구를 찾을 수 없습니다.');
    END;
    IF p_amount > l_unpaid THEN
      pkg_common.fail(pkg_common.c_bad_amount, '남은 금액 ' || l_unpaid || '원보다 많이 받을 수 없습니다.');
    END IF;

    INSERT INTO payment (bill_id, pay_date, pay_type, method, amount, created_by)
    VALUES (p_bill_id, p_pay_date, 'P', p_method, p_amount, pkg_common.actor)
    RETURNING payment_id INTO l_payment_id;
    UPDATE bill SET paid_amt = paid_amt + p_amount WHERE bill_id = p_bill_id;
    RETURN l_payment_id;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_bill.pay');
      ROLLBACK TO sp_pay;
      RAISE;
  END pay;

  FUNCTION refund(p_payment_id NUMBER, p_amount NUMBER, p_pay_date DATE DEFAULT TRUNC(SYSDATE)) RETURN NUMBER IS
    l_orig       payment%ROWTYPE;
    l_refunded   payment.amount%TYPE;
    l_payment_id payment.payment_id%TYPE;
    l_bill_id    bill.bill_id%TYPE;
  BEGIN
    SAVEPOINT sp_refund;
    check_money(p_amount, p_pay_date);
    BEGIN
      SELECT * INTO l_orig FROM payment WHERE payment_id = p_payment_id AND pay_type = 'P';
    EXCEPTION
      WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '환불할 수납을 찾을 수 없습니다.');
    END;
    IF p_pay_date < l_orig.pay_date THEN
      pkg_common.fail(pkg_common.c_bad_input, '환불일은 수납일보다 빠를 수 없습니다.');
    END IF;

    -- 청구 행을 잠근 뒤에 환불액을 더해야 동시에 두 번 환불되지 않는다
    SELECT bill_id INTO l_bill_id FROM bill WHERE bill_id = l_orig.bill_id FOR UPDATE;
    SELECT NVL(SUM(amount), 0) INTO l_refunded
    FROM   payment
    WHERE  bill_id = l_orig.bill_id AND orig_payment_id = p_payment_id;
    IF p_amount > l_orig.amount - l_refunded THEN
      pkg_common.fail(pkg_common.c_bad_amount, '환불할 수 있는 금액은 ' || (l_orig.amount - l_refunded) || '원입니다.');
    END IF;

    INSERT INTO payment (bill_id, pay_date, pay_type, method, amount, orig_payment_id, created_by)
    VALUES (l_orig.bill_id, p_pay_date, 'R', l_orig.method, p_amount, p_payment_id, pkg_common.actor)
    RETURNING payment_id INTO l_payment_id;
    UPDATE bill SET paid_amt = paid_amt - p_amount WHERE bill_id = l_orig.bill_id;
    RETURN l_payment_id;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_bill.refund');
      ROLLBACK TO sp_refund;
      RAISE;
  END refund;

END pkg_bill;
/

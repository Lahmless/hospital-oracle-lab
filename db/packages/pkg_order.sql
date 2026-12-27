-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 처방 입력과 확정. 확정하면 방문이 완료되고 처방을 더는 고칠 수 없다.
CREATE OR REPLACE PACKAGE pkg_order AS
  FUNCTION  add_item(p_visit_id NUMBER, p_item_code VARCHAR2, p_qty NUMBER DEFAULT 1) RETURN NUMBER;
  PROCEDURE remove_item(p_visit_id NUMBER, p_line_no NUMBER);
  PROCEDURE confirm(p_visit_id NUMBER);
END pkg_order;
/
CREATE OR REPLACE PACKAGE BODY pkg_order AS

  c_first_visit CONSTANT service_item.item_code%TYPE := 'C001';
  c_next_visit  CONSTANT service_item.item_code%TYPE := 'C002';

  -- 접수된 방문인지 확인하고 잠근다
  FUNCTION lock_open_visit(p_visit_id NUMBER) RETURN visit%ROWTYPE IS
    l_visit visit%ROWTYPE;
  BEGIN
    SELECT * INTO l_visit FROM visit WHERE visit_id = p_visit_id FOR UPDATE;
    IF l_visit.status <> 'A' THEN
      pkg_common.fail(pkg_common.c_bad_state, '접수 상태인 방문만 처방할 수 있습니다.');
    END IF;
    RETURN l_visit;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN pkg_common.fail(pkg_common.c_not_found, '방문을 찾을 수 없습니다.');
  END lock_open_visit;

  FUNCTION next_line(p_visit_id NUMBER) RETURN NUMBER IS
    l_line visit_order.line_no%TYPE;
  BEGIN
    SELECT NVL(MAX(line_no), 0) + 1 INTO l_line FROM visit_order WHERE visit_id = p_visit_id;
    RETURN l_line;
  END next_line;

  FUNCTION add_item(p_visit_id NUMBER, p_item_code VARCHAR2, p_qty NUMBER DEFAULT 1) RETURN NUMBER IS
    l_visit visit%ROWTYPE;
    l_line  visit_order.line_no%TYPE;
    l_found PLS_INTEGER;
  BEGIN
    l_visit := lock_open_visit(p_visit_id);

    IF p_qty IS NULL OR p_qty < 1 OR p_qty <> TRUNC(p_qty) OR p_qty > 999 THEN
      pkg_common.fail(pkg_common.c_bad_input, '수량은 1에서 999 사이의 정수로 적으세요.');
    END IF;
    -- 진찰료는 확정할 때 자동으로 들어가므로 직접 넣지 못하게 한다
    SELECT COUNT(*) INTO l_found FROM service_item
    WHERE  item_code = p_item_code AND use_yn = 'Y' AND item_type <> 'CONSULT';
    IF l_found = 0 THEN
      pkg_common.fail(pkg_common.c_bad_input, '처방할 수 없는 항목입니다: ' || p_item_code);
    END IF;

    l_line := next_line(p_visit_id);
    INSERT INTO visit_order (visit_id, line_no, item_code, qty) VALUES (p_visit_id, l_line, p_item_code, p_qty);
    RETURN l_line;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_order.add_item'); RAISE;
  END add_item;

  PROCEDURE remove_item(p_visit_id NUMBER, p_line_no NUMBER) IS
    l_visit visit%ROWTYPE;
  BEGIN
    l_visit := lock_open_visit(p_visit_id);
    DELETE FROM visit_order WHERE visit_id = p_visit_id AND line_no = p_line_no;
    IF SQL%ROWCOUNT = 0 THEN
      pkg_common.fail(pkg_common.c_not_found, '처방 항목을 찾을 수 없습니다.');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN pkg_common.log_error('pkg_order.remove_item'); RAISE;
  END remove_item;

  PROCEDURE confirm(p_visit_id NUMBER) IS
    l_visit visit%ROWTYPE;
    l_past  PLS_INTEGER;
    l_line  visit_order.line_no%TYPE;
  BEGIN
    SAVEPOINT sp_confirm;
    l_visit := lock_open_visit(p_visit_id);

    -- 같은 진료과에서 이 진료일까지 완료한 방문이 있으면 재진
    SELECT COUNT(*) INTO l_past
    FROM   visit
    WHERE  patient_id = l_visit.patient_id
    AND    dept_code  = l_visit.dept_code
    AND    status     = 'C'
    AND    visit_date <= l_visit.visit_date
    AND    ROWNUM     = 1;

    l_line := next_line(p_visit_id);
    INSERT INTO visit_order (visit_id, line_no, item_code, qty)
    VALUES (p_visit_id, l_line, CASE l_past WHEN 0 THEN c_first_visit ELSE c_next_visit END, 1);

    UPDATE visit SET status = 'C' WHERE visit_id = p_visit_id;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_common.log_error('pkg_order.confirm');
      ROLLBACK TO sp_confirm;
      RAISE;
  END confirm;

END pkg_order;
/

-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 테이블 정의. HOSP 계정으로 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF

CREATE SEQUENCE seq_patient CACHE 100;
CREATE SEQUENCE seq_slot    CACHE 1000;
CREATE SEQUENCE seq_visit   CACHE 1000;
CREATE SEQUENCE seq_bill    CACHE 1000;
CREATE SEQUENCE seq_payment CACHE 1000;
CREATE SEQUENCE seq_log     CACHE 1000;

---------------------------------------------------------------- 기준 정보
CREATE TABLE dept (
  dept_code  VARCHAR2(4)        CONSTRAINT pk_dept PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  dept_name  VARCHAR2(50 CHAR)  NOT NULL,
  use_yn     CHAR(1) DEFAULT 'Y' NOT NULL CONSTRAINT ck_dept_use CHECK (use_yn IN ('Y','N'))
);

CREATE TABLE doctor (
  doctor_id    NUMBER(6)         CONSTRAINT pk_doctor PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  doctor_name  VARCHAR2(50 CHAR) NOT NULL,
  dept_code    VARCHAR2(4)       NOT NULL CONSTRAINT fk_doctor_dept REFERENCES dept,
  use_yn       CHAR(1) DEFAULT 'Y' NOT NULL CONSTRAINT ck_doctor_use CHECK (use_yn IN ('Y','N'))
);

CREATE TABLE service_item (
  item_code   VARCHAR2(8)        CONSTRAINT pk_service_item PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  item_name   VARCHAR2(100 CHAR) NOT NULL,
  item_type   VARCHAR2(7)        NOT NULL CONSTRAINT ck_item_type CHECK (item_type IN ('CONSULT','TEST','PROC','DRUG')),
  covered_yn  CHAR(1)            NOT NULL CONSTRAINT ck_item_covered CHECK (covered_yn IN ('Y','N')),
  use_yn      CHAR(1) DEFAULT 'Y' NOT NULL CONSTRAINT ck_item_use CHECK (use_yn IN ('Y','N'))
);

CREATE TABLE service_price (
  item_code   VARCHAR2(8) NOT NULL CONSTRAINT fk_price_item REFERENCES service_item,
  valid_from  DATE        NOT NULL,
  valid_to    DATE DEFAULT DATE '9999-12-31' NOT NULL,
  unit_price  NUMBER(9)   NOT NULL CONSTRAINT ck_price_amt CHECK (unit_price >= 0),
  CONSTRAINT pk_service_price PRIMARY KEY (item_code, valid_from) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT ck_price_period CHECK (valid_from <= valid_to
             AND valid_from = TRUNC(valid_from) AND valid_to = TRUNC(valid_to))
);

CREATE TABLE copay_rate (
  copay_type  VARCHAR2(8)  NOT NULL CONSTRAINT ck_rate_type CHECK (copay_type IN ('GENERAL','PREGNANT','INFANT','SELF')),
  valid_from  DATE         NOT NULL,
  valid_to    DATE DEFAULT DATE '9999-12-31' NOT NULL,
  rate_pct    NUMBER(5,2)  NOT NULL CONSTRAINT ck_rate_pct CHECK (rate_pct BETWEEN 0 AND 100),
  CONSTRAINT pk_copay_rate PRIMARY KEY (copay_type, valid_from) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT ck_rate_period CHECK (valid_from <= valid_to
             AND valid_from = TRUNC(valid_from) AND valid_to = TRUNC(valid_to))
);

---------------------------------------------------------------- 환자와 진료
CREATE TABLE patient (
  patient_id    NUMBER(10) DEFAULT seq_patient.NEXTVAL CONSTRAINT pk_patient PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  patient_no    VARCHAR2(10)      NOT NULL CONSTRAINT uk_patient_no UNIQUE USING INDEX TABLESPACE hosp_idx,
  patient_name  VARCHAR2(50 CHAR) NOT NULL,
  birth_date    DATE              NOT NULL,
  sex           CHAR(1)           NOT NULL CONSTRAINT ck_patient_sex CHECK (sex IN ('M','F')),
  phone         VARCHAR2(13)
);

CREATE TABLE clinic_slot (
  slot_id     NUMBER(12) DEFAULT seq_slot.NEXTVAL CONSTRAINT pk_clinic_slot PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  doctor_id   NUMBER(6)  NOT NULL CONSTRAINT fk_slot_doctor REFERENCES doctor,
  slot_start  DATE       NOT NULL,
  capacity    NUMBER(3)  NOT NULL,
  booked_cnt  NUMBER(3) DEFAULT 0 NOT NULL,
  CONSTRAINT uk_slot_time UNIQUE (doctor_id, slot_start) USING INDEX TABLESPACE hosp_idx,
  -- 프로그램이 틀려도 정원을 넘지 못하게 하는 마지막 안전장치
  CONSTRAINT ck_slot_booked CHECK (booked_cnt BETWEEN 0 AND capacity)
);

-- 파티션은 처음에 8MB씩 잡힌다. 한 달 데이터가 그보다 작으면 빈 블록까지 읽게 되므로 1MB로 줄인다
CREATE TABLE visit (
  visit_id    NUMBER(12) DEFAULT seq_visit.NEXTVAL NOT NULL,
  visit_date  DATE        NOT NULL,
  patient_id  NUMBER(10)  NOT NULL CONSTRAINT fk_visit_patient REFERENCES patient,
  slot_id     NUMBER(12)  NOT NULL CONSTRAINT fk_visit_slot REFERENCES clinic_slot,
  dept_code   VARCHAR2(4) NOT NULL CONSTRAINT fk_visit_dept REFERENCES dept,
  copay_type  VARCHAR2(8) NOT NULL CONSTRAINT ck_visit_copay CHECK (copay_type IN ('GENERAL','PREGNANT','INFANT','SELF')),
  status      CHAR(1) DEFAULT 'R' NOT NULL CONSTRAINT ck_visit_status CHECK (status IN ('R','A','C','X')),
  created_at  DATE DEFAULT SYSDATE NOT NULL,
  CONSTRAINT pk_visit PRIMARY KEY (visit_id) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT ck_visit_date CHECK (visit_date = TRUNC(visit_date))
)
STORAGE (INITIAL 1M)
PARTITION BY RANGE (visit_date) INTERVAL (NUMTOYMINTERVAL(1,'MONTH'))
( PARTITION p_before_2024 VALUES LESS THAN (DATE '2024-01-01') );

-- 처방 항목. 방문과 같은 달 파티션에 함께 저장된다
CREATE TABLE visit_order (
  visit_id   NUMBER(12)  NOT NULL,
  line_no    NUMBER(3)   NOT NULL,
  item_code  VARCHAR2(8) NOT NULL CONSTRAINT fk_order_item REFERENCES service_item,
  qty        NUMBER(5)   NOT NULL CONSTRAINT ck_order_qty CHECK (qty > 0),
  CONSTRAINT pk_visit_order PRIMARY KEY (visit_id, line_no) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT fk_order_visit FOREIGN KEY (visit_id) REFERENCES visit
)
STORAGE (INITIAL 1M)
PARTITION BY REFERENCE (fk_order_visit);

---------------------------------------------------------------- 청구와 수납
CREATE TABLE bill (
  bill_id        NUMBER(12) DEFAULT seq_bill.NEXTVAL NOT NULL,
  visit_id       NUMBER(12) NOT NULL CONSTRAINT fk_bill_visit REFERENCES visit,
  bill_date      DATE       NOT NULL,
  covered_amt    NUMBER(11) NOT NULL,
  uncovered_amt  NUMBER(11) NOT NULL,
  copay_amt      NUMBER(11) NOT NULL,
  insurer_amt    NUMBER(11) NOT NULL,
  patient_amt    NUMBER(11) NOT NULL,
  paid_amt       NUMBER(11) DEFAULT 0 NOT NULL,
  unpaid_amt     NUMBER(11) GENERATED ALWAYS AS (patient_amt - paid_amt) VIRTUAL,
  CONSTRAINT pk_bill PRIMARY KEY (bill_id) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT uk_bill_visit UNIQUE (visit_id) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT ck_bill_date CHECK (bill_date = TRUNC(bill_date)),
  CONSTRAINT ck_bill_split CHECK (covered_amt = copay_amt + insurer_amt AND patient_amt = copay_amt + uncovered_amt),
  CONSTRAINT ck_bill_sign CHECK (covered_amt >= 0 AND uncovered_amt >= 0 AND copay_amt >= 0 AND insurer_amt >= 0),
  CONSTRAINT ck_bill_paid CHECK (paid_amt BETWEEN 0 AND patient_amt)
)
STORAGE (INITIAL 1M)
PARTITION BY RANGE (bill_date) INTERVAL (NUMTOYMINTERVAL(1,'MONTH'))
( PARTITION p_before_2024 VALUES LESS THAN (DATE '2024-01-01') );

CREATE TABLE bill_item (
  bill_id     NUMBER(12)  NOT NULL,
  line_no     NUMBER(3)   NOT NULL,
  item_code   VARCHAR2(8) NOT NULL CONSTRAINT fk_billitem_item REFERENCES service_item,
  covered_yn  CHAR(1)     NOT NULL CONSTRAINT ck_billitem_covered CHECK (covered_yn IN ('Y','N')),
  qty         NUMBER(5)   NOT NULL,
  unit_price  NUMBER(9)   NOT NULL,
  amount      NUMBER(11)  NOT NULL,
  CONSTRAINT pk_bill_item PRIMARY KEY (bill_id, line_no) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT fk_billitem_bill FOREIGN KEY (bill_id) REFERENCES bill,
  CONSTRAINT ck_billitem_amt CHECK (amount = qty * unit_price)
)
STORAGE (INITIAL 1M)
PARTITION BY REFERENCE (fk_billitem_bill);

-- 돈의 기록은 고치지 않고 쌓는다. 환불은 원래 수납을 가리키는 새 행이다
CREATE TABLE payment (
  payment_id       NUMBER(12) DEFAULT seq_payment.NEXTVAL NOT NULL,
  bill_id          NUMBER(12) NOT NULL CONSTRAINT fk_payment_bill REFERENCES bill,
  pay_date         DATE       NOT NULL,
  pay_type         CHAR(1)    NOT NULL CONSTRAINT ck_payment_type CHECK (pay_type IN ('P','R')),
  method           VARCHAR2(4) NOT NULL CONSTRAINT ck_payment_method CHECK (method IN ('CARD','CASH')),
  amount           NUMBER(11) NOT NULL CONSTRAINT ck_payment_amt CHECK (amount > 0),
  orig_payment_id  NUMBER(12),
  created_by       VARCHAR2(64 CHAR) NOT NULL,
  created_at       DATE DEFAULT SYSDATE NOT NULL,
  CONSTRAINT pk_payment PRIMARY KEY (payment_id) USING INDEX TABLESPACE hosp_idx,
  CONSTRAINT fk_payment_orig FOREIGN KEY (orig_payment_id) REFERENCES payment,
  CONSTRAINT ck_payment_date CHECK (pay_date = TRUNC(pay_date)),
  CONSTRAINT ck_payment_orig CHECK ((pay_type = 'P' AND orig_payment_id IS NULL) OR (pay_type = 'R' AND orig_payment_id IS NOT NULL))
)
STORAGE (INITIAL 1M)
PARTITION BY RANGE (pay_date) INTERVAL (NUMTOYMINTERVAL(1,'MONTH'))
( PARTITION p_before_2024 VALUES LESS THAN (DATE '2024-01-01') );

CREATE TABLE daily_close (
  close_date     DATE       CONSTRAINT pk_daily_close PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  status         CHAR(1)    NOT NULL CONSTRAINT ck_close_status CHECK (status IN ('C','O')),
  run_no         NUMBER(3)  NOT NULL,
  pay_amt        NUMBER(13) NOT NULL,
  refund_amt     NUMBER(13) NOT NULL,
  net_amt        NUMBER(13) GENERATED ALWAYS AS (pay_amt - refund_amt) VIRTUAL,
  closed_by      VARCHAR2(64 CHAR) NOT NULL,
  closed_at      DATE       NOT NULL,
  reopen_reason  VARCHAR2(200 CHAR)
);

CREATE TABLE daily_close_dept (
  close_date  DATE        NOT NULL CONSTRAINT fk_closedept_close REFERENCES daily_close,
  dept_code   VARCHAR2(4) NOT NULL CONSTRAINT fk_closedept_dept REFERENCES dept,
  pay_amt     NUMBER(13)  NOT NULL,
  refund_amt  NUMBER(13)  NOT NULL,
  CONSTRAINT pk_daily_close_dept PRIMARY KEY (close_date, dept_code) USING INDEX TABLESPACE hosp_idx
);

---------------------------------------------------------------- 이력
CREATE TABLE change_log (
  log_id       NUMBER(14) DEFAULT seq_log.NEXTVAL CONSTRAINT pk_change_log PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  table_name   VARCHAR2(30)       NOT NULL,
  row_key      NUMBER(12)         NOT NULL,
  column_name  VARCHAR2(30)       NOT NULL,
  old_value    VARCHAR2(200 CHAR),
  new_value    VARCHAR2(200 CHAR),
  changed_by   VARCHAR2(64 CHAR)  NOT NULL,
  changed_at   DATE DEFAULT SYSDATE NOT NULL
);

CREATE TABLE error_log (
  log_id        NUMBER(14) DEFAULT seq_log.NEXTVAL CONSTRAINT pk_error_log PRIMARY KEY USING INDEX TABLESPACE hosp_idx,
  program_name  VARCHAR2(60)        NOT NULL,
  error_code    NUMBER(6)           NOT NULL,
  error_msg     VARCHAR2(1000 CHAR) NOT NULL,
  logged_by     VARCHAR2(64 CHAR)   NOT NULL,
  logged_at     DATE DEFAULT SYSDATE NOT NULL
);
EXIT

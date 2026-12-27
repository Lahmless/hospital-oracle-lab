-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 진료과, 의사, 진료 항목, 단가, 본인부담률. 이름과 단가는 모두 가상이다.
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET FEEDBACK OFF DEFINE OFF

INSERT INTO dept (dept_code, dept_name)
SELECT 'IM', '내과'       FROM dual UNION ALL
SELECT 'GS', '외과'       FROM dual UNION ALL
SELECT 'OS', '정형외과'   FROM dual UNION ALL
SELECT 'PD', '소아청소년과' FROM dual UNION ALL
SELECT 'OG', '산부인과'   FROM dual UNION ALL
SELECT 'DM', '피부과'     FROM dual UNION ALL
SELECT 'EN', '이비인후과' FROM dual UNION ALL
SELECT 'NR', '신경과'     FROM dual;

-- 진료과마다 의사 5명, 모두 40명
INSERT INTO doctor (doctor_id, doctor_name, dept_code)
SELECT d.rn * 100 + n.no, '가상의사' || TO_CHAR((d.rn - 1) * 5 + n.no, 'FM00'), d.dept_code
FROM   (SELECT dept_code, ROW_NUMBER() OVER (ORDER BY dept_code) rn FROM dept) d
CROSS  JOIN (SELECT LEVEL no FROM dual CONNECT BY LEVEL <= 5) n;

INSERT INTO service_item (item_code, item_name, item_type, covered_yn)
SELECT 'C001', '초진 진찰료',        'CONSULT', 'Y' FROM dual UNION ALL
SELECT 'C002', '재진 진찰료',        'CONSULT', 'Y' FROM dual UNION ALL
SELECT 'T001', '일반 혈액 검사',     'TEST',    'Y' FROM dual UNION ALL
SELECT 'T002', '간 기능 검사',       'TEST',    'Y' FROM dual UNION ALL
SELECT 'T003', '소변 검사',          'TEST',    'Y' FROM dual UNION ALL
SELECT 'T004', '흉부 엑스선 검사',   'TEST',    'Y' FROM dual UNION ALL
SELECT 'T005', '심전도 검사',        'TEST',    'Y' FROM dual UNION ALL
SELECT 'T006', '복부 초음파 검사',   'TEST',    'N' FROM dual UNION ALL
SELECT 'P001', '상처 소독',          'PROC',    'Y' FROM dual UNION ALL
SELECT 'P002', '근육 주사',          'PROC',    'Y' FROM dual UNION ALL
SELECT 'P003', '물리 치료',          'PROC',    'Y' FROM dual UNION ALL
SELECT 'P004', '영양 수액',          'PROC',    'N' FROM dual UNION ALL
SELECT 'D001', '해열 진통제',        'DRUG',    'Y' FROM dual UNION ALL
SELECT 'D002', '항생제',             'DRUG',    'Y' FROM dual UNION ALL
SELECT 'D003', '소화제',             'DRUG',    'Y' FROM dual UNION ALL
SELECT 'D004', '혈압약',             'DRUG',    'Y' FROM dual;

-- 해마다 1월 1일에 단가가 바뀐다. 2024년 기준에서 해마다 약 2% 올리고 10원 단위로 맞춘다
INSERT INTO service_price (item_code, valid_from, valid_to, unit_price)
SELECT b.item_code,
       ADD_MONTHS(DATE '2024-01-01', 12 * y.n),
       CASE y.n WHEN 2 THEN DATE '9999-12-31' ELSE ADD_MONTHS(DATE '2024-01-01', 12 * (y.n + 1)) - 1 END,
       ROUND(b.price * POWER(1.02, y.n), -1)
FROM  (SELECT 'C001' item_code, 18000 price FROM dual UNION ALL
       SELECT 'C002', 13000 FROM dual UNION ALL
       SELECT 'T001',  9500 FROM dual UNION ALL
       SELECT 'T002', 12400 FROM dual UNION ALL
       SELECT 'T003',  4300 FROM dual UNION ALL
       SELECT 'T004', 11200 FROM dual UNION ALL
       SELECT 'T005',  8700 FROM dual UNION ALL
       SELECT 'T006', 90000 FROM dual UNION ALL
       SELECT 'P001',  7600 FROM dual UNION ALL
       SELECT 'P002',  5200 FROM dual UNION ALL
       SELECT 'P003', 10800 FROM dual UNION ALL
       SELECT 'P004', 50000 FROM dual) b
CROSS JOIN (SELECT LEVEL - 1 n FROM dual CONNECT BY LEVEL <= 3) y;

-- 국민건강보험법 시행령 별표 2, 종합병원·동 지역 외래. 시연을 위해 전체 기간에 같은 값을 쓴다
INSERT INTO copay_rate (copay_type, valid_from, rate_pct)
SELECT 'GENERAL',  DATE '2024-01-01',  50 FROM dual UNION ALL
SELECT 'PREGNANT', DATE '2024-01-01',  30 FROM dual UNION ALL
SELECT 'INFANT',   DATE '2024-01-01',  15 FROM dual UNION ALL
SELECT 'SELF',     DATE '2024-01-01', 100 FROM dual;

COMMIT;
EXIT

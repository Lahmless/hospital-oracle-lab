-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 매일 아침 점검. SYS 권한으로 CDB에서 실행한다. 조회만 한다.
SET FEEDBACK OFF PAGESIZE 100 LINESIZE 160 TRIMSPOOL ON
COLUMN item FORMAT A34
COLUMN value FORMAT A60
COLUMN tablespace_name FORMAT A20
COLUMN job_name FORMAT A24
COLUMN status FORMAT A12
COLUMN message FORMAT A80
COLUMN waiter FORMAT A20
COLUMN blocker FORMAT A20
COLUMN event FORMAT A32

PROMPT [1] 백업과 복구 영역
SELECT '마지막으로 성공한 백업' item, NVL(TO_CHAR(MAX(end_time), 'YYYY-MM-DD HH24:MI'), '없음') value
FROM   v$rman_backup_job_details WHERE status = 'COMPLETED'
UNION ALL
SELECT '복구 영역 사용률', ROUND(space_used / space_limit * 100, 1) || '% (' || ROUND(space_used / 1073741824, 1) || 'GB / ' || ROUND(space_limit / 1073741824) || 'GB)'
FROM   v$recovery_file_dest;

ALTER SESSION SET CONTAINER = FREEPDB1;

PROMPT
PROMPT [2] 저장 공간 (무료판 한도는 사용자 데이터 12GB)
SELECT m.tablespace_name, ROUND(m.used_space * t.block_size / 1048576) used_mb,
       ROUND(m.tablespace_size * t.block_size / 1048576) max_mb, ROUND(m.used_percent, 1) used_pct
FROM   dba_tablespace_usage_metrics m JOIN dba_tablespaces t ON t.tablespace_name = m.tablespace_name
WHERE  t.contents = 'PERMANENT' ORDER BY m.tablespace_name;

PROMPT
PROMPT [3] 다른 접속을 기다리게 하는 접속
SELECT w.sid || ',' || w.serial# || ' ' || w.username waiter, b.sid || ',' || b.serial# || ' ' || b.username blocker,
       w.event, w.seconds_in_wait sec
FROM   v$session w JOIN v$session b ON b.sid = w.blocking_session ORDER BY w.seconds_in_wait DESC;

PROMPT
PROMPT [4] 최근 7일 작업 실행
SELECT job_name, status, COUNT(*) cnt, TO_CHAR(MAX(actual_start_date), 'MM-DD HH24:MI') last_run
FROM   dba_scheduler_job_run_details WHERE owner = 'HOSP' AND actual_start_date > SYSTIMESTAMP - 7 GROUP BY job_name, status;

PROMPT
PROMPT [5] 최근 24시간 오류 기록
SELECT TO_CHAR(logged_at, 'MM-DD HH24:MI') at, program_name || ' ' || SUBSTR(REPLACE(error_msg, CHR(10), ' '), 1, 60) message
FROM   hosp.error_log WHERE logged_at > SYSDATE - 1 ORDER BY log_id DESC FETCH FIRST 10 ROWS ONLY;

PROMPT
PROMPT [6] 깨진 객체와 꺼진 트리거 (0이어야 정상)
SELECT '사용할 수 없는 객체' item, TO_CHAR(COUNT(*)) value FROM dba_objects WHERE owner = 'HOSP' AND status <> 'VALID'
UNION ALL SELECT '사용할 수 없는 인덱스', TO_CHAR(COUNT(*)) FROM dba_indexes WHERE owner = 'HOSP' AND status = 'UNUSABLE'
UNION ALL SELECT '꺼진 트리거', TO_CHAR(COUNT(*)) FROM dba_triggers WHERE owner = 'HOSP' AND status <> 'ENABLED'
UNION ALL SELECT '꺼진 제약', TO_CHAR(COUNT(*)) FROM dba_constraints WHERE owner = 'HOSP' AND status <> 'ENABLED';

PROMPT
PROMPT [7] 최근 7일 중 수납은 있는데 마감하지 않은 날
SELECT TO_CHAR(p.pay_date, 'YYYY-MM-DD') pay_day, COUNT(*) cnt
FROM   hosp.payment p LEFT JOIN hosp.daily_close c ON c.close_date = p.pay_date AND c.status = 'C'
WHERE  p.pay_date >= TRUNC(SYSDATE) - 7 AND p.pay_date < TRUNC(SYSDATE) AND c.close_date IS NULL GROUP BY p.pay_date ORDER BY p.pay_date;
EXIT

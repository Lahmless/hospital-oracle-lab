-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 야간 마감 작업. 매일 00:30에 어제를 마감한다. HOSP 계정으로 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF
BEGIN
  DBMS_SCHEDULER.CREATE_JOB(
    job_name        => 'JOB_NIGHTLY_CLOSE',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'PKG_CLOSE.RUN_NIGHTLY',
    start_date      => TO_TIMESTAMP_TZ('2026-01-01 00:30:00 Asia/Seoul', 'YYYY-MM-DD HH24:MI:SS TZR'),
    repeat_interval => 'FREQ=DAILY; BYHOUR=0; BYMINUTE=30; BYSECOND=0',
    enabled         => FALSE,
    comments        => '어제 수납을 마감한다');
  -- 실패하면 스케줄러가 간격을 늘려 가며 다시 시도한다
  DBMS_SCHEDULER.SET_ATTRIBUTE('JOB_NIGHTLY_CLOSE', 'restartable', TRUE);
  DBMS_SCHEDULER.ENABLE('JOB_NIGHTLY_CLOSE');
END;
/
EXIT

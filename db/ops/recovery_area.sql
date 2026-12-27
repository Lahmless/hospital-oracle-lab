-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 백업과 아카이브 로그를 백업 볼륨에 모은다. SYS 권한으로 CDB에서 실행한다.
WHENEVER SQLERROR EXIT FAILURE
SET FEEDBACK OFF
ALTER SYSTEM SET db_recovery_file_dest_size = 20G SCOPE = BOTH;
ALTER SYSTEM SET db_recovery_file_dest = '/opt/oracle/backup' SCOPE = BOTH;
-- 실수로 바꾼 데이터를 1시간 전까지 되돌려 볼 수 있게 한다
ALTER SYSTEM SET undo_retention = 3600 SCOPE = BOTH;
ALTER SYSTEM ARCHIVE LOG CURRENT;
EXIT

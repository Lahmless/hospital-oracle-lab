#!/bin/bash
# Copyright (c) 2026 Jong Seo Im. All rights reserved.
# 전체 백업과 확인. 업무를 멈추지 않고 실행한다.
# 실행: docker compose exec db bash /work/scripts/backup.sh
set -euo pipefail
rman target / <<'RMAN'
CONFIGURE CONTROLFILE AUTOBACKUP ON;
CONFIGURE RETENTION POLICY TO RECOVERY WINDOW OF 7 DAYS;
BACKUP AS COMPRESSED BACKUPSET DATABASE PLUS ARCHIVELOG DELETE INPUT;
DELETE NOPROMPT OBSOLETE;
# 백업 파일을 실제로 읽어 복구에 쓸 수 있는지 확인한다
RESTORE DATABASE VALIDATE;
RMAN

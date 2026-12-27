-- Copyright (c) 2026 Jong Seo Im. All rights reserved.
-- 테이블스페이스, 계정, 역할을 만든다. SYS 권한으로 FREEPDB1에서 실행한다.
-- 인자: 1=HOSP 암호, 2=HOSP_APP 암호, 3=HOSP_READ 암호
WHENEVER SQLERROR EXIT FAILURE
SET VERIFY OFF FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;

-- 데이터와 인덱스를 나누어 용량을 따로 관리한다
CREATE TABLESPACE hosp_data DATAFILE '/opt/oracle/oradata/FREE/FREEPDB1/hosp_data01.dbf' SIZE 200M AUTOEXTEND ON NEXT 100M MAXSIZE 6G;
CREATE TABLESPACE hosp_idx  DATAFILE '/opt/oracle/oradata/FREE/FREEPDB1/hosp_idx01.dbf'  SIZE 200M AUTOEXTEND ON NEXT 100M MAXSIZE 4G;

-- HOSP: 테이블과 패키지의 주인. 업무 접속에는 쓰지 않는다
CREATE USER hosp IDENTIFIED BY "&1"
  DEFAULT TABLESPACE hosp_data QUOTA UNLIMITED ON hosp_data QUOTA UNLIMITED ON hosp_idx;
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SEQUENCE,
      CREATE PROCEDURE, CREATE TRIGGER, CREATE JOB TO hosp;
GRANT EXECUTE ON sys.dbms_lock TO hosp;

-- HOSP_APP: 업무 프로그램 접속용. HOSP_READ: 통계·조회용
CREATE USER hosp_app  IDENTIFIED BY "&2";
CREATE USER hosp_read IDENTIFIED BY "&3";
CREATE ROLE hosp_app_role;
CREATE ROLE hosp_read_role;
GRANT CREATE SESSION TO hosp_app_role, hosp_read_role;
GRANT hosp_app_role  TO hosp_app;
GRANT hosp_read_role TO hosp_read;
EXIT

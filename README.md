# hospital-oracle-lab

> 병원 외래의 예약부터 일마감까지를 Oracle SQL과 PL/SQL로 처리하는 데이터베이스

<p align="center">
  <img src="https://img.shields.io/badge/Oracle_26ai_Free-F80000?style=flat-square" alt="Oracle 26ai Free">
  <img src="https://img.shields.io/badge/PL%2FSQL-1F4E79?style=flat-square" alt="PL/SQL">
  <img src="https://img.shields.io/badge/RMAN-5A5A5A?style=flat-square" alt="RMAN">
  <img src="https://img.shields.io/badge/Docker-2496ED?style=flat-square&logo=docker&logoColor=white" alt="Docker">
</p>

- 진행 기간: 2026.12
- 참여 인원: 1명(개인 프로젝트)

병원 업무에서 데이터베이스가 맡는 일에 집중한 학습 프로젝트입니다. 화면 없이 업무 규칙을 PL/SQL 패키지에 담고, 요구분석부터 운영까지 폭포수 순서로 진행하며 단계마다 문서와 코드를 남겼습니다. 환자와 진료 데이터는 모두 프로그램으로 만든 가상 데이터입니다.

## 확인한 결과

<table align="center">
  <tr><th>확인한 것</th><th>결과</th></tr>
  <tr><td>접속 30개가 남은 5자리를 동시에 예약</td><td>5건만 저장. 잠그지 않은 비교 버전은 30건이 들어감</td></tr>
  <tr><td>업무 규칙 59건, 권한 7건, 동시 처리 7건</td><td>모두 통과. 코드를 일부러 망가뜨린 11곳도 시험이 모두 잡음</td></tr>
  <tr><td>방문 101만 건에서 한 환자의 최근 방문 조회</td><td>20.0ms → 0.1ms, 읽은 블록 7,774개 → 12개</td></tr>
  <tr><td>방문 27,055건 목록에서 행마다 부르던 함수를 조인으로 변경</td><td>212.4ms → 14.4ms, 읽은 블록 54,358개 → 254개</td></tr>
  <tr><td>완전히 지운 수납 테이블과 사라진 데이터 파일 복구</td><td>각각 약 2분. 되돌린 환자·수납·청구 전체 행이 원래와 같음</td></tr>
</table>

모두 개인 PC에서 잰 값이며, 측정 조건과 전체 결과는 아래 문서에 있습니다.

## 단계별 산출물

<table align="center">
  <tr><th>단계</th><th>문서</th><th>코드</th></tr>
  <tr><td>1. 요구분석</td><td><a href="docs/01_요구사항정의서.md">요구사항 정의서</a></td><td></td></tr>
  <tr><td>2. 설계</td><td><a href="docs/02_설계서.md">설계서와 ERD</a>, <a href="docs/02_테이블정의서.md">테이블 정의서</a></td><td><a href="db/01_tables.sql">테이블</a>, <a href="db/00_admin.sql">계정과 권한</a></td></tr>
  <tr><td>3. 구현</td><td><a href="docs/03_프로그램명세서.md">프로그램 명세서</a></td><td><a href="db/packages">패키지</a>, <a href="db/05_triggers.sql">트리거</a></td></tr>
  <tr><td>4. 시험</td><td><a href="docs/04_시험결과서.md">시험 결과서</a></td><td><a href="db/test/test_rules.sql">규칙 시험</a>, <a href="scripts/test_concurrency.sh">동시 처리 시험</a></td></tr>
  <tr><td>5. 튜닝</td><td><a href="docs/05_튜닝보고서.md">튜닝 보고서</a></td><td><a href="db/tuning/measure.sql">전후 측정</a></td></tr>
  <tr><td>6. 운영</td><td><a href="docs/06_운영매뉴얼.md">운영 매뉴얼</a></td><td><a href="scripts/backup.sh">백업</a>, <a href="scripts/drill_recovery.sh">복구 훈련</a></td></tr>
</table>

## 주요 기능

- 여러 접속이 마지막 자리를 동시에 예약해도 정원만큼만 받습니다.
- 진료일 당시 단가와 본인부담률로 계산하고 100원 미만을 버립니다.
- 수납 기록은 고치지 않고 쌓으며, 환불은 원래 수납을 가리키는 새 기록으로 남깁니다.
- 마감과 수납이 겹쳐도 금액이 빠지지 않고, 마감한 날에는 수납이 들어가지 않습니다.
- 업무 계정은 패키지만 실행하고, 조회 계정은 이름과 전화번호를 가린 뷰만 봅니다.

## 실행

Docker Desktop이 필요합니다. 처음 실행할 때 Oracle 공식 이미지 약 2.1GB를 받으며 Oracle의 라이선스 조건이 적용됩니다.

`.env.example`을 `.env`로 복사해 암호 네 개를 정한 뒤 실행합니다.

```bash
docker compose up -d
docker compose exec db bash /work/scripts/install.sh
docker compose exec db bash /work/scripts/test_all.sh
```

가상 데이터 생성, 튜닝 측정, 백업과 복구는 [운영 매뉴얼](docs/06_운영매뉴얼.md)에 있습니다.

## 프로젝트 구조

```text
hospital-oracle-lab/
├── db/
│   ├── packages/   # 예약, 처방, 수납, 마감 PL/SQL
│   ├── seed/       # 가상 데이터 생성
│   ├── test/       # 업무 규칙 시험
│   ├── tuning/     # 튜닝 전후 측정
│   └── ops/        # 점검, 감사, 복구 영역 설정
├── docs/           # 단계별 문서
└── scripts/        # 설치, 시험, 백업, 복구 훈련
```

## 제한 사항

- 학습용이며 실제 병원에서 쓰는 시스템이 아닙니다. 진료 항목과 단가는 가상입니다.
- 본인부담률은 종합병원·동 지역 외래의 네 가지 구분만 다루며, 산정특례와 65세 이상 기준은 넣지 않았습니다.
- 대기 서버와 저장 데이터 암호화는 구성하지 않았습니다.

## AI 활용

문서와 코드는 Claude(AI)의 도움을 받아 작성했습니다. 시험과 측정은 실제 Oracle 데이터베이스에서 실행한 결과입니다.

---

© 2026 Jong Seo Im. All rights reserved. 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.

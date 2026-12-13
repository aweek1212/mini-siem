# CLAUDE.md — 미니 SIEM 작업 지침

## 설계 우선
- 코드보다 설계서(docs/REPORT.md)가 먼저. 우선순위(보안·규제 1순위, 가용성 2순위)를 문서에서 확정한 뒤 그 범위에서만 구현.

## 보안·시크릿
- API 키/비밀번호/tfstate/tfvars 실제 값을 커밋·리포트·캡처에 넣지 않는다. CloudStack 키는 저장소 밖에서 TF_VAR_api_key / TF_VAR_secret_key 환경 변수로만 주입한다.
- 공격·재현은 본인 소유 격리망 VM(web01/02)만 대상. 타인 시스템·실제 개인정보 금지.
- weak_test_password 는 재현 전용 합성값이며 실제 자격증명이 아니다.

## 품질 게이트(머지 전)
- terraform fmt -recursive / validate
- 정적 분석 1개 이상(Trivy config): HIGH/CRITICAL 0건 또는 사유 명시
- cloud-init/promtool/amtool/nginx -t 구문 검사

## AI 결과 확인
- AI 생성 탐지 규칙·설정은 실측으로 검증(오탐·미탐 재현).
- AI가 틀린/놓친 부분은 ai-log.md 에 기록.

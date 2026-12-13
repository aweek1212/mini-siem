# AI 활용 기록

원칙: 설계와 지침을 먼저 정하고, AI가 만든 것은 직접 확인한 뒤에만 쓴다.
아래 "내가 확인한 것" 칸은 본인이 실제로 해 본 뒤에 채운다.

| 맡긴 일 | AI(Claude)가 한 것 | AI 쪽 검증 | 내가 확인한 것 | 고친 점 |
| --- | --- | --- | --- | --- |
| 설계서 초안 | 요구사항 수치, 아키텍처, 컴포넌트 비교(Wazuh 대 Loki), 시나리오 3개 | 수업 자료(W01~W14)와 과제 공지에 맞춰 봄 | | Promtail은 2026-03 지원 종료라 Alloy로 변경 |
| 자원 계산 | 한도 대비 사용량 표 | 9주차 실습의 오퍼링 사양으로 계산 | 콘솔 Limit 화면(볼륨 16, 스토리지 240GiB) | 한도 증설 요청 |
| Terraform·cloud-init 코드 | 네트워크, 방화벽, VM 8대, 역할별 설정 | provider 0.5.0 스키마로 `terraform validate`, cloud-init 스키마 검사, promtool·amtool·`nginx -t` 통과. Loki·Alloy 설정은 실행 검증 못 함 | | 외부 포트를 2개에서 1개로 줄임(VIP는 포트포워딩 대상이 못 됨), 방화벽 출발지는 수업 자료대로 유지 |

## 시나리오 1 재현 메모
- 1차 배포에서 모든 호스트의 비밀번호 인증을 껐더니, web01에 대한 무차별 대입이 "does not support password authentication"으로 문 앞에서 막혔다. 이게 사실상 "개선 후" 상태다.
- `harden_web` 변수(기본 true=안전)를 넣어 전/후를 한 번에 전환하도록 바꿨다. 재현은 `-var harden_web=false`(취약: 비밀번호 인증 on, 약한 testuser, fail2ban 꺼짐)로 하고, 개선은 기본값(true)으로 되돌려 재적용한다. testuser 비밀번호는 실습용 약한 값이며 공격 사전의 마지막 항목과 같아 "실패 뒤 성공"까지 재현된다.

## 진행 기록 (AI 활용 전 과정)

수치는 모두 실측값이다(hydra·loadgen 출력, bastion `/var/log/alert-sink.log`, Prometheus·Loki 쿼리). 추정은 "추정"이라고 적었다.
"사람이 검증/수정"은 AI 제안을 사람이 보고 바꾸거나 정한 부분이다. "내가 확인한 것" 칸은 표 형식 그대로 본인이 채운다.

| 맡긴 일 | AI(Claude)가 한 것 | 결과(실측) | 사람이 검증/수정한 것 | 내가 확인한 것 |
| --- | --- | --- | --- | --- |
| 설계·코드 생성 | 요구사항에서 아키텍처, Terraform, cloud-init, 탐지 규칙(LogQL·PromQL) 초안 생성 | `terraform validate`, promtool·amtool·`nginx -t` 통과 | 외부 포트 1개(Bastion SSH)로 축소, Grafana는 SSH 터널로만, 수집 경로 TLS + basic auth 로 결정 | |
| 배포 | `terraform apply` 로 VM 8대(리소스 20개: 네트워크 4, 시크릿 8, VM 8) 생성 | 상태 파일 분실 뒤 콘솔에서 정리하고 재배포해 같은 구성이 다시 만들어짐(재현성) | 재배포 판단, 콘솔 정리 | VM 8대 생성·cloud-init 완료를 콘솔/SSH로 직접 확인. Grafana(SSH 터널) 로그인해 8대 로그 수집·공격 시 알림 뜨는지 눈으로 확인 |
| 시나리오 1: SSH 무차별 대입 | attack01 에서 hydra 로 web01·web02 testuser 대입·스프레이(`scripts/attack-ssh.sh`) | SSHBruteForce, SSHPasswordSpray, SSHLoginFromAttackSource 탐지. 재실행에서 공격 시작→알림 수신 31초 | `harden_web` 변수로 취약/개선 전환하도록 바꿈(위 메모) | hydra 재현 후 SSHBruteForce 알림이 수초 내 뜨는 것 확인 |
| 오탐 튜닝 1: LogTampering | 전 호스트 오탐 원인 2가지 찾음: ① 관리자 로그인 때 landscape-sysinfo 가 /var/log 에 기록 ② 감사 규칙 로드·부팅 때 남는 `type=CONFIG_CHANGE` 메타로그(key= 포함) | `audit.rules` 를 삭제·이동·핵심 파일 절단만 보도록 축소, LogQL 에 `\|= "type=SYSCALL"` 추가. 검증: lb01 `augenrules --load` 뒤 신규 알림 0건(CONFIG_CHANGE 로그는 Loki 에 들어왔지만 걸러짐) | 감시 범위를 줄이는 것과 탐지력 사이 균형을 정함 | |
| 오탐 튜닝 2: 수집 끊김 탐지 | `LogSourceSilent`(absent_over_time)가 한가한 호스트에서 오탐 → 폐기하고 Prometheus `AgentDown`(`up{job="alloy"} == 0`, for 2m)으로 교체 | 시나리오 2 에서 siem01 Alloy 정지 140초 뒤 AgentDown 발생, 복구 41초 뒤 해제 | 로그 유무가 아니라 에이전트 생존으로 보는 쪽을 택함 | |
| 탐지 공백 보강 | 로그 삭제는 잡지만 절단(`truncate`, `: >`)은 못 잡는 공백 발견 → 핵심 로그 파일(auth.log, syslog, audit.log)에 `perm=wa` 감시 추가 | 삭제 16~21초, 절단 12초에 탐지. 재검증: web01 `truncate -s 0 /var/log/syslog` → 16초 | 사람 세션(auid>=1000)만 보게 해 데몬 쓰기는 제외 | |
| 시나리오 2: SIEM 노드 장애 | siem01 서비스 6개 `systemctl stop` 중 web01 부하(200줄/초) + web02 공격 | siem02 에 loadgen 59,400줄 누락 0, web02 공격 31초 탐지, HostDown 80초·AgentDown 140초 발생 → 복구 뒤 26초·41초에 해제, 알림 중복 0 (`evidence/scenario2-20261213.txt`) | 재부팅 대신 서비스 정지로 장애 주입(운영 VM 보존) | 장애 중에도 수집이 끊기지 않고 알림이 중복되지 않는 것 확인 |
| 측정 | M1 부하·SLO, M2 VIP 페일오버, M3 백업·복원 | M1: 500/1000/2000 목표 전 단계 성공률 1.0·drop 0, 실측 최대 약 1,870줄/초 손실 0(생성기가 호스트당 약 900줄/초에서 먼저 포화). M2: lb01→lb02 연결불가 약 1.1초, 복귀 때 0초. M3: RTO 15초(첫 쿼리 응답), 백업은 수동이라 RPO = 마지막 백업 이후 시간, siem01 에서 466줄 사라졌지만 siem02 사본으로 서비스 손실 0 (`evidence/measurements-20261213.txt`) | bastion 에 siem01 키가 없어 backup/restore 를 맥에서 같은 명령으로 실행 | evidence 수치(유실 0·페일오버·RPO/RTO)를 보고서 표와 대조 확인 |
| 정적 분석·보안 점검 | Trivy로 terraform 정적 분석, 결과 해석, 수동으로 방화벽 규칙 점검 | Trivy 지적 0건(단, CloudStack 리소스용 규칙이 없어 방화벽 미검사). 수동 점검에서 Bastion SSH가 0.0.0.0/0 로 열린 것 확인 (`evidence/static-analysis.txt`) | Bastion auth.log 로 VPN 재작성 발신주소(10.0.0.10) 확인 후 admin_cidr 기본값을 10.0.0.10/32 로 조치(코드 반영) | Trivy 0건이어도 방화벽은 수동 점검이 필요하다는 걸 직접 확인 |

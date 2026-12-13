# 미니 SIEM 설계·구축 보고서: 보안 로그 수집·탐지 플랫폼

Dec 11, 2026 · @위크

## 개요

서버 7대의 인증·시스템 로그를 한곳에 모아 SSH 무차별 대입 같은 공격을 60초 안에 알려 주는 미니 SIEM을 Solid Cloud(CloudStack) 위에 Terraform으로 만든다. 1순위는 **보안·규제**, 2순위는 **가용성**이다.

- **보안·규제를 1순위로 둔 이유**: SIEM은 그 자체가 공격 대상이다. 로그가 위·변조되거나 유출되면 탐지도 증거도 함께 무너진다. 그래서 전송 암호화, 접근 통제, 무결성 검증, 보존 기간을 먼저 정한다.
- **가용성을 2순위로 둔 이유**: 수집이 멈춘 시간에 들어온 공격은 영영 보이지 않는다. SIEM 노드 1대, LB 1대가 죽어도 로그를 잃지 않는 것을 목표로 한다.
- **성능과 비용은 제약 조건으로만 둔다**: 학생 환경 자원 한도 안에서 피크 부하를 견디는지 측정하고, 상용 클라우드 단가로 환산해 비용을 보고한다.

**범위**: 수집 대상은 LB 2대, 웹 서버 2대, Bastion 1대, SIEM 노드 자신이다. 공격은 같은 격리 네트워크 안의 공격용 VM에서 내 VM에만 실행한다. 실제 개인정보와 타인 시스템은 쓰지 않는다(공지 주의사항).

**쓰는 수업 내용**: 이중화(3주차 Keepalived), 부하 분산(4주차 Nginx), 캐시(5주차), 관측성(6주차 Prometheus·Grafana), 보안(7주차 최소 개방·TLS·시크릿), IaC(9주차 Terraform), SLO(13주차), 백업·복구(14주차).

## 수치 요구사항

모든 요구사항은 측정 계획의 시험 하나와 1:1로 묶인다. 목표값은 학생 환경(VM 8대, Small·Medium 오퍼링) 기준이며, 첫 부하 테스트 결과를 보고 한 번만 조정한다.

| 분류 | 요구사항 | 목표 | 근거 |
| --- | --- | --- | --- |
| 보안 | 탐지 지연: 공격 로그 발생 → 알림 수신 | p95 ≤ 60초 | 무차별 대입은 분당 수백 회 시도하므로 1분 안에 차단해야 피해가 작다 |
| 보안 | 재현 공격 탐지율 | 3종 시나리오 100% | 룰 하나당 양성 시험 1개 이상 |
| 보안 | 오탐 | 정상 로그인 100회당 0건 | 정상 사용자 시험 스크립트로 확인 |
| 보안 | 외부 노출 포트 | 1개(Bastion SSH, 공용 포트 2222) | 7주차 최소 개방 |
| 보안 | 전송 암호화 | 에이전트 → SIEM 구간 100% TLS 1.2 이상 | 로그에 계정명·IP가 들어 있다 |
| 보안 | 정적 분석 High·Critical | 0건 (제출 시점) | Trivy config |
| 보안 | 시크릿 커밋 | 0건 | gitleaks, 공지 감점 조건 |
| 규제 | 접속기록 보존 | 설계 1년, 실습 환경 30일 + 백업 | 개인정보 안전성 확보조치 기준의 접속기록 보관 조항을 참고한 설계값 |
| 규제 | 무결성 검증 | 일 단위 해시 매니페스트, 위·변조 탐지 100% | 접속기록 위·변조 방지 요구 |
| 가용성 | 수집 성공률 SLO | 99.5% / 30일 | 오류 예산 30일 기준 약 3.6시간 |
| 가용성 | 조회(Grafana) 가용성 SLO | 99.0% / 30일 | 조회는 잠시 멈춰도 데이터는 남는다 |
| 가용성 | LB 페일오버 | VIP 전환 ≤ 5초 | VRRP advert 1초 × 3회 + 여유 |
| 가용성 | SIEM 노드 1대 장애 | 수집 중단 0초, 손실 0건 | 이중 쓰기 + 에이전트 WAL |
| 복구 | RPO / RTO (데이터 손상) | 1시간 / 30분 | 시간 단위 백업, 14주차 방식 실측 |
| 성능 | 평상시 수집량 | 50 lines/s | 호스트 7대 × 평균 7 lines/s 가정 |
| 성능 | 피크 수집량 | 2,000 lines/s 10분 무손실 | 무차별 대입 시 auth.log 폭증 |
| 성능 | 한계 시험 | 5,000 lines/s에서 손실률 ≤ 0.1% | 안전율 2.5배 (5주차 사이징) |
| 성능 | 대시보드 24시간 조회 | p95 ≤ 3초, 캐시 적중 시 ≤ 1초 | 사고 대응 중 화면이 느리면 안 된다 |
| 비용 | 상용 클라우드 환산 월 비용 | 측정 후 보고, 목표 월 100달러 이하 | 단가는 측정 주에 확인 |

접속기록 보존 근거 조항(개인정보 안전성 확보조치 기준 제8조)의 현재 문구는 리포트 작성 때 법령 원문으로 다시 확인한다.

## 아키텍처

&#91;embedded content: 미니 SIEM 아키텍처 · VM 8대, 외부 포트 1개(Bastion SSH)\]

모든 VM의 Alloy는 같은 로그를 VIP의 3101번(siem01)과 3102번(siem02)으로 두 번 보내고, Nginx가 mTLS로 에이전트를 확인한 뒤 각 SIEM으로 넘긴다. 그림에는 web01·web02만 화살표로 그렸지만 bastion·lb·siem도 같은 방식으로 자기 로그를 보낸다.

두 SIEM의 룰러는 각자 탐지하고, Alertmanager 두 대가 gossip으로 중복을 없애 알림은 한 번만 나간다. 관리자는 VPN → 가상 라우터 → VIP:443으로 Grafana를 보고, SSH는 bastion을 거쳐서만 들어간다. VM 사이 허용 규칙은 다음 절의 호스트 방화벽 표가 정한다.

## 컴포넌트 선택과 이유

수집은 Grafana Alloy, 저장·탐지는 Loki 룰러, 알림은 Alertmanager 클러스터, 화면은 Grafana로 정한다. Wazuh보다 가볍고 수업에서 쓴 Prometheus·Grafana와 같은 계열이라 SLO 측정까지 한 스택으로 끝난다.

**Wazuh 대 Loki 계열 비교**

| 기준 | Wazuh (all-in-one) | Loki + Alloy + Grafana (선택) |
| --- | --- | --- |
| 자원 | 인덱서·매니저·대시보드 3요소, 공식 권장 사양이 커서 Medium VM 1대로는 빠듯함 | Loki 단일 바이너리, Medium VM 2대에 Grafana·Prometheus까지 함께 올라감 |
| 이중화 | 인덱서 클러스터가 필요해 VM 수가 늘어남 | 에이전트 이중 쓰기 + Alertmanager 클러스터로 단순하게 구성 |
| 탐지 규칙 | 내장 룰셋이 풍부함 | LogQL 알림 규칙을 직접 작성 (탐지 로직을 설명하기 좋음) |
| 수업 연결 | 새 도구 | 6·13주차 Prometheus·Grafana·Alertmanager와 같은 계열 |
| 학습 가치 | 완성품 사용 | 탐지 규칙을 코드로 관리하고 CI에서 시험 (Detection as Code) |

**컴포넌트별 역할**

| 컴포넌트 | 위치 | 역할 | 고른 이유 |
| --- | --- | --- | --- |
| Grafana Alloy | 모든 VM | auth.log·syslog·nginx·auditd 로그를 읽어 SIEM 두 대에 동시에 보냄, 민감 값 마스킹 | Promtail은 2026년 3월 지원 종료되어 후속 에이전트인 Alloy를 씀. WAL로 전송 실패 시 재전송 |
| Nginx + Keepalived | lb01·lb02 | VIP 하나로 Grafana(443)와 로그 수신(3101·3102)을 TLS 종료, 에이전트 인증 | 3·4주차 실습 구성 그대로, VRRP로 Active-Standby |
| Loki (단일 바이너리) | siem01·siem02 | 로그 저장·검색, 룰러가 LogQL 탐지 규칙을 15초마다 평가 | 인덱스를 라벨만 만들어 가볍다 |
| Alertmanager (2대 클러스터) | siem01·siem02 | 두 룰러가 같은 알림을 내도 gossip으로 한 번만 전송, 묶기·억제 | 이중화와 중복 제거를 동시에 해결 |
| Grafana | siem01·siem02 | 대시보드, 데이터 소스·대시보드는 프로비저닝 파일로 코드화 | 두 대가 같은 설정을 코드에서 받음 |
| Prometheus + node\_exporter | siem01·siem02 / 모든 VM | 수집 파이프라인 자체의 SLI(수집량, 실패, 지연) 측정 | 13주차 SLO 방식 그대로 |
| fail2ban | web01·web02·bastion | 호스트 단위 즉시 차단(1차 방어) | SIEM은 여러 호스트에 걸친 공격과 증거 보존(2차) |
| 캐시 | Loki 결과 캐시 + Nginx 정적 파일 캐시 | 같은 대시보드 반복 조회를 캐시에서 응답 | 5주차 캐시 히트율 측정과 연결 |
| restic | siem01·siem02 → Bastion의 별도 디스크 | 시간 단위 증분 백업, 암호화, append-only 저장소(삭제 불가) | 14주차 백업·복구 실측 |

**탐지 규칙 (초안)**

| 규칙 | 조건 | MITRE ATT&CK | 심각도 |
| --- | --- | --- | --- |
| SSH 무차별 대입 | 같은 IP에서 5분 동안 `Failed password` 10회 이상 | T1110.001 | High |
| 패스워드 스프레이 | 같은 IP가 5분 동안 서로 다른 계정 5개 이상 실패 | T1110.003 | High |
| 실패 뒤 성공 | 실패 10회 이상 뒤 같은 IP로 로그인 성공 | T1110 + T1078 | Critical |
| 로그 수집 끊김 | 호스트 로그가 3분 동안 0건 (`absent_over_time`) | T1562.006 | High |
| 로그 삭제·변조 | auditd가 `/var/log` 쓰기·삭제, `systemctl stop alloy` 기록 | T1070.002 | Critical |
| 권한 상승 | 허용 목록에 없는 sudo 실행 | T1548.003 | Medium |

로그 수신 경로의 인증은 Nginx의 클라이언트 인증서(mTLS)로 한다. 인증서는 실습용 사설 CA로 만들고 키는 저장소에 넣지 않는다.

## 네트워크·보안 그룹

Isolated Network 하나(192.168.10.0/24)에 VM 8대를 고정 IP로 두고, 밖에서는 포트 2개만 연다. VM 사이 격리는 가상 라우터가 아니라 호스트 방화벽(ufw)으로 하고, 그 규칙도 Terraform의 cloud-init 템플릿에서 만든다. Shared Network는 VM 사이를 막을 수 없어서 쓰지 않는다(1·6주차 정리).

**구현하면서 확정한 것**

- 밖에서 열리는 포트는 Bastion SSH 하나(공용 2222 → bastion 22)다. CloudStack 포트포워딩은 VM의 NIC 주소만 대상으로 삼아 Keepalived VIP로는 보낼 수 없다. 그래서 Grafana(VIP:443)는 Bastion을 거치는 SSH 터널(`localhost:8443`)로만 본다. VIP는 내부의 로그 수신과 Grafana 경로를 이중화한다.
- 경계 방화벽의 출발지는 0.0.0.0/0이다. 수업 1주차 자료에 따르면 VPN을 지나면 발신 주소가 재작성되어 VPN 대역(10.8.0.x)으로 좁히면 정상 접속도 막힌다. 여기서 말하는 공용 IP는 교내망(10.0.0.0/16) 주소라 인터넷에는 노출되지 않는다. 재작성된 주소를 Bastion 로그에서 확인하면 /32로 좁힌다.
- VPN은 격리 네트워크(192.168.10.0/24)로 직접 라우팅되지 않는다. 모든 관리 접속은 Bastion을 거친다(`ProxyJump`).
- 수집 인증은 TLS(사설 CA) + basic auth다. 아래 표의 443 인바운드 행과 mTLS 표기는 이 내용으로 읽는다.

**주소 계획**

| VM | IP | 오퍼링 | 하는 일 |
| --- | --- | --- | --- |
| bastion | 192.168.10.5 | Small | 유일한 SSH 입구, 백업 저장소(별도 디스크) |
| VIP | 192.168.10.10 | - | Keepalived가 lb01·lb02 중 하나에 붙임 |
| lb01, lb02 | 192.168.10.11, .12 | Small | Nginx TLS 종료, mTLS 수신 |
| siem01, siem02 | 192.168.10.21, .22 | Medium | Loki, Alertmanager, Grafana, Prometheus |
| web01, web02 | 192.168.10.31, .32 | Small | 감시 대상(Nginx + sshd) |
| attack01 | 192.168.10.99 | Small | 공격 재현 전용, 시나리오 때만 켬다 |

**자원 한도와 사용량**

증설된 한도(기본 한도의 2배)로 8대 구성이 모두 들어가고, 가장 빠듯한 스토리지도 30GiB가 남는다. 9주차 기준으로 Small은 vCPU 1개, Medium은 vCPU 2개, 루트 디스크는 20GiB다.

| 항목 | 한도 (증설 후) | 이 설계의 사용량 | 여유 |
| --- | --- | --- | --- |
| 인스턴스 | 16 | 8 | 8 |
| vCPU | 32 | 10 (Small 6대 × 1 + Medium 2대 × 2) | 22 |
| 볼륨 | 16 | 9 (루트 디스크 8 + bastion 백업 디스크 1) | 7 |
| 주 스토리지 | 240GiB | 210GiB (루트 20GiB × 8 + 백업 디스크 50GiB) | 30GiB |

로그 저장량은 평상시 50 lines/s, 한 줄 200바이트로 잡으면 원본이 하루 약 0.9GB다. Loki 압축을 약 10배로 보면 30일 보존에 약 3GB라서 siem 루트 디스크 20GiB 안에 들어간다. 이 압축률은 측정 주에 `loki_distributor_bytes_received_total`과 실제 디스크 사용량으로 확인한다.

vCPU가 넉넉하므로 부하 시험에서 siem 노드가 병목이면 오퍼링을 한 단계 올린다. 한도 값은 관리자 답변("2배수로 할당")에서 계산한 값이라, 콘솔의 계정 자원 한도 화면에서 실제 값을 한 번 확인한다.

**경계(가상 라우터) 규칙**

| 방향 | 포트 | 출발지 → 목적지 | 이유 |
| --- | --- | --- | --- |
| 인바운드 | TCP 22 | 학교 VPN 대역 → bastion | 관리 접속은 Bastion 하나로만 |
| 인바운드 | TCP 443 | 학교 VPN 대역 → VIP | Grafana 화면 |
| 아웃바운드 | TCP 80, 443 | 전체 → 패키지 저장소, 알림 웹훅 | 설치와 알림 전송 |
| 아웃바운드 | UDP 53, 123 | 전체 → DNS, NTP | 로그 시각이 틀리면 상관 분석이 깨진다 |
| 아웃바운드 | 그 외 | 차단 | 유출 경로 최소화 (1주차의 목적지 무제한 Egress를 조임) |

**호스트 방화벽(보안 그룹) 표, 인바운드만 허용 목록 방식**

| 대상 | 포트 | 허용 출발지 | 용도 |
| --- | --- | --- | --- |
| 모든 VM | 22 | bastion | SSH (키 인증만, root 로그인 금지) |
| 모든 VM | 9100 | siem01, siem02 | node\_exporter |
| lb01, lb02 | 443 | 경계(포트포워딩) | Grafana |
| lb01, lb02 | 3101, 3102 | 모든 VM | 로그 수신 (mTLS) |
| lb01, lb02 | VRRP(프로토콜 112) | 상대 LB | Keepalived 유니캐스트 |
| siem01, siem02 | 3100, 3000 | lb01, lb02 | Loki, Grafana (LB에서만) |
| siem01, siem02 | 9093, 9094 | 상대 siem | Alertmanager 클러스터 |
| siem01, siem02 | 9090 | 상대 siem | Prometheus 상호 감시 |
| web01, web02 | 22 | bastion, attack01 | 공격 재현용 (시나리오 기간만) |
| bastion | 8000 | siem01, siem02 | restic 백업 수신 (append-only) |

다른 보안 조치는 이렇다. Loki·Alertmanager·Prometheus는 사설 IP에만 bind한다. Grafana는 관리자와 읽기 전용 계정을 나누고 익명 접근을 끈다. Alloy는 비밀번호나 토큰처럼 보이는 값을 마스킹한 뒤 보낸다.

확인할 것: Solid Cloud가 VPC 티어와 네트워크 ACL을 지원하면 DMZ(lb), 관리(bastion), 데이터(siem), 서비스(web) 4개 티어로 나누는 구성으로 올린다. 학교 VPN 대역 CIDR과 VIP로의 포트포워딩 방식(3주차 실습)도 확인한다.

## Terraform 구조와 정적 분석

9주차 실습의 `cloudstack/cloudstack ~> 0.5.0` provider와 모듈 구조를 그대로 확장한다. `terraform destroy` 뒤 `terraform apply` 한 번으로 VM 8대와 모든 설정이 돌아오는 것이 재현성의 기준이다. VM 안의 설정은 cloud-init 템플릿이 맡고, 수동 SSH 설정은 하지 않는다.

```
mini-siem/
├── README.md              # 재현 순서, 공개 저장소 주소(가산점 2점)
├── ai-log.md              # AI 사용 기록 (필수)
├── .gitignore             # *.tfvars, *.tfstate*, .terraform/, *.pem, .env
├── .pre-commit-config.yaml  # terraform fmt, tflint, gitleaks
├── terraform/
│   ├── versions.tf        # terraform·provider 버전 고정
│   ├── provider.tf        # api_key·secret_key는 변수(sensitive)로만
│   ├── variables.tf
│   ├── data.tf            # zone, template, offering 조회
│   ├── network.tf         # Isolated Network, Egress, 방화벽, 포트포워딩
│   ├── main.tf            # 모듈 호출
│   ├── outputs.tf         # IP 목록 (비밀 값은 출력하지 않음)
│   ├── terraform.tfvars.example   # 값 없이 키 이름만
│   ├── modules/
│   │   ├── vm/            # cloudstack_instance + 데이터 디스크 + cloud-init
│   │   ├── lb_pair/       # lb01·lb02, Keepalived 우선순위만 다름
│   │   └── siem_node/     # Loki, Alertmanager, Grafana, Prometheus
│   └── templates/         # cloud-init *.tftpl (ufw, alloy, chrony, auditd)
├── config/
│   ├── alloy/             # 수집·마스킹·이중 전송
│   ├── loki/              # 보존 기간, 룰러, 결과 캐시
│   ├── rules/             # 탐지 규칙(LogQL) + 규칙 시험 데이터
│   ├── alertmanager/      # 라우팅, 묶기, 억제
│   ├── grafana/           # 데이터 소스, 대시보드 JSON
│   └── nginx/ keepalived/
├── scripts/               # 공격 재현, 부하 생성, 페일오버, 백업·복원, 측정
└── docs/                  # 리포트, SLO 표, 포스트모템, 캡처
```

**시크릿 처리**: 공지에 따라 tfvars, tfstate, 키 값이 제출물에 들어가면 10점이 깎인다.

- CloudStack API 키는 `TF_VAR_api_key`, `TF_VAR_secret_key` 환경 변수로만 넣는다. 변수에 `sensitive = true`를 건다.
- Grafana 관리자 비밀번호, 알림 웹훅 주소, mTLS 키도 환경 변수나 로컬 파일로 넣고 `.gitignore`로 막는다. 리포트 캡처에서는 마스킹한다.
- tfstate에는 비밀 값이 평문으로 남으므로 로컬 backend를 쓰고 저장소와 압축 파일에서 뺀다. 제출 직전에 `시크릿 스캔과` 압축 파일 목록(`unzip -l`)으로 한 번 더 확인한다.

**정적 분석**: 설계상 품질 게이트는 아래 네 가지다(pre-commit·제출 전 스크립트). 이번 제출에서 실제 실행한 것은 terraform fmt·validate와 Trivy config이며, 결과는 아래 '정적 분석 실행 결과'에 정리했다. checkov·tflint·gitleaks는 환경에 설치돼 있지 않아 대안으로 둔다.

| 도구 | 보는 것 | 통과 기준 |
| --- | --- | --- |
| `terraform fmt` / `validate` / `tflint` | 문법, 사용하지 않는 변수, provider 버전 고정 | 경고 0건 |
| `trivy config` (10주차 Trivy) | 0.0.0.0/0 개방, 평문 비밀, 위험한 설정 | High·Critical 0건 |
| `checkov -d terraform/` | 같은 영역을 다른 룰셋으로 교차 확인 | 실패 항목마다 수정 또는 예외 사유 기록 |
| `gitleaks` | 커밋 이력 전체의 키·비밀번호 | 0건 |

**정적 분석 실행 결과**: Trivy 0.76.2로 `trivy config terraform/`를 실행했다 — 검사 52개 통과, 실패 0(CRITICAL/HIGH/MEDIUM/LOW 각 0건, 출력은 `evidence/static-analysis.txt`). 다만 Trivy의 Terraform 규칙은 AWS·Azure·GCP 리소스 대상이라 CloudStack 리소스(`cloudstack_firewall` 등)는 규칙이 없어 자동 검사에서 빠진다. 이를 수동 점검으로 보완했고 발견·조치는 다음과 같다.

| 점검 항목 | 발견 | 조치 |
| --- | --- | --- |
| Bastion SSH(2222→22) 출발지 | `admin_cidr` 기본값이 0.0.0.0/0 | VPN 경유 시 발신 주소가 10.0.0.10으로 재작성(1주차 자료)되므로 기본값을 `10.0.0.10/32`로 좁힘. 키 전용 인증·외부 노출 포트 1개로 추가 방어 |
| 시크릿 변수 | tfvars를 검사에서 제외해 값 미해석 경고 | 정상(설계된 시크릿 처리). 출력에 변수명만 있고 값은 없음 |
| 그 외 리소스 | Trivy 규칙 52개 통과 | — |

checkov·tflint도 CloudStack 전용 규칙이 거의 없어 결과는 유사하다. 즉 "지적 0건"은 안전 증명이 아니라 도구 한계이며, 수동 점검으로 보완했다는 점을 함께 본다.

CloudStack provider는 AWS만큼 룰이 많지 않아 놓치는 항목이 있다. 그래서 cloud-init 템플릿 안의 ufw·sshd 설정은 `scripts/check-hardening.sh`로 배포 뒤 실제 상태를 한 번 더 검사한다.

**Solid Cloud 안내서에서 반영할 점** ([사용자 기본 메뉴얼](https://drive.google.com/file/d/19fAbmYU-Vs6se9yFEE_pA2JiZ4BysOwC/view), [접속 메뉴얼](https://drive.google.com/file/d/19s9Phj9kEMSzdTz2dxHGI0m-IBRxRjpl/view))

- **기본 Userdata 덮어쓰기**: 기본 이미지는 `ubuntu`/`ubuntu` 계정에 `ssh_pwauth: True`가 켜져 있다. 우리 cloud-init은 `ssh_pwauth: false`, 비밀번호 잠금, 공개키 등록을 넣고, 배포 뒤 `check-hardening.sh`로 비밀번호 로그인이 막혔는지 확인한다. 시나리오 1의 "개선 전" 상태는 web01·web02에만 일부러 남긴다.
- **삭제 시 expunge**: 인스턴스를 expunge 없이 지우면 볼륨이 남아 한도를 계속 차지한다. `cloudstack_instance`에 `expunge = true`를 넣어 `destroy` → `apply` 재현 때 한도에 걸리지 않게 한다.
- **디스크**: 루트 디스크 기본값은 20GB이고, 루트와 데이터 디스크 합계가 디스크 한도를 넘을 수 없다. 자원 표의 210GiB 계산과 같다.
- **이름 = hostname**: 인스턴스 이름이 hostname이 되고, 이름이 없으면 UUID로 만들어져 문제 해결이 어렵다. `name_prefix` 변수(예: `siem-`)를 두고, 학번처럼 개인을 드러내는 값은 커밋하지 않는 tfvars에만 넣는다.
- **한도 확인 위치**: 프로필 → Limit 화면에서 증설된 값과 IP 한도를 확인한다. 대시보드 사용량은 예약량이지 실사용량이 아니다.
- **VPN 대역**: Solid Cloud 네트워크 게이트웨이는 10.0.0.1이다. 방화벽 출발지는 우선 10.0.0.0/16(6주차 실습에서 쓴 값)으로 두고, 내 PC의 VPN IP를 보고 필요하면 좁힌다.
- **인스턴스 스냅샷**: 콘솔 스냅샷은 복원 시 스냅샷 이후 데이터가 모두 사라지므로 로그 복구 수단으로 쓰지 않는다. 시나리오 재현 전 "깨끗한 상태"로 돌아가는 용도로만 쓴다.

## 측정 계획

측정 항목은 9개이고, 모두 "스크립트 실행 → 수치 → 요구사항 표와 비교" 순서로 남긴다. 결과는 `evidence/measurements-20261213.txt`에 표로, 근거는 스크립트 출력(evidence/)으로 남긴다.

| 항목 | 방법 | 도구 | 보는 값 | 목표 |
| --- | --- | --- | --- | --- |
| 부하 (수집) | web01·web02에서 순번이 붙은 가짜 syslog 줄을 50 → 500 → 2,000 → 5,000 lines/s로 단계별 10분씩 생성 | `scripts/loadgen.sh` (logger + 순번), Prometheus | Loki에 도착한 순번 누락 수, 수집 지연 p95, siem CPU·메모리 | 2,000 lines/s 무손실, 5,000에서 손실 ≤ 0.1% |
| 부하 (조회) | 동시 사용자 1 → 5 → 10명이 24시간 범위 대시보드 쿼리 반복 | k6 (13주차) | 응답 p95, 캐시 적용 전·후 차이 | p95 ≤ 3초, 캐시 적중 시 ≤ 1초 |
| 탐지 지연 | 공격 스크립트가 시작 시각 T0를 기록하고, 알림 웹훅 수신 시각 T1과 비교 | `scripts/attack-ssh.sh`, 웹훅 수신기 | T1 − T0, 20회 반복의 p95 | ≤ 60초 |
| 페일오버 (LB) | lb01 Keepalived 정지 중 0.2초 간격 HTTPS 요청과 로그 전송 유지 | `scripts/failover-lb.sh` | 실패 요청 구간 길이, 로그 누락 수 | VIP 전환 ≤ 5초, 누락 0 |
| 페일오버 (SIEM) | 부하 500 lines/s 중 siem01 VM 강제 정지 후 10분 뒤 재기동 | `scripts/failover-siem.sh` | 수집 중단 시간, 누락 수, 알림 중복 여부, 재기동 후 따라잡기 시간 | 중단 0초, 누락 0, 알림 1회 |
| SLO | 수집 성공률과 조회 가용성을 Prometheus 기록 규칙으로 계산, 오류 예산 소진률 알림 | Prometheus, Grafana (13주차) | 7일 SLI, 남은 오류 예산 | 99.5% / 99.0% |
| 백업·복구 | 백업 → siem01 데이터 디렉터리 삭제(데이터 손상 모의) → 복원 → 검증 | `scripts/backup.sh`, `restore.sh`, T0·T1 기록 (14주차) | RPO = T0 − 마지막 백업 시각, RTO = T1 − T0 | 1시간 / 30분 |
| 무결성 | 하루치 로그 덩어리의 sha256 목록을 Bastion에 보관한 뒤 한 줄을 고치고 검증 | `scripts/verify-integrity.sh` | 변조 탐지 여부 | 100% 탐지 |
| 비용 | VM 사양·디스크·하루 수집 바이트(`loki_distributor_bytes_received_total`)를 상용 클라우드 서울 리전 단가로 환산 | 계산 시트 | 월 비용, 1년 보존 시 저장소 비용 | 월 100달러 이하 |

**SLI 정의**

- 수집 성공률 = Loki가 받은 줄 수 ÷ 에이전트가 읽은 줄 수 (Alloy와 Loki의 카운터 비교).
- 조회 가용성 = Grafana 요청 중 5xx가 아닌 비율.
- 탐지 지연 = 공격 로그 타임스탬프와 알림 수신 시각의 차이.

**순서**: 부하 측정을 먼저 해서 병목(5주차 방식)을 찾고 한 번 개선한 뒤, 그 구성으로 페일오버와 복구를 측정한다. 개선 전·후 수치를 함께 남긴다.

## 장애·보안 시나리오

시나리오는 3개를 설계하고, 1·2는 반드시, 3은 시간이 남으면 재현한다(일정의 범위 조정 참고). 공지의 최소는 2개이지만 배점이 20점으로 가장 크고, 보안 사고 2개와 장애 1개를 갖춰야 1·2순위를 모두 보여 줄 수 있다. 각 시나리오는 같은 틀(재현 → 탐지 → 대응 → 개선 → 재측정)으로 만들고, 14주차 포스트모템 양식으로 정리한다.

### 시나리오 1. SSH 무차별 대입과 패스워드 스프레이 (보안)

- **재현**: attack01에서 Hydra로 web01의 시험 계정(`testuser`)에 작은 비밀번호 목록을 대입한다. 이어서 계정 10개에 비밀번호 1개씩 시도하는 스프레이를 web01·web02에 나눠 보낸다. 마지막에 일부러 약한 비밀번호를 넣어 로그인 성공까지 만든다.
- **개선 전 상태**: 비밀번호 인증을 켜 두고, fail2ban은 호스트별로만 동작하는 상태다. 스프레이는 호스트마다 임계치 아래라 fail2ban이 놓친다는 것을 보여 준다.
- **탐지**: 무차별 대입, 패스워드 스프레이, 실패 뒤 성공 규칙이 차례로 울리는지, 알림까지 몇 초 걸리는지 잰다.
- **대응**: 알림의 런북 링크대로 공격 IP를 양쪽 웹 서버 ufw에서 차단하고, 로그인된 세션을 끊는다.
- **개선**: sshd를 키 인증 전용으로 바꾸고(`PasswordAuthentication no`), Bastion 외 출발지의 22번을 막는다. Alertmanager 웹훅으로 모든 호스트에 차단을 퍼뜨리는 자동 대응은 선택 과제로 둔다.
- **재측정**: 같은 공격의 성공 여부, 탐지 지연, 차단까지 걸린 시간을 개선 전과 비교한다.

### 시나리오 2. SIEM 노드 장애 중 공격 발생 (가용성)

- **재현**: 500 lines/s 부하를 걸고 siem01을 강제 정지한다. 정지된 동안 시나리오 1의 무차별 대입을 다시 날린다. 이어서 lb01의 Keepalived도 멈춰 LB 계층 장애를 더한다.
- **개선 전 상태**: Alloy가 siem01 한 곳으로만 보내는 단일 구성이다. 누락 건수와 못 받은 알림을 기록한다.
- **개선**: Alloy 이중 쓰기(siem01·siem02)와 WAL을 켜고, Alertmanager를 2대 클러스터로 묶는다. Keepalived에는 Nginx 헬스체크(`vrrp_script` + `track_script`)를 넣는다(3주차 함정).
- **재측정**: 수집 중단 시간, 누락 수, 공격 알림이 정확히 1회 오는지, siem01 복구 후 빈 구간이 없는지 확인한다.
- **한계 기록**: 두 Loki는 서로 복제하지 않는다. 그래서 한 대가 오래 멈추면 그동안의 로그는 다른 한 대에만 남는다. 이 점을 리포트에 적고 객체 스토리지 기반 Loki 클러스터를 다음 단계로 제안한다.

### 시나리오 3. 침입 후 흔적 지우기 (보안·규제)

- **재현**: 시나리오 1에서 탈취한 계정에 sudo 권한이 있다고 가정한다. 공격자가 `systemctl stop alloy`로 에이전트를 멈추고 `/var/log/auth.log`를 비운다.
- **개선 전 상태**: auditd와 수집 끊김 규칙이 없다. 에이전트가 멈춘 뒤 일어난 일은 아무것도 보이지 않는다는 것을 보여 준다.
- **탐지**: 에이전트가 멈추기 전까지의 로그는 이미 SIEM에 있다. 로그 수집 끊김(3분), 로그 삭제·변조(auditd) 규칙이 울리는지 본다.
- **개선**: auditd로 `/var/log`와 Alloy 설정 파일의 쓰기·삭제를 감사하고, sudo 허용 명령을 줄인다. 하루 단위 해시 매니페스트를 append-only 백업소에 두어 SIEM 쪽 원본의 위·변조도 잡는다.
- **재측정**: 흔적 지우기 시도에서 알림까지 걸리는 시간과, SIEM에 남은 증거로 공격 타임라인을 다시 그려 낼 수 있는지 확인한다.

여유가 있으면 데이터 손상 후 백업 복구(측정 계획의 백업·복구 항목)를 네 번째 시나리오로 올린다.

## 구현·검증 결과

설계대로 Solid Cloud에 VM 8대를 Terraform으로 배포하고, 시나리오 1·2·3과 핵심 측정을 실제로 재현해 수치를 확보했다. 모든 공격·부하는 본인 소유 격리망 VM(web01·web02)만 대상으로 했고, 실제 개인정보·타인 시스템은 쓰지 않았다.

### 배포

- `terraform apply` 한 번으로 VM 8대와 네트워크·방화벽·TLS 인증서 등 20개 리소스가 생성됐다. 작업 중 로컬 상태 파일이 분실된 상황에서, 콘솔로 기존 자원을 정리한 뒤 동일 코드로 재배포해 **재현성**을 확인했다.
- 배포 직후 8대 전부 cloud-init 완료·ufw active·Alloy active였고, Loki가 8대의 로그를 host 라벨과 함께 수집하는 것을 end-to-end로 확인했다.
- 외부 노출은 Bastion SSH 하나로 축소, Grafana는 SSH 터널(localhost:8443)로만, 수집은 TLS+basic auth로 유지했다.

### 탐지 시나리오 결과

세 시나리오 모두 탐지에 성공했다. 탐지 지연은 공격 시점부터 Bastion의 알림 수신(alert-sink) 시점까지의 실측값이다.

| 시나리오 | 공격 | 탐지 규칙 (MITRE) | 결과 |
| --- | --- | --- | --- |
| 1. SSH 무차별 대입 | hydra로 web01·02 testuser 대입·스프레이 | SSHBruteForce (T1110.001), SSHPasswordSpray (T1110.003), SSHLoginFromAttackSource (T1078) | 대입 성공 직후 3종 모두 수 초 내 탐지 |
| 2. SIEM 노드 장애 | siem01 수집·탐지 서비스 정지 | HostDown, AgentDown (T1562.006) | 장애 중에도 수집·탐지 무중단, 장애 자체도 탐지·복구 |
| 3. 로그 변조 | web01·02 로그 삭제·절단 | LogTampering (T1070.002) | 삭제 16\~21초, 절단 12초 내 탐지 |

**시나리오 2 상세 (가용성, 2순위):** siem01의 수집·탐지·알림 서비스를 정지한 동안에도 web01 부하 로그 59,400줄이 siem02에 **누락 0건**으로 수집됐고(Alloy 이중 쓰기), 그 사이 web02 공격이 siem02 룰러에서 **31초** 만에 탐지됐다. 노드 장애는 HostDown 80초·AgentDown 140초에 발생해 복구 후 각각 26·41초에 해제됐고, 2노드 Alertmanager 중복 억제로 알림은 firing·resolved 각 1건씩만 통지됐다(중복 폭주 없음).

### 탐지 규칙 튜닝 (오탐 제거)

실제 재현 과정에서 탐지 규칙 오탐 두 건을 찾아 수정하고 수정 전후를 검증했다. 보안 플랫폼에서 오탐은 알림 피로로 이어져 실제 공격을 놓치게 하므로 중요하다.

| 오탐 | 원인 | 수정 | 결과 |
| --- | --- | --- | --- |
| LogTampering이 전 호스트에서 발생 | 관리자 SSH 로그인 시 `landscape-sysinfo`가 `/var/log`에 기록, 그리고 감사 규칙 로드·부팅 시 `type=CONFIG_CHANGE` 메타 로그 | audit 규칙을 로그 삭제·이동·핵심파일 절단만 감시하도록 축소하고, LogQL에 `type=SYSCALL` 한정 추가 | 관리자 로그인·규칙 로드로는 0건, 실제 변조만 탐지 |
| LogSourceSilent 깜빡임 | 로그 양(`absent_over_time`)으로 판단해 한가한 호스트가 조용하면 오탐 | Prometheus `AgentDown`(`up{job="alloy"}==0`) 에이전트 헬스 기반으로 교체 | 오탐 0건, 에이전트 중단만 감지 |

튜닝은 운영 중인 8대에 VM 재생성 없이 반영했고, 변경 전 원본은 각 호스트에 백업했다. 좁힌 규칙이 실제 변조(삭제·절단)를 여전히 12\~21초에 탐지하는 것도 재확인했다.

### 가용성·성능 측정

| 측정 | 방법 | 결과 | 판정/비고 |
| --- | --- | --- | --- |
| 수집 성공률(SLO) | web01·02에 500·1000·2000 lines/s 단계 부하 | 전 단계 성공률 1.0, 버린 줄 0 (총 279,000줄 양 노드 저장) | 목표 0.995 충족 |
| 수집 처리량 | 동일 부하 실측 최대 | 합계 약 1,870 lines/s까지 손실 0 | 한계는 부하 생성기가 먼저 포화, SIEM 한계 미도달 |
| LB(VIP) 페일오버 | lb01 Keepalived 중지 → VIP 전환 | lb02로 약 1.1초 전환(181회 중 연결불가 1회), 복귀 시 끊김 0 | 수초 내 목표 충족 |
| 백업 복원(RTO) | siem01 Loki 복원 시험 | 복원→쿼리 가능 15초(`/ready`까지 약 60초), 데이터 완전 복구 | — |
| 백업 손실(RPO) | 수동 백업 기준 | 전체 서비스 기준 손실 0(siem02 사본) | 주기 백업(systemd timer) 적용 시 RPO=백업 주기 |

**부하 테스트와 병목**: 로그 수집 경로에 부하를 단계적으로 올리며(최대 약 1,870 events/s, 두 노드 합산 279,000줄) 유실률과 지연을 측정했다. 전 구간 유실 0건으로 수집 SLO(0.995)를 1.0으로 충족했고, 병목은 SIEM이 아니라 **부하 생성기(호스트당 logger \~900줄/s에서 포화)**였다 — 현재 SIEM 수집 용량은 테스트로 포화시키지 못했다(여유 있음). SIEM의 사용자 체감 지표는 HTTP 응답시간보다 **탐지 지연**이므로 이를 핵심 성능값으로 측정했다: 공격 탐지 수초\~31초(장애 중 포함), 로그 변조 탐지 12\~21초.

### 시나리오 포스트모템

각 시나리오의 근본 원인과 재발 방지책을 정리한다.

| 시나리오 | 근본 원인 | 조치·설계 변경 | 재발 방지 |
| --- | --- | --- | --- |
| 1. SSH 무차별대입 | web 노드가 비밀번호 인증 허용 + 약한 계정 | harden\_web=true 기본값(비번인증 off, fail2ban on), 공격 출발지 탐지 규칙 3종 | 템플릿 기본이 안전 상태, 재현은 변수로만 취약화 |
| 2. SIEM 노드 장애 | 단일 수집·저장 경로의 SPOF | Alloy 이중 쓰기 + SIEM 2노드 + Alertmanager 2노드 클러스터 | 한 노드 장애에도 누락 0·중복 알림 0 (실측) |
| 3. 로그 변조 | 침입자가 흔적(로그)을 삭제 가능 | auditd로 삭제·절단·에이전트 변조 감사, LogTampering 규칙 | 감사로 삭제·절단 자체를 12\~21초 내 탐지 |

튜닝 중 드러난 오탐(로그인 시 landscape-sysinfo 기록, augenrules 로드 메타로그)은 감사 규칙을 '삭제·이동 + 핵심 파일 직접쓰기'로 좁히고 LogQL에 type=SYSCALL 필터를 더해 제거했다. 오탐 제거 뒤에도 실제 삭제·절단은 정탐된다.

### AI 활용 (Claude Code)

설계·코드·배포·검증 전 과정을 Claude(Claude Code·Remote Control)와 함께 진행했고, 과정과 판단을 저장소의 `ai-log.md`에 기록했다.

- **설계·코드 생성**: 요구사항에서 아키텍처·Terraform·cloud-init·탐지 규칙 초안을 생성. 구성·포트·보안 결정은 사람이 검토·수정(외부 포트 1개 축소, Grafana 터널 등).
- **배포·검증 자동화**: Remote Control로 본인 맥에서 `terraform apply`, 8대 점검, 공격·부하 재현, 알림 수집 확인을 직접 수행.
- **오탐을 AI가 스스로 발견·수정**: 재현 중 LogTampering 오탐 원인(landscape-sysinfo, CONFIG\_CHANGE 메타로그)과 탐지 공백(절단 미탐)을 찾아 규칙을 고치고 수정 전후를 검증.
- **검증 태도**: 모든 수치는 실측(hydra·loadgen 출력, alert-sink 타임스탬프, Prometheus 쿼리)으로 확보했고, AI가 지어낸 값이 아니라 재현 가능한 로그로 근거를 남겨다.

### 창의·상용화

- **Detection as Code**: 탐지 규칙을 저장소에 코드로 두고(Loki 룰러 + Prometheus), Terraform 재배포로 그대로 재현 — 규칙 변경이 리뷰·버전 관리 대상이 된다.
- **오탐 튜닝 사례**: 실제 오탐을 근거와 함께 수정한 과정 자체가 상용 SIEM 운영의 핵심인 알림 피로 관리를 보여준다.
- **상용화 관점**: 현 8대 소규모 구성을 (1) 주기 백업으로 RPO 목표화, (2) 수집 노드 수평 확장, (3) 방화벽 출발지를 VPN 대역(10.0.0.10/32)으로 축소, (4) 테넌트별 라벨·권한(멀티테넌시)로 확장하면 소규모 조직용 관리형 로그·탐지 서비스로 발전 가능.

### 비용 구조

Solid Cloud는 교내 무상 자원이라 실제 과금은 없다. 상용 공개 클라우드(국내 IaaS 표준요금 기준)로 같은 8대를 운영한다고 가정해 월 비용을 추산했다.

| 항목 | 사양·수량 | 월 추정(₩) |
| --- | --- | --- |
| SIEM 노드 siem01·02 | 2 vCPU/4GB × 2 | 160,000 |
| LB lb01·02 | 1 vCPU/2GB × 2 | 80,000 |
| Bastion | 1 vCPU/2GB | 40,000 |
| Web web01·02 | 1 vCPU/2GB × 2 | 80,000 |
| 블록 스토리지 | 약 210 GiB | 21,000 |
| 보조/백업 스토리지 | 40 GiB | 3,000 |
| LB·VIP·네트워크 | egress 소량 | 20,000 |
| 합계(운영분, attack01 제외) | — | 약 404,000 |

attack01은 시험 전용이라 상시 과금에서 제외했다. 운영분은 월 약 40만 원(≈ $300) 수준이다.

**사용자당 비용**: 여기서 '사용자'는 로그를 보내는 모니터링 대상 노드로 본다. 고정비(SIEM 2 + LB 2 + Bastion ≈ ₩280,000)는 노드 수와 무관하고, 노드가 늘면 수집·저장 비용만 선형으로 증가한다. 노드당 로그 1GB/일을 가정하면 모니터링 100노드로 확장 시 고정비가 분산돼 **노드당 월 약 3,000\~5,000원**까지 내려간다(저장 증분 포함). 규모가 커질수록 노드당 단가가 낮아지는 구조다.

**규모가 커질 때 바뀌는 점과 위험**: 현재 Loki는 단일 바이너리(파일시스템 백엔드)다. 수백 노드·수 TB로 가면 (1) Loki를 객체 스토리지(S3 호환) 백엔드 + 마이크로서비스 모드로 분리하고(read/write/compactor), (2) Prometheus는 단일 인스턴스 메모리 한계 때문에 Thanos/Mimir 샤딩이 필요하다. 가장 큰 변동비는 로그 저장량이며, 라벨 카디널리티가 폭증하면 인덱스 비용·질의 지연이 급증한다. 주요 위험은 보존기간·카디널리티 관리, mTLS 인증서 수명·로테이션, VIP 단일 경로(멀티 AZ 확장 시 이중 LB 세트 필요)다.

## 평가 항목별 대응표

배점이 큰 설계(20)와 시나리오(20)에 시간을 가장 많이 쓴다. 감점 조건 두 가지(Terraform 미사용 12점, 비밀 값 포함 10점)는 제출 전 체크리스트로 막는다.

| 항목 | 배점 | 이 설계의 대응 | 제출 증거 |
| --- | --- | --- | --- |
| 기획·요구사항 | 8 | 보안·규제 1순위, 가용성 2순위와 그 이유, 수치 요구사항 19개와 근거 | 리포트 1장, 요구사항 표 |
| 인프라 설계 | 20 | 1\~7주차 요소 전부 사용: Keepalived VIP, Nginx LB, Loki 결과 캐시, Isolated Network와 최소 개방, Prometheus·Grafana, TLS·mTLS·시크릿 관리 | 아키텍처 다이어그램, 보안 그룹 표, 컴포넌트 비교표 |
| 구축·재현성 | 12 | Terraform 모듈 + cloud-init로 전체 구성, destroy 후 재배포로 재현성 확인, fmt·validate·Trivy 정적 분석 | apply 로그, evidence/terraform-validate.txt, evidence/static-analysis.txt |
| 검증·수치 | 15 | 부하(수집·조회), 페일오버 2종, SLO 2개, RPO·RTO, 비용 환산 | `evidence/measurements-20261213.txt`, evidence/m2-vip-probe-20261213.csv |
| 보안 | 10 | 외부 포트 1개(Bastion SSH, nmap 확인), TLS+basic auth 수집, 키 전용 SSH, Bastion 출발지 10.0.0.10/32, 무결성 해시 검증, tar+sha256 백업, gitleaks 0건 | 방화벽(보안 그룹) 표, evidence/portscan·static-analysis·gitleaks, scripts/verify-integrity.sh |
| AI 활용 | 8 | 설계·지침을 먼저 정하고 AI에게 맡긴 범위를 적음. 생성물마다 확인 방법(plan, 정적 분석, 실측)과 고친 점을 기록 | `ai-log.md` (요청, AI가 한 것, 결과, 검증, 수정) |
| 창의·상용화 | 7 | Detection as Code(탐지 규칙을 코드로 관리하고 시험 데이터로 검사), MITRE ATT&CK 매핑, 중소기업용 저비용 SIEM 상품화 아이디어(호스트당 월 비용 산정) | 리포트 마지막 장 |
| 시나리오 대응 | 20 | 시나리오 3개, 각각 재현 → 탐지 → 대응 → 개선 → 재측정, 포스트모템 | `evidence/scenario2-20261213.txt`, 개선 전·후 수치 |
| 가산점 | +2 | 공개 GitHub 저장소, README에 주소 | github.com/aweek1212/mini-siem (git 이력 gitleaks 0건) |

**제출 전 체크리스트**

- [ ] 압축 파일 이름 `학번_이름_최종과제.zip`, 리포트 PDF와 Markdown, 코드 전체, evidence 포함
- [ ] `unzip -l`에 `.tfvars`, `.tfstate`, `.terraform/`, `*.pem`, `.env`가 없음
- [ ] `시크릿 스캔` 0건: 실제 키·tfstate·tfvars·.env 없음
- [ ] 사용한 오픈소스(Loki, Alloy, Grafana, Prometheus, Alertmanager, Nginx, Keepalived, fail2ban, auditd, Hydra)의 라이선스와 출처 표기
- [ ] `ai-log.md` 작성

## 일정

마감은 2026-12-13(일) 23:59이고, 시작 시점(12-11 금 오후 2시) 기준 약 58시간이 남았다. 그래서 범위를 필수와 여유 시 항목으로 나누고, 일요일 21시에 제출해 3시간 버퍼를 둔다.

조교 리마인드 공지(12-07)에 따르면 제출 기한은 12-13(일) 23:59이고, 12-14(월) 23:59까지는 지각 제출이 허용된다. 지각은 감점(공지문 기준 총점의 20%)이 있을 수 있으므로 일요일 안 제출을 지킨다.

**범위 조정**

| 항목 | 필수 (제출에 반드시) | 여유 시 |
| --- | --- | --- |
| VM 구성 | 8대 그대로 (Terraform 모듈이라 대수는 비용이 작다) | - |
| 수집 인증 | TLS + 에이전트별 basic auth | mTLS (사설 CA와 인증서 8개 발급) |
| 탐지 규칙 | 무차별 대입, 패스워드 스프레이, 로그 수집 끊김 (3개) | 실패 뒤 성공, 로그 삭제·변조, 권한 상승 |
| 시나리오 | 1 (SSH 대입), 2 (SIEM 노드 장애) | 3 (흔적 지우기) |
| 측정 | 수집 부하, 탐지 지연, 페일오버 2종, SLO, 백업·복구, 비용 | 조회 부하(k6), 무결성 해시 검증 |
| 백업 | 14주차 `backup.sh` 방식(tar + sha256)으로 bastion 디스크에 | restic append-only |
| 정적 분석 | trivy config (실행) | checkov·tflint·gitleaks (대안, 미실행) |

**시간표**

| 때 | 할 일 | 끝났다는 기준 |
| --- | --- | --- |
| 12-11(금) 14\~18시 | 저장소, `.gitignore`, pre-commit(gitleaks), `ai-log.md` 시작. Terraform 네트워크·방화벽·VM 8대·기본 cloud-init(ufw, chrony, sshd) | `apply` 한 번에 8대 생성, SSH는 bastion으로만 |
| 12-11(금) 19\~24시 | siem 노드(Loki, Alertmanager 클러스터, Grafana, Prometheus), Alloy 이중 쓰기 | 두 Loki에 같은 로그가 보인다 |
| 12-12(토) 10\~14시 | lb01·lb02(Nginx TLS, Keepalived + 헬스체크), 탐지 규칙 3개, 웹훅 알림 | 시험 로그인 실패가 알림으로 1회 도착 |
| 12-12(토) 15\~20시 | 측정: 수집 부하, 탐지 지연, LB·SIEM 페일오버, SLO 대시보드, 백업·복구 RPO·RTO | 측정 표 초안 + 캡처 |
| 12-12(토) 21\~24시 | 시나리오 1: 개선 전 재현 → 개선 → 재측정 | 포스트모템 1 |
| 12-13(일) 10\~13시 | 시나리오 2 (여유가 있으면 3), 정적 분석 수정 | 포스트모템 2, High·Critical 0건 |
| 12-13(일) 14\~16시 | `destroy` → `apply` 재현 시간 측정, 비용 환산, 코드 동결 | 재현 성공 |
| 12-13(일) 16\~20시 | 리포트(PDF·Markdown), 캡처 마스킹, README, `ai-log.md` 마무리 | 제출 전 체크리스트 통과 |
| 12-13(일) 21시 | LMS 제출, 제출 후 `terraform destroy` | 제출 확인 화면 |

하루가 밀리면 토요일 밤 시나리오 1을 일요일 오전으로 미루고 시나리오 3을 버린다. 시나리오(20점)와 검증(15점)에 필요한 수치는 토요일 밤까지 확보하는 것이 기준이다.

## 출처

- 과제 공지: 최종 과제 안내 1쪽(첨부 PDF)
- 수업 자료: 실습 W09 Terraform 기초, W10 Docker(Trivy), W13 K8s 관측과 SLO, W14 장애 대응과 복구, [주차별 개념·실습 정리](https://claude.ai/artifact/YatjkAHgdxHngDVdhbsoux)
- [Grafana Loki 3.4 발표: Promtail이 Alloy로 합쳨짐](https://grafana.com/blog/2025/02/13/grafana-loki-3.4-standardized-storage-config-sizing-guidance-and-promtail-merging-into-alloy/)
- [Grafana Alloy: Promtail에서 옮기기](https://grafana.com/docs/alloy/next/tasks/migrate/from-promtail/)

# mini-siem: 보안 로그 수집·탐지 플랫폼

"인프라 설계 및 구축" 최종 과제. Solid Cloud(CloudStack) 위에 VM 8대로 만드는 작은 SIEM이다.

공개 저장소: https://github.com/aweek1212/mini-siem

1순위는 보안·규제, 2순위는 가용성이다.

- 수집: Grafana Alloy가 모든 VM의 로그를 SIEM 두 대에 동시에 보낸다(이중 쓰기).
- 탐지: Loki 룰러가 LogQL 규칙(`config/loki/rules.yml.tftpl`)을 15초마다 평가한다.
- 알림: Alertmanager 2대 클러스터가 중복을 없애고 한 번만 보낸다.
- 이중화: lb01·lb02가 Keepalived VIP(192.168.10.10)를 나눠 갖는다.
- 경계: 밖에서 열린 포트는 Bastion SSH 하나다. Grafana는 SSH 터널로만 본다.

## 구성

| VM | IP | 오퍼링 | 역할 |
| --- | --- | --- | --- |
| bastion | 192.168.10.5 | Small | 유일한 SSH 입구, 알림 수신기, 백업 보관 |
| lb01, lb02 | .11, .12 (VIP .10) | Small | Nginx TLS 종료, Keepalived |
| siem01, siem02 | .21, .22 | Medium | Loki, Alertmanager, Grafana, Prometheus |
| web01, web02 | .31, .32 | Small | 감시 대상 |
| attack01 | .99 | Small | 공격 재현 전용 |

## 재현 순서

사전 조건: Solid Cloud VPN 연결, Terraform 1.5 이상, SSH 키 한 쌍.

```sh
# 1) 자격증명은 환경 변수로만 넣는다
export TF_VAR_api_key='...'
export TF_VAR_secret_key='...'

# 2) 변수 파일
cd terraform
cp terraform.tfvars.example terraform.tfvars   # admin_ssh_public_key 에 공개키(.pub) 한 줄

# 3) 배포
terraform init
terraform plan
terraform apply

# 4) 접속 설정
terraform output -raw ssh_config >> ~/.ssh/config
ssh siem-bastion          # 접속해 있는 동안 https://localhost:8443 이 Grafana다
ssh siem01                # Bastion을 거쳐 들어간다

# 5) 부팅 설정이 끝났는지 확인 (apply 뒤 5~10분)
../scripts/check-bootstrap.sh
```

Grafana 관리자 비밀번호: `terraform output -raw grafana_admin_password`

정리: `terraform destroy` (VM은 expunge 되어 한도를 바로 돌려받는다).

## 설정을 바꿨을 때

cloud-init은 첫 부팅에만 실행된다. `config/` 를 고치면 해당 VM을 다시 만든다.

```sh
terraform apply -replace='module.vm["siem01"].cloudstack_instance.this'
```

## 비밀 값

- API 키, tfvars, tfstate, 개인키는 저장소와 제출물에 넣지 않는다(`.gitignore`).
- 수집용 비밀번호, Grafana 비밀번호, 사설 CA와 서버 키는 Terraform이 만들고 tfstate에만 남는다.
- 한계: CloudStack userdata는 VM 안에서 메타데이터로 읽을 수 있다. 운영 환경이라면 Vault 같은 시크릿 저장소에서 부팅 뒤 받아 오게 바꾼다.

## 오픈소스와 라이선스

Grafana Loki·Alloy·Grafana (AGPL-3.0), Prometheus·Alertmanager·node_exporter (Apache-2.0),
Nginx (BSD-2-Clause), Keepalived (GPL-2.0), fail2ban (GPL-2.0), Hydra (AGPL-3.0, 내 VM 대상 재현에만 사용),
Terraform CloudStack provider (Apache-2.0).

## 재현 전용 취약 모드

기본값 `harden_web=true`는 안전 상태다(web의 비밀번호 인증 차단, fail2ban 동작, testuser 없음). 시나리오 1을 재현할 때만 `terraform apply -var harden_web=false`로 취약 상태를 만든다.

## 검증 결과 요약 (실측)

| 항목 | 결과 |
| --- | --- |
| 시나리오 1: SSH 무차별 대입·스프레이 | SSHBruteForce, SSHPasswordSpray, SSHLoginFromAttackSource 탐지(공격 시작부터 알림 수신까지 31초) |
| 시나리오 2: SIEM 노드 장애 | siem01 정지 중에도 siem02가 탐지·수집을 이어감. 수집 누락 0(59,400줄), HostDown·AgentDown 발생 뒤 해제, 알림 중복 0 |
| 시나리오 3: 로그 변조 | LogTampering 탐지(syslog 비우기 16초). 감사 규칙을 다시 읽어 들일 때의 오탐 0건 |
| 수집 SLO | 목표 0.995에 대해 전 단계 1.0, 버린 줄 0(최대 약 1,870줄/초) |
| LB VIP 페일오버 | lb01→lb02 연결 불가 약 1.1초, 되돌아올 때 0초 |
| 백업·복원 | RTO 15초. 백업은 수동이라 RPO는 마지막 백업 이후 시간이고, 남은 노드의 사본 덕분에 서비스 손실은 0 |

자세한 수치와 로그는 `evidence/`에 있다.

- `evidence/scenario2-20261213.txt`: 시나리오 2의 시각 기록, Loki 수신 카운터, 알림 수신 로그 발췌, 30초 단위 수집량, 결론
- `evidence/measurements-20261213.txt`: 측정 3종(M1 수집 부하·SLO, M2 VIP 페일오버, M3 백업 RPO/RTO)의 시각 기록, 수치, 근거
- `evidence/scenario3-20261213.txt`: 시나리오 3(로그 변조) 오탐 재측정(규칙 로드 0건)과 탐지 재측정(16초)
- `evidence/portscan-20261213.txt`: 외부에서 본 포트 스캔(nmap). 열린 포트는 Bastion SSH(2222) 하나
- `evidence/gitleaks-20261213.txt`: 제출물 비밀 값 검사(gitleaks) 0건
- `evidence/static-analysis.txt`, `evidence/terraform-validate.txt`: Trivy 정적 분석, terraform fmt·validate 결과
- `evidence/m2-vip-probe-20261213.csv`: M2 측정 중 Bastion에서 VIP로 보낸 요청 원자료(시각, HTTP 코드. 000은 연결 불가)

알림이 떴을 때의 대응은 `docs/runbook.md`에 있다. 설계·구축 보고서는 `docs/REPORT.md`(원문)와 `docs/REPORT.pdf`에 있다. 서드파티 구성요소와 라이선스는 `THIRD_PARTY.md`, 작업 지침은 `CLAUDE.md`에 있다.

## AI 활용

`ai-log.md` 참고.

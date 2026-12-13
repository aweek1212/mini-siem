# THIRD_PARTY

본 프로젝트가 사용한 오픈소스/서드파티 구성요소. 모두 네트워크 서비스로 원본 그대로(미수정) 배포했으며 수정 소스를 재배포하지 않았으므로 AGPL/GPL의 소스 공개 의무는 본 배포에서 발생하지 않습니다.

| 구성요소 | 역할 | 버전 | 라이선스 | 출처 |
|---|---|---|---|---|
| Grafana Loki | 로그 저장·질의·룰러 | 최신 | AGPL-3.0 | https://github.com/grafana/loki |
| Grafana | 대시보드 | 최신 | AGPL-3.0 | https://github.com/grafana/grafana |
| Grafana Alloy | 로그 수집 에이전트 | 최신 | Apache-2.0 | https://github.com/grafana/alloy |
| Prometheus | 메트릭·알람 규칙 | 최신 | Apache-2.0 | https://github.com/prometheus/prometheus |
| Alertmanager | 알림 중복 제거·라우팅 | 최신 | Apache-2.0 | https://github.com/prometheus/alertmanager |
| node_exporter | 노드 메트릭 | 최신 | Apache-2.0 | https://github.com/prometheus/node_exporter |
| Nginx | TLS 종단·역방향 프록시·LB | apt | BSD-2-Clause | https://nginx.org |
| Keepalived | VIP 페일오버(VRRP) | apt | GPL-2.0-or-later | https://github.com/acassen/keepalived |
| fail2ban | 무차별대입 차단 | apt | GPL-2.0-or-later | https://github.com/fail2ban/fail2ban |
| auditd | 파일 변조 감사 | apt | GPL-2.0 | https://github.com/linux-audit/audit-userspace |
| UFW | 호스트 방화벽 | apt | GPL-3.0 | https://launchpad.net/ufw |
| rsyslog | 시스템 로그 | apt (8.2312) | GPL-3.0 / Apache-2.0 | https://www.rsyslog.com |
| chrony | 시각 동기화 | apt (4.5) | GPL-2.0 | https://chrony-project.org |
| OpenSSH | 원격 접속 | apt | BSD | https://www.openssh.com |
| Ubuntu Server LTS | 기반 OS | 24.04 | 복합 | https://ubuntu.com |
| Terraform | IaC | 1.16.x | BUSL-1.1 | https://github.com/hashicorp/terraform |
| terraform-provider-cloudstack | CloudStack 프로비저닝 | ~>0.5.0 | Apache-2.0 | https://github.com/cloudstack/terraform-provider-cloudstack |
| hashicorp/tls provider | 키·인증서 생성 | ~>4.0 | MPL-2.0 | https://github.com/hashicorp/terraform-provider-tls |
| hashicorp/random provider | 난수 | ~>3.6 | MPL-2.0 | https://github.com/hashicorp/terraform-provider-random |
| Trivy | IaC 정적 분석 | 최신 | Apache-2.0 | https://github.com/aquasecurity/trivy |
| THC Hydra | 시나리오1 재현 전용 시험도구(본인 격리망 VM 대상) | apt | AGPL-3.0 | https://github.com/vanhauser-thc/thc-hydra |

> Hydra는 보안 사고 재현 목적으로만, 본인 소유 격리 네트워크(web01/web02)에서만 사용했습니다. 타인 시스템·실제 개인정보를 대상으로 하지 않았습니다.

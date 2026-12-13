# 알림 대응 런북

알림의 `runbook` 주석이 이 문서의 앵커를 가리킨다. 알림마다 의미, 확인 방법, 대응 순서로 적는다.
Grafana는 Bastion SSH 터널(`https://localhost:8443`)로 들어가서 Explore에서 Loki/Prometheus 쿼리를 실행한다.

| 알림 | 심각도 | MITRE | 출처 | 앵커 |
| --- | --- | --- | --- | --- |
| SSHBruteForce | high | T1110.001 | Loki | [#ssh-brute-force](#ssh-brute-force) |
| SSHPasswordSpray | high | T1110.003 | Loki | [#password-spray](#password-spray) |
| SSHLoginFromAttackSource | critical | T1078 | Loki | [#compromised-account](#compromised-account) |
| LogTampering | critical | T1070.002 | Loki | [#log-tampering](#log-tampering) |
| AgentDown | high | T1562.006 | Prometheus | [#log-source-silent](#log-source-silent) |
| HostDown | high | - | Prometheus | [#host-down](#host-down) |
| IngestSLOBurnRateHigh | high | - | Prometheus | [#ingest-slo-burn](#ingest-slo-burn) |

---

<a id="ssh-brute-force"></a>
## SSHBruteForce — SSH 무차별 대입 (T1110.001)

- **의미**: 한 출발지 IP가 한 호스트에 5분 동안 SSH 비밀번호 실패를 10회 이상 냈다.
- **확인**
  - Loki: `{job="auth"} |= "Failed password"`에서 알림의 `src_ip`, `host`로 좁힌다.
  - 실패한 계정 이름과 시도 간격을 본다. 일정한 간격으로 빠르게 반복되면 자동화 도구다.
  - 같은 출발지에서 로그인에 성공한 기록이 있으면 [#compromised-account](#compromised-account)로 넘어간다.
- **대응**
  1. 출발지를 차단한다(fail2ban 상태 확인, 또는 `ufw deny from <src_ip>`).
  2. 대상 계정을 점검한다: 비밀번호 인증이 꼭 필요한지, 비밀번호가 약하지 않은지.
  3. 비밀번호 인증을 끈 상태(`harden_web=true`)로 되돌린다.

<a id="password-spray"></a>
## SSHPasswordSpray — 패스워드 스프레이 (T1110.003)

- **의미**: 한 출발지가 5분 동안 서로 다른 계정 5개 이상에 로그인을 실패했다(계정 여러 개에 흔한 비밀번호 하나).
- **확인**
  - Loki: `{job="auth"} |= "Failed password"`에서 `src_ip`로 좁혀 계정 이름 분포를 본다.
  - 이 알림에는 `host` 라벨이 없다(출발지 기준으로 묶음). 대상 호스트는 로그에서 확인한다.
- **대응**
  1. 출발지를 차단한다.
  2. 계정 잠금 정책과 쓰지 않는 계정이 남아 있는지 점검한다.
  3. 시도된 계정 중 실제로 있는 계정은 비밀번호를 바꾼다.

<a id="compromised-account"></a>
## SSHLoginFromAttackSource — 대입 실패 뒤 로그인 성공 (T1078)

- **의미**: 10분 안에 실패를 10회 이상 낸 출발지가 같은 기간에 비밀번호 로그인에 성공했다. 계정이 탈취됐을 가능성이 높다.
- **확인**
  - Loki: `{job="auth"} |= "Accepted password"`에서 `src_ip`, `host`, 계정 이름을 확인한다.
  - 로그인 뒤 그 세션이 한 일을 확인한다: `{job="audit", host="<host>"}`, sudo 사용, 파일 변경.
- **대응**
  1. 세션을 끊고 계정을 잠근다(`pkill -u <user>`, `usermod -L <user>`).
  2. 출발지를 차단하고, 같은 비밀번호를 쓰는 다른 계정과 호스트의 비밀번호를 바꾼다.
  3. 침해 범위를 조사한다: 새 키(`authorized_keys`), cron, 새 계정, 바뀐 바이너리.
  4. 필요하면 호스트를 격리한 뒤 다시 만든다(`terraform apply -replace=...`).

<a id="log-tampering"></a>
## LogTampering — 로그 삭제·변조 (T1070.002)

- **의미**: 사람이 로그인한 세션(auid ≥ 1000)이 `/var/log` 아래 로그를 지우거나 옮겼다. 또는 핵심 로그(auth.log, syslog, audit.log)를 비우거나 직접 썼다. Alloy 설정을 바꿔도 이 알림이 뜬다(`key=agenttamper`).
- **확인**
  - Loki: `{job="audit", host="<host>"} |= "type=SYSCALL" |~ "key=\"(logtamper|agenttamper)\""`
  - 같은 이벤트의 `auid`(누가), `exe`·`comm`(무엇으로), `name`(어떤 파일)을 본다.
  - 감사 규칙을 다시 읽어 들이거나 부팅할 때 남는 `type=CONFIG_CHANGE` 로그는 규칙 변경 기록일 뿐이다. 그래서 탐지에서 뺐다.
- **대응**
  1. 중앙 사본으로 대조한다. 로그는 Loki 두 대(siem01·siem02)에 이미 들어가 있으므로, 지워진 구간을 Loki에서 확인한다.
  2. 해당 호스트를 조사한다: 작업한 계정의 세션 기록, 같은 시각의 다른 알림.
  3. 권한 없는 작업이면 [#compromised-account](#compromised-account) 절차로 넘어간다.

<a id="log-source-silent"></a>
## AgentDown — 수집 에이전트 중단 (T1562.006)

- **의미**: Prometheus가 2분 넘게 호스트의 Alloy를 수집하지 못했다(`up{job="alloy"} == 0`). 그 호스트의 로그가 SIEM에 들어오지 않는 중이다.
- **확인**
  - `ssh <host> 'systemctl status alloy'`, `journalctl -u alloy -n 50`.
  - 호스트 자체가 죽었는지 확인한다(같은 호스트에 [HostDown](#host-down)이 함께 떴는지).
  - LB 경로를 점검한다: VIP(192.168.10.10) 응답, 3101/3102 TLS, basic auth 실패 로그.
- **대응**
  1. `sudo systemctl restart alloy`.
  2. 누가 멈췄는지 확인한다: audit `key=svcctl`(systemctl 실행), `key=agenttamper`(설정 변경).
  3. 의도하지 않은 중단이면 공격자의 방어 회피로 보고 그 호스트를 조사한다.

<a id="host-down"></a>
## HostDown — 호스트 응답 없음

- **의미**: 1분 넘게 node_exporter 수집에 실패했다(`up{job="node"} == 0`). 호스트가 꺼졌거나 네트워크·방화벽 문제다.
- **확인**: Bastion에서 `ssh <host>`. CloudStack 콘솔에서 VM 상태를 본다. 같은 시각의 AgentDown을 확인한다.
- **대응**: VM을 기동하거나 네트워크를 복구한다. SIEM 노드라면 남은 노드가 수집과 탐지를 이어받는지 확인한다(이중 쓰기, Alertmanager 클러스터).

<a id="ingest-slo-burn"></a>
## IngestSLOBurnRateHigh — 수집 성공률 SLO 소진

- **의미**: 수집 성공률(목표 0.995)의 오류 예산을 14.4배 속도로 쓰고 있다. 즉 에이전트가 버리는 줄이 5분 평균 7.2% 이상이다.
- **확인**: Prometheus `siem:ingest_success:ratio5m`, `siem:agent_dropped_lines:rate5m`, `siem:loki_received_lines:rate1m`. 어느 호스트에서 줄을 버리는지, Loki 두 대가 모두 받고 있는지 본다.
- **대응**: Loki·LB 상태와 디스크 여유를 확인한다. 부하가 원인이면 수집량을 줄이거나 Loki 자원을 늘린다.

#!/bin/sh
# 모든 VM 공통 초기 설정. cloud-init runcmd 가 첫 부팅에 한 번 실행한다.
set -eu
export DEBIAN_FRONTEND=noninteractive

# 1) 호스트 방화벽과 SSH 설정을 먼저 적용한다
/usr/local/sbin/siem-ufw.sh
systemctl restart ssh

# 2) 감사 규칙 적용
augenrules --load || true
systemctl enable --now auditd chrony rsyslog

# 3) Grafana 저장소에서 수집 에이전트(Alloy)를 설치한다
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -q
apt-get install -y -q -o Dpkg::Options::=--force-confold alloy

# 4) 에이전트가 로그와 비밀번호 파일을 읽을 수 있게 한다
usermod -aG adm alloy
chgrp alloy /etc/alloy/push.pass
systemctl enable alloy
systemctl restart alloy

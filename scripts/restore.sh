#!/bin/sh
# 복원: Bastion의 백업을 siem 노드로 올려 복원하고 검증한다. RPO/RTO 실측용.
# bastion에서 실행한다.
NODE="${1:-siem01}"
BK=$(ls -t /srv/backup/"$NODE"-*.tar.gz | head -1)
echo "T0(incident)=$(date -u +%FT%TZ)"
echo "사용할 백업: $BK"
sha256sum -c "${BK%.tar.gz}.sha256" || { echo "체크섬 불일치"; exit 1; }
ssh "$NODE" 'sudo systemctl stop loki && sudo rm -rf /var/lib/loki && sudo mkdir -p /var/lib/loki'
cat "$BK" | ssh "$NODE" 'sudo tar -C /var/lib -xzf -'
ssh "$NODE" 'sudo chown -R loki /var/lib/loki && sudo systemctl start loki'
echo "T1(restored)=$(date -u +%FT%TZ)"
echo "RPO = T0 - backup_utc,  RTO = T1 - T0"

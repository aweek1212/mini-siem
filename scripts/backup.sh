#!/bin/sh
# 백업: siem 노드의 Loki 데이터를 tar + sha256으로 묶어 Bastion에 보낸다. (14주차 방식)
# bastion에서 실행한다. append-only 디렉터리라 덮어쓰기/삭제가 안 된다.
NODE="${1:-siem01}"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
DEST=/srv/backup
ssh "$NODE" 'sudo tar -C /var/lib -czf - loki' > "/tmp/$NODE-$STAMP.tar.gz"
sha256sum "/tmp/$NODE-$STAMP.tar.gz" | tee "/tmp/$NODE-$STAMP.sha256"
sudo install -m 0444 "/tmp/$NODE-$STAMP.tar.gz" "$DEST/"
sudo install -m 0444 "/tmp/$NODE-$STAMP.sha256" "$DEST/"
printf 'backup_utc=%s\n' "$STAMP" | sudo tee "$DEST/$NODE-$STAMP.meta"
echo "백업 완료: $DEST/$NODE-$STAMP.tar.gz"

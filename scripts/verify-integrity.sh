#!/bin/sh
# 무결성: 하루치 로그 덩어리의 sha256 목록을 Bastion에 보관한 뒤,
# 한 줄을 바꿔 변조가 탐지되는지 본다. 시나리오 3 보조.
NODE="${1:-siem01}"
ssh "$NODE" 'sudo find /var/lib/loki/chunks -type f -newermt "-24 hours" -exec sha256sum {} +' \
  | sudo tee "/srv/backup/integrity-$NODE-$(date -u +%Y%m%dT%H%M%SZ).txt" >/dev/null
echo "무결성 기준 목록 저장 완료. 나중에 같은 명령으로 다시 만들어 diff 로 비교한다."

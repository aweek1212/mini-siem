#!/bin/sh
# 수집 부하 테스트. web01/web02에서 가짜 syslog 줄을 단계별로 만들어 수집 한계를 잰다.
# 본인 환경 전용. 사용: bastion에서 ssh web01 'sudo sh -s' < loadgen.sh RATE SECONDS
RATE="${1:-500}"; SECONDS_="${2:-600}"
end=$(( $(date +%s) + SECONDS_ ))
host=$(hostname)
i=0
while [ "$(date +%s)" -lt "$end" ]; do
  start=$(date +%s%N)
  n=0
  while [ "$n" -lt "$RATE" ]; do
    i=$((i+1)); n=$((n+1))
    logger -t loadgen "synthetic line seq=$i host=$host"
  done
  # 1초에 맞춰 쉰다
  spent=$(( ($(date +%s%N) - start) / 1000000 ))
  [ "$spent" -lt 1000 ] && sleep "$(awk "BEGIN{print (1000-$spent)/1000}")"
done
echo "sent about $i lines at ${RATE}/s target"

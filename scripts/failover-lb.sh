#!/bin/sh
# LB 페일오버 측정. lb01의 Keepalived를 멈추고 VIP가 lb02로 넘어가는 시간과
# 그동안 놓친 요청 수를 잰다. bastion에서 실행한다 (VIP로 가는 터널 필요).
VIP="${1:-192.168.10.10}"
OUT=/tmp/failover-lb.csv
echo "ts,code" > "$OUT"
( while true; do
    c=$(curl -ks -o /dev/null -w '%{http_code}' --max-time 1 "https://$VIP/api/health")
    echo "$(date +%s.%N),$c" >> "$OUT"
    sleep 0.2
  done ) &
probe=$!
sleep 5
echo "== lb01 Keepalived 중지"; ssh lb01 'sudo systemctl stop keepalived'; t0=$(date +%s.%N)
sleep 20
echo "== lb01 Keepalived 복구"; ssh lb01 'sudo systemctl start keepalived'
sleep 15
kill "$probe"
fail=$(awk -F, 'NR>1 && $2!="200"{c++} END{print c+0}' "$OUT")
echo "T0(stop)=$t0  실패 요청 수=$fail (요청 간격 0.2s)"
echo "VIP 전환 시간 ~= 실패 요청 수 x 0.2s"

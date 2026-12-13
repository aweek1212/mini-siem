#!/bin/sh
# SIEM 노드 페일오버. 부하를 거는 동안 siem01을 재시작하고,
# 수집 누락과 알림 중복 여부를 본다. bastion에서 실행한다.
echo "== web01에 500 lines/s 부하 시작 (백그라운드)"
ssh web01 'sudo sh -s' < "$(dirname "$0")/loadgen.sh" 500 180 &
sleep 10
echo "== siem01 재부팅"; ssh siem01 'sudo systemctl reboot' || true; t0=$(date +%s)
echo "T0(reboot)=$t0"
echo "복구 뒤 확인:"
echo "  1) siem02에 그동안의 로그가 다 있는지: ssh siem02 'logcli query ...' 또는 Grafana"
echo "  2) 두 Loki의 수신 줄 수 차이: curl siemXX:3100/metrics | grep loki_distributor_lines_received_total"
echo "  3) 알림이 1회만 왔는지: ssh bastion 'cat /var/log/alert-sink.log'"
wait

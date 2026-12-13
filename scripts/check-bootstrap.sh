#!/bin/sh
# 모든 VM의 초기 설정이 끝났는지, 보안 설정이 실제로 적용됐는지 확인한다.
# 사용: ~/.ssh/config 에 terraform output ssh_config 를 넣은 뒤 실행한다.
HOSTS="${*:-bastion lb01 lb02 siem01 siem02 web01 web02}"
for h in $HOSTS; do
  [ "$h" = "bastion" ] && t="siem-bastion" || t="$h"
  printf '%-8s ' "$h"
  ssh -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "$t" '
    done_=no; [ -f /var/lib/siem-bootstrap.done ] && done_=yes
    ufw_=$(sudo ufw status | head -1 | cut -d" " -f2)
    pw_=$(sudo sshd -T 2>/dev/null | awk "/^passwordauthentication/{print \$2}")
    alloy_=$(systemctl is-active alloy 2>/dev/null)
    ci_=$(cloud-init status 2>/dev/null | awk "{print \$2}")
    echo "cloud-init=$ci_ bootstrap=$done_ ufw=$ufw_ ssh_password=$pw_ alloy=$alloy_"
  ' 2>/dev/null || echo "접속 실패"
done
echo
echo "기대값: cloud-init=done bootstrap=yes ufw=active ssh_password=no alloy=active"

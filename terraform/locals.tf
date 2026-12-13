locals {
  net_cidr = "192.168.10.0/24"
  gateway  = "192.168.10.1"
  vip      = "192.168.10.10"

  all_hosts = {
    bastion  = { ip = "192.168.10.5", role = "bastion", size = "small" }
    lb01     = { ip = "192.168.10.11", role = "lb", size = "small" }
    lb02     = { ip = "192.168.10.12", role = "lb", size = "small" }
    siem01   = { ip = "192.168.10.21", role = "siem", size = "medium" }
    siem02   = { ip = "192.168.10.22", role = "siem", size = "medium" }
    web01    = { ip = "192.168.10.31", role = "web", size = "small" }
    web02    = { ip = "192.168.10.32", role = "web", size = "small" }
    attack01 = { ip = "192.168.10.99", role = "attack", size = "small" }
  }

  hosts = { for k, v in local.all_hosts : k => v if k != "attack01" || var.enable_attack_vm }

  offering_ids = {
    small  = data.cloudstack_service_offering.small.id
    medium = data.cloudstack_service_offering.medium.id
  }

  ip = { for k, v in local.all_hosts : k => v.ip }

  peer = {
    lb01   = local.ip.lb02
    lb02   = local.ip.lb01
    siem01 = local.ip.siem02
    siem02 = local.ip.siem01
  }

  # 감시 대상 호스트 (공격용 VM은 로그 끊김 감시에서 뺀다)
  monitored_hosts = [for k, v in local.all_hosts : k if v.role != "attack"]
  node_targets    = { for k, v in local.hosts : k => v.ip if v.role != "attack" }
  siem_targets    = { siem01 = local.ip.siem01, siem02 = local.ip.siem02 }

  # ---------------------------------------------------------------------------
  # 호스트 방화벽(ufw) 규칙: 보안 그룹 역할. 인바운드는 허용 목록 방식이다.
  # ---------------------------------------------------------------------------
  ufw_common = [
    "ufw allow from ${local.ip.siem01} to any port 9100,12345 proto tcp comment 'metrics from siem01'",
    "ufw allow from ${local.ip.siem02} to any port 9100,12345 proto tcp comment 'metrics from siem02'",
  ]

  ufw_ssh_from_bastion = ["ufw allow from ${local.ip.bastion} to any port 22 proto tcp comment 'ssh from bastion'"]

  ufw_by_role = {
    bastion = [
      # 가상 라우터의 포트포워딩으로 들어오는 SSH. 출발지는 경계 방화벽(admin_cidr)이 거른다.
      "ufw allow 22/tcp comment 'ssh via port forward'",
      "ufw allow from ${local.ip.siem01} to any port 9099 proto tcp comment 'alert sink'",
      "ufw allow from ${local.ip.siem02} to any port 9099 proto tcp comment 'alert sink'",
    ]
    lb = [
      "ufw allow from ${local.ip.bastion} to any port 443 proto tcp comment 'grafana via bastion tunnel'",
      "ufw allow from ${local.net_cidr} to any port 3101,3102 proto tcp comment 'log ingest (tls + auth)'",
    ]
    siem = [
      "ufw allow from ${local.ip.lb01} to any port 3100,3000 proto tcp comment 'from lb01'",
      "ufw allow from ${local.ip.lb02} to any port 3100,3000 proto tcp comment 'from lb02'",
    ]
    web = [
      "ufw allow from ${local.net_cidr} to any port 80 proto tcp comment 'web service'",
      "ufw allow from ${local.ip.attack01} to any port 22 proto tcp comment 'scenario: attack source'",
    ]
    attack = []
  }

  ufw_by_host = {
    # VRRP 광고(프로토콜 112, 멀티캐스트)를 상대 LB에서만 받는다
    lb01 = ["ufw allow from ${local.ip.lb02} comment 'vrrp peer'"]
    lb02 = ["ufw allow from ${local.ip.lb01} comment 'vrrp peer'"]
    siem01 = [
      "ufw allow from ${local.ip.siem02} to any port 9093,9094,9090,3100 proto tcp comment 'siem peer'",
      "ufw allow from ${local.ip.siem02} to any port 9094 proto udp comment 'alertmanager gossip'",
    ]
    siem02 = [
      "ufw allow from ${local.ip.siem01} to any port 9093,9094,9090,3100 proto tcp comment 'siem peer'",
      "ufw allow from ${local.ip.siem01} to any port 9094 proto udp comment 'alertmanager gossip'",
    ]
  }

  ufw_script = {
    for k, v in local.hosts : k => join("\n", concat(
      ["#!/bin/sh", "set -eu", "ufw --force reset", "ufw default deny incoming", "ufw default allow outgoing"],
      v.role == "bastion" ? [] : local.ufw_ssh_from_bastion,
      local.ufw_common,
      local.ufw_by_role[v.role],
      lookup(local.ufw_by_host, k, []),
      ["ufw --force enable", ""],
    ))
  }
}

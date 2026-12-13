# 격리 네트워크 하나. VM 사이 격리는 호스트 방화벽(ufw)이 맡는다 (locals.tf 의 ufw 규칙).
resource "cloudstack_network" "siem" {
  name             = "${var.name_prefix}-net"
  display_text     = "mini SIEM isolated network"
  cidr             = local.net_cidr
  gateway          = local.gateway
  network_offering = var.network_offering
  zone             = data.cloudstack_zone.this.name
  source_nat_ip    = true
}

# 아웃바운드: 기본 정책이 Deny 라서 필요한 포트만 연다.
resource "cloudstack_egress_firewall" "siem" {
  network_id = cloudstack_network.siem.id

  # 패키지 저장소, 알림 웹훅
  rule {
    cidr_list = [local.net_cidr]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  # DNS, NTP (로그 시각이 틀리면 상관 분석이 깨진다)
  rule {
    cidr_list = [local.net_cidr]
    protocol  = "udp"
    ports     = ["53", "123"]
  }

  rule {
    cidr_list = [local.net_cidr]
    protocol  = "icmp"
    icmp_type = -1
    icmp_code = -1
  }
}

# 인바운드: 밖에서 들어오는 문은 Bastion SSH 하나뿐이다.
# Grafana(VIP:443)는 Bastion을 거치는 SSH 터널로만 본다.
resource "cloudstack_firewall" "bastion_ssh" {
  ip_address_id = cloudstack_network.siem.source_nat_ip_id

  rule {
    cidr_list = [var.admin_cidr]
    protocol  = "tcp"
    ports     = [tostring(var.bastion_public_port)]
  }
}

resource "cloudstack_port_forward" "bastion_ssh" {
  ip_address_id = cloudstack_network.siem.source_nat_ip_id

  forward {
    protocol           = "tcp"
    private_port       = 22
    public_port        = var.bastion_public_port
    virtual_machine_id = module.vm["bastion"].id
  }
}

module "vm" {
  source   = "./modules/vm"
  for_each = local.hosts

  name           = "${var.name_prefix}-${each.key}"
  zone           = data.cloudstack_zone.this.name
  template_id    = data.cloudstack_template.ubuntu.id
  offering_id    = local.offering_ids[each.value.size]
  network_id     = cloudstack_network.siem.id
  ip_address     = each.value.ip
  root_disk_size = var.root_disk_size
  # gzip으로 줄여 보낸다. CloudStack userdata 한도는 32KB이고 cloud-init은 gzip을 풀어 읽는다.
  user_data = base64gzip("#cloud-config\n${yamlencode(local.cloud_config[each.key])}")

  # Egress 규칙이 먼저 있어야 첫 부팅의 패키지 설치가 성공한다
  depends_on = [cloudstack_egress_firewall.siem]
}

output "public_ip" {
  description = "가상 라우터의 공용 IP (교내망 10.0.x.x). VPN을 연결한 상태에서만 닿는다"
  value       = cloudstack_network.siem.source_nat_ip_address
}

output "ssh_bastion" {
  description = "Bastion 접속 명령"
  value       = "ssh -i ~/.ssh/mini_siem -p ${var.bastion_public_port} ubuntu@${cloudstack_network.siem.source_nat_ip_address}"
}

output "ssh_config" {
  description = "~/.ssh/config 에 붙여 넣으면 'ssh siem01' 처럼 접속된다"
  value = join("\n", concat(
    [
      "Host siem-bastion",
      "  HostName ${cloudstack_network.siem.source_nat_ip_address}",
      "  Port ${var.bastion_public_port}",
      "  User ubuntu",
      "  IdentityFile ~/.ssh/mini_siem",
      "  LocalForward 8443 ${local.vip}:443",
    ],
    flatten([for k, v in local.hosts : [
      "Host ${k}",
      "  HostName ${v.ip}",
      "  User ubuntu",
      "  IdentityFile ~/.ssh/mini_siem",
      "  ProxyJump siem-bastion",
    ] if k != "bastion"]),
  ))
}

output "private_ips" {
  value = { for k, v in module.vm : k => v.ip_address }
}

output "grafana_url" {
  description = "Bastion에 접속한 동안(터널) 브라우저에서 연다. 사설 CA라 인증서 경고가 뜬다"
  value       = "https://localhost:8443"
}

output "grafana_admin_password" {
  description = "terraform output -raw grafana_admin_password 로 확인한다. 캡처에 넣지 않는다"
  value       = random_password.grafana_admin.result
  sensitive   = true
}

# 비밀 값은 Terraform이 만들고 tfstate에만 남는다. tfstate는 저장소와 제출물에 넣지 않는다.

resource "random_password" "push" {
  length  = 32
  special = false
}

resource "random_password" "grafana_admin" {
  length  = 24
  special = false
}

resource "random_password" "vrrp" {
  length  = 8
  special = false
}

# 사설 CA와 LB 서버 인증서. 에이전트는 이 CA만 믿는다.
resource "tls_private_key" "ca" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_self_signed_cert" "ca" {
  private_key_pem       = tls_private_key.ca.private_key_pem
  is_ca_certificate     = true
  validity_period_hours = 24 * 90
  allowed_uses          = ["cert_signing", "crl_signing"]

  subject {
    common_name  = "mini-siem lab CA"
    organization = "mini-siem"
  }
}

resource "tls_private_key" "lb" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_cert_request" "lb" {
  private_key_pem = tls_private_key.lb.private_key_pem
  ip_addresses    = [local.vip, local.hosts.lb01.ip, local.hosts.lb02.ip]
  dns_names       = ["siem.internal"]

  subject {
    common_name  = "siem.internal"
    organization = "mini-siem"
  }
}

resource "tls_locally_signed_cert" "lb" {
  cert_request_pem      = tls_cert_request.lb.cert_request_pem
  ca_private_key_pem    = tls_private_key.ca.private_key_pem
  ca_cert_pem           = tls_self_signed_cert.ca.cert_pem
  validity_period_hours = 24 * 90
  allowed_uses          = ["digital_signature", "key_encipherment", "server_auth"]
}

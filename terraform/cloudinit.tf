# VM 안의 설정은 전부 cloud-init이 한다. 수동 SSH 설정은 하지 않는다.
# 주의: cloud-init은 첫 부팅에만 실행된다. 설정을 바꾸면 해당 VM을 다시 만든다:
#   terraform apply -replace='module.vm["siem01"].cloudstack_instance.this'

locals {
  cfg = "${path.module}/../config"

  packages_common = ["ufw", "chrony", "auditd", "rsyslog", "curl", "gnupg", "prometheus-node-exporter"]

  packages_by_role = {
    bastion = ["python3"]
    lb      = ["nginx", "keepalived"]
    siem    = ["prometheus", "prometheus-alertmanager"]
    web     = ["nginx", "fail2ban"]
    attack  = ["hydra", "sshpass"]
  }

  # ---- 모든 VM 공통 파일 ----
  files_common = {
    for k, v in local.hosts : k => [
      {
        path        = "/etc/ssh/sshd_config.d/00-hardening.conf"
        permissions = "0644"
        # web의 "개선 전(취약)" 상태에서는 비밀번호 인증을 켠 설정을 쓴다 (시나리오 1 재현)
        content = (v.role == "web" && !var.harden_web) ? file("${local.cfg}/common/sshd-web-open.conf") : file("${local.cfg}/common/sshd-hardening.conf")
      },
      {
        path        = "/etc/audit/rules.d/siem.rules"
        permissions = "0640"
        content     = file("${local.cfg}/common/audit.rules")
      },
      {
        path        = "/usr/local/sbin/siem-ufw.sh"
        permissions = "0750"
        content     = local.ufw_script[k]
      },
      {
        path        = "/etc/alloy/config.alloy"
        permissions = "0644"
        content = templatefile("${local.cfg}/alloy/config.alloy.tftpl", {
          host = k
          role = v.role
          vip  = local.vip
        })
      },
      {
        path        = "/etc/alloy/ca.crt"
        permissions = "0644"
        content     = tls_self_signed_cert.ca.cert_pem
      },
      {
        path        = "/etc/alloy/push.pass"
        permissions = "0640"
        content     = random_password.push.result
      },
      {
        path        = "/etc/default/alloy"
        permissions = "0644"
        content     = <<-EOT
          CONFIG_FILE="/etc/alloy/config.alloy"
          CUSTOM_ARGS="--server.http.listen-addr=${v.ip}:12345"
          RESTART_ON_UPGRADE=true
        EOT
      },
      {
        path        = "/usr/local/sbin/siem-bootstrap-common.sh"
        permissions = "0750"
        content     = file("${local.cfg}/common/bootstrap-common.sh")
      },
    ]
  }

  # ---- 역할별 파일 ----
  files_lb = {
    for k, v in local.hosts : k => [
      {
        path        = "/etc/nginx/conf.d/siem-lb.conf"
        permissions = "0644"
        content = templatefile("${local.cfg}/nginx/siem-lb.conf.tftpl", {
          siem01_ip = local.ip.siem01
          siem02_ip = local.ip.siem02
        })
      },
      {
        path        = "/etc/nginx/tls/server.crt"
        permissions = "0644"
        content     = "${tls_locally_signed_cert.lb.cert_pem}${tls_self_signed_cert.ca.cert_pem}"
      },
      {
        path        = "/etc/nginx/tls/server.key"
        permissions = "0600"
        content     = tls_private_key.lb.private_key_pem
      },
      {
        path        = "/etc/nginx/push.pass"
        permissions = "0600"
        content     = random_password.push.result
      },
      {
        path        = "/etc/keepalived/keepalived.conf"
        permissions = "0600"
        content = templatefile("${local.cfg}/keepalived/keepalived.conf.tftpl", {
          host      = k
          interface = "__NIC__"
          priority  = k == "lb01" ? 110 : 100
          auth_pass = random_password.vrrp.result
          vip       = local.vip
        })
      },
    ] if v.role == "lb"
  }

  files_siem = {
    for k, v in local.hosts : k => [
      {
        path        = "/etc/loki/config.yml"
        permissions = "0644"
        content = templatefile("${local.cfg}/loki/config.yml.tftpl", {
          ip                = v.ip
          retention_hours   = var.retention_hours
          alertmanager_urls = "http://${local.ip.siem01}:9093,http://${local.ip.siem02}:9093"
        })
      },
      {
        path        = "/etc/loki/rules/fake/siem.yml"
        permissions = "0644"
        content = templatefile("${local.cfg}/loki/rules.yml.tftpl", {
          hosts = local.monitored_hosts
        })
      },
      {
        path        = "/etc/prometheus/alertmanager.yml"
        permissions = "0640"
        content = templatefile("${local.cfg}/alertmanager/alertmanager.yml.tftpl", {
          bastion_ip          = local.ip.bastion
          discord_webhook_url = var.alert_discord_webhook_url
        })
      },
      {
        path        = "/etc/default/prometheus-alertmanager"
        permissions = "0644"
        content     = "ARGS=\"--web.listen-address=${v.ip}:9093 --cluster.listen-address=${v.ip}:9094 --cluster.peer=${local.peer[k]}:9094\"\n"
      },
      {
        path        = "/etc/prometheus/prometheus.yml"
        permissions = "0644"
        content = templatefile("${local.cfg}/prometheus/prometheus.yml.tftpl", {
          host                 = k
          alertmanager_targets = "\"${local.ip.siem01}:9093\", \"${local.ip.siem02}:9093\""
          node_targets         = local.node_targets
          siem_targets         = local.siem_targets
        })
      },
      {
        path        = "/etc/prometheus/rules/slo.yml"
        permissions = "0644"
        content     = file("${local.cfg}/prometheus/slo-rules.yml")
      },
      {
        path        = "/etc/default/prometheus"
        permissions = "0644"
        content     = "ARGS=\"--web.listen-address=${v.ip}:9090 --storage.tsdb.retention.time=15d\"\n"
      },
      {
        path        = "/etc/grafana/provisioning/datasources/siem.yml"
        permissions = "0644"
        content = templatefile("${local.cfg}/grafana/datasources.yml.tftpl", {
          ip = v.ip
        })
      },
      {
        # Grafana 설정은 환경 변수로 준다. 관리자 비밀번호가 들어 있어 0600 이다.
        path        = "/etc/systemd/system/grafana-server.service.d/override.conf"
        permissions = "0600"
        content     = <<-EOT
          [Service]
          Environment=GF_SERVER_HTTP_ADDR=${v.ip}
          Environment=GF_SECURITY_ADMIN_PASSWORD=${random_password.grafana_admin.result}
          Environment=GF_AUTH_ANONYMOUS_ENABLED=false
          Environment=GF_USERS_ALLOW_SIGN_UP=false
          Environment=GF_ANALYTICS_REPORTING_ENABLED=false
          Environment=GF_ANALYTICS_CHECK_FOR_UPDATES=false
        EOT
      },
    ] if v.role == "siem"
  }

  files_bastion = {
    for k, v in local.hosts : k => [
      {
        path        = "/usr/local/bin/alert-sink.py"
        permissions = "0755"
        content     = file("${local.cfg}/common/alert-sink.py")
      },
      {
        path        = "/etc/systemd/system/alert-sink.service"
        permissions = "0644"
        content     = <<-EOT
          [Unit]
          Description=Alertmanager webhook sink (detection latency measurement)
          After=network-online.target

          [Service]
          ExecStart=/usr/bin/python3 /usr/local/bin/alert-sink.py ${v.ip}
          Restart=always

          [Install]
          WantedBy=multi-user.target
        EOT
      },
    ] if v.role == "bastion"
  }

  # ---- 역할별 마무리 명령 (공통 부트스트랩 뒤에 실행) ----
  runcmd_by_role = {
    bastion = [
      "mkdir -p /srv/backup && chmod 700 /srv/backup",
      "systemctl daemon-reload",
      "systemctl enable --now alert-sink.service",
    ]
    lb = [
      "rm -f /etc/nginx/sites-enabled/default",
      "printf 'agent:%s\\n' \"$(openssl passwd -apr1 -in /etc/nginx/push.pass)\" > /etc/nginx/siem.htpasswd",
      "chown root:www-data /etc/nginx/siem.htpasswd && chmod 640 /etc/nginx/siem.htpasswd",
      "nginx -t && systemctl restart nginx",
      # NIC 이름은 부팅 뒤 기본 경로에서 찾아 넣는다 (ens3 등)
      "sed -i \"s/__NIC__/$(ip -o -4 route show to default | awk '{print $5; exit}')/\" /etc/keepalived/keepalived.conf",
      "systemctl enable keepalived && systemctl restart keepalived",
    ]
    siem = [
      "mkdir -p /var/lib/loki",
      "DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confold loki grafana",
      "chown -R loki /var/lib/loki",
      "chgrp prometheus /etc/prometheus/alertmanager.yml",
      "systemctl daemon-reload",
      "systemctl enable loki grafana-server",
      "systemctl restart loki prometheus prometheus-alertmanager grafana-server",
    ]
    web = concat(
      ["systemctl enable --now nginx"],
      var.harden_web ? ["systemctl enable --now fail2ban"] : ["systemctl disable --now fail2ban || true"],
    )
    attack = []
  }

  cloud_config = {
    for k, v in local.hosts : k => {
      hostname          = k
      preserve_hostname = false
      manage_etc_hosts  = true
      # web의 취약 상태에서만 비밀번호 인증을 켠다
      ssh_pwauth = (v.role == "web" && !var.harden_web)
      users = concat(
        [
          {
            name                = "ubuntu"
            groups              = ["sudo", "adm"]
            shell               = "/bin/bash"
            sudo                = "ALL=(ALL) NOPASSWD:ALL"
            lock_passwd         = true
            ssh_authorized_keys = [trimspace(var.admin_ssh_public_key)]
          },
        ],
        # 시나리오 1 재현용 약한 계정. 취약 web에만 둔다.
        (v.role == "web" && !var.harden_web) ? [
          {
            name              = "testuser"
            shell             = "/bin/bash"
            lock_passwd       = false
            plain_text_passwd = var.weak_test_password
          },
        ] : [],
      )
      package_update = true
      packages       = concat(local.packages_common, local.packages_by_role[v.role])
      write_files = concat(
        local.files_common[k],
        lookup(local.files_lb, k, []),
        lookup(local.files_siem, k, []),
        lookup(local.files_bastion, k, []),
      )
      runcmd = concat(
        ["/usr/local/sbin/siem-bootstrap-common.sh"],
        local.runcmd_by_role[v.role],
        ["touch /var/lib/siem-bootstrap.done"],
      )
    }
  }
}

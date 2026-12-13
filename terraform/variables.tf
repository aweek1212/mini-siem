variable "api_url" {
  description = "CloudStack API 엔드포인트"
  type        = string
  default     = "https://dku.kloud.zone/client/api"
}

variable "api_key" {
  description = "API Key (환경 변수 TF_VAR_api_key 로 넣는다)"
  type        = string
  sensitive   = true
}

variable "secret_key" {
  description = "Secret Key (환경 변수 TF_VAR_secret_key 로 넣는다)"
  type        = string
  sensitive   = true
}

variable "name_prefix" {
  description = "VM·네트워크 이름 앞에 붙는 값. 계정 안에서 구분만 되면 된다"
  type        = string
  default     = "siem"
}

variable "admin_ssh_public_key" {
  description = "관리자 SSH 공개키 한 줄 (예: ~/.ssh/mini_siem.pub 의 내용). 모든 VM의 ubuntu 계정에 등록된다"
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-)", var.admin_ssh_public_key))
    error_message = "공개키(.pub) 한 줄을 넣어야 한다. 개인키를 넣지 않는다."
  }
}

variable "admin_cidr" {
  description = "Bastion SSH 접속 허용 출발지(공용 2222 → Bastion 22). VPN 경유 시 발신 주소가 10.0.0.10 으로 재작성되어(1주차 자료, Bastion auth.log 로 확인) 해당 /32 로 제한한다"
  type        = string
  # VPN 경유 시 발신 주소가 10.0.0.10 으로 재작성됨(1주차 자료). SSH 출발지를 VPN 재작성 주소로 제한.
  default = "10.0.0.10/32"
}

variable "bastion_public_port" {
  description = "가상 라우터 공용 IP에서 Bastion 22번으로 전달할 포트"
  type        = number
  default     = 2222
}

variable "network_offering" {
  description = "Isolated Network 오퍼링 이름 (1주차 실습에서 쓴 값)"
  type        = string
  default     = "DefaultIsolatedNetworkOfferingWithSourceNatService"
}

variable "zone_name" {
  type    = string
  default = "DKU"
}

variable "template_regex" {
  description = "템플릿 이름 정규식. 앵커가 없으면 VSCode·Jupyter 템플릿이 걸릴 수 있다"
  type        = string
  default     = "^Ubuntu_24.04$"
}

variable "root_disk_size" {
  description = "루트 디스크 크기(GB). 8대 x 20 = 160GiB, 한도 240GiB"
  type        = number
  default     = 20
}

variable "retention_hours" {
  description = "Loki 로그 보존 시간. 실습 환경 30일"
  type        = number
  default     = 720
}

variable "alert_discord_webhook_url" {
  description = "탐지 알림을 받을 Discord 웹훅 주소. 비워 두면 Bastion의 알림 수신기에만 기록된다"
  type        = string
  default     = ""
  sensitive   = true
}

variable "enable_attack_vm" {
  description = "공격 재현용 VM(attack01)을 만들지 여부. 시나리오가 끝나면 false 로 바꿔 지운다"
  type        = bool
  default     = true
}

variable "harden_web" {
  description = "web01·web02를 안전 상태로 둘지. true(기본)=비밀번호 인증 차단·fail2ban 동작(개선 후). false=시나리오 1 재현용 취약 상태(비밀번호 인증 허용·약한 testuser·fail2ban 꺼짐)"
  type        = bool
  default     = true
}

# 시나리오1 재현 전용 합성값. 실제 자격증명 아님. harden_web=true(기본)이면 testuser 자체가 생성되지 않음.
variable "weak_test_password" {
  description = "시나리오 재현용 약한 계정(testuser) 비밀번호. 공격 사전의 마지막 항목과 같아야 '실패 뒤 성공'이 재현된다. 실습 전용이라 민감하지 않다"
  type        = string
  default     = "dku2026!"
}

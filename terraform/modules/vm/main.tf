terraform {
  required_providers {
    cloudstack = {
      source = "cloudstack/cloudstack"
    }
  }
}

variable "name" { type = string }
variable "zone" { type = string }
variable "template_id" { type = string }
variable "offering_id" { type = string }
variable "network_id" { type = string }
variable "ip_address" { type = string }
variable "root_disk_size" { type = number }

variable "user_data" {
  type      = string
  sensitive = true
}

resource "cloudstack_instance" "this" {
  name             = var.name
  display_name     = var.name
  service_offering = var.offering_id
  network_id       = var.network_id
  ip_address       = var.ip_address
  template         = var.template_id
  zone             = var.zone
  root_disk_size   = var.root_disk_size
  user_data        = var.user_data

  # destroy 때 휴지통에 남기지 않는다. 남으면 볼륨이 한도를 계속 차지한다.
  expunge = true
}

output "id" {
  value = cloudstack_instance.this.id
}

output "ip_address" {
  value = cloudstack_instance.this.ip_address
}

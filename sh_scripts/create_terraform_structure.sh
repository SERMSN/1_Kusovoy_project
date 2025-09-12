#!/bin/bash

# Скрипт создания структуры проекта Terraform для Yandex Cloud

set -e

# Создаем корневую директорию
mkdir -p terraform/modules/{network,web,monitoring,logging,backup}

# Создаем основные файлы в корне
cat > terraform/providers.tf << 'EOF'
terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.95.0"
    }
  }
}

provider "yandex" {
  token     = var.yc_token
  cloud_id  = var.yc_cloud_id
  folder_id = var.yc_folder_id
  zone      = var.yc_zone
}
EOF

cat > terraform/variables.tf << 'EOF'
variable "yc_token" {
  description = "Yandex Cloud OAuth token"
  type        = string
  sensitive   = true
}

variable "yc_cloud_id" {
  description = "Yandex Cloud ID"
  type        = string
}

variable "yc_folder_id" {
  description = "Yandex Cloud Folder ID"
  type        = string
}

variable "yc_image_id" {
  description = "Yandex Cloud Image ID"
  type        = string
  default     = "fd8vsghfu10ev5gdatkh"
}

variable "yc_zone" {
  description = "Zone"
  type        = string
  default     = "ru-central1-a"
}

variable "ssh_public_key" {
  description = "SSH public key for VM access"
  type        = string
}

variable "bastion_ssh_cidr" {
  description = "CIDR for bastion SSH access"
  type        = string
  default     = "0.0.0.0/0"
}
EOF

cat > terraform/terraform.tfvars << 'EOF'
yc_token        = "y0__xDR2fYlGMHdEyDX4"
yc_cloud_id     = "b1g4u08kmhkhn7n929"
yc_folder_id    = "b1gsjli4q63fcdrigt"
yc_image_id     = "fd8vsghfu10ev5gdatkh"
yc_zone         = "ru-central1-a"
ssh_public_key  = "/home/msn/.ssh/id_ed255.pub"
bastion_ssh_cidr = "0.0.0.0/0"
EOF

cat > terraform/main.tf << 'EOF'
# Создаем сеть
module "network" {
  source = "./modules/network"
  
  network_name    = "web-network"
  public_subnets = {
    "ru-central1-a" = "192.168.10.0/24"
    "ru-central1-b" = "192.168.20.0/24"
  }
  private_subnets = {
    "ru-central1-a" = "192.168.30.0/24"
    "ru-central1-b" = "192.168.40.0/24"
  }
  bastion_ssh_cidr = var.bastion_ssh_cidr
  yc_image_id      = var.yc_image_id
  ssh_public_key   = var.ssh_public_key
}

# Создаем веб-сервера
module "web" {
  source = "./modules/web"
  
  network_id          = module.network.network_id
  public_subnet_ids   = module.network.public_subnet_ids
  private_subnet_ids  = module.network.private_subnet_ids
  bastion_sg_id       = module.network.bastion_sg_id
  yc_image_id         = var.yc_image_id
  ssh_public_key      = var.ssh_public_key
}

# Создаем мониторинг
module "monitoring" {
  source = "./modules/monitoring"
  
  network_id          = module.network.network_id
  public_subnet_ids   = module.network.public_subnet_ids
  bastion_sg_id       = module.network.bastion_sg_id
  web_server_ips      = module.web.web_server_private_ips
  yc_image_id         = var.yc_image_id
  ssh_public_key      = var.ssh_public_key
}

# Создаем систему логирования
module "logging" {
  source = "./modules/logging"
  
  network_id          = module.network.network_id
  public_subnet_ids   = module.network.public_subnet_ids
  private_subnet_ids  = module.network.private_subnet_ids
  bastion_sg_id       = module.network.bastion_sg_id
  web_server_ips      = module.web.web_server_private_ips
  yc_image_id         = var.yc_image_id
  ssh_public_key      = var.ssh_public_key
}

# Настраиваем резервное копирование
module "backup" {
  source = "./modules/backup"
  
  vm_ids = concat(
    module.web.vm_ids,
    module.monitoring.vm_ids,
    module.logging.vm_ids
  )
}
EOF

cat > terraform/outputs.tf << 'EOF'
output "web_server_public_ips" {
  value = module.web.web_server_public_ips
}

output "web_server_private_ips" {
  value = module.web.web_server_private_ips
}

output "load_balancer_ip" {
  value = module.web.load_balancer_ip
}

output "zabbix_server_ip" {
  value = module.monitoring.zabbix_server_ip
}

output "kibana_server_ip" {
  value = module.logging.kibana_server_ip
}

output "bastion_host_ip" {
  value = module.network.bastion_host_ip
}

output "elasticsearch_ip" {
  value = module.logging.elasticsearch_ip
}
EOF

cat > terraform/cloud-init.yml << 'EOF'
#cloud-config
package_update: true
package_upgrade: true

packages:
  - nginx

users:
  - name: admin
    groups: sudo
    shell: /bin/bash
    sudo: ['ALL=(ALL) NOPASSWD:ALL']
    ssh-authorized-keys:
      - ${ssh_public_key}

runcmd:
  - systemctl enable nginx
  - systemctl start nginx
EOF

# Создаем модуль Network
cat > terraform/modules/network/main.tf << 'EOF'
# Переменные модуля
variable "network_name" { type = string }
variable "public_subnets" { type = map(string) }
variable "private_subnets" { type = map(string) }
variable "bastion_ssh_cidr" { type = string }
variable "yc_image_id" { type = string }
variable "ssh_public_key" { type = string }

# Ресурсы
resource "yandex_vpc_network" "network" {
  name = var.network_name
}

resource "yandex_vpc_subnet" "public" {
  for_each = var.public_subnets

  name           = "public-${each.key}"
  zone           = each.key
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = [each.value]
}

resource "yandex_vpc_subnet" "private" {
  for_each = var.private_subnets

  name           = "private-${each.key}"
  zone           = each.key
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = [each.value]
}

resource "yandex_vpc_security_group" "bastion" {
  name        = "bastion-sg"
  network_id  = yandex_vpc_network.network.id

  ingress {
    protocol    = "TCP"
    port        = 22
    description = "SSH from anywhere"
    cidr_blocks = [var.bastion_ssh_cidr]
  }

  egress {
    protocol    = "ANY"
    from_port   = 0
    to_port     = 65535
    description = "Outbound to all"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "bastion" {
  name        = "bastion-host"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores  = 2
    memory = 2
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 10
    }
  }

  network_interface {
    subnet_id = values(yandex_vpc_subnet.public)[0].id
    nat       = true
    security_group_ids = [yandex_vpc_security_group.bastion.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key)}"
  }
}

# Outputs
output "network_id" { value = yandex_vpc_network.network.id }
output "public_subnet_ids" { value = { for k, v in yandex_vpc_subnet.public : k => v.id } }
output "private_subnet_ids" { value = { for k, v in yandex_vpc_subnet.private : k => v.id } }
output "bastion_sg_id" { value = yandex_vpc_security_group.bastion.id }
output "bastion_host_ip" { value = yandex_compute_instance.bastion.network_interface.0.nat_ip_address }
EOF

# Создаем модуль Web
cat > terraform/modules/web/main.tf << 'EOF'
# Переменные
variable "network_id" { type = string }
variable "public_subnet_ids" { type = map(string) }
variable "private_subnet_ids" { type = map(string) }
variable "bastion_sg_id" { type = string }
variable "yc_image_id" { type = string }
variable "ssh_public_key" { type = string }

# Ресурсы
resource "yandex_compute_instance" "web_server" {
  for_each = var.public_subnet_ids

  name        = "web-server-${each.key}"
  platform_id = "standard-v3"
  zone        = each.key

  resources {
    cores  = 2
    memory = 2
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 10
    }
  }

  network_interface {
    subnet_id = each.value
    nat       = true
    security_group_ids = [yandex_vpc_security_group.web.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key)}"
    user-data = file("${path.module}/../../cloud-init.yml")
  }
}

resource "yandex_vpc_security_group" "web" {
  name        = "web-sg"
  network_id  = var.network_id

  ingress {
    protocol       = "TCP"
    port           = 80
    description    = "HTTP from ALB"
    security_group_ids = [yandex_vpc_security_group.alb.id]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    description    = "SSH from bastion"
    security_group_ids = [var.bastion_sg_id]
  }
}

resource "yandex_vpc_security_group" "alb" {
  name        = "alb-sg"
  network_id  = var.network_id

  ingress {
    protocol    = "TCP"
    port        = 80
    description = "HTTP from internet"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol    = "TCP"
    port        = 80
    description = "HTTP to web servers"
    security_group_ids = [yandex_vpc_security_group.web.id]
  }
}

resource "yandex_alb_target_group" "web_servers" {
  name = "web-servers-tg"

  dynamic "target" {
    for_each = yandex_compute_instance.web_server
    content {
      subnet_id  = target.value.network_interface.0.subnet_id
      ip_address = target.value.network_interface.0.ip_address
    }
  }
}

resource "yandex_alb_backend_group" "web_backend" {
  name = "web-backend-group"

  http_backend {
    name             = "web-http-backend"
    weight           = 1
    port             = 80
    target_group_ids = [yandex_alb_target_group.web_servers.id]

    healthcheck {
      timeout             = "10s"
      interval            = "15s"
      healthy_threshold   = 3
      unhealthy_threshold = 5
      http_healthcheck {
        path = "/"
      }
    }
  }
}

resource "yandex_alb_http_router" "web_router" {
  name = "web-http-router"
}

resource "yandex_alb_virtual_host" "web_virtual_host" {
  name           = "web-virtual-host"
  http_router_id = yandex_alb_http_router.web_router.id

  route {
    name = "root-route"
    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.web_backend.id
      }
    }
  }
}

resource "yandex_alb_load_balancer" "web_balancer" {
  name        = "web-alb-balancer"
  network_id  = var.network_id

  allocation_policy {
    dynamic "location" {
      for_each = var.public_subnet_ids
      content {
        zone_id   = location.key
        subnet_id = location.value
      }
    }
  }

  listener {
    name = "web-listener"
    endpoint {
      address {
        external_ipv4_address {}
      }
      ports = [80]
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.web_router.id
      }
    }
  }

  security_group_ids = [yandex_vpc_security_group.alb.id]
}

# Outputs
output "web_server_public_ips" { value = { for k, v in yandex_compute_instance.web_server : k => v.network_interface.0.nat_ip_address } }
output "web_server_private_ips" { value = { for k, v in yandex_compute_instance.web_server : k => v.network_interface.0.ip_address } }
output "vm_ids" { value = [for vm in yandex_compute_instance.web_server : vm.id] }
output "load_balancer_ip" { value = yandex_alb_load_balancer.web_balancer.listener[0].endpoint[0].address[0].external_ipv4_address[0].address }
EOF

# Создаем модуль Monitoring
cat > terraform/modules/monitoring/main.tf << 'EOF'
# Переменные
variable "network_id" { type = string }
variable "public_subnet_ids" { type = map(string) }
variable "bastion_sg_id" { type = string }
variable "web_server_ips" { type = map(string) }
variable "yc_image_id" { type = string }
variable "ssh_public_key" { type = string }

# Ресурсы
resource "yandex_compute_instance" "zabbix_server" {
  name        = "zabbix-server"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores  = 4
    memory = 8
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 20
    }
  }

  network_interface {
    subnet_id = values(var.public_subnet_ids)[0]
    nat       = true
    security_group_ids = [yandex_vpc_security_group.zabbix.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key)}"
  }
}

resource "yandex_vpc_security_group" "zabbix" {
  name        = "zabbix-sg"
  network_id  = var.network_id

  ingress {
    protocol       = "TCP"
    port           = 80
    description    = "Zabbix web UI from bastion"
    security_group_ids = [var.bastion_sg_id]
  }

  ingress {
    protocol       = "TCP"
    port           = 10051
    description    = "Zabbix server from agents"
    security_group_ids = [yandex_vpc_security_group.zabbix_agents.id]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    description    = "SSH from bastion"
    security_group_ids = [var.bastion_sg_id]
  }
}

resource "yandex_vpc_security_group" "zabbix_agents" {
  name        = "zabbix-agents-sg"
  network_id  = var.network_id

  ingress {
    protocol       = "TCP"
    port           = 10050
    description    = "Zabbix agent to server"
    security_group_ids = [yandex_vpc_security_group.zabbix.id]
  }
}

# Outputs
output "zabbix_server_ip" { value = yandex_compute_instance.zabbix_server.network_interface.0.nat_ip_address }
output "vm_ids" { value = [yandex_compute_instance.zabbix_server.id] }
EOF

# Создаем модуль Logging
cat > terraform/modules/logging/main.tf << 'EOF'
# Переменные
variable "network_id" { type = string }
variable "public_subnet_ids" { type = map(string) }
variable "private_subnet_ids" { type = map(string) }
variable "bastion_sg_id" { type = string }
variable "web_server_ips" { type = map(string) }
variable "yc_image_id" { type = string }
variable "ssh_public_key" { type = string }

# Ресурсы
resource "yandex_compute_instance" "elasticsearch" {
  name        = "elasticsearch"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores  = 4
    memory = 8
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 50
    }
  }

  network_interface {
    subnet_id = values(var.private_subnet_ids)[0]
    security_group_ids = [yandex_vpc_security_group.elasticsearch.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key)}"
  }
}

resource "yandex_compute_instance" "kibana" {
  name        = "kibana"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores  = 2
    memory = 4
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 20
    }
  }

  network_interface {
    subnet_id = values(var.public_subnet_ids)[0]
    nat       = true
    security_group_ids = [yandex_vpc_security_group.kibana.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key)}"
  }
}

resource "yandex_vpc_security_group" "elasticsearch" {
  name        = "elasticsearch-sg"
  network_id  = var.network_id

  ingress {
    protocol       = "TCP"
    port           = 9200
    description    = "Elasticsearch from Kibana"
    security_group_ids = [yandex_vpc_security_group.kibana.id]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    description    = "SSH from bastion"
    security_group_ids = [var.bastion_sg_id]
  }
}

resource "yandex_vpc_security_group" "kibana" {
  name        = "kibana-sg"
  network_id  = var.network_id

  ingress {
    protocol       = "TCP"
    port           = 5601
    description    = "Kibana from bastion"
    security_group_ids = [var.bastion_sg_id]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    description    = "SSH from bastion"
    security_group_ids = [var.bastion_sg_id]
  }
}

# Outputs
output "kibana_server_ip" { value = yandex_compute_instance.kibana.network_interface.0.nat_ip_address }
output "elasticsearch_ip" { value = yandex_compute_instance.elasticsearch.network_interface.0.ip_address }
output "vm_ids" { value = [yandex_compute_instance.elasticsearch.id, yandex_compute_instance.kibana.id] }
EOF

# Создаем модуль Backup
cat > terraform/modules/backup/main.tf << 'EOF'
# Переменные
variable "vm_ids" { type = list(string) }

# Ресурсы
resource "yandex_compute_snapshot_schedule" "daily_backup" {
  name = "daily-snapshots"

  schedule_policy {
    expression = "0 1 * * *"
  }

  snapshot_count = 7

  snapshot_spec {
    description = "Daily backup"
  }

  dynamic "disk_ids" {
    for_each = toset(var.vm_ids)
    content {
      disk_id = disk_ids.value
    }
  }
}

# Outputs
output "snapshot_schedule_id" { value = yandex_compute_snapshot_schedule.daily_backup.id }
EOF

# Создаем README файл
cat > terraform/README.md << 'EOF'
# Terraform Infrastructure for Yandex Cloud

## Структура проекта

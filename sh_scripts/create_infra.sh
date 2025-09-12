#!/bin/bash

# Создаем основную структуру каталогов
mkdir -p infrastructure/{terraform,ansible}

# Создаем структуру Terraform
mkdir -p infrastructure/terraform/modules/{network,compute,loadbalancer}
mkdir -p infrastructure/terraform/environments/production
mkdir -p infrastructure/terraform/scripts

# Создаем базовые файлы для модуля network
cat > infrastructure/terraform/modules/network/main.tf << 'EOF'
# Основные сетевые ресурсы
resource "yandex_vpc_network" "this" {
  name = var.network_name
}

resource "yandex_vpc_subnet" "public" {
  for_each       = var.public_subnets
  name           = each.key
  zone           = each.value.zone
  network_id     = yandex_vpc_network.this.id
  v4_cidr_blocks = [each.value.cidr]
}

resource "yandex_vpc_subnet" "private" {
  for_each       = var.private_subnets
  name           = each.key
  zone           = each.value.zone
  network_id     = yandex_vpc_network.this.id
  v4_cidr_blocks = [each.value.cidr]
  route_table_id = yandex_vpc_route_table.nat.id
}
EOF

cat > infrastructure/terraform/modules/network/variables.tf << 'EOF'
variable "network_name" {
  description = "Name of the network"
  type        = string
  default     = "web-network"
}

variable "public_subnets" {
  description = "Map of public subnets"
  type = map(object({
    zone = string
    cidr = string
  }))
}

variable "private_subnets" {
  description = "Map of private subnets"
  type = map(object({
    zone = string
    cidr = string
  }))
}
EOF

cat > infrastructure/terraform/modules/network/outputs.tf << 'EOF'
output "network_id" {
  value = yandex_vpc_network.this.id
}

output "public_subnets" {
  value = yandex_vpc_subnet.public
}

output "private_subnets" {
  value = yandex_vpc_subnet.private
}
EOF

# Создаем базовые файлы для модуля compute
cat > infrastructure/terraform/modules/compute/main.tf << 'EOF'
resource "yandex_compute_instance" "this" {
  for_each    = var.instances
  name        = each.key
  platform_id = "standard-v3"
  zone        = each.value.zone

  resources {
    cores  = each.value.cores
    memory = each.value.memory
  }

  boot_disk {
    initialize_params {
      image_id = each.value.image_id
      size     = each.value.disk_size
    }
  }

  network_interface {
    subnet_id          = each.value.subnet_id
    nat                = lookup(each.value, "nat", false)
    security_group_ids = each.value.security_group_ids
  }

  metadata = {
    ssh-keys = "ubuntu:${file(var.ssh_public_key_path)}"
  }
}
EOF

cat > infrastructure/terraform/modules/compute/variables.tf << 'EOF'
variable "instances" {
  description = "Map of instances to create"
  type = map(object({
    zone               = string
    cores              = number
    memory             = number
    image_id           = string
    disk_size          = number
    subnet_id          = string
    nat                = bool
    security_group_ids = list(string)
  }))
}

variable "ssh_public_key_path" {
  description = "Path to SSH public key"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}
EOF

cat > infrastructure/terraform/modules/compute/outputs.tf << 'EOF'
output "instances" {
  value = yandex_compute_instance.this
}
EOF

# Создаем базовые файлы для модуля loadbalancer
cat > infrastructure/terraform/modules/loadbalancer/main.tf << 'EOF'
resource "yandex_lb_target_group" "this" {
  name      = var.name
  region_id = var.region

  dynamic "target" {
    for_each = var.targets
    content {
      subnet_id = target.value.subnet_id
      address   = target.value.address
    }
  }
}

resource "yandex_lb_network_load_balancer" "this" {
  name      = var.name
  region_id = var.region

  listener {
    name = "http-listener"
    port = 80
    external_address_spec {
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.this.id

    healthcheck {
      name = "http"
      http_options {
        port = 80
        path = "/"
      }
    }
  }
}
EOF

cat > infrastructure/terraform/modules/loadbalancer/variables.tf << 'EOF'
variable "name" {
  description = "Name of the load balancer"
  type        = string
}

variable "region" {
  description = "Region ID"
  type        = string
  default     = "ru-central1"
}

variable "targets" {
  description = "List of target instances"
  type = list(object({
    subnet_id = string
    address   = string
  }))
}
EOF

cat > infrastructure/terraform/modules/loadbalancer/outputs.tf << 'EOF'
output "lb_public_ip" {
  value = yandex_lb_network_load_balancer.this.listener[*].external_address_spec[*].address
}
EOF

# Создаем файлы для production окружения
cat > infrastructure/terraform/environments/production/main.tf << 'EOF'
module "network" {
  source = "../../modules/network"

  network_name = "web-network"
  public_subnets = {
    "public-a" = {
      zone = "ru-central1-a",
      cidr = "192.168.10.0/24"
    }
  }
  private_subnets = {
    "private-a" = {
      zone = "ru-central1-a",
      cidr = "192.168.30.0/24"
    }
    "private-b" = {
      zone = "ru-central1-b",
      cidr = "192.168.40.0/24"
    }
  }
}
EOF

cat > infrastructure/terraform/environments/production/variables.tf << 'EOF'
variable "yc_token" {
  description = "Yandex Cloud OAuth token"
  type        = string
  sensitive   = true
}

variable "yc_cloud_id" {
  description = "Yandex Cloud ID"
  type        = string
  sensitive   = true
}

variable "yc_folder_id" {
  description = "Yandex Cloud Folder ID"
  type        = string
  sensitive   = true
}
EOF

cat > infrastructure/terraform/environments/production/outputs.tf << 'EOF'
output "bastion_public_ip" {
  value = module.bastion.instances["bastion-host"].network_interface.0.nat_ip_address
}

output "alb_public_ip" {
  value = module.load_balancer.lb_public_ip
}
EOF

cat > infrastructure/terraform/environments/production/terraform.tfvars << 'EOF'
yc_token     = "your_oauth_token"
yc_cloud_id  = "your_cloud_id"
yc_folder_id = "your_folder_id"
EOF

# Создаем скрипт деплоя
cat > infrastructure/terraform/scripts/deploy.sh << 'EOF'
#!/bin/bash

set -e

cd ../environments/production

terraform init
terraform validate
terraform plan -out=tfplan
terraform apply -auto-approve tfplan

terraform output -json > outputs.json

echo "Infrastructure deployed successfully!"
EOF

chmod +x infrastructure/terraform/scripts/deploy.sh

# Создаем базовый README
cat > infrastructure/README.md << 'EOF'
# Infrastructure as Code

This repository contains Terraform and Ansible configurations for deploying:

- Virtual machines in Yandex Cloud
- Network infrastructure
- Load balancing
- Monitoring with Zabbix
- Logging with ELK stack

## Structure

- `terraform/` - Infrastructure as code
  - `modules/` - Reusable Terraform modules
  - `environments/` - Environment-specific configurations
  - `scripts/` - Deployment scripts
- `ansible/` - Configuration management

## Deployment

1. Initialize Terraform:
```bash
cd terraform/environments/production
terraform init

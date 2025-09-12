###############################################################################
## ОСНОВНЫЕ ПЕРЕМЕННЫЕ И ПРОВАЙДЕР
###############################################################################
# Настройки провайдера и переменные определены в отдельных файлах:
# - providers.tf: настройка Yandex Cloud провайдера
# - variables.tf: все переменные (токены, ID облака, папки, образов и т.д.)
# - outputs.tf: вывод внешних и внутренних IP адресов созданных ресурсов

###############################################################################
## 1. СЕТЕВАЯ ИНФРАСТРУКТУРА
###############################################################################

# Основная VPC сеть
resource "yandex_vpc_network" "network" {
  name = "web-network"
}

# Приватные подсети для веб-серверов
resource "yandex_vpc_subnet" "subnet_a" {
  name           = "subnet-a"
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.10.0/24"]
}

resource "yandex_vpc_subnet" "subnet_b" {
  name           = "subnet-b"
  zone           = "ru-central1-b"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.20.0/24"]
}

# Публичные подсеты для доступа к интернету
resource "yandex_vpc_subnet" "subnet_public_a" {
  name           = "subnet-public-a"
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.30.0/24"]
}

resource "yandex_vpc_subnet" "subnet_public_b" {
  name           = "subnet-public-b"
  zone           = "ru-central1-b"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.31.0/24"]
}

# Приватная подсеть для внутренних сервисов
resource "yandex_vpc_subnet" "subnet_private" {
  name           = "subnet-private"
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.40.0/24"]
}

###############################################################################
## 2. GRUPS БЕЗОПАСНОСТИ (SECURITY GROUPS)
###############################################################################

# Бастион хост - единственная точка входа по SSH
resource "yandex_vpc_security_group" "bastion_sg" {
  name        = "bastion-security-group"
  network_id  = yandex_vpc_network.network.id

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"] # SSH доступ из интернета
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"] # Полный исходящий доступ
  }
  # Мониторинг Zabbix
  ingress {
    protocol       = "TCP"
    port           = 10050
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети Zabbix
  }
}

# Веб-серверы - принимают HTTP/HTTPS трафик
resource "yandex_vpc_security_group" "web_sg" {
  name        = "web-security-group"
  network_id  = yandex_vpc_network.network.id

  # Публичный HTTP/HTTPS доступ
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH доступ только через бастион
  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.bastion_sg.id
  }

  # Мониторинг Zabbix
  ingress {
    protocol       = "TCP"
    port           = 10050
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети Zabbix
  }

  # Отправка логов в Elasticsearch
  ingress {
    protocol       = "TCP"
    port           = 5044
    v4_cidr_blocks = ["192.168.40.0/24"] # Подсеть Elasticsearch
  }

  # Health checks от ALB
  ingress {
    protocol       = "TCP"
    port           = 80
    description    = "Health checks from ALB"
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети ALB
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# Zabbix сервер - система мониторинга
resource "yandex_vpc_security_group" "zabbix_sg" {
  name        = "zabbix-security-group"
  network_id  = yandex_vpc_network.network.id

  # Веб-интерфейс Zabbix
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Порт для приема метрик от агентов
  ingress {
    protocol       = "TCP"
    port           = 10051
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH доступ через бастион
  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.bastion_sg.id
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  # Мониторинг Zabbix
  ingress {
    protocol       = "TCP"
    port           = 10050
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети Zabbix
  }
}

# Elasticsearch - система хранения и поиска логов
resource "yandex_vpc_security_group" "elasticsearch_sg" {
  name        = "elasticsearch-security-group"
  network_id  = yandex_vpc_network.network.id

  # Доступ к Elasticsearch API
  ingress {
    protocol       = "TCP"
    port           = 9200
  # Подсети Kibana и web серверов
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24", "192.168.10.0/24", "192.168.20.0/24"]
  }

  # Прием логов от Filebeat
  ingress {
    protocol       = "TCP"
    port           = 5044
    v4_cidr_blocks = ["192.168.10.0/24", "192.168.20.0/24"] # Подсети веб-серверов
  }

  # SSH доступ через бастион
  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.bastion_sg.id
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  # Мониторинг Zabbix
  ingress {
    protocol       = "TCP"
    port           = 10050
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети Zabbix
  }
}

# Kibana - веб-интерфейс для просмотра логов
resource "yandex_vpc_security_group" "kibana_sg" {
  name        = "kibana-security-group"
  network_id  = yandex_vpc_network.network.id

  # Веб-доступ к Kibana
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Стандартный порт Kibana
  ingress {
    protocol       = "TCP"
    port           = 5601
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH доступ через бастион
  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.bastion_sg.id
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Мониторинг Zabbix
  ingress {
    protocol       = "TCP"
    port           = 10050
    v4_cidr_blocks = ["192.168.30.0/24", "192.168.31.0/24"] # Подсети Zabbix
  }
}

# ALB - Application Load Balancer
resource "yandex_vpc_security_group" "alb_sg" {
  name        = "alb-security-group"
  network_id  = yandex_vpc_network.network.id

  # Публичный HTTP/HTTPS доступ к балансировщику
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Health checks от инфраструктуры Yandex Cloud
  ingress {
    protocol       = "TCP"
    port           = 30080
    description    = "Internal health checks from Yandex Cloud"
    v4_cidr_blocks = ["198.18.235.0/24", "198.18.248.0/24"] # Диапазоны Yandex Cloud
  }

  ingress {
    protocol       = "TCP"
    port           = 80
    description    = "Health checks from Yandex Cloud"
    v4_cidr_blocks = ["198.18.235.0/24", "198.18.248.0/24"] # Диапазоны Yandex Cloud
  }

  # Исходящий трафик к веб-серверам
  egress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["192.168.10.0/24", "192.168.20.0/24"] # Приватные подсети веб-серверов
  }

  egress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["192.168.10.0/24", "192.168.20.0/24"] # Приватные подсети веб-серверов
  }
}

###############################################################################
## 3. ВЫЧИСЛИТЕЛЬНЫЕ РЕСУРСЫ (ВИРТУАЛЬНЫЕ МАШИНЫ)
###############################################################################

## 3.1. БАСТИОН ХОСТ - точка входа в инфраструктуру
resource "yandex_compute_instance" "bastion" {
  name        = "bastion-host"
  hostname    = "bastion-host"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 10
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_public_a.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.bastion_sg.id]
  }

  metadata = {
    ssh-keys = "wrcs:${file(var.ssh_public_key)}"
    user-data = file("./cloud-init.yml")
  }
}

## 3.2. ВЕБ-СЕРВЕРЫ - основное приложение
resource "yandex_compute_instance" "vm1" {
  name        = "web-server-1"
  hostname    = "web-server-1"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 10
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_a.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.web_sg.id]
  }

  metadata = {
    ssh-keys           = "wrcs:${file(var.ssh_public_key)}"
    user-data          = file("./cloud-init.yml")
    serial-port-enable = 1
  }
}

resource "yandex_compute_instance" "vm2" {
  name        = "web-server-2"
  hostname    = "web-server-2"
  platform_id = "standard-v3"
  zone        = "ru-central1-b"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 10
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_b.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.web_sg.id]
  }

  metadata = {
    ssh-keys           = "wrcs:${file(var.ssh_public_key)}"
    user-data          = file("./cloud-init.yml")
    serial-port-enable = 1
  }
}

## 3.3. СИСТЕМА МОНИТОРИНГА - Zabbix
resource "yandex_compute_instance" "zabbix" {
  name        = "zabbix-server"
  hostname    = "zabbix-server"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores         = 4
    memory        = 8
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 20
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_public_a.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.zabbix_sg.id]
  }

  metadata = {
    ssh-keys = "wrcs:${file(var.ssh_public_key)}"
    user-data = file("./cloud-init.yml")
  }

  depends_on = [yandex_compute_instance.bastion]
}

## 3.4. СИСТЕМА ЛОГИРОВАНИЯ - Elasticsearch
resource "yandex_compute_instance" "elasticsearch" {
  name        = "elk-server"
  hostname    = "elk-server"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores         = 4
    memory        = 8
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 30
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_private.id # Приватная подсеть
    nat                = false
    security_group_ids = [yandex_vpc_security_group.elasticsearch_sg.id]
  }

  metadata = {
    ssh-keys = "wrcs:${file(var.ssh_public_key)}"
    user-data = file("./cloud-init.yml")
  }

  depends_on = [yandex_compute_instance.bastion]
}

## 3.5. ВЕБ-ИНТЕРФЕЙС ДЛЯ ЛОГОВ - Kibana
resource "yandex_compute_instance" "kibana" {
  name        = "kibana-server"
  hostname    = "kibana-server"
  platform_id = "standard-v3"
  zone        = "ru-central1-a"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = var.yc_image_id
      size     = 15
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet_public_a.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.kibana_sg.id]
  }

  metadata = {
    ssh-keys = "wrcs:${file(var.ssh_public_key)}"
    user-data = file("./cloud-init.yml")
  }

  depends_on = [
    yandex_compute_instance.elasticsearch,
    yandex_compute_instance.bastion
  ]
}

###############################################################################
## 4. БАЛАНСИРОВЩИК НАГРУЗКИ (ALB)
###############################################################################

# Целевая группа для веб-серверов
resource "yandex_alb_target_group" "alb_web_servers" {
  name = "alb-web-servers-tg"

  target {
    subnet_id  = yandex_vpc_subnet.subnet_a.id
    ip_address = yandex_compute_instance.vm1.network_interface.0.ip_address
  }

  target {
    subnet_id  = yandex_vpc_subnet.subnet_b.id
    ip_address = yandex_compute_instance.vm2.network_interface.0.ip_address
  }

  depends_on = [yandex_compute_instance.vm1, yandex_compute_instance.vm2]
}

# Группа бэкендов с настройками health check
resource "yandex_alb_backend_group" "web_backend" {
  name = "web-backend-group"

  http_backend {
    name             = "web-http-backend"
    weight           = 1
    port             = 80
    target_group_ids = [yandex_alb_target_group.alb_web_servers.id]

    healthcheck {
      timeout              = "10s"
      interval             = "15s"
      healthy_threshold    = 3
      unhealthy_threshold  = 5
      http_healthcheck {
        path = "/" # Проверка доступности по корневому пути
      }
    }
  }
}

# HTTP роутер для маршрутизации трафика
resource "yandex_alb_http_router" "web_router" {
  name = "web-http-router"
}

# Виртуальный хост с правилами маршрутизации
resource "yandex_alb_virtual_host" "web_virtual_host" {
  http_router_id = yandex_alb_http_router.web_router.id
  name           = "web-virtual-host"

  route {
    name = "root-route"
    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.web_backend.id
      }
    }
  }
}

# Application Load Balancer
resource "yandex_alb_load_balancer" "web_balancer" {
  name        = "web-alb-balancer"
  network_id  = yandex_vpc_network.network.id

  # Распределение по зонам доступности
  allocation_policy {
    location {
      zone_id   = "ru-central1-a"
      subnet_id = yandex_vpc_subnet.subnet_public_a.id
    }
    location {
      zone_id   = "ru-central1-b"
      subnet_id = yandex_vpc_subnet.subnet_public_b.id
    }
  }

  # HTTP listener на порту 80
  listener {
    name = "web-listener"
    endpoint {
      address {
        external_ipv4_address {} # Публичный IP адрес
      }
      ports = [80]
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.web_router.id
      }
    }
  }

  security_group_ids = [yandex_vpc_security_group.alb_sg.id]
}

###############################################################################
## 5. РЕЗЕРВНОЕ КОПИРОВАНИЕ
###############################################################################

# Расписание создания снапшотов
resource "yandex_compute_snapshot_schedule" "vm_backup" {
  name = "daily-vm-backup"

  schedule_policy {
    expression = "0 2 * * *" # Ежедневно в 2:00 ночи
  }

  snapshot_count = 7 # Хранить 7 последних снапшотов

  snapshot_spec {
    description = "Daily backup"
  }

  # Диски всех ВМ для резервного копирования
  disk_ids = [
    yandex_compute_instance.vm1.boot_disk.0.disk_id,
    yandex_compute_instance.vm2.boot_disk.0.disk_id,
    yandex_compute_instance.zabbix.boot_disk.0.disk_id,
    yandex_compute_instance.elasticsearch.boot_disk.0.disk_id,
    yandex_compute_instance.kibana.boot_disk.0.disk_id,
    yandex_compute_instance.bastion.boot_disk.0.disk_id
  ]

  depends_on = [
    yandex_compute_instance.vm1,
    yandex_compute_instance.vm2,
    yandex_compute_instance.zabbix,
    yandex_compute_instance.elasticsearch,
    yandex_compute_instance.kibana,
    yandex_compute_instance.bastion
  ]
}
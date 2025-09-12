# terraform/outputs.tf

locals {
  green = "\u001b[32m"
  blue  = "\u001b[34m"
  purple = "\u001b[35m"
  reset = "\u001b[0m"
}

# Индивидуальные output'ы для скрипта
output "bastion_internal_ip" {
  value = yandex_compute_instance.bastion.network_interface.0.ip_address
}

output "zabbix_internal_ip" {
  value = yandex_compute_instance.zabbix.network_interface.0.ip_address
}

output "kibana_internal_ip" {
  value = yandex_compute_instance.kibana.network_interface.0.ip_address
}

output "vm1_internal_ip" {
  value = yandex_compute_instance.vm1.network_interface.0.ip_address
}

output "vm2_internal_ip" {
  value = yandex_compute_instance.vm2.network_interface.0.ip_address
}

output "elasticsearch_internal_ip" {
  value = yandex_compute_instance.elasticsearch.network_interface.0.ip_address
}

output "bastion_ip" {
  value = yandex_compute_instance.bastion.network_interface.0.nat_ip_address
}

output "zabbix_ip" {
  value = yandex_compute_instance.zabbix.network_interface.0.nat_ip_address
}

output "kibana_ip" {
  value = yandex_compute_instance.kibana.network_interface.0.nat_ip_address
}

output "vm1_ip" {
  value = yandex_compute_instance.vm1.network_interface.0.nat_ip_address
}

output "vm2_ip" {
  value = yandex_compute_instance.vm2.network_interface.0.nat_ip_address
}

# Красивый вывод для пользователя
output "formatted_ips" {
  value = <<EOT
${local.green}Внутренние IP:${local.reset}
  Bastion:       ${yandex_compute_instance.bastion.network_interface.0.ip_address}
  Zabbix:        ${yandex_compute_instance.zabbix.network_interface.0.ip_address}
  Kibana:        ${yandex_compute_instance.kibana.network_interface.0.ip_address}
  VM1:           ${yandex_compute_instance.vm1.network_interface.0.ip_address}
  VM2:           ${yandex_compute_instance.vm2.network_interface.0.ip_address}
  Elasticsearch: ${yandex_compute_instance.elasticsearch.network_interface.0.ip_address}

${local.blue}Внешние IP:${local.reset}
  Bastion:      ${yandex_compute_instance.bastion.network_interface.0.nat_ip_address}
  Zabbix:       ${yandex_compute_instance.zabbix.network_interface.0.nat_ip_address}
  Kibana:       ${yandex_compute_instance.kibana.network_interface.0.nat_ip_address}
  VM1:          ${yandex_compute_instance.vm1.network_interface.0.nat_ip_address}
  VM2:          ${yandex_compute_instance.vm2.network_interface.0.nat_ip_address}

${local.purple}Load Balancer:${local.reset}
  ${try(yandex_alb_load_balancer.web_balancer.listener[0].endpoint[0].address[0].external_ipv4_address[0].address, "not-available")}
EOT
}
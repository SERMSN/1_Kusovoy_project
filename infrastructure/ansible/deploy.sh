#!/bin/bash
# ansible/deploy.sh

set -e

echo "🚀 Starting deployment process..."

# Переходим в terraform каталог
cd ../terraform

echo "📡 Getting ALL IP addresses..."

# Получаем ВСЕ внутренние IP адреса
BASTION_INT_IP=$(terraform output -raw bastion_internal_ip)
WEB1_INT_IP=$(terraform output -raw vm1_internal_ip)
WEB2_INT_IP=$(terraform output -raw vm2_internal_ip)
ZABBIX_INT_IP=$(terraform output -raw zabbix_internal_ip)
ELASTICSEARCH_INT_IP=$(terraform output -raw elasticsearch_internal_ip)
KIBANA_INT_IP=$(terraform output -raw kibana_internal_ip)

# Получаем внешние IP
BASTION_IP=$(terraform output -raw bastion_ip)
WEB1_EXT_IP=$(terraform output -raw vm1_ip)
WEB2_EXT_IP=$(terraform output -raw vm2_ip)
ZABBIX_EXT_IP=$(terraform output -raw zabbix_ip)
KIBANA_EXT_IP=$(terraform output -raw kibana_ip)

# Возвращаемся в ansible каталог
cd ../ansible

echo "✅ IP addresses obtained:"
echo "   Bastion (Public): $BASTION_IP"
echo "   Web Server 1 - Internal: $WEB1_INT_IP, External: $WEB1_EXT_IP"
echo "   Web Server 2 - Internal: $WEB2_INT_IP, External: $WEB2_EXT_IP"
echo "   Zabbix - Internal: $ZABBIX_INT_IP, External: $ZABBIX_EXT_IP"
echo "   Kibana - Internal: $KIBANA_INT_IP, External: $KIBANA_EXT_IP"
echo "   Elasticsearch - Internal: $ELASTICSEARCH_INT_IP"

# Создаем inventory с ВНУТРЕННИМИ IP для всех серверов
echo "📝 Creating inventory file..."
cat > inventory.yml << EOF
all:
  children:
    web_servers:
      hosts:
        web_server_1:
          ansible_host: $WEB1_INT_IP
          server_id: 1
        web_server_2:
          ansible_host: $WEB2_INT_IP
          server_id: 2
    
    monitoring:
      hosts:
        zabbix_server:
          ansible_host: $ZABBIX_INT_IP
    
    bastion:
      hosts:
        bastion_server:
          ansible_host: $BASTION_INT_IP

    logging:
      hosts:
        elasticsearch_server:
          ansible_host: $ELASTICSEARCH_INT_IP
        kibana_server:
          ansible_host: $KIBANA_INT_IP

  vars:
    ansible_python_interpreter: /usr/bin/python3
    ansible_user: wrcs
    ansible_ssh_private_key_file: ~/.ssh/id_ed25519
    ansible_ssh_common_args: -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ProxyJump=wrcs@$BASTION_IP
    zabbix_server_ip: $ZABBIX_INT_IP
    elasticsearch_ip: $ELASTICSEARCH_INT_IP
EOF

echo "✅ Inventory file created with internal IPs"

# Тестируем подключения через bastion
echo "🔍 Testing connections through bastion..."

echo "Testing bastion..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no wrcs@$BASTION_IP "echo '✅ Bastion connection successful'"

echo "Testing web server 1..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no -J wrcs@$BASTION_IP wrcs@$WEB1_INT_IP "echo '✅ Web Server 1 connection successful'"

echo "Testing web server 2..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no -J wrcs@$BASTION_IP wrcs@$WEB2_INT_IP "echo '✅ Web Server 2 connection successful'"

echo "Testing zabbix server..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no -J wrcs@$BASTION_IP wrcs@$ZABBIX_INT_IP "echo '✅ Zabbix Server connection successful'"

echo "Testing kibana server..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no -J wrcs@$BASTION_IP wrcs@$KIBANA_INT_IP "echo '✅ Kibana Server connection successful'"

echo "Testing elasticsearch server..."
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=no -J wrcs@$BASTION_IP wrcs@$ELASTICSEARCH_INT_IP "echo '✅ Elasticsearch Server connection successful'"

# Запускаем Ansible playbooks
echo "🎯 Starting Ansible deployment..."

echo "🌐 Deploying web servers..."
ansible-playbook -i inventory.yml playbook-web.yml --limit web_servers

echo "📊 Deploying Zabbix server..."
ansible-playbook -i inventory.yml playbook-zabbix-docker.yml --limit zabbix_server

echo "🗄️ Deploying Elasticsearch..."
ansible-playbook -i inventory.yml playbook-elasticsearch.yml --limit elasticsearch_server

echo "📈 Deploying Kibana..."
ansible-playbook -i inventory.yml playbook-kibana.yml --limit kibana_server

echo "🔄 Deploying zabbix agent all servers..."
ansible-playbook -i inventory.yml playbook-zabbix-agent.yml

echo "🔄 Deploying filebeat on web servers..."
ansible-playbook -i inventory.yml playbook-filebeat.yml --limit web_servers

echo "✅ All playbooks executed successfully!"

echo "🎉 Deployment completed successfully!"
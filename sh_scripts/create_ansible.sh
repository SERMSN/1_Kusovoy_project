#!/bin/bash

# Создаем основную структуру каталогов Ansible
mkdir -p infrastructure/ansible/{inventory,group_vars,playbooks,roles,files,templates}

# Создаем inventory файлы
cat > infrastructure/ansible/inventory/production << 'EOF'
[bastion]
bastion-host ansible_host=<PUBLIC_IP> ansible_user=ubuntu

[web_servers]
web-server-a ansible_host=<PRIVATE_IP_A> ansible_user=ubuntu
web-server-b ansible_host=<PRIVATE_IP_B> ansible_user=ubuntu

[zabbix]
zabbix-server ansible_host=<PUBLIC_IP_ZABBIX> ansible_user=ubuntu

[elasticsearch]
elasticsearch-server ansible_host=<PRIVATE_IP_ES> ansible_user=ubuntu

[kibana]
kibana-server ansible_host=<PUBLIC_IP_KIBANA> ansible_user=ubuntu

[all:vars]
ansible_ssh_common_args='-o ProxyJump=ubuntu@<PUBLIC_IP>'
EOF

# Создаем group_vars
cat > infrastructure/ansible/group_vars/all.yml << 'EOF'
---
# Общие переменные для всех хостов
timezone: Europe/Moscow
admin_email: admin@example.com

# Настройки Zabbix
zabbix_version: '6.0'
zabbix_server: "{{ hostvars['zabbix-server']['ansible_default_ipv4']['address'] }}"
zabbix_db_name: zabbix
zabbix_db_user: zabbix
zabbix_db_password: "!Zabbix123"

# Настройки Elasticsearch
elasticsearch_version: '7.x'
elasticsearch_cluster_name: 'web-logs'
elasticsearch_heap_size: '2g'

# Настройки Nginx
nginx_site_name: 'web-site'
nginx_root_dir: '/var/www/html'
EOF

# Создаем playbooks
cat > infrastructure/ansible/playbooks/site.yml << 'EOF'
---
- name: Configure all infrastructure
  hosts: all
  become: yes
  gather_facts: yes

  tasks:
    - name: Update and upgrade packages
      apt:
        update_cache: yes
        upgrade: dist

    - name: Install common packages
      apt:
        name: ['curl', 'wget', 'htop', 'unzip', 'git']
        state: present

- import_playbook: web.yml
- import_playbook: monitoring.yml
- import_playbook: logging.yml
EOF

cat > infrastructure/ansible/playbooks/web.yml << 'EOF'
---
- name: Configure web servers
  hosts: web_servers
  become: yes
  vars_files:
    - ../group_vars/web.yml

  roles:
    - common
    - nginx

  tasks:
    - name: Deploy website content
      copy:
        src: ../files/site-content/
        dest: "{{ nginx_root_dir }}"
        owner: www-data
        group: www-data
        mode: '0755'

    - name: Ensure nginx is running
      service:
        name: nginx
        state: started
        enabled: yes
EOF

# Создаем структуру ролей
roles=("common" "nginx" "zabbix_server" "zabbix_agent" "elasticsearch" "kibana" "filebeat")

for role in "${roles[@]}"; do
  mkdir -p "infrastructure/ansible/roles/${role}"/{tasks,handlers,templates,files,defaults,vars,meta}
  
  # Создаем основные файлы задач для каждой роли
  touch "infrastructure/ansible/roles/${role}/tasks/main.yml"
  
  # Для nginx добавляем конфиг-шаблон
  if [ "$role" == "nginx" ]; then
    cat > infrastructure/ansible/roles/nginx/templates/nginx.conf.j2 << 'EOF'
server {
    listen 80;
    server_name _;

    root {{ nginx_root_dir }};
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }

    access_log /var/log/nginx/access.log;
    error_log /var/log/nginx/error.log;
}
EOF
  fi

  # Для filebeat добавляем конфиг
  if [ "$role" == "filebeat" ]; then
    cat > infrastructure/ansible/roles/filebeat/tasks/main.yml << 'EOF'
---
- name: Install Filebeat
  apt:
    name: filebeat
    state: present

- name: Configure Filebeat
  template:
    src: filebeat.yml.j2
    dest: /etc/filebeat/filebeat.yml
  notify: restart filebeat

- name: Enable nginx module
  command: filebeat modules enable nginx
  changed_when: false

- name: Setup Filebeat
  command: filebeat setup
  changed_when: false

- name: Start and enable Filebeat
  service:
    name: filebeat
    state: started
    enabled: yes
EOF

    cat > infrastructure/ansible/roles/filebeat/templates/filebeat.yml.j2 << 'EOF'
filebeat.inputs:
- type: filestream
  enabled: true
  paths:
    - /var/log/nginx/access.log
    - /var/log/nginx/error.log

output.elasticsearch:
  hosts: ["{{ elasticsearch_host }}:9200"]
EOF
  fi
done

# Создаем файлы для мониторинга
cat > infrastructure/ansible/playbooks/monitoring.yml << 'EOF'
---
- name: Configure monitoring with Zabbix
  hosts: zabbix
  become: yes

  roles:
    - zabbix_server

- name: Install Zabbix agents
  hosts: all
  become: yes

  roles:
    - zabbix_agent
EOF

# Создаем файлы для системы логов
cat > infrastructure/ansible/playbooks/logging.yml << 'EOF'
---
- name: Configure Elasticsearch
  hosts: elasticsearch
  become: yes

  roles:
    - elasticsearch

- name: Configure Kibana
  hosts: kibana
  become: yes

  roles:
    - kibana

- name: Configure Filebeat on web servers
  hosts: web_servers
  become: yes

  roles:
    - filebeat
EOF

# Создаем базовый конфиг Ansible
cat > infrastructure/ansible/ansible.cfg << 'EOF'
[defaults]
inventory = ./inventory/production
roles_path = ./roles
retry_files_enabled = False
host_key_checking = False
stdout_callback = yaml
deprecation_warnings = False

[ssh_connection]
ssh_args = -o ControlMaster=auto -o ControlPersist=60s -o UserKnownHostsFile=/dev/null
pipelining = True
EOF

echo "Структура Ansible успешно создана!"

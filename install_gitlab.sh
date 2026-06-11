#!/bin/bash

set -e

echo "======================================"
echo "Mise à jour du système"
echo "======================================"

while sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do
    echo "Waiting for dpkg lock..."
    sleep 5
done

sudo dpkg --configure -a
sudo apt-get update

echo "======================================"
echo "Installation des dépendances"
echo "======================================"

sudo apt-get install -y \
    ca-certificates \
    curl \
    git \
    python3-pip \
    sshpass \
    apt-transport-https \
    software-properties-common

echo "======================================"
echo "Installation Docker"
echo "======================================"

sudo install -m 0755 -d /etc/apt/keyrings

# curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
# | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

sudo mkdir -p /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
| sudo tee /etc/apt/keyrings/docker.asc > /dev/null

sudo chmod a+r /etc/apt/keyrings/docker.asc

echo \
"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu \
$(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
| sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt-get update

sudo apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

sudo systemctl enable docker
sudo systemctl start docker

sudo usermod -aG docker vagrant

echo "======================================"
echo "Installation Ansible"
echo "======================================"

sudo apt-get install -y ansible

ansible --version

echo "======================================"
echo "Test connectivité Internet"
echo "======================================"

ping -c 4 github.com

echo "======================================"
echo "Clone du projet"
echo "======================================"

cd /tmp

rm -rf cursus-devops

git clone \
https://github.com/diranetafen/cursus-devops.git


cd cursus-devops/ansible

find . -type f -name "*.j2" -exec sed -i \
's#/usr/local/bin/docker-compose#/usr/bin/docker compose#g' {} \;

echo "======================================"
echo "Installation des rôles Ansible"
echo "======================================"

ansible-galaxy install -r roles/requirements.yml

echo "======================================"
echo "Détection IP GitLab"
echo "======================================"

GITLAB_EXTERNAL_HOSTNAME=$(ip -f inet addr show enp0s8 \
| sed -En 's/.*inet ([0-9.]+).*/\1/p')

echo "IP détectée : ${GITLAB_EXTERNAL_HOSTNAME}"

echo "======================================"
echo "Création des certificats SSL"
echo "======================================"

sudo mkdir -p /etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}
sudo mkdir -p /opt/gitlab/cert

sudo openssl req -x509 \
-nodes \
-newkey rsa:4096 \
-days 365 \
-keyout /etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.key \
-out /etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.crt \
-subj "/C=SN/ST=Dakar/L=Dakar/O=DevOps/CN=${GITLAB_EXTERNAL_HOSTNAME}"

sudo chmod 600 /etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/*.key
sudo chmod 600 /etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/*.crt

sudo cp \
/etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.key \
/opt/gitlab/cert/

sudo cp \
/etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.crt \
/opt/gitlab/cert/

echo "======================================"
echo "Déploiement GitLab"
echo "======================================"

ansible-playbook install_gitlab_ci.yml \
--extra-vars "gitlab_external_hostname=${GITLAB_EXTERNAL_HOSTNAME}"

echo "======================================"
echo "Correction du service GitLab Docker"
echo "======================================"

sudo tee /etc/systemd/system/gitlab-docker.service > /dev/null <<EOF
[Unit]
Description=Start gitlab-docker service
After=docker.service
Requires=docker.service

[Service]
Type=simple
ExecStart=/bin/bash -c "/usr/bin/docker compose -f /opt/compose-files/gitlab-docker/gitlab-compose.yml up"
ExecStop=/bin/bash -c "/usr/bin/docker compose -f /opt/compose-files/gitlab-docker/gitlab-compose.yml down"
Restart=always

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable gitlab-docker.service
sudo systemctl restart gitlab-docker.service


echo "======================================"
echo "Configuration certificat Docker"
echo "======================================"

sudo rm -f \
/etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.key

sudo mv \
/etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/${GITLAB_EXTERNAL_HOSTNAME}.crt \
/etc/docker/certs.d/${GITLAB_EXTERNAL_HOSTNAME}/ca.crt

echo "======================================"
echo "INSTALLATION TERMINEE"
echo "======================================"



docker compose -f /opt/compose-files/gitlab-docker/gitlab-compose.yml up -d

echo "GitLab sera accessible via :"
echo "http://${GITLAB_EXTERNAL_HOSTNAME}"

echo ""
echo "Suivi du démarrage :"
echo "sudo journalctl -u gitlab-docker.service -f"
echo "docker ps"
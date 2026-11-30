#!/bin/bash
# User data para Amazon Linux 2023: instala Docker y deja el nodo listo para unirse a Swarm.
set -euxo pipefail
dnf update -y
dnf install -y docker git jq
systemctl enable --now docker
usermod -aG docker ec2-user
# Limita el tamano de logs de contenedores
cat > /etc/docker/daemon.json <<JSON
{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }
JSON
systemctl restart docker

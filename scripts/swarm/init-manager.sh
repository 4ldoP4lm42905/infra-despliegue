#!/usr/bin/env bash
# Ejecutar EN EL NODO MANAGER. Inicializa el cluster Swarm y etiqueta el nodo para las BDs.
set -euo pipefail

PRIVATE_IP="${ADVERTISE_ADDR:-$(hostname -I | awk '{print $1}')}"

if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != "active" ]; then
  docker swarm init --advertise-addr "$PRIVATE_IP"
else
  echo "Este nodo ya pertenece a un Swarm."
fi

# Las bases de datos (volumenes locales) se fijan a este nodo
docker node update --label-add db=true "$(docker info --format '{{.Swarm.NodeID}}')" >/dev/null

echo
echo "== Comando para unir WORKERS =="
docker swarm join-token worker | grep 'docker swarm join'
echo
echo "== Comando para unir otros MANAGERS (alta disponibilidad: usar 3 o 5 managers) =="
docker swarm join-token manager | grep 'docker swarm join'
echo
docker node ls

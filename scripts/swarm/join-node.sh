#!/usr/bin/env bash
# Ejecutar EN EL NODO NUEVO (worker o manager).
#   ./join-node.sh <TOKEN> <IP_PRIVADA_MANAGER>
# El token define el rol: el de "join-token worker" une un worker y el de "join-token manager" un manager.
set -euo pipefail
TOKEN="${1:?Uso: $0 <TOKEN> <IP_PRIVADA_MANAGER>}"
MANAGER_IP="${2:?Uso: $0 <TOKEN> <IP_PRIVADA_MANAGER>}"

if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" = "active" ]; then
  echo "Este nodo ya pertenece a un Swarm"; exit 0
fi
docker swarm join --token "$TOKEN" "${MANAGER_IP}:2377"

#!/usr/bin/env bash
# Despliega (o actualiza) el stack "sistema" en el Swarm. Ejecutar en un nodo MANAGER.
#   DOCKERHUB_USERNAME=usuario TAG=latest ./deploy-stack.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${DOCKERHUB_USERNAME:?Definir DOCKERHUB_USERNAME}"
export TAG="${TAG:-latest}" AWS_REGION="${AWS_REGION:-us-east-1}"
STACK="${STACK:-sistema}"

docker stack deploy -c docker-stack.yml --with-registry-auth --prune "$STACK"

echo "Esperando que los servicios converjan..."
for i in $(seq 1 40); do
  PENDIENTES=$(docker stack services "$STACK" --format '{{.Replicas}}' | awk -F/ '$1!=$2' | wc -l)
  [ "$PENDIENTES" -eq 0 ] && break
  sleep 10
done
docker stack services "$STACK"

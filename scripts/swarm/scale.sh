#!/usr/bin/env bash
# Escala servicios del stack. Ejemplos:
#   ./scale.sh ms-compras 4                 # hacia arriba
#   ./scale.sh ms-compras 1                 # hacia abajo
#   ./scale.sh ms-compras 3 ms-usuarios 3   # varios a la vez
set -euo pipefail
STACK="${STACK:-sistema}"
[ $# -ge 2 ] || { echo "Uso: $0 <servicio> <replicas> [<servicio> <replicas> ...]"; exit 1; }

ARGS=()
while [ $# -ge 2 ]; do ARGS+=("${STACK}_$1=$2"); shift 2; done
docker service scale "${ARGS[@]}"

for kv in "${ARGS[@]}"; do
  svc="${kv%%=*}"
  echo "== $svc =="
  docker service ps "$svc" --filter desired-state=running --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}'
done

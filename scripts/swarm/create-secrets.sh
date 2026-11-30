#!/usr/bin/env bash
# Crea los Docker secrets del stack a partir de variables de entorno (idempotente).
#   JWT_SECRET=... DB_PASSWORD=... DB_ROOT_PASSWORD=... ADMIN_PASSWORD=... ./create-secrets.sh
# Los secretos quedan cifrados en el Raft log del Swarm y solo se montan (en memoria, /run/secrets)
# en los contenedores de los servicios que los declaran.
set -euo pipefail

create() {
  local name=$1 value=$2
  if [ -z "$value" ]; then echo "Falta valor para $name"; exit 1; fi
  if docker secret inspect "$name" >/dev/null 2>&1; then
    echo "secret $name ya existe (para rotarlo: docker stack rm, docker secret rm $name y volver a crear)"
  else
    printf '%s' "$value" | docker secret create "$name" - >/dev/null
    echo "secret $name creado"
  fi
}

create jwt_secret       "${JWT_SECRET:-}"
create db_password      "${DB_PASSWORD:-}"
create db_root_password "${DB_ROOT_PASSWORD:-}"
create admin_password   "${ADMIN_PASSWORD:-}"
docker secret ls

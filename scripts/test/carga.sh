#!/usr/bin/env bash
# Prueba de carga simple (sin herramientas extra): N peticiones con C en paralelo contra el gateway.
#   ./carga.sh http://<IP_EC2>:8080 300 20
# Luego, en el manager, ver como se reparten entre replicas:
#   docker service logs sistema_api-gateway --since 2m 2>/dev/null | grep -o 'destino=[0-9.:]*' | sort | uniq -c
set -euo pipefail
GW="${1:-http://localhost:8080}"; N="${2:-200}"; C="${3:-20}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin123}"

TOKEN=$(curl -s -X POST "$GW/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"email\":\"admin@duoc.cl\",\"password\":\"$ADMIN_PASSWORD\"}" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
[ -n "$TOKEN" ] || { echo "No se pudo obtener token"; exit 1; }

echo "Enviando $N peticiones ($C concurrentes) a $GW ..."
INICIO=$(date +%s)
seq 1 "$N" | xargs -P "$C" -I{} sh -c '
  if [ $(( {} % 4 )) -eq 0 ]; then
    curl -s -o /dev/null -w "%{http_code} %{time_total}\n" -X POST "$0/api/compras" \
      -H "Authorization: Bearer $1" -H "Content-Type: application/json" \
      -d "{\"idUsuario\":1,\"idVideojuego\":$(( {} % 5 + 1 )),\"cantidad\":1}"
  else
    curl -s -o /dev/null -w "%{http_code} %{time_total}\n" "$0/api/usuarios" -H "Authorization: Bearer $1"
  fi' "$GW" "$TOKEN" > /tmp/carga.txt
FIN=$(date +%s)

echo "== Codigos HTTP =="; awk '{print $1}' /tmp/carga.txt | sort | uniq -c
awk -v n="$N" -v t="$((FIN-INICIO))" '{s+=$2; if($2>m)m=$2} END {printf "Tiempo total: %ss | promedio: %.3fs | maximo: %.3fs | %.1f req/s\n", t, s/n, m, (t>0?n/t:n)}' /tmp/carga.txt

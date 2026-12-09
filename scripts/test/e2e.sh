#!/usr/bin/env bash
# Prueba de extremo a extremo del sistema:
#   login -> registro -> compra (gateway -> ms-compras -> ms-usuarios) -> SQS -> Lambda -> DynamoDB
#   -> callback -> compra PROCESADA. Ademas valida que el gateway proteja el backend.
#
#   ./e2e.sh http://<IP_EC2>:8080          (o la URL de AWS API Gateway)
#   ADMIN_PASSWORD=admin123 ./e2e.sh http://localhost:8080
set -uo pipefail
GW="${1:-http://localhost:8080}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@duoc.cl}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin123}"
ESPERA_PROCESADA="${ESPERA_PROCESADA:-90}"
OK=0; FAIL=0

json() { sed -n "s/.*\"$1\":\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" | head -n1; }
primer_id() { grep -o '"id":[0-9]*' | head -n1 | cut -d: -f2; }   # id de primer nivel (la compra trae el videojuego anidado)
check() { if [ "$2" = "$3" ]; then echo "  [OK]   $1"; OK=$((OK+1)); else echo "  [FAIL] $1 (esperado $3, obtenido $2)"; FAIL=$((FAIL+1)); fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

echo "== Gateway: $GW"

echo "1) Seguridad del API Gateway"
check "GET /api/compras sin token -> 401"        "$(code "$GW/api/compras")" 401
check "GET /api/usuarios con token falso -> 401" "$(code "$GW/api/usuarios" -H 'Authorization: Bearer a.b.c')" 401

echo "2) Login (JWT emitido por ms-usuarios)"
ADMIN_TOKEN=$(curl -s -X POST "$GW/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$ADMIN_EMAIL\",\"password\":\"$ADMIN_PASSWORD\"}" | json token)
check "login admin entrega token" "$([ -n "$ADMIN_TOKEN" ] && echo si || echo no)" si

EMAIL="cliente$(date +%s)@duoc.cl"
check "registro de usuario -> 201" "$(code -X POST "$GW/api/auth/register" -H 'Content-Type: application/json' \
  -d "{\"nombre\":\"Cliente E2E\",\"email\":\"$EMAIL\",\"password\":\"clave123\"}")" 201
LOGIN=$(curl -s -X POST "$GW/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"clave123\"}")
TOKEN=$(echo "$LOGIN" | json token)
UID_USR=$(echo "$LOGIN" | json id)   # usuario.id dentro de la respuesta
echo "     usuario $EMAIL (id $UID_USR)"

echo "3) Autorizacion por rol"
check "USER no puede borrar usuarios -> 403" "$(code -X DELETE "$GW/api/usuarios/1" -H "Authorization: Bearer $TOKEN")" 403

echo "4) Catalogo y compra: gateway -> ms-compras -> ms-usuarios (JWT propagado) -> MySQL -> SQS"
check "GET /api/videojuegos (catalogo) -> 200" "$(code "$GW/api/videojuegos" -H "Authorization: Bearer $TOKEN")" 200
COMPRA=$(curl -s -X POST "$GW/api/compras" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"idVideojuego":1,"cantidad":1}')
ID=$(echo "$COMPRA" | primer_id)
check "compra creada en estado PENDIENTE" "$(echo "$COMPRA" | json estado)" PENDIENTE
echo "     compra id=$ID"

echo "5) Procesamiento asincrono: SQS -> Lambda -> DynamoDB -> callback (max ${ESPERA_PROCESADA}s)"
ESTADO=""
for _ in $(seq 1 $((ESPERA_PROCESADA/3))); do
  ESTADO=$(curl -s "$GW/api/compras/$ID" -H "Authorization: Bearer $TOKEN" | json estado)
  [ "$ESTADO" = "PROCESADA" ] && break
  sleep 3
done
check "compra $ID PROCESADA por la Lambda" "$ESTADO" PROCESADA

if command -v aws >/dev/null 2>&1 && [ -n "$ID" ]; then
  ITEM=$(aws dynamodb get-item --table-name compras-procesadas --key "{\"idCompra\":{\"N\":\"$ID\"}}" \
    --query 'Item.{estado:estado.S,puntos:puntos.N}' --output text 2>/dev/null)
  echo "     DynamoDB compras-procesadas[$ID]: ${ITEM:-sin acceso/no encontrado}"
fi

echo "6) Aislamiento: el usuario solo ve sus compras"
LISTA=$(curl -s "$GW/api/compras" -H "Authorization: Bearer $TOKEN")
AJENAS=$(echo "$LISTA" | grep -o '"idUsuario":[0-9]*' | grep -vc "\"idUsuario\":$UID_USR$")
check "GET /api/compras no devuelve compras ajenas" "$AJENAS" 0

echo
echo "Resultado: $OK OK, $FAIL fallidas"
[ "$FAIL" -eq 0 ]

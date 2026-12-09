#!/usr/bin/env bash
# Vacia la tabla DynamoDB compras-procesadas (la borra y la vuelve a crear vacia).
# Usar junto con swarm/reset-bd-compras.sh: si los ids de compras vuelven a empezar en 1,
# la Lambda encontraria registros antiguos con el mismo idCompra.
set -euo pipefail
export MSYS_NO_PATHCONV=1
AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
TABLE_NAME="${TABLE_NAME:-compras-procesadas}"
DIR="$(cd "$(dirname "$0")" && pwd)"

if aws dynamodb describe-table --table-name "$TABLE_NAME" >/dev/null 2>&1; then
  echo "==> Borrando $TABLE_NAME"
  aws dynamodb delete-table --table-name "$TABLE_NAME" >/dev/null
  aws dynamodb wait table-not-exists --table-name "$TABLE_NAME"
fi
echo "==> Recreando $TABLE_NAME"
bash "$DIR/provision-cloud.sh"

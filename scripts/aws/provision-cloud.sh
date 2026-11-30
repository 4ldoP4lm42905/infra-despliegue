#!/usr/bin/env bash
# Provisiona (de forma idempotente) los servicios cloud que usa la solucion:
#   - SQS: compras-dlq (dead letter queue) y compras-queue (redrive tras 3 intentos)
#   - DynamoDB: compras-procesadas (on-demand)
# Se puede ejecutar cuantas veces se quiera: si el recurso existe, solo se actualiza/valida.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash en Windows: no convertir argumentos que empiezan con /
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

AWS_REGION="${AWS_REGION:-us-east-1}"
QUEUE_NAME="${QUEUE_NAME:-compras-queue}"
DLQ_NAME="${DLQ_NAME:-compras-dlq}"
TABLE_NAME="${TABLE_NAME:-compras-procesadas}"
export AWS_DEFAULT_REGION="$AWS_REGION"

echo "==> SQS: $DLQ_NAME"
DLQ_URL=$(aws sqs create-queue --queue-name "$DLQ_NAME" \
  --attributes MessageRetentionPeriod=1209600 --query QueueUrl --output text)
DLQ_ARN=$(aws sqs get-queue-attributes --queue-url "$DLQ_URL" \
  --attribute-names QueueArn --query Attributes.QueueArn --output text)

echo "==> SQS: $QUEUE_NAME (redrive -> $DLQ_NAME)"
QUEUE_URL=$(aws sqs create-queue --queue-name "$QUEUE_NAME" --query QueueUrl --output text)
ATTRS=$(mktemp)
cat > "$ATTRS" <<JSON
{
  "VisibilityTimeout": "60",
  "ReceiveMessageWaitTimeSeconds": "20",
  "MessageRetentionPeriod": "345600",
  "RedrivePolicy": "{\"deadLetterTargetArn\":\"${DLQ_ARN}\",\"maxReceiveCount\":\"3\"}"
}
JSON
aws sqs set-queue-attributes --queue-url "$QUEUE_URL" --attributes "file://$(winpath "$ATTRS")"
rm -f "$ATTRS"

echo "==> DynamoDB: $TABLE_NAME"
if ! aws dynamodb describe-table --table-name "$TABLE_NAME" >/dev/null 2>&1; then
  aws dynamodb create-table --table-name "$TABLE_NAME" \
    --attribute-definitions AttributeName=idCompra,AttributeType=N \
    --key-schema AttributeName=idCompra,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST >/dev/null
  aws dynamodb wait table-exists --table-name "$TABLE_NAME"
fi

echo
echo "QUEUE_URL=$QUEUE_URL"
echo "DLQ_ARN=$DLQ_ARN"
echo "TABLE=$TABLE_NAME ($(aws dynamodb describe-table --table-name "$TABLE_NAME" --query Table.TableStatus --output text))"

#!/usr/bin/env bash
# (Opcional) AWS API Gateway HTTP API delante del Spring Cloud Gateway de EC2, protegido con
# el Lambda Authorizer "jwt-authorizer" (repo lambda-compras) y con throttling.
#
#   Cliente ──► AWS API Gateway ──(Lambda Authorizer JWT)──► http://<EC2>:8080 (Spring Cloud Gateway) ──► microservicios
#
# Uso:  EC2_HOST=<ip_publica_manager> ./scripts/aws/provision-apigateway.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash en Windows: no convertir argumentos que empiezan con /
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
: "${EC2_HOST:?Definir EC2_HOST}"
API_NAME="${API_NAME:-ep3-videojuegos-api}"
BACKEND="http://${EC2_HOST}:8080"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AUTH_FN_ARN=$(aws lambda get-function --function-name jwt-authorizer --query Configuration.FunctionArn --output text)

API_ID=$(aws apigatewayv2 get-apis --query "Items[?Name=='$API_NAME'].ApiId | [0]" --output text)
if [ "$API_ID" = "None" ]; then
  API_ID=$(aws apigatewayv2 create-api --name "$API_NAME" --protocol-type HTTP \
    --cors-configuration 'AllowOrigins=*,AllowMethods=GET,POST,PUT,PATCH,DELETE,OPTIONS,AllowHeaders=authorization,content-type' \
    --query ApiId --output text)
  echo "API creada: $API_ID"
else
  echo "API existente: $API_ID (se recrean rutas e integraciones)"
  for r in $(aws apigatewayv2 get-routes --api-id "$API_ID" --query 'Items[].RouteId' --output text); do
    aws apigatewayv2 delete-route --api-id "$API_ID" --route-id "$r"; done
  for i in $(aws apigatewayv2 get-integrations --api-id "$API_ID" --query 'Items[].IntegrationId' --output text); do
    aws apigatewayv2 delete-integration --api-id "$API_ID" --integration-id "$i"; done
  for a in $(aws apigatewayv2 get-authorizers --api-id "$API_ID" --query 'Items[].AuthorizerId' --output text); do
    aws apigatewayv2 delete-authorizer --api-id "$API_ID" --authorizer-id "$a"; done
fi

integration() {
  aws apigatewayv2 create-integration --api-id "$API_ID" --integration-type HTTP_PROXY \
    --integration-method "$1" --integration-uri "$2" --payload-format-version 1.0 \
    --query IntegrationId --output text
}
INT_PROXY=$(integration ANY "$BACKEND/api/{proxy}")
INT_LOGIN=$(integration POST "$BACKEND/api/auth/login")
INT_REGISTER=$(integration POST "$BACKEND/api/auth/register")

AUTH_ID=$(aws apigatewayv2 create-authorizer --api-id "$API_ID" --name jwt-authorizer \
  --authorizer-type REQUEST --identity-source '$request.header.Authorization' \
  --authorizer-uri "arn:aws:apigateway:${AWS_REGION}:lambda:path/2015-03-31/functions/${AUTH_FN_ARN}/invocations" \
  --authorizer-payload-format-version 2.0 --enable-simple-responses \
  --authorizer-result-ttl-in-seconds 60 --query AuthorizerId --output text)

aws lambda add-permission --function-name jwt-authorizer --statement-id "apigw-${API_ID}-${AUTH_ID}" \
  --action lambda:InvokeFunction --principal apigateway.amazonaws.com \
  --source-arn "arn:aws:execute-api:${AWS_REGION}:${ACCOUNT_ID}:${API_ID}/authorizers/${AUTH_ID}" >/dev/null 2>&1 || true

# Rutas publicas (login/registro) y ruta protegida por el authorizer
aws apigatewayv2 create-route --api-id "$API_ID" --route-key 'POST /api/auth/login'    --target "integrations/$INT_LOGIN" >/dev/null
aws apigatewayv2 create-route --api-id "$API_ID" --route-key 'POST /api/auth/register' --target "integrations/$INT_REGISTER" >/dev/null
aws apigatewayv2 create-route --api-id "$API_ID" --route-key 'ANY /api/{proxy+}' --target "integrations/$INT_PROXY" \
  --authorization-type CUSTOM --authorizer-id "$AUTH_ID" >/dev/null

# Stage con despliegue automatico y throttling (protege al backend de picos/abuso)
if ! aws apigatewayv2 get-stage --api-id "$API_ID" --stage-name '$default' >/dev/null 2>&1; then
  aws apigatewayv2 create-stage --api-id "$API_ID" --stage-name '$default' --auto-deploy >/dev/null
fi
aws apigatewayv2 update-stage --api-id "$API_ID" --stage-name '$default' \
  --default-route-settings ThrottlingBurstLimit=50,ThrottlingRateLimit=100 >/dev/null

ENDPOINT=$(aws apigatewayv2 get-api --api-id "$API_ID" --query ApiEndpoint --output text)
echo
echo "AWS API Gateway listo: $ENDPOINT"
echo "  Login:     curl -X POST $ENDPOINT/api/auth/login -H 'Content-Type: application/json' -d '{\"email\":\"admin@duoc.cl\",\"password\":\"...\"}'"
echo "  Protegido: curl $ENDPOINT/api/compras -H 'Authorization: Bearer <token>'   (sin token => 401 del authorizer)"

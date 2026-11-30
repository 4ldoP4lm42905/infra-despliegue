#!/usr/bin/env bash
# Ejecutar DESDE TU PC. Arma el cluster completo por SSH:
#   inicializa el manager, une los workers y copia los archivos de despliegue al manager.
#
#   MANAGER=<ip_publica_manager> WORKERS="<ip_publica_w1> <ip_publica_w2>" KEY=~/labsuser.pem \
#     ./scripts/swarm/bootstrap-cluster.sh
set -euo pipefail
: "${MANAGER:?Definir MANAGER}"
KEY="${KEY:-labsuser.pem}"
USER_SSH="${USER_SSH:-ec2-user}"
SSH="ssh -i $KEY -o StrictHostKeyChecking=accept-new"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

echo "==> Esperando Docker en el manager ($MANAGER)"
until $SSH "$USER_SSH@$MANAGER" 'docker info >/dev/null 2>&1'; do sleep 10; done

echo "==> Copiando archivos de despliegue"
$SSH "$USER_SSH@$MANAGER" 'mkdir -p ~/infra/scripts'
scp -i "$KEY" -r "$ROOT/docker-stack.yml" "$USER_SSH@$MANAGER:~/infra/"
scp -i "$KEY" -r "$ROOT/scripts/swarm" "$ROOT/scripts/test" "$USER_SSH@$MANAGER:~/infra/scripts/"

echo "==> Inicializando Swarm"
$SSH "$USER_SSH@$MANAGER" 'bash ~/infra/scripts/swarm/init-manager.sh'
TOKEN=$($SSH "$USER_SSH@$MANAGER" 'docker swarm join-token -q worker')
MANAGER_PRIV=$($SSH "$USER_SSH@$MANAGER" "hostname -I | awk '{print \$1}'")

for W in ${WORKERS:-}; do
  echo "==> Uniendo worker $W"
  until $SSH "$USER_SSH@$W" 'docker info >/dev/null 2>&1'; do sleep 10; done
  $SSH "$USER_SSH@$W" "docker swarm join --token $TOKEN $MANAGER_PRIV:2377" || true
done

$SSH "$USER_SSH@$MANAGER" 'docker node ls'
echo "Listo. Ahora carga los secretos y despliega (ver README, seccion 4)."

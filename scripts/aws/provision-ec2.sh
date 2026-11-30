#!/usr/bin/env bash
# Crea la infraestructura EC2 del cluster Docker Swarm en AWS Academy (idempotente por tags):
#   - Security Group "ep3-swarm-sg" (SSH, 8080 gateway, 8761 eureka, 8090 visualizer + puertos de Swarm)
#   - 1 instancia manager + N workers (Amazon Linux 2023, t3.medium, LabInstanceProfile)
#   - IMDSv2 con hop limit 2 para que los CONTENEDORES obtengan las credenciales del rol (SQS)
#   - Elastic IP para el manager (la IP publica no cambia al reiniciar el lab)
#
# Uso:  WORKERS=1 ./scripts/aws/provision-ec2.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash en Windows: no convertir argumentos que empiezan con /
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
INSTANCE_TYPE="${INSTANCE_TYPE:-t3.medium}"
WORKERS="${WORKERS:-1}"
KEY_NAME="${KEY_NAME:-vockey}"                 # key pair por defecto de AWS Academy (labsuser.pem)
PROFILE="${INSTANCE_PROFILE:-LabInstanceProfile}"
SG_NAME="ep3-swarm-sg"
ADMIN_CIDR="${ADMIN_CIDR:-0.0.0.0/0}"          # recomendado: tu IP publica /32
DIR="$(cd "$(dirname "$0")" && pwd)"

VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)
AMI_ID=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
echo "VPC=$VPC_ID AMI=$AMI_ID"

# ---------- Security Group ----------
SG_ID=$(aws ec2 describe-security-groups --filters Name=group-name,Values=$SG_NAME Name=vpc-id,Values=$VPC_ID \
  --query 'SecurityGroups[0].GroupId' --output text)
if [ "$SG_ID" = "None" ]; then
  SG_ID=$(aws ec2 create-security-group --group-name $SG_NAME --vpc-id "$VPC_ID" \
    --description "EP3 Docker Swarm" --query GroupId --output text)
  allow() { aws ec2 authorize-security-group-ingress --group-id "$SG_ID" "$@" >/dev/null; }
  allow --protocol tcp --port 22   --cidr "$ADMIN_CIDR"     # SSH (GitHub Actions + admin)
  allow --protocol tcp --port 8080 --cidr 0.0.0.0/0        # API Gateway (unica entrada publica de la API)
  allow --protocol tcp --port 8761 --cidr "$ADMIN_CIDR"     # Dashboard Eureka
  allow --protocol tcp --port 8090 --cidr "$ADMIN_CIDR"     # Visualizer
  # Trafico interno del cluster: 2377/tcp (gestion), 7946/tcp+udp (gossip), 4789/udp (overlay VXLAN)
  allow --ip-permissions "IpProtocol=-1,UserIdGroupPairs=[{GroupId=$SG_ID}]"
  echo "Security group creado: $SG_ID"
else
  echo "Security group existente: $SG_ID"
fi

# ---------- Instancias ----------
launch() {
  local name=$1 role=$2
  local existing
  existing=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$name" "Name=instance-state-name,Values=pending,running,stopped" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text)
  if [ "$existing" != "None" ]; then
    aws ec2 start-instances --instance-ids "$existing" >/dev/null 2>&1 || true
    echo "$existing"; return
  fi
  aws ec2 run-instances --image-id "$AMI_ID" --instance-type "$INSTANCE_TYPE" --key-name "$KEY_NAME" \
    --security-group-ids "$SG_ID" --iam-instance-profile Name="$PROFILE" \
    --metadata-options HttpTokens=required,HttpPutResponseHopLimit=2,HttpEndpoint=enabled \
    --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=20,VolumeType=gp3}' \
    --user-data "file://$(winpath "$DIR/user-data.sh")" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$name},{Key=SwarmRole,Value=$role},{Key=Proyecto,Value=EP3}]" \
    --query 'Instances[0].InstanceId' --output text
}

MANAGER_ID=$(launch swarm-manager manager)
WORKER_IDS=()
for i in $(seq 1 "$WORKERS"); do WORKER_IDS+=("$(launch "swarm-worker-$i" worker)"); done
echo "Esperando que las instancias esten 'running'..."
aws ec2 wait instance-running --instance-ids "$MANAGER_ID" "${WORKER_IDS[@]}"

# ---------- Elastic IP para el manager ----------
if [ "${USE_EIP:-true}" = "true" ]; then
  ALLOC=$(aws ec2 describe-addresses --filters Name=tag:Name,Values=swarm-manager-eip \
    --query 'Addresses[0].AllocationId' --output text)
  if [ "$ALLOC" = "None" ]; then
    ALLOC=$(aws ec2 allocate-address --domain vpc \
      --tag-specifications 'ResourceType=elastic-ip,Tags=[{Key=Name,Value=swarm-manager-eip}]' \
      --query AllocationId --output text)
  fi
  aws ec2 associate-address --instance-id "$MANAGER_ID" --allocation-id "$ALLOC" >/dev/null
fi

echo
echo "================ Cluster ================"
aws ec2 describe-instances --instance-ids "$MANAGER_ID" "${WORKER_IDS[@]}" \
  --query 'Reservations[].Instances[].{Nombre:Tags[?Key==`Name`]|[0].Value,Id:InstanceId,IP_publica:PublicIpAddress,IP_privada:PrivateIpAddress}' \
  --output table
echo "Siguiente paso: MANAGER=<IP_publica_manager> WORKERS='<ip_worker1> ...' KEY=labsuser.pem ./scripts/swarm/bootstrap-cluster.sh"

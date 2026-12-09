# infra-despliegue – Sistema de venta de videojuegos (EP3 JVY0101)

Repositorio de **infraestructura y despliegue**: Docker Compose (local), stack de **Docker Swarm**
(AWS EC2), scripts de provisión AWS (EC2, SQS, DynamoDB, API Gateway), pruebas end-to-end y el pipeline
que despliega el sistema completo.

## Repositorios del sistema

| Repo | Rol | Puerto |
|---|---|---|
| `ms-usuarios` | Usuarios + login, emite JWT | 8081 (interno) |
| `ms-compras` | Compras, productor SQS | 8082 (interno) |
| `eureka-server` | Service discovery | 8761 |
| `api-gateway` | Entrada única, valida JWT, enruta vía Eureka | **8080 (público)** |
| `lambda-compras` | Lambda consumidora de SQS + Lambda Authorizer JWT | – |
| `infra-despliegue` | Este repo | – |

## Arquitectura

Diagrama editable en Draw.io: [`docs/arquitectura.drawio`](docs/arquitectura.drawio) (páginas *Arquitectura* y *Modelo de datos*).
Guía de la evaluación final: [`docs/guia-eft.md`](docs/guia-eft.md). Colección Postman: [`postman/`](postman/).

```
                         ┌──────────────────── AWS (us-east-1) ─────────────────────────────────────┐
                         │                                                                          │
 Cliente/Postman ──► [AWS API Gateway + Lambda Authorizer JWT] (opcional)                           │
        │                         │                                                                 │
        └──────────────► :8080 ───┴─► Docker Swarm (EC2 manager + EC2 worker, red overlay 10.20/16)  │
                                      ┌───────────────┐  lb://   ┌─────────────┐ x2  ┌──────────────┐│
                                      │ api-gateway x2│ ───────► │ ms-usuarios │ ──► │mysql-usuarios││
                                      │ (JWT, rutas)  │          └─────────────┘     └──────────────┘│
                                      └──────┬────────┘                ▲ JWT propagado               │
                                             │ lb://            ┌──────┴──────┐ x2  ┌──────────────┐ │
                                             └────────────────► │ ms-compras  │ ──► │mysql-compras │ │
                                       eureka-server (registro) └──────┬──────┘     └──────────────┘ │
                                                                       │ SendMessage (rol LabInstanceProfile)
                                                                       ▼                              │
                                                  SQS compras-queue ──(3 fallos)──► SQS compras-dlq   │
                                                                       │ event source mapping         │
                                                                       ▼                              │
                                                       Lambda procesar-compras ──► DynamoDB compras-procesadas
                                                                       │                              │
                                                                       └─ PATCH /api/compras/{id}/estado (JWT SERVICE) vía :8080
                         └──────────────────────────────────────────────────────────────────────────┘
```

---

## 1. Local con Docker Compose (IE2, IE3)

```bash
# los 6 repos clonados en la misma carpeta
cd infra-despliegue && cp .env.example .env
docker compose up -d --build
docker compose ps                         # todos "healthy"
open http://localhost:8761                # Eureka: ver ms-usuarios, ms-compras, api-gateway
ADMIN_PASSWORD=admin123 ./scripts/test/e2e.sh http://localhost:8080
```

`docker-compose.yml` levanta **2 BDs MySQL + 4 apps Java** en la red `backend`.
Cada app depende de que su BD esté *healthy* (`depends_on: condition: service_healthy`).
Localmente SQS está desactivado (`AWS_SQS_ENABLED=false`): la compra queda `PENDIENTE` y el
mensaje se ve en `docker compose logs ms-compras`. Para usar SQS real desde tu PC pon las credenciales de AWS Academy en `.env`.

---

## 2. Infraestructura en AWS Academy

Requisitos: Learner Lab iniciado, AWS CLI v2 con las credenciales de *AWS Details*, y `labsuser.pem`.

```bash
./scripts/aws/provision-ec2.sh            # SG + manager + 1 worker (t3.medium) + Elastic IP
./scripts/aws/provision-cloud.sh          # SQS compras-queue + compras-dlq + DynamoDB
```

`provision-ec2.sh` crea las instancias con **`LabInstanceProfile`** y **IMDSv2 con hop limit 2**:
así los contenedores de ms-compras obtienen credenciales temporales del rol para usar SQS, sin guardar
claves en imágenes ni variables.

Security group `ep3-swarm-sg`:

| Puerto | Origen | Uso |
|---|---|---|
| 22/tcp | ADMIN_CIDR | SSH (GitHub Actions / admin) |
| 8080/tcp | 0.0.0.0/0 | API Gateway (única entrada de la API) |
| 8761, 8090/tcp | ADMIN_CIDR | Eureka / Visualizer |
| todo | el mismo SG | Swarm: 2377/tcp, 7946/tcp+udp, 4789/udp |

---

## 3. Cluster Docker Swarm (IE7)

### Opción automática (desde tu PC)

```bash
MANAGER=<ip_publica_manager> WORKERS="<ip_publica_worker1>" KEY=~/labsuser.pem \
  ./scripts/swarm/bootstrap-cluster.sh
```

### Opción manual

**En el manager:**
```bash
ssh -i labsuser.pem ec2-user@<IP_MANAGER>
git clone https://github.com/<usuario>/infra-despliegue.git ~/infra && cd ~/infra
./scripts/swarm/init-manager.sh            # docker swarm init + label db=true + imprime los tokens
```

**Añadir un nodo WORKER** (en el nuevo nodo):
```bash
./scripts/swarm/join-node.sh <TOKEN_WORKER> <IP_PRIVADA_MANAGER>
# equivale a: docker swarm join --token <TOKEN_WORKER> <IP_PRIVADA_MANAGER>:2377
```

**Añadir un nodo MANAGER** (alta disponibilidad del plano de control):
```bash
# en el manager actual:  docker swarm join-token manager
./scripts/swarm/join-node.sh <TOKEN_MANAGER> <IP_PRIVADA_MANAGER>
```
Usar un número **impar** de managers (1, 3 o 5): Raft necesita mayoría (con 3 managers se tolera la caída de 1).

**Otras operaciones de nodos:**
```bash
docker node ls                                        # estado de los nodos
docker node promote <nodo> / docker node demote <nodo>
docker node update --availability drain <nodo>        # mantenimiento: mueve sus tareas a otros nodos
docker node update --availability active <nodo>
docker node update --label-add db=true <nodo>         # dónde pueden correr las BDs
docker swarm leave                                    # (en el nodo) salir del cluster
```

---

## 4. Desplegar el stack

```bash
# en el manager
export JWT_SECRET='...' DB_PASSWORD='...' DB_ROOT_PASSWORD='...' ADMIN_PASSWORD='...'
./scripts/swarm/create-secrets.sh                     # Docker secrets
DOCKERHUB_USERNAME=<usuario> ./scripts/swarm/deploy-stack.sh
./scripts/swarm/status.sh                             # nodos, servicios, réplicas por nodo
```

Visualizer: `http://<IP_MANAGER>:8090` · Eureka: `http://<IP_MANAGER>:8761`

## 5. Escalado (IE8)

```bash
./scripts/swarm/scale.sh ms-compras 4                 # hacia arriba
./scripts/swarm/scale.sh ms-compras 1                 # hacia abajo
./scripts/swarm/scale.sh api-gateway 3 ms-usuarios 3

# Carga mientras se escala y verificación del balanceo entre réplicas:
./scripts/test/carga.sh http://<IP_MANAGER>:8080 400 25
docker service logs sistema_api-gateway --since 2m 2>/dev/null | grep -o 'destino=[0-9.:]*' | sort | uniq -c
```

Las réplicas nuevas se registran en Eureka (~10 s) y el gateway empieza a repartirles tráfico; al bajar,
Eureka las expulsa en ≤10 s (self-preservation desactivado) y el `retry(2)` del gateway cubre el intervalo.

## 6. Pruebas end-to-end

Reinicio de datos de compras (una vez, al pasar a la versión EFT): `scripts/swarm/reset-bd-compras.sh` (en el manager) y `scripts/aws/reset-dynamodb.sh`.


```bash
ADMIN_PASSWORD=... ./scripts/test/e2e.sh http://<IP_MANAGER>:8080
```
Verifica: 401 sin token / token falso → login → registro → 403 por rol → compra `PENDIENTE` →
SQS → Lambda → DynamoDB → callback → compra `PROCESADA` → aislamiento de datos por usuario.

## 7. AWS API Gateway + Lambda Authorizer (opcional, IE12)

```bash
EC2_HOST=<IP_MANAGER> ./scripts/aws/provision-apigateway.sh
./scripts/test/e2e.sh https://<api-id>.execute-api.us-east-1.amazonaws.com
```
Agrega un segundo nivel: el JWT se valida en AWS (Lambda Authorizer) y hay *throttling* (100 req/s, ráfaga 50)
antes de que el tráfico llegue a EC2.

---

## 8. CI/CD (IE4, IE5)

Cada repo tiene su pipeline en `.github/workflows/`:

| Repo | Etapas |
|---|---|
| ms-usuarios, eureka-server, api-gateway | build + test → imagen (push Docker Hub, escaneo Trivy) → `docker service update` en Swarm → smoke test |
| ms-compras | igual + **provisión de SQS/DLQ** |
| lambda-compras | tests → **provisión SQS/DLQ/DynamoDB** → despliegue de funciones + trigger SQS → e2e por la cola |
| infra-despliegue | validación de archivos → **provisión SQS/DLQ/DynamoDB** → secrets + `docker stack deploy` → e2e |

Trazabilidad: las imágenes se etiquetan con el SHA corto del commit (`ms-compras:3f2a1bc`) y llevan
el label `org.opencontainers.image.revision`; `docker service inspect` muestra qué commit corre.

### Secrets de GitHub (Settings → Secrets and variables → Actions)

| Secret | Valor |
|---|---|
| `DOCKERHUB_USERNAME` / `DOCKERHUB_TOKEN` | Usuario y *access token* de Docker Hub |
| `EC2_HOST` | IP pública (Elastic IP) del manager |
| `EC2_USER` | `ec2-user` |
| `EC2_SSH_KEY` | Contenido de `labsuser.pem` |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Learner Lab → AWS Details → AWS CLI (**cambian en cada sesión del lab**) |
| `JWT_SECRET` | ≥ 32 caracteres, solo letras/números (igual en todos los repos) |
| `DB_PASSWORD`, `DB_ROOT_PASSWORD`, `ADMIN_PASSWORD` | Contraseñas |

Tip: con GitHub CLI se cargan en todos los repos de una vez:
`for r in ms-usuarios ms-compras eureka-server api-gateway lambda-compras infra-despliegue; do gh secret set -f secrets.env -R <usuario>/$r; done`

---

## 9. Decisiones técnicas del cluster (IE9)

**Escalabilidad**
- Servicios *stateless* (JWT, sin sesión): cualquier réplica atiende cualquier petición → se escalan con `docker service scale`.
- Descubrimiento con **Eureka + balanceo client-side** (`lb://`): el gateway y ms-compras reparten entre todas las réplicas registradas. La subred overlay fija (`10.20.0.0/16`) + `preferred-networks` garantizan que cada réplica se registre con la IP correcta.
- El **routing mesh** de Swarm publica 8080 en todos los nodos: se puede entrar por cualquier IP del cluster.
- El trabajo pesado post-compra se saca del request (SQS + Lambda), que escala sola según la cola.
- Límites de CPU/memoria por servicio + `MaxRAMPercentage=75`: el scheduler sabe cuántas réplicas caben por nodo.

**Disponibilidad**
- 2 réplicas por servicio repartidas entre manager y worker: si cae un nodo o un contenedor, el otro sigue atendiendo y Swarm recrea las tareas (`restart_policy: any`).
- **Rolling updates** `start-first`, de a una réplica, con `HEALTHCHECK` de la imagen y `failure_action: rollback`: un despliegue malo se revierte solo, sin downtime.
- Elastic IP en el manager: la dirección pública no cambia entre sesiones del lab.
- DLQ: un mensaje que falla 3 veces no se pierde.
- Escalable a 3 managers para tolerar la caída de uno (Raft).

**Mantenibilidad / seguridad**
- Un solo archivo declarativo (`docker-stack.yml`) versionado en Git; los pipelines son la única vía de cambio.
- Imágenes inmutables etiquetadas por commit → rollback a cualquier versión: `docker service update --image usuario/ms-compras:<sha> sistema_ms-compras` o `docker service rollback`.
- **Docker secrets** (cifrados en Raft, montados en memoria) en lugar de contraseñas en variables; Spring los lee con `configtree`.
- **Base de datos por microservicio** (`bd_usuarios`, `bd_compras`), fijadas con `node.labels.db==true` al nodo que tiene el volumen.
- Solo el gateway expone la API; microservicios y BDs viven únicamente en la red overlay.
- Imágenes multi-stage, Alpine JRE, usuario no-root, escaneadas con Trivy en cada build.

**Limitaciones conocidas (y cómo se resolverían en producción)**
- MySQL con volumen local en un nodo → en producción: Amazon RDS Multi-AZ.
- Un solo manager → 3 managers en distintas zonas de disponibilidad.
- HTTP sin TLS hacia EC2 → TLS en AWS API Gateway / ALB con certificado ACM.

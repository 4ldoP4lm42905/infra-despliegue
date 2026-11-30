# Guion del video (3–8 min) – EP3

Orden pensado para seguir la pauta (IE2 → IE15) con un hilo conductor: *"seguimos una compra de principio a fin"*.
Tiempo sugerido entre paréntesis. Tener todo levantado ANTES de grabar (el primer arranque de Java tarda).

| # | Indicador | Qué mostrar | Comandos / pantalla |
|---|---|---|---|
| 0 | IE16 (0:20) | Intro: problema, arquitectura | Diagrama del README de `infra-despliegue` |
| 1 | IE2 (0:45) | Build y arranque local; endpoints de cada microservicio | `docker compose up -d --build`, `docker compose ps` (healthy); Postman: login en `:8081`, compra en `:8082`, lo mismo vía gateway `:8080` |
| 2 | IE3 (0:30) | Estructura de `docker-compose.yml` y `docker-stack.yml` | Señalar: 2 BDs, 4 apps, red, `depends_on` healthy; en el stack: `deploy`, `replicas`, `secrets`, red overlay |
| 3 | IE7 (0:30) | Cluster: manager + worker | `docker node ls`, `./scripts/swarm/status.sh`, Visualizer `:8090` |
| 4 | IE6 (0:50) | Pipeline en acción | Cambiar un mensaje en ms-compras → `git push` → GitHub Actions: build/test → Docker Hub → provisión SQS → deploy → smoke test verde; `docker service ps sistema_ms-compras` muestra la imagen nueva (SHA) |
| 5 | IE8 (0:40) | Escalado dinámico | `./scripts/test/carga.sh ... &` y en paralelo `./scripts/swarm/scale.sh ms-compras 4` → Visualizer + Eureka muestran 4 réplicas → `... ms-compras 1`; la carga sigue respondiendo 200 |
| 6 | IE9 (0:40) | Decisiones del cluster | Sección 9 del README: stateless + Eureka, réplicas en 2 nodos, rolling update con rollback, secrets, BD por servicio |
| 7 | IE11 (0:25) | La cola en AWS | Consola SQS: `compras-queue` (redrive a `compras-dlq`, visibility 60 s). Por qué: la compra no espera el post-procesamiento |
| 8 | IE12 (0:30) | API Gateway protegiendo el backend | `curl :8080/api/compras` → 401; token alterado → 401; USER haciendo DELETE → 403; mostrar que 8081/8082 no están publicados en EC2. (Opcional: AWS API Gateway + Lambda Authorizer) |
| 9 | IE13 (0:30) | Lambda | Consola Lambda `procesar-compras`: trigger SQS, variables, código del handler; ejemplo con `events/sqs-compra.json` |
| 10 | IE14 (0:30) | Productor → cola → consumidor | Crear compra en Postman → CloudWatch Logs de la Lambda → item en DynamoDB → `GET /api/compras/{id}` = PROCESADA |
| 11 | IE15 (0:30) | Prueba end-to-end + escalabilidad | `./scripts/test/e2e.sh http://<IP>:8080` (todo OK) y resultado de `carga.sh` |
| 12 | IE16 (0:10) | Cierre | Resumen y mejoras futuras (RDS, 3 managers, TLS) |

Consejos (IE17): grabar con audífonos con micrófono, en una habitación silenciosa; ensayar una vez; subir el tamaño de letra de la terminal.

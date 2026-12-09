# Guía EFT JVY0101 — qué mostrar en el video y dónde está cada evidencia

> Esta guía indica **qué mostrar y con qué comando**. La explicación técnica, las justificaciones de diseño y
> las conclusiones del video deben ser **con tus palabras** (la pauta prohíbe redactarlas con IA).
> Duración exigida: **5 a 15 minutos**.

## 1. Encargo (grupal)

| IE | Entregable | Dónde |
|---|---|---|
| IE1, IE2 | Diagrama general de arquitectura (Draw.io), página **Arquitectura** | `docs/arquitectura.drawio` → exportar PNG |
| IE8 (apoyo) | Página **Modelo de datos** del mismo archivo (relación `videojuegos 1 ── N compras`) | `docs/arquitectura.drawio` |
| IE3 | Capas controller / service / repository / model + DTO, mapper, exception, config | `ms-usuarios/ARQUITECTURA.md`, `ms-compras/ARQUITECTURA.md` |
| IE8 | `@OneToMany` / `@ManyToOne` / `@JoinColumn` | `ms-compras/src/main/java/.../model/Videojuego.java` y `Compra.java` |
| IE10 | Ramas `main`, `develop`, `feature/*` y Pull Requests | GitHub → pestañas **Branches**, **Pull requests**, **Commits** |

**Exportar el diagrama:** abrir https://app.diagrams.net → *Abrir archivo existente* → `arquitectura.drawio` →
*Archivo → Exportar como → PNG* (zoom 100 %, borde 10, fondo blanco). Repetir con la página *Modelo de datos*.

## 2. Presentación (individual): qué mostrar por indicador

| IE | Qué mostrar | Cómo |
|---|---|---|
| **IE4** Endpoints REST | Controladores con `@RestController`, `@GetMapping`, `@PostMapping`…; códigos 201+Location, 204, 404, 409; paginación | `VideojuegoController.java`, `CompraController.java`, `UsuarioController.java` · Swagger `http://localhost:8082/swagger-ui.html` |
| **IE5** Pruebas Postman | Colección `postman/EFT-Videojuegos.postman_collection.json`: casos OK **y errores** (400, 401, 403, 404, 409) | Postman → *Run collection* → mostrar los tests en verde |
| **IE6** Conexión a BD | `application.properties` (`spring.datasource.*`, `spring.jpa.*`) y `pom.xml` (`spring-boot-starter-data-jpa`, `mysql-connector-j`, `h2` para tests) | ver comandos de la sección 3 |
| **IE7** CRUD con persistencia | Postman carpeta **4** (videojuegos) y **3** (usuarios): crear → leer → actualizar → eliminar → 404; luego ver la fila en MySQL | sección 3 |
| **IE9** Maven | `clean`, `test`, `package`, el `.jar` generado y ejecutarlo | sección 4 |
| **IE11** Dockerfile | Multi-stage, capas del jar, JRE Alpine, usuario no-root, HEALTHCHECK, `.dockerignore`; `docker build` + `docker images` | sección 5 |
| **IE12** Compose / Swarm | `docker-compose.yml` (local) y `docker-stack.yml` (Swarm: redes overlay, volúmenes, secrets, deploy) | `docker compose ps` · `docker stack services sistema` |
| **IE13** Pipeline CI/CD | `.github/workflows/ci-cd.yml`: disparadores por rama, jobs y `needs` | GitHub → Actions → ejecución sobre `main` |
| **IE14** Etapas cloud | Job **Provisionar cola SQS** (ms-compras), **provision** (lambda-compras), **provision-cloud** (infra) | abrir el log del job: `create-queue`, `create-table` |
| **IE15** Pipeline exitoso | Ejecución en verde + servicio respondiendo en la nube | smoke test del pipeline + Postman contra `44.216.170.166:8080` |
| **IE16** Cluster Swarm | Nodos manager y worker, servicios repartidos | `docker node ls` · `./scripts/swarm/status.sh` · Visualizer `:8090` |
| **IE17** Escalabilidad | Escalar réplicas con carga y mostrar el efecto | `./scripts/test/carga.sh` + `./scripts/swarm/scale.sh ms-compras 4` → `1` · Visualizer · Eureka · reparto `destino=` en logs |
| **IE18** FaaS + cola | Productor (ms-compras) → SQS → Lambda (consumidor) → DynamoDB → callback | Postman 5.1 → SQS → Lambda → CloudWatch → DynamoDB → Postman 5.2 `PROCESADA` |
| **IE19 / IE20** | Orden e hilo conductor, lenguaje técnico, audio limpio | audífonos con micrófono, sin ruido |

## 3. Base de datos (IE6, IE7, IE8)

```bash
# Propiedades de conexión y dependencias
cat ms-compras/src/main/resources/application.properties | grep -E "datasource|jpa"
grep -A2 -E "data-jpa|mysql-connector|<artifactId>h2" ms-compras/pom.xml

# Ver las tablas que creó Hibernate y la FK de la relación (entorno local)
cd infra-despliegue
docker compose exec -T mysql-compras sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" bd_compras -e "SHOW TABLES; SHOW CREATE TABLE compras\G"'

# Persistencia efectiva: después de un POST/PUT/DELETE en Postman
docker compose exec -T mysql-compras sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" bd_compras -e "SELECT id,titulo,plataforma,precio,stock FROM videojuegos; SELECT id,id_usuario,videojuego_id,cantidad,monto_total,estado FROM compras;"'
```

En AWS (desde el manager):
```bash
docker exec -it $(docker ps -q -f name=sistema_mysql-compras) sh -c 'mysql -uroot -p"$(cat /run/secrets/DB_ROOT_PASSWORD)" bd_compras -e "SELECT id,titulo,stock FROM videojuegos; SELECT id,videojuego_id,estado FROM compras ORDER BY id DESC LIMIT 5;"'
```

## 4. Maven (IE9)

Requiere JDK 17 o superior en tu PC (`java -version`). Desde Git Bash:

```bash
cd /c/ep3/EP3-repos/ms-compras
./mvnw -v                    # versión de Maven y Java
./mvnw clean                 # borra target/
./mvnw test                  # compila y ejecuta tests (JUnit + H2) → "Tests run: N, Failures: 0"
./mvnw package -DskipTests   # genera target/app.jar
ls -lh target/*.jar          # el artefacto
./mvnw verify                # ciclo completo: compile → test → package
```

Para mostrar que el `.jar` es **ejecutable** sin depender de bases de datos, usa eureka-server:

```bash
cd /c/ep3/EP3-repos/eureka-server
./mvnw -q package -DskipTests && java -jar target/app.jar --server.port=8762
# abrir http://localhost:8762 y luego Ctrl + C
```

## 5. Docker (IE11)

```bash
cd /c/ep3/EP3-repos/ms-compras
docker build -t ms-compras:demo .
docker images ms-compras            # tamaño de la imagen final
docker history ms-compras:demo      # capas (dependencias separadas de la aplicación)
docker run --rm --entrypoint id ms-compras:demo   # uid/gid del usuario sin privilegios "spring"
```

## 6. Reiniciar datos de compras (una sola vez al pasar de EP3 a EFT)

La tabla `compras` cambió (nueva FK `videojuego_id`). Después de desplegar la versión EFT:

```bash
# Local
cd /c/ep3/EP3-repos/infra-despliegue && docker compose down -v && docker compose up -d --build

# AWS (en el manager)
cd ~/infra && ./scripts/swarm/reset-bd-compras.sh

# AWS (en tu PC): vaciar DynamoDB
cd /c/ep3/EP3-repos/infra-despliegue && ./scripts/aws/reset-dynamodb.sh
```

## 7. Declaración de uso de IA (obligatoria según la pauta)

Completa y revisa este registro con lo que realmente usaste; **la reflexión personal debe escribirla cada
integrante sin IA**. Formato de cita: https://bibliotecas.duoc.cl/ia

| Herramienta | Uso | Revisión hecha por el equipo |
|---|---|---|
| Claude (Anthropic), Opus 5.5 | Apoyo en código (seguridad JWT, catálogo JPA, Dockerfiles, pipelines, scripts), generación del archivo base del diagrama y de la colección Postman | *(describir qué revisaste, probaste y modificaste)* |

#!/usr/bin/env bash
# Ejecutar EN EL MANAGER. Reinicia la base de datos bd_compras (borra su volumen) para que
# Hibernate cree el esquema nuevo: tablas videojuegos + compras con la FK videojuego_id.
# Necesario una sola vez al pasar de la version EP3 (compras.id_videojuego) a la EFT.
set -euo pipefail
STACK="${STACK:-sistema}"
VOL="${STACK}_mysql_compras"

echo "==> Deteniendo ms-compras y mysql-compras"
docker service scale "${STACK}_ms-compras=0" "${STACK}_mysql-compras=0" >/dev/null

echo "==> Borrando el volumen $VOL"
for i in $(seq 1 30); do
  if docker volume rm "$VOL" >/dev/null 2>&1 || ! docker volume inspect "$VOL" >/dev/null 2>&1; then
    echo "    volumen eliminado"; break
  fi
  sleep 3
done

echo "==> Levantando mysql-compras (BD vacia)"
docker service scale "${STACK}_mysql-compras=1" >/dev/null
for i in $(seq 1 40); do
  docker service ps "${STACK}_mysql-compras" --filter desired-state=running --format '{{.CurrentState}}' | grep -q Running && break
  sleep 3
done
sleep 20   # primer arranque de MySQL: crea usuario y base de datos

echo "==> Levantando ms-compras (crea tablas y carga el catalogo)"
docker service scale "${STACK}_ms-compras=2"
docker service ls --filter name="${STACK}_"

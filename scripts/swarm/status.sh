#!/usr/bin/env bash
# Estado del cluster y del stack
STACK="${STACK:-sistema}"
echo "== Nodos ==";      docker node ls
echo; echo "== Servicios =="; docker stack services "$STACK"
echo; echo "== Tareas por nodo =="
docker stack ps "$STACK" --filter desired-state=running --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}'

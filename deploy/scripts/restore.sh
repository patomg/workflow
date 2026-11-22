#!/usr/bin/env bash
# Restaura un respaldo hecho con backup.sh (por ejemplo, del notebook al servidor).
# Reemplaza TODO lo que haya en la base de esta máquina.
# Uso (desde la carpeta deploy):  ./scripts/restore.sh backups/n8n-AAAAMMDD-HHMMSS.dump
set -euo pipefail
dump="$(realpath "${1:?Indica el archivo .dump a restaurar}")"
cd "$(dirname "$0")/.."

docker compose stop n8n 2>/dev/null || true
docker compose up -d --wait postgres
docker compose cp "$dump" postgres:/tmp/restore.dump
docker compose exec -T postgres sh -c \
  'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists --no-owner /tmp/restore.dump; rm -f /tmp/restore.dump'

echo "Restaurado. Ahora levanta todo con: docker compose --profile <dev|prod> up -d"

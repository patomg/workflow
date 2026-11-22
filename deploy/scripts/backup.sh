#!/usr/bin/env bash
# Respaldo completo de n8n: flujos, credenciales (cifradas), data tables y ejecuciones.
# Uso (desde la carpeta deploy):  ./scripts/backup.sh
# Deja el archivo en deploy/backups/ y conserva los últimos 7.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p backups
file="n8n-$(date +%Y%m%d-%H%M%S).dump"

docker compose exec -T postgres sh -c \
  "pg_dump -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" -Fc -f /tmp/$file"
docker compose cp "postgres:/tmp/$file" "backups/$file"
docker compose exec -T postgres rm -f "/tmp/$file"

ls -1t backups/n8n-*.dump | tail -n +8 | xargs -r rm --
echo "Respaldo listo: deploy/backups/$file"

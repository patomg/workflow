# Despliegue del bot: n8n + Postgres

Un solo `docker-compose.yml` para los dos ambientes. Lo único que cambia entre el notebook y el servidor es el archivo `.env`.

| | Desarrollo (notebook Windows) | Producción (Hetzner, desde el 6-dic) |
|---|---|---|
| Comando | `docker compose --profile dev up -d` | `docker compose --profile prod up -d` |
| Cómo llega internet | Cloudflare Tunnel (`cloudflared`) | Caddy con HTTPS automático |
| URL | `https://dev.tudominio.cl` | `https://bot.tudominio.cl` |

Probado con n8n 2.48.7, Postgres 17, Caddy 2 y cloudflared 2026.11.1.

## Reglas para que la migración no obligue a tocar los flujos

1. **La misma `N8N_ENCRYPTION_KEY` en dev y prod.** Con otra clave, las credenciales migradas no se pueden leer.
2. **Se migra la base de datos completa** (`backup.sh` → `restore.sh`). Así los flujos, credenciales y data tables conservan sus IDs y ningún nodo hay que volver a configurar.
3. **La misma versión de n8n** en los dos lados (`N8N_VERSION`). Se actualiza primero en dev y después en prod, nunca al revés.
4. **Nada de URLs fijas en los nodos.** La URL pública sale de `N8N_DOMAIN`. Los números de teléfono y datos de cada negocio van en una tabla, no escritos en los nodos.
5. **Lo que cambia entre ambientes son los valores de las credenciales**, por ejemplo la app de Meta de dev y la de prod. Se edita el contenido de la credencial, que sigue siendo la misma, y los flujos no se tocan.

---

## A. Desarrollo en el notebook (Windows)

### 1. Instalar Docker Desktop
1. Descárgalo de docker.com e instálalo con la opción **WSL 2**. Reinicia el PC.
2. En PowerShell revisa: `docker compose version`
3. En Docker Desktop → Settings → General, marca "Start Docker Desktop when you sign in" si quieres que arranque solo.

### 2. Bajar el repo
```powershell
git clone -b claude/gallant-heisenberg-gbwbmd https://github.com/patomg/workflow C:\bot\workflow
cd C:\bot\workflow\deploy
copy .env.example .env
notepad .env
```
Completa el `.env`:
- `POSTGRES_PASSWORD`: genérala con `docker run --rm alpine sh -c "head -c 24 /dev/urandom | base64"`
- `N8N_ENCRYPTION_KEY`: si vas a migrar tu n8n viejo, usa la que ya tenía (paso 6). Si no, genera una con el mismo comando, cambiando `24` por `32`. **Guárdala también en un lugar seguro, fuera del PC.**
- `N8N_DOMAIN`: `dev.tudominio.cl`

### 3. Dominio en Cloudflare (una vez)
El túnel con URL fija necesita un dominio administrado por Cloudflare (plan gratis).
1. Compra el dominio, por ejemplo un `.cl` en nic.cl.
2. En dash.cloudflare.com → **Add a domain**, plan **Free**.
3. En NIC Chile, cambia los servidores DNS por los dos que te indique Cloudflare. Espera a que Cloudflare diga **Active** (pueden pasar horas).

### 4. Crear el túnel
1. Cloudflare → **Zero Trust → Networks → Tunnels → Create a tunnel → Cloudflared**, con el nombre `bot-dev`.
2. En "Install and run a connector" copia el **token** (el texto largo después de `--token`) y pégalo en `CLOUDFLARE_TUNNEL_TOKEN` del `.env`. No hay que instalar nada en Windows: el conector corre dentro de Docker.
3. En **Public Hostname**: subdominio `dev`, tu dominio, tipo **HTTP**, URL **`n8n:5678`**.

### 5. Levantar
```powershell
docker compose --profile dev up -d
docker compose ps
docker compose logs cloudflared    # debe decir "Registered tunnel connection"
```
Abre `https://dev.tudominio.cl` (o `http://localhost:5678`).
- **Si vas a migrar tu n8n viejo, salta al paso 6 antes de crear nada**: la migración reemplaza todo, incluido el usuario.
- Si partes de cero, crea tu usuario y activa el **MFA** (Settings → Personal).

### 6. Traer lo que tienes en el n8n viejo (una sola vez)
Tu n8n de `npx n8n` guarda todo en `C:\Users\<tu-usuario>\.n8n` (SQLite). Con estos pasos se pasa todo con los mismos IDs, data tables incluidas.

1. Cierra el n8n viejo y **haz una copia** de la carpeta `C:\Users\<tu-usuario>\.n8n`.
2. Abre `C:\Users\<tu-usuario>\.n8n\config` y copia el valor de `encryptionKey` en `N8N_ENCRYPTION_KEY` del `.env`.
3. Exporta con la **misma versión** de n8n que usa Docker (en PowerShell):
   ```powershell
   $env:Path = "C:\nvm4w\nodejs;" + $env:Path
   npx n8n@2.48.7 export:entities --outputDir=C:\bot\workflow\deploy\migracion
   ```
4. Importa en el n8n nuevo (antes de usarlo; esto **reemplaza** lo que tenga):
   ```powershell
   docker compose --profile dev up -d
   docker compose stop n8n
   docker compose run --rm --no-deps -v ./migracion:/migracion n8n import:entities --inputDir=/migracion --truncateTables --skipMigrationChecks
   docker compose --profile dev up -d
   ```
   (`--skipMigrationChecks` hace falta porque SQLite y Postgres registran sus actualizaciones internas con nombres distintos.)
5. Entra con el usuario que tenías en el n8n viejo y revisa que estén los flujos, las credenciales y las tablas. Después **borra la carpeta `migracion`**.

### 7. Webhook de Meta (WhatsApp Cloud API)
- **Usa una app de Meta para dev y otra para prod.** Cada app tiene una sola URL de webhook para WhatsApp. La de dev puede usar el **número de prueba gratis** que da Meta.
- Con el nodo **WhatsApp Trigger**, n8n registra la URL en la app de Meta cuando activas el flujo, usando `N8N_DOMAIN`. Si usas un nodo Webhook genérico, la URL de producción del nodo va en Meta → tu app → WhatsApp → Configuration → Webhook, junto con el token de verificación.

### Uso diario
```powershell
docker compose --profile dev up -d      # prender
docker compose --profile dev down       # apagar (los datos quedan guardados)
docker compose logs -f n8n              # ver qué pasa
```
**Nunca** uses `down -v`: la `-v` borra la base de datos.

---

## B. Producción en Hetzner (desde el 6 de diciembre)

### 1. Crear el servidor
1. En console.hetzner.com crea un proyecto y agrega tu llave SSH. En Windows se genera con `ssh-keygen -t ed25519` y se copia el contenido de `C:\Users\<tu-usuario>\.ssh\id_ed25519.pub`.
2. **Add Server:**
   - Ubicación en Europa (Nuremberg, Falkenstein o Helsinki): los planes CX solo existen ahí y la latencia no importa para WhatsApp.
   - Imagen **Ubuntu 24.04**.
   - Tipo **CX22**. Si ya no aparece, el equivalente de 2 vCPU y 4 GB; la ARM **CAX11** también sirve.
   - IPv4 pública activada.
   - Opcional: **Backups** de Hetzner (cuesta un 20 % del precio del servidor).
3. **Firewall** (Hetzner → Firewalls): entrada solo TCP 22, 80 y 443. Aplícalo al servidor.
4. En Cloudflare → DNS, crea un registro **A** `bot` apuntando a la IP del servidor, en modo **DNS only** (nube gris). Así Caddy puede sacar el certificado.

### 2. Preparar el servidor
```bash
ssh root@IP_DEL_SERVIDOR
curl -fsSL https://get.docker.com | sh
apt-get install -y unattended-upgrades
git clone -b claude/gallant-heisenberg-gbwbmd https://github.com/patomg/workflow /opt/bot
```

### 3. Día del cambio
**En el notebook:**
```powershell
cd C:\bot\workflow\deploy
mkdir backups -Force
docker compose exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc -f /tmp/n8n.dump'
docker compose cp postgres:/tmp/n8n.dump .\backups\n8n.dump
docker compose --profile dev down                 # dev apagado, para que no respondan los dos
scp .\backups\n8n.dump root@IP_DEL_SERVIDOR:/opt/bot/deploy/
scp .env root@IP_DEL_SERVIDOR:/opt/bot/deploy/.env
```
(Con Git Bash también sirve `./scripts/backup.sh`.)

**En el servidor:**
```bash
cd /opt/bot/deploy
nano .env        # N8N_DOMAIN=bot.tudominio.cl, ACME_EMAIL=tu correo; el token del túnel se puede borrar
./scripts/restore.sh n8n.dump
docker compose --profile prod up -d
docker compose logs -f caddy     # espera "certificate obtained successfully"
rm n8n.dump
```
Abre `https://bot.tudominio.cl` y entra con tu mismo usuario. Después:
1. Edita las credenciales de WhatsApp con los datos de la **app de Meta de producción**. Es la misma credencial, así que los flujos no cambian.
2. Desactiva y vuelve a activar el flujo para que n8n registre la URL nueva en Meta.
3. Prueba por WhatsApp.
4. Cambia la URL de UptimeRobot a `https://bot.tudominio.cl/healthz`.

### 4. Respaldo diario automático
```bash
crontab -e
# agregar esta línea (todos los días a las 04:00):
0 4 * * * cd /opt/bot/deploy && mkdir -p backups && ./scripts/backup.sh >> backups/backup.log 2>&1
```
Se guardan los últimos 7 en `/opt/bot/deploy/backups`. Una vez por semana bájate uno al notebook:
`scp root@IP_DEL_SERVIDOR:/opt/bot/deploy/backups/<archivo>.dump .`

### Actualizar n8n
1. Cambia `N8N_VERSION` en el `.env` de dev y prueba.
2. Si todo funciona, haz un respaldo en prod, cambia la misma versión en el `.env` del servidor y corre `docker compose --profile prod up -d`.

---

## Archivos
| Archivo | Para qué |
|---|---|
| `docker-compose.yml` | n8n + Postgres; `cloudflared` (perfil dev) y `caddy` (perfil prod) |
| `.env.example` | Plantilla del `.env`, que nunca se sube |
| `Caddyfile` | HTTPS automático hacia n8n |
| `scripts/backup.sh` | Respaldo de la base en `backups/` (deja los últimos 7) |
| `scripts/restore.sh` | Restaura un respaldo, por ejemplo en el servidor nuevo |

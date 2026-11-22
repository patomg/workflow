# Contexto del proyecto: Bot de WhatsApp con IA (n8n + Twilio + Groq)

## Qué es
Bot de WhatsApp que responde preguntas frecuentes usando IA, buscando respuestas en una tabla de datos de n8n. Pensado como "proyecto base" para vender como servicio a negocios locales (freelance).

## Estado actual: FUNCIONANDO end-to-end como DEMO DE BARBERÍA (actualizado 29-09-2026, noche)
Probado con éxito por WhatsApp: responde con la info de la barbería (tabla "q&a barberia"), da la bienvenida de barbería al primer contacto, y admite honestamente cuando no sabe algo (no inventa respuestas).

---

## Arquitectura del workflow en n8n (actualizada 29-09-2026, demo barbería)

Workflow: **"WhatsApp AI Bot (Twilio + Claude + Data Table)"** (ID: `kUr0MUpa7ey8akeR`)

Flujo principal:
Webhook → ¿Ya es contacto? → ¿Es nuevo? → (si nuevo: Guardar contacto → Enviar bienvenida con menú (Twilio)) → Leer Q&A → AI Agent → ¿Mostrar menú? → (sí: ¿Contacto nuevo? → si NO es nuevo: Enviar menú (Twilio); si es nuevo no manda nada porque ya recibió el menú en la bienvenida / no: ¿Lleva imagen? → (sí: Enviar respuesta con imagen (Twilio) / no: Enviar respuesta (Twilio)) → ¿Escalar? → (si sí: Avisar al dueño (Twilio)))
Si falla el envío con imagen o del menú (salida de error) → cae a Enviar respuesta (Twilio) solo texto. Si falla la bienvenida con menú → cae a Enviar bienvenida (Twilio) solo texto.
AI Agent (salida de error, roja) → Mensaje de respaldo (Twilio)

Nodos:
1. **Webhook** (`webhook` v2): POST `/whatsapp`. URL producción: `https://scouring-staunch-robe.ngrok-free.dev/webhook/whatsapp`
2. **¿Ya es contacto?** (`dataTable` v1.1, get): busca en la tabla "contactos" (ID `pxToH6Fe86Yt9pRC`, columna `phone`) el `From` del Webhook. `alwaysOutputData: true` (si no hay fila, igual sigue con un item vacío).
3. **¿Es nuevo?** (`if` v2.3): verdadero si `$json.id` no existe.
4. **Guardar contacto** (`dataTable`, insert): guarda `phone` = `From` del Webhook.
5. **Enviar bienvenida con menú (Twilio)** (`httpRequest` v4.2, igual que 10c pero con `ContentSid` del menú y `ContentVariables` = `{"1": "¡Hola! 💈 Bienvenido/a ... Toca Ver opciones o escríbeme tu pregunta 👇"}`). `onError: continueErrorOutput` → error va a:
5b. **Enviar bienvenida (Twilio)** (`twilio` v1 normal): respaldo en solo texto: "¡Hola! 💈 Bienvenido/a a la barbería. Soy el asistente virtual: te respondo al instante sobre precios, horarios y servicios, y te ayudo a agendar tu hora. ¿En qué te ayudo?". `onError: continueRegularOutput`.
6. **Leer Q&A** (`dataTable`, get, returnAll): lee TODA la tabla **"q&a barberia"** (ID `lo5BymmN88CmElNE`). `alwaysOutputData: true`. (Para volver a la demo genérica, apuntarlo de nuevo a "q&a", ID `chwpKBxWSQF63eZg`, y revertir bienvenida + primera línea del prompt.)
7. **AI Agent** (`agent` v2): texto = `{{ $('Webhook').first().json.body.Body }}`. `executeOnce: true` (porque Leer Q&A entrega varios items). `onError: continueErrorOutput`. **SIN tools.** El prompt de sistema parte con "Eres el asistente virtual de una barbería y respondes por WhatsApp..." e incluye todas las filas de la tabla q&a vía expresión (`$('Leer Q&A').all()...`), y le pide responder solo con esa info; si la pregunta no está cubierta, la respuesta debe empezar con la marca `[ESCALAR]`.
8. **Simple Memory** (`memoryBufferWindow` v1.3): sessionKey = `{{ $('Webhook').first().json.body.From }}`, ventana 10.
9. **Groq Chat Model** (`lmChatGroq` v1): modelo `openai/gpt-oss-20b`, temperatura 0.2. Credencial "Groq account 2".
10. **Enviar respuesta (Twilio)** (`twilio` v1 normal): mensaje = output del Agent (`$('AI Agent').first()`) sin las marcas `[ESCALAR]`, `[MENU]` e `[IMG:n]`; si viene vacío manda el mensaje de respaldo.
10b. **¿Lleva imagen?** (`if`): verdadero si el output trae una marca `[IMG:<id>]` que corresponde a una fila de Leer Q&A con columna `image` llena, Y no trae `[ESCALAR]`.
10c. **Enviar respuesta con imagen (Twilio)** (`httpRequest` v4.2): POST `https://api.twilio.com/2010-04-01/Accounts/<Account SID>/Messages.json` (el SID real está puesto en el nodo; sale en la consola de Twilio o en el output de cualquier nodo Twilio como `account_sid`. NO subirlo al repo público), autenticación predefinida `twilioApi` (credencial "Twilio account"), body form-urlencoded: `From=whatsapp:+14155238886`, `To` = From del Webhook (ya trae `whatsapp:`), `Body` = texto limpio, `MediaUrl` = link de la fila. `onError: continueErrorOutput` → salida de error va a Enviar respuesta (Twilio) para que al menos llegue el texto. (El nodo Twilio v1 de n8n NO soporta adjuntar media, por eso se usa HTTP Request.)
10d. **¿Mostrar menú?** (`if`): verdadero si el output trae `[MENU]` y no trae `[ESCALAR]`. La IA pone `[MENU]` en saludos, agradecimientos, cuando piden opciones o no queda claro qué necesitan.
10e. **¿Contacto nuevo?** (`if`): verdadero si `$('¿Ya es contacto?').first().json.id` no existe (el contacto recién recibió el menú en la bienvenida → no se manda nada más). Falso → Enviar menú.
10f. **Enviar menú (Twilio)** (`httpRequest` v4.2): como 10c pero con `ContentSid=HX8dd27fb0bab842ff44cb0470ee523601` y `ContentVariables` = JSON `{"1": texto limpio de la IA en una sola línea, o "¿En qué te ayudo?"}`. Error → Enviar respuesta (Twilio).
11. **¿Escalar?** (`if`): verdadero si el output del Agent contiene `[ESCALAR]`.
12. **Avisar al dueño (Twilio)**: manda a WhatsApp de Patricio (número fijo en el nodo, inscrito en el Sandbox) el número del cliente y su mensaje. Con cliente real, cambiar el "To" al número del negocio.
13. **Mensaje de respaldo (Twilio)**: conectado a la salida de error del AI Agent. Mensaje fijo "Uy, tuvimos un problema técnico...".

Todos los nodos Twilio: from `+14155238886` (Sandbox), to = `From` del Webhook con `.replace('whatsapp:', '')`, `toWhatsapp: true`, credencial "Twilio account".

### Menú de opciones con lista de WhatsApp (30-09-2026, Mejora #8)
- Plantilla de Twilio Content API tipo `twilio/list-picker`, nombre `menu_barberia`, SID `HX8dd27fb0bab842ff44cb0470ee523601`. Creada con un workflow temporal (POST `https://content.twilio.com/v1/Content`, credencial predefinida `twilioApi`; "TEMP - Crear menu lista en Twilio", ID `37RSJ5OYcEsCUywn`, archivado).
- Cuerpo = variable `{{1}}` (se le pasa el texto por `ContentVariables`), botón "Ver opciones", 7 opciones: Precios, Horario, Servicios, Agendar una hora, Medios de pago, Ubicación, Hablar con una persona. También trae versión `twilio/text` de respaldo.
- Cuando el cliente toca una opción, a Twilio le llega un mensaje con `Body` = título de la opción (ej. "Precios") y `ListId` (ej. `precios`). El bot usa `Body` como siempre, y el prompt le explica las opciones. "Hablar con una persona" → `[ESCALAR]`.
- Las listas NO necesitan aprobación de WhatsApp, pero solo funcionan dentro de la ventana de 24 h desde el último mensaje del cliente (siempre se cumple porque el bot responde).
- Límites: máx. 10 opciones, título ≤ 24 caracteres, descripción ≤ 72, botón ≤ 20. Para cambiar las opciones hay que crear una plantilla nueva (no se editan) y poner el nuevo SID en los 2 nodos HTTP del menú + actualizar la lista de opciones en el prompt.
- PROBADO OK el 30-09-2026 en el Sandbox: "hola" → llegó la lista; tocar "Precios" → llegó `Body`="precios", `ListId`="precios", `MessageType`="interactive", y el bot respondió con los precios + imagen. Falta probar "Hablar con una persona" y la bienvenida con menú (borrar el número de "contactos").

### Por qué se quitaron las tools (29-09-2026)
Antes el AI Agent usaba tools (`dataTableTool` para buscar y `twilioTool` para responder) para esquivar el bug de "output vacío" de modelos gratis. Pero `gpt-oss-20b` en Groq corrompe los nombres de las tools (ej. `responder<|channel|>commentary` → error 400 `tool_use_failed`) y además seguía en loop después de responder, lo que mandaba respuesta + mensaje de error. Solución: sin tools, tabla completa en el prompt, y envío con nodo Twilio normal. Funciona bien. Si la tabla creciera mucho (cientos de filas) habría que volver a un esquema de búsqueda.

### Lecciones técnicas clave
- Para conectar un nodo como "tool" de un AI Agent, TIENE que ser la versión `...Tool` del nodo.
- `toolHttpRequest` NO sirve para Twilio (manda JSON; Twilio exige form-urlencoded).
- Credencial nativa `twilioApi` (Account SID + Auth Token) es distinta a Basic Auth.
- Con `toWhatsapp: true`, el "To" debe ir SIN el prefijo `whatsapp:` (Twilio lo agrega).
- Si se agregan nodos entre el Webhook y el Agent, referenciar `$('Webhook').first().json.body...` en vez de `$json.body...`.
---

## Data Tables (proyecto n8n `dTNxfHdPQwPEufSw`)

### "q&a barberia" (ID `lo5BymmN88CmElNE`) — LA QUE USA EL BOT HOY
Columnas: `question`, `answers`, `tags`, `image` (string; `image` agregada el 29-09-2026 = link público a una imagen, vacío si la fila no lleva imagen). Filas con imagen: las 4 de tag `precios` → precios.png; `horario` y `pagos` → horario.png. 13 filas cargadas desde `qa_barberia.csv` (horario, ubicación, servicios, precios de corte/barba/niños/tinte, agendar, sin hora, cancelar, duración, pagos, productos). Precios de ejemplo en CLP, ficticios para la demo (corte clásico $10.000, fade $12.000, barba $6.000, combo $15.000, niños $8.000, tinte desde $20.000; domingos cerrado).

### "q&a" (ID `chwpKBxWSQF63eZg`) — demo genérica, ya no conectada
Columnas usadas: `question`, `answers`, `tags` (hay columnas viejas sin usar: `Name`, `email`, `isTrusted`, resabios de una tabla de ejemplo de n8n). 11 filas: 1 original ("como ser programador?") + 10 genéricas de atención al cliente. Se dejó intacta por si se quiere volver a la demo genérica.

### "contactos" (ID `pxToH6Fe86Yt9pRC`)
Columna `phone` (formato `whatsapp:+569...`). Para volver a ver la bienvenida con un número, hay que borrar su fila. El conector MCP de n8n NO tiene herramienta para borrar filas: el 29-09-2026 se hizo con un workflow temporal (Manual Trigger → Data Table `deleteRows` con filtro `phone` = número), se ejecutó una vez y se archivó ("TEMP - Borrar contacto de prueba", ID `fVBDGKSLYpkRum14`). También se puede borrar a mano desde la UI de n8n (Data tables → contactos).

---

## Infraestructura local (PC de Patricio, Windows)

- **n8n**: se corre con `npx n8n` (no requiere carpeta fija).
- **ngrok**: dominio fijo gratis reservado: `scouring-staunch-robe.ngrok-free.dev`. Ejecutable en `C:\Users\pato_\AppData\Local\Microsoft\WinGet\Links\ngrok.exe` (NO usar el paquete npm de ngrok, Windows Defender lo bloquea como falso positivo).
- **Problema de versiones de Node resuelto**: el PC tiene 3 instalaciones de Node compitiendo (fnm, nvm-windows en `C:\nvm4w\nodejs`, y una standalone en `C:\Program Files\nodejs`). `fnm` gana la carrera del PATH y estaba clavado en v18 (rompe n8n). Fix aplicado: se corrió `nvm use 22.22.3` como Administrador para fijar la versión 22 en `C:\nvm4w\nodejs`, y el script de auto-inicio fuerza ese path al principio del PATH para evitar que fnm interfiera.
- **Remote Control de Claude Code** (15-10-2026): Patricio lo dejó funcionando en su PC (`claude remote-control` en PowerShell) para manejar el PC desde el celular (comandos y archivos, sin pantalla). Para ver la pantalla: Chrome Remote Desktop. La sesión de Claude en la nube NO llega al PC; el trabajo local (SSH a la VM, comandos) se hace desde la sesión de Remote Control.
- **Script de auto-inicio creado**: `iniciar-bot.bat` en el Escritorio. Contenido:
  ```bat
  @echo off
  set PATH=C:\nvm4w\nodejs;%PATH%
  set WEBHOOK_URL=https://scouring-staunch-robe.ngrok-free.dev/
  start "ngrok" "C:\Users\pato_\AppData\Local\Microsoft\WinGet\Links\ngrok.exe" http 5678 --domain=scouring-staunch-robe.ngrok-free.dev
  timeout /t 3 /nobreak >nul
  start "n8n" cmd /k npx n8n
  ```
  Confirmado funcionando: doble clic, espera ~15 seg, y el bot queda activo.
- **Twilio**: cuenta Sandbox de WhatsApp, número compartido `+14155238886`. Webhook configurado en "WHEN A MESSAGE COMES IN" con la URL de producción de ngrok + `/webhook/whatsapp` (POST).

---

## Modelo de IA: por qué Groq y no Anthropic/Gemini
- Anthropic (Claude API) requiere billing con tarjeta real, y Patricio no tiene tarjeta ni plata — su suscripción de Claude.ai NO da créditos de API (son sistemas de facturación separados). Descartado por ahora.
- Gemini 2.5 Pro: cuota gratis en 0 para esta cuenta/proyecto (no es un límite temporal, es cero de entrada). Gemini Flash sí tenía cuota gratis pero sufría el mismo bug de "respuesta vacía" que Groq (ver arriba, ya resuelto arquitectónicamente).
- Groq (`openai/gpt-oss-20b`, gratis): funciona bien. Límite de tokens/minuto bajo en el modelo de 120b, por eso se usa el de 20b.

---

## Plan de monetización (en curso)
Dirección elegida: vender como servicio freelance a negocios locales (pymes), usando el bot mismo como demo en vivo para cerrar clientes.

Pasos sugeridos:
0. ✅ **Post de LinkedIn redactado** (29-09-2026): presenta el bot (responde precios/horarios/servicios, bienvenida, escala a humano sin inventar, mensaje de respaldo, respuestas editables en tabla), stack n8n + Twilio + Groq, aprendizajes, y cierra invitando a negocios a escribirle. Sugerencia: acompañarlo con captura/video del chat de barbería, tapando números de teléfono. Pendiente: que Patricio lo publique.
1. Grabar un video corto de demo (idea: cliente pregunta precio de un fade → pide hora → hace una pregunta fuera de la tabla y se escala).
2. Definir el pitch/oferta y precios (en CLP).
3. Empezar por contactos conocidos (barberías/peluquerías primero, ya que la demo es de ese rubro).

### Prerrequisitos técnicos para vender de VERDAD (no solo demo)
1. **Hosting real** (que no dependa del PC prendido) — EN PROGRESO, ver abajo.
2. **WhatsApp Business API real** (no Sandbox) — el Sandbox NO sirve para un cliente real porque usa un número compartido de Twilio y exige que cada usuario mande un código "join" antes de poder escribir. Ver sección "WhatsApp Business" más abajo.

**Importante**: mientras no se resuelvan estos dos puntos, lo que existe hoy es una excelente herramienta de DEMO para cerrar ventas, pero no el producto entregable. Estrategia sugerida: usar el bot local para conseguir el primer cliente, y financiar el hosting + WhatsApp Business con ese primer pago.

---

## Hosting: PLAN NUEVO (22-11-2026) — Oracle DESCARTADO
Oracle Santiago no tenía capacidad ARM. Decisión de Patricio:
1. **Desarrollo:** Docker Compose (n8n + Postgres) en su notebook Windows, expuesto con **Cloudflare Tunnel** (`cloudflared` dentro del compose, perfil `dev`) para el webhook de **Meta (WhatsApp Cloud API)**. Requiere un dominio en Cloudflare (ej. `dev.tudominio.cl`).
2. **Producción desde el 6-dic-2026:** el MISMO compose en **Hetzner CX22** (o el equivalente de 2 vCPU/4 GB si CX22 ya no se vende; ubicación en Europa) con **Caddy** + HTTPS (perfil `prod`, ej. `bot.tudominio.cl`, registro DNS "DNS only").
- Todo está en `deploy/` (rama `claude/gallant-heisenberg-gbwbmd`): `docker-compose.yml`, `.env.example`, `Caddyfile`, `scripts/backup.sh`, `scripts/restore.sh` y `README.md` con el paso a paso. Probado el 22-11 en contenedor: n8n 2.48.7 + Postgres 17 levantan, y backup → borrar todo → restore conserva flujos y credenciales.
- **Portabilidad:** misma `N8N_ENCRYPTION_KEY` en dev y prod; se migra la BASE COMPLETA con pg_dump/pg_restore (mismos IDs, cero cambios en flujos); misma `N8N_VERSION`; las URLs salen de `N8N_DOMAIN`. Entre ambientes solo cambia el contenido de las credenciales (app de Meta dev vs prod: una app por ambiente, porque cada app tiene una sola URL de webhook).
- **Migración desde el n8n viejo (npx, SQLite):** usar como `N8N_ENCRYPTION_KEY` la `encryptionKey` de `C:\Users\pato_\.n8n\config`, exportar con `npx n8n@2.48.7 export:entities` e importar con `import:entities --truncateTables --skipMigrationChecks` (probado: conserva IDs y credenciales).

## Hosting: historial Oracle (ya no aplica)

**Novedad 09-10-2026:** Patricio confirmó que el registro en Oracle Cloud ya está listo (se destrabó el bloqueo de la tarjeta). Siguiente paso: crear la VM Ampere A1 (Always Free) — ver "Plan de hosting" más abajo. Lo que sigue (bloqueo de la tarjeta) queda como historial.
**Actualización 13-10-2026:** Patricio volvió a crear la cuenta y está "esperando confirmación" de Oracle (aprovisionamiento). El Cloud Account Name podría ya no ser `patogc`: confirmarlo en el email de bienvenida de Oracle cuando llegue. Recomendado crear la VM desde el PC (no el celular) para que la llave SSH `.key` quede en el PC.
**14-10-2026:** llegó el correo de Oracle, cuenta ACTIVA. Siguiente: entrar a cloud.oracle.com con el Cloud Account Name del correo y crear la VM (paso 1b).

Se descartó AWS (aunque Patricio tiene cuenta de estudiante) porque los créditos estudiantiles se GASTAN con el uso — no sirven para algo que debe quedar prendido 24/7 indefinidamente.

**Opción elegida: Oracle Cloud "Always Free" tier** — no es un crédito que se gasta, es una asignación de recursos gratis para siempre (VM ARM Ampere, gratis mientras te quedes en ese tamaño). Requiere tarjeta real solo para verificación de identidad (retención temporal, no cobro real).

### Bloqueo actual
- Tarjeta **CMR (Falabella crédito)**: rechazada directamente por Oracle/CyberSource ("Your credit card has been declined").
- Tarjeta **BancoEstado débito (Cuenta RUT)**: NO fue rechazada por ser inválida — Oracle intentó una retención de verificación de **$908 CLP** y falló por **saldo insuficiente** en la Cuenta RUT (llegó email de BancoEstado confirmando esto). Solución: cargar unos **$2.000-3.000 CLP** a la Cuenta RUT y reintentar el registro en signup.cloud.oracle.com. Esto NO se ha hecho todavía — Patricio dijo "por ahora nada" y decidimos volver a modo local mientras tanto.
- Datos ya usados en el signup de Oracle: país Chile, usuario `pato_gc@outlook.cl`, nombre de cuenta `patogc`, región `Chile Central (Santiago)`.

### Plan de hosting cuando se retome
1. ✅ Completar el registro en Oracle Cloud (hecho, 09-10-2026).
1b. Crear la VM: Compute → Instances → Create instance, Ubuntu (aarch64), shape `VM.Standard.A1.Flex` (sugerido 2 OCPU / 12 GB; el máximo gratis es 4 OCPU / 24 GB en total), VCN nueva con subred pública + IP pública, y guardar la llave SSH privada (.key). Si sale "Out of capacity", reintentar más tarde o con menos OCPU. Ojo: Oracle puede recuperar instancias Always Free muy ociosas (uso <20% durante 7 días); vigilarlo cuando esté corriendo.
2. Instalar Docker + n8n en la VM.
3. HTTPS con Caddy (certificado automático gratis) + subdominio gratis de DuckDNS (ya que Twilio exige HTTPS).
4. Migrar el workflow (exportar/importar) y los datos de la tabla q&a.
5. Apagar ngrok y el PC local para siempre — la VM tiene IP pública propia.

---

## WhatsApp Business API (para cuando haya cliente real)
- Se gestiona desde la MISMA cuenta de Twilio (Console → "Senders" → "WhatsApp senders").
- Requiere vincular con un Meta Business Account (verificación de negocio ante Meta, gratis, puede tardar horas/días).
- Requiere un número de teléfono dedicado (se puede comprar en Twilio, ~USD 1-2/mes).
- El costo real (compra del número + mensajes, centavos de USD c/u) recién aparece cuando se activa — el registro/verificación en sí es gratis.
- No depende del hosting: se puede tramitar en paralelo, y cuando esté aprobado solo se cambia el campo "from" en el nodo de Twilio del workflow.

---

## Mejoras locales: progreso

1. ✅ **Script de auto-inicio en Windows** (`iniciar-bot.bat`) — hecho.
2. ✅ **Mensaje de respaldo si el bot falla** — hecho (salida de error del AI Agent → Twilio).
3. ✅ **Mensaje de bienvenida al primer contacto** — hecho (tabla "contactos"). Probado OK.
4. ✅ **Escalar a humano** — hecho (marca `[ESCALAR]` + aviso al WhatsApp de Patricio). Probado OK.
5. ✅ **Monitoreo con UptimeRobot** — cuenta creada (login con Google), monitor HTTP(s) sobre `https://scouring-staunch-robe.ngrok-free.dev/healthz` cada 5 min, en verde. No hay que cerrar nada en UptimeRobot al terminar. PENDIENTE confirmar que avisa: al apagar el PC/n8n debería llegar email "Down" en 5-10 min (ojo: la página de advertencia de ngrok gratis podría hacer que marque "Up" aunque n8n esté caído). Si no quiere emails mientras el PC está apagado: abrir el monitor → Pause (y Resume al volver).
6. ✅ **Demo de rubro específico: PELUQUERÍA / BARBERÍA** — HECHO el 29-09-2026 con el conector de n8n:
   - Creada tabla "q&a barberia" (ID `lo5BymmN88CmElNE`) con las 13 filas de `qa_barberia.csv`.
   - Leer Q&A apunta a la tabla nueva; bienvenida y primera línea del prompt cambiadas a barbería (regla `[ESCALAR]` intacta).
   - Workflow publicado. Patricio probó por WhatsApp y responde bien.
   - Se borró su número (`whatsapp:+569...` de Patricio) de "contactos" para que vuelva a recibir la bienvenida en el siguiente mensaje (útil para la captura del post).

### Próximos pasos sugeridos (cuando se retome)
- Confirmar alerta "Down" de UptimeRobot (ver punto 5).
- Publicar el post de LinkedIn con captura del chat.
- Grabar video demo y definir oferta/precios (ver "Plan de monetización").
- Hosting: ver "PLAN NUEVO (22-11-2026)" — dev en notebook con Docker + Cloudflare Tunnel; prod en Hetzner desde el 6-dic.
- Mejora #7 (imágenes) HECHA; opcional: collage "Nuestros cortes".

### Mejora #7 — Imágenes en el bot (HECHA y probada con precios)
Idea: que el bot mande una imagen junto al texto cuando la pregunta calce. Máximo 1 imagen por respuesta, nunca en saludos. Con un cliente real se reemplazan por fotos/datos del negocio (argumento de venta: "tu bot muestra TUS cortes").

**Hecho (29-09-2026):** 2 imágenes PNG 1080x1350 estilo barbería (fondo oscuro, dorado, postes de barbero), con los mismos datos de la tabla "q&a barberia". Están en el repo público `patomg/workflow`, carpeta `imagenes/`. Links públicos (probados, responden 200 como image/png):
- **Lista de precios** → usar en filas de precios (corte, barba, niños, tinte):
  `https://raw.githubusercontent.com/patomg/workflow/claude/ecstatic-johnson-k1g3wn/imagenes/precios.png`
- **Horario y medios de pago** → usar en filas "horario" y "métodos de pago":
  `https://raw.githubusercontent.com/patomg/workflow/claude/ecstatic-johnson-k1g3wn/imagenes/horario.png`

OJO: los links apuntan a la rama `claude/ecstatic-johnson-k1g3wn`. Si esa rama se fusiona a `main` (o se borra), cambiar el nombre de la rama por `main` en los links.

Fuentes editables en `imagenes/fuente/` (HTML + CSS + tipografías Oswald/Inter + `render.js` con playwright-core; correr con `CHROME_PATH=<ruta a chrome> node render.js`). Para un cliente real: editar precios/nombre en el HTML y regenerar.

**Hecho (29-09-2026, noche) con el conector de n8n — workflow PUBLICADO. Patricio probó por WhatsApp y llegó bien la imagen de precios con el texto:**
- Columna `image` agregada a "q&a barberia" y links cargados (con workflow temporal "TEMP - Cargar imagenes en q&a barberia", ID `P4iquw885YsrBflP`, ya archivado).
- El prompt del AI Agent ahora muestra `Imagen: [IMG:<id de fila>]` en las filas que tienen imagen, y le pide agregar esa marca al final (máx. 1, nunca en saludos ni con `[ESCALAR]`).
- Nodos nuevos `¿Lleva imagen?` + `Enviar respuesta con imagen (Twilio)` (ver arquitectura). El texto va como pie de la imagen en UN solo mensaje.
- Para que el dueño de un negocio agregue/cambie imágenes: solo editar la columna `image` de la fila en la tabla (sin tocar el workflow).

**Pendiente:**
1. (Opcional) Probar también "a qué hora abren" (imagen de horario), "hola" (sin imagen) y algo fuera de la tabla (escala, sin imagen). Si una imagen no llega, revisar la ejecución en n8n (nodo "Enviar respuesta con imagen").
2. Riesgo conocido: gpt-oss-20b podría olvidar la marca o poner una equivocada → en ese caso solo llega el texto (no se rompe nada).
3. Collage "Nuestros cortes": por decisión de Patricio, la demo usa la PLANTILLA SIN FOTOS (recuadros "FOTO FADE / CLÁSICO / BARBA") como imagen de la fila "que servicios ofrecen" (id 3). Link: `https://raw.githubusercontent.com/patomg/workflow/claude/stoic-meitner-246a3c/imagenes/cortes.png` (cargado el 30-09-2026 con workflow temporal `KkzUza6plmQEQUwF`, archivado). OJO: cuando cortes.png esté en la rama principal (`claude/zen-clarke-y0j322`), conviene cambiar el link a esa rama. Para poner fotos reales: dejar foto-fade.jpg, foto-clasico.jpg y foto-barba.jpg en `imagenes/fuente/`, correr `node render.js cortes` y volver a subir cortes.png (este entorno no puede descargar de Pexels/Unsplash; Patricio tiene que subir las fotos al chat).
4. Limitación: el modelo (gpt-oss-20b) solo lee texto; si un cliente MANDA una foto, no la entiende → escalar al dueño.

---

## Nota sobre el conector de n8n
El conector MCP de n8n permite operar el workflow directamente sin capturas. Se desconecta a veces a mitad de conversación (error `404 CLIENT_HTTP_NOT_IMPLEMENTED`). Reconectarlo NO revive la conexión en la MISMA conversación — hay que abrir una conversación nueva. Pasó de nuevo el 29-09-2026 justo antes de la tarea #6 (se retomó en conversación nueva y funcionó), y otra vez al final de esa sesión, después de terminar todo.

Herramientas del conector útiles ya usadas: `get_workflow_details`, `update_workflow` (con `setNodeParameter`), `publish_workflow`, `search_data_tables`, `create_data_table`, `add_data_table_rows`, `search_workflow_executions` / `get_workflow_execution` (para ver qué llegó al Webhook), `create_workflow_from_code` + `execute_workflow` + `archive_workflow` (workflows temporales de mantenimiento). No existe herramienta para leer ni borrar filas de una tabla directamente.

---

## Archivos entregados anteriormente (ya no existen en ningún repo)
Al principio del proyecto se entregó un JSON del workflow + un README vía descarga directa (no se pudo hacer push a GitHub por permisos, error 403 "Resource not accessible by integration"). Esos archivos probablemente están desactualizados respecto al estado actual del workflow (que se editó muchas veces en vivo desde entonces). Si se necesita una copia actualizada, exportar el workflow de nuevo desde n8n.

---

## Estilo de comunicación con Patricio
- **Comando canario:** empezar SIEMPRE cada respuesta con la palabra "Patricio" en la primera línea. Si no aparece, Patricio sabe que algo falló (por ejemplo, que no se leyó esta memoria).
- Es principiante en n8n, prefiere explicaciones paso a paso con capturas de pantalla cuando no hay conector activo.
- Sin plata por ahora ("no tengo nada de plata") — cualquier recomendación de costo debe ser honesta sobre alternativas gratis primero.
- Prefiere ir resolviendo un tema a la vez (ej. explícitamente pidió resolver hosting antes que material de venta, y luego mejoras locales antes que seguir con hosting).

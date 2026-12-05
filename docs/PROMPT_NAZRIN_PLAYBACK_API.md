# Prompt maestro — Nazrin Playback / Listening API

Copia y pega este bloque completo a tu agente / servidor. La API debe quedar **abierta y documentada** (OpenAPI) para que Nazrin (Flutter) y cualquier cliente puedan enviar y consultar datos de reproducción estilo Spotify.

**Fuera de alcance ahora:** no implementes sync de cola remota (`PUT /sessions`), ni disparar builds CI. Solo la API de listening/scrobble + lectura.

---

## PROMPT

Eres un ingeniero backend. Implementá una **API abierta REST + JSON** para Nazrin (reproductor iOS/Android con bibliotecas **remotas** SMB/FTP/SFTP **y carpetas locales** del teléfono — Files / En mi iPhone / Android Files) que recolecte y exponga datos de escucha similares a Spotify (Recently Played, Top tracks/artists, listening time).

### Objetivos
1. Recibir eventos de reproducción en tiempo casi-real desde la app.
2. Persistir historial, agregados (tops, minutos) y estado “continue listening”.
3. Exponer endpoints de lectura para dashboards, “Wrapped”, y para que Nazrin sincronice historial.
4. Publicar **OpenAPI 3.1** en `/openapi.json` y docs en `/docs` (Swagger UI o Redoc).
5. Autenticación simple por **API key** (`Authorization: Bearer <key>` o header `X-Nazrin-Key`), multi-dispositivo por `device_id` + `user_id` opcional.

### Stack sugerido (libre, pero preferible)
- Node (Fastify/Nest) o Python (FastAPI) + Postgres.
- Migraciones versionadas.
- Timezone UTC en storage; ISO-8601 en respuestas.

### Modelo de datos mínimo

**users** (opcional al inicio: un solo tenant)
- `id` uuid
- `display_name`
- `created_at`

**devices**
- `id` (string del cliente, estable)
- `user_id` nullable
- `platform` (`ios`|`android`|`other`)
- `app_version`
- `last_seen_at`

**libraries** (antes “servers”: NAS **o** carpeta local del dispositivo)
- `id` (mismo id local de Nazrin)
- `name`
- `protocol` (`smb`|`ftp`|`ftps`|`sftp`|`local`)
- `host` (IP/hostname **o**, si `local`, la ruta absoluta de la carpeta raíz; nunca secretos)
- `platform_hint` nullable (`ios_files`|`android_saf`|`other`)

**tracks** (catálogo deduplicado)
- `id` uuid interno
- `library_id` (FK libraries.id; aceptar alias `server_id` en el JSON de entrada por compat)
- `path` (ruta remota canónica **o** path absoluto local)
- `title`
- `artist` nullable
- `album` nullable
- `format` (ext: `xm`,`flac`,`vgz`,…)
- `duration_ms` nullable
- `is_module` boolean
- `is_local` boolean (derivado de protocol=local)
- unique(`library_id`,`path`)

**plays** (eventos / scrobbles)
- `id` uuid
- `device_id`
- `user_id` nullable
- `track_id`
- `started_at`
- `ended_at` nullable
- `listened_ms` (int, ≥ 0)
- `progress_ms_at_end` nullable
- `completed` boolean (listened_ms ≥ 80% duration o ≥ 30s si no hay duration)
- `source` (`queue`|`folder`|`local_folder`|`continue`|`search`|`unknown`)
- `shuffle` boolean
- `loop_mode` (`off`|`playlist`|`file`)
- `client_event_id` (uuid idempotente del cliente)
- unique(`client_event_id`)

### Reglas de scrobble (como Spotify/Last.fm light)
- Aceptar un play si `listened_ms >= 5000`.
- Marcar `completed=true` si:
  - hay `duration_ms` y `listened_ms >= 0.8 * duration_ms`, o
  - sin duration y `listened_ms >= 30000`.
- Idempotencia estricta por `client_event_id` (reintentos del móvil no duplican).
- Tratar `protocol: "local"` igual que remoto en tops/stats; incluir breakdown `local_play_count` vs `remote_play_count` en overview.

### Endpoints (API abierta)

Base: `/v1`

#### Salud / discovery
- `GET /v1/health` → `{ "ok": true, "version": "…" }`
- `GET /openapi.json`
- `GET /docs`

#### Ingesta (Nazrin → servidor)
- `POST /v1/devices/upsert`
  Body: `{ "device_id", "platform", "app_version", "user_id?" }`
- `POST /v1/plays`
  Body:
  ```json
  {
    "client_event_id": "uuid",
    "device_id": "string",
    "played_at": "2026-12-04T22:10:00.000Z",
    "listened_ms": 183000,
    "progress_ms": 183000,
    "source": "local_folder",
    "shuffle": false,
    "loop_mode": "off",
    "track": {
      "server_id": "uuid-local",
      "server_name": "Music",
      "protocol": "local",
      "host": "/var/mobile/Containers/Data/.../Music",
      "path": "/var/mobile/Containers/Data/.../Music/foo.xm",
      "title": "Song Name Inside Module",
      "artist": "Composer",
      "album": "FolderOrGame",
      "format": "xm",
      "duration_ms": 240000,
      "is_module": true
    }
  }
  ```
  También debe aceptar ejemplos remotos (`protocol: "smb"`, `source: "folder"`, host IP).
  Response `201` o `200` si idempotente: `{ "play_id": "…", "deduped": false }`

- `POST /v1/plays/batch` — hasta 100 eventos (misma forma), respuesta con resultados por `client_event_id`.

#### Lectura (estilo Spotify)
- `GET /v1/me/player/recently-played?limit=50`
  → lista de plays con track embebido, orden `played_at DESC`
- `GET /v1/me/player/continue?limit=12`
  → última reproducción distinta por track (como “Seguir escuchando”)
- `GET /v1/me/top/tracks?range=short_term|medium_term|long_term&limit=50`
  - `short_term` ≈ 4 semanas, `medium_term` ≈ 6 meses, `long_term` ≈ all
  - ranking por `SUM(listened_ms)` y desempate por play count
- `GET /v1/me/top/artists?range=…&limit=50`
- `GET /v1/me/stats/overview`
  ```json
  {
    "total_listened_ms": 0,
    "play_count": 0,
    "unique_tracks": 0,
    "unique_artists": 0,
    "module_play_count": 0,
    "local_play_count": 0,
    "remote_play_count": 0,
    "top_formats": [{"format":"flac","count":10}],
    "by_day": [{"day":"2026-12-01","listened_ms":12345}]
  }
  ```
- `GET /v1/me/stats/wrapped?year=2026` — resumen anual (top 10 tracks/artists, minutos, formato favorito, día más activo, % local vs remoto).

Query opcional en todos los `me/*`: `device_id`, `protocol` (`local`|`smb`|…) para filtrar; sin filtro = agregado del user/tenant.

#### Admin ligero
- `DELETE /v1/me/history` — borra plays del user/device (GDPR-ish).
- Rate limit: 120 req/min por API key; batch plays cuenta 1.

### Contrato de errores
```json
{ "error": { "code": "validation_error", "message": "…", "details": {} } }
```
Códigos HTTP: 400 validación, 401 key, 404, 409 conflicto idempotente raro, 429, 500.

### CORS
Habilitar CORS para apps y web dashboards (`*` en dev; orígenes explícitos en prod).

### Seguridad
- Nunca guardar passwords SMB/FTP.
- Paths y hosts sí (incl. paths locales del dispositivo); secrets no.
- API key en env `NAZRIN_API_KEYS=` (lista).
- Logs sin PII sensible.

### Entregables
1. Código del servicio + Dockerfile + `docker-compose` (api + postgres).
2. `openapi.yaml` completo y montado en runtime.
3. Seed de ejemplo con plays **remotos y locales** (al menos 20).
4. README con: URL base, cómo generar API key, curl de `POST /v1/plays` (local + smb) y `GET /v1/me/player/recently-played`.
5. Tests de idempotencia y de reglas `completed`.

### Criterio de aceptación
- Puedo pegar el OpenAPI en Nazrin / otro cliente y scrobblear sin código ad-hoc.
- `POST /v1/plays` dos veces con el mismo `client_event_id` crea un solo play.
- Tops y recently-played reflejan `listened_ms`, no solo conteo de eventos.
- Plays con `protocol: "local"` aparecen en stats y recently-played.
- Documentación pública en `/docs` sin pasos manuales extra.

Implementá esto de punta a punta. Si falta alguna decisión (auth provider, multi-user), elegí lo más simple, documentalo en el README, y dejá extensiones claras.

---

## Notas para Nazrin (cliente)

Cuando el servidor esté vivo, la app deberá:

1. Guardar `base_url` + `api_key` en settings / secure storage.
2. En cada `_commitHistory` (hoy local SQLite), además hacer `POST /v1/plays` con `client_event_id` nuevo.
3. Preferir el **título embebido del módulo** (`title` interno) sobre el filename.
4. Enviar `protocol: "local"` y `source: "local_folder"` para bibliotecas del teléfono.
5. Reintentar con cola offline (batch) si no hay red.
6. **Nunca** auto-reproducir al abrir la app; el historial remoto es solo datos.

Campos locales actuales en Nazrin útiles para mapear:
`PlaybackEvent`: `serverId`, `trackPath`, `title`, `artist`, `album`, `listenedMs`, `playedAt`.
`ServerProtocol`: `smb` | `ftp` | `ftps` | `sftp` | `local` | `https`.

---

## Extensión — Biblioteca HTTPS (fuckspotify / cloud Opus)

Además del scrobble, el mismo backend (BD compartida con **vhoda.cl/backoffice**) debe exponer una **biblioteca remota por HTTPS** que Nazrin usa como protocolo `https`.

### Login en Nazrin (simple — sin API keys)
En la app el usuario solo ingresa:
1. **Host** — hostname sin puerto (`fuckspotify.vhoda.sh`)
2. **Usuario**
3. **Contraseña**

Sin puerto, sin initial path, **sin API key**. La raíz de la biblioteca la resuelve el servidor (`GET /v1/library/browse?path=` vacío = home del usuario).

Auth de biblioteca: **HTTP Basic** (`Authorization: Basic base64(user:pass)`).  
Para stream/cover (mpv no manda headers): aceptar las mismas credenciales embebidas en la URL `https://user:pass@host/v1/library/tracks/{id}/stream`.

Usar las **mismas cuentas** del backoffice vhoda (email/usuario + password). No inventar un segundo sistema de API keys para Nazrin library.

### Hosts
- Público / edge: **`https://fuckspotify.vhoda.sh`**
- Origen / backoffice: **`https://vhoda.cl/backoffice`** (misma BD; metadata + uploads)

Nazrin construye `https://{host}` y llama a `/v1/...`.

### Objetivo de producto
1. Subir canciones (FLAC preferido) desde el backoffice.
2. Persistir **metadata** (title, artist, album, cover, duration) en la misma BD de vhoda.
3. **Transcodificar cada FLAC → Opus** (ogg/opus) al subir o en cola de workers; servir Opus por defecto al stream.
4. Permitir a Nazrin navegar carpetas/álbumes, streamear y pedir carátulas **sin SMB**.

### Modelo ampliado (además de lo anterior)

**library_tracks** (o ampliar `tracks`)
- `id` uuid (también usable como `path` en el cliente)
- `user_id` / tenant
- `title`, `artist`, `album`, `album_artist` nullable
- `duration_ms`
- `format_original` (`flac`, `wav`, …)
- `format_stream` (`opus` — obligatorio tras pipeline)
- `storage_key_original` (objeto FLAC)
- `storage_key_opus` (objeto Opus listo para stream)
- `cover_key` nullable
- `folder_path` (ruta lógica tipo `/Albums/Foo` para browse)
- `uploaded_at`, `transcode_status` (`pending`|`ready`|`failed`)

### Pipeline FLAC → Opus
- Al completar upload: encolar job.
- `ffmpeg -i input.flac -c:a libopus -b:a 160k -vn output.opus` (o 128–192k; documentar default 160k).
- Guardar `storage_key_opus`; marcar `transcode_status=ready`.
- Stream **solo** cuando `ready`; si `pending`, `409` con `{ "error": { "code": "transcoding" } }`.
- Conservar FLAC original para re-encode / descarga admin; Nazrin no necesita el FLAC.

### Endpoints biblioteca (Nazrin HTTPS)

Base: `https://fuckspotify.vhoda.sh/v1`  
Auth: **HTTP Basic** con usuario/contraseña del backoffice. `401` si fallan.

- `GET /v1/health` → `{ "ok": true, "version": "…", "library": true }` (puede exigir Basic o ser público; si exige auth, Nazrin ya la manda)
- `GET /v1/library/browse?path=`  
  - `path` vacío = **home del usuario autenticado** (el servidor decide la raíz; Nazrin no envía initial path).  
  - Response:
  ```json
  {
    "path": "/",
    "entries": [
      {
        "name": "Album Name",
        "path": "/Album Name",
        "type": "dir",
        "is_directory": true
      },
      {
        "id": "uuid",
        "name": "01 - Track.flac",
        "path": "uuid",
        "type": "track",
        "is_audio": true,
        "title": "Track",
        "artist": "Artist",
        "album": "Album Name",
        "duration_ms": 240000,
        "size": 1234567
      }
    ]
  }
  ```
  - Nazrin usa `path` (id o ruta) para stream/cover; metadata `title`/`artist`/`album` si vienen rellenan Now Playing sin parsear el filename.
- `GET /v1/library/tracks/{id}/stream`  
  - `Content-Type: audio/ogg` (Opus en Ogg) o `audio/opus`.  
  - Soportar `Range`.  
  - Redirect 302 a CDN firmado OK si es estable.
- `GET /v1/library/tracks/{id}/cover`  
  - JPEG/PNG; 404 si no hay arte.
- `GET /v1/library/tracks/{id}` → metadata JSON (opcional).

### Backoffice (vhoda.cl)
- UI de subida multi-archivo FLAC + edición de title/artist/album/cover.
- Lista estado de transcode.
- Mismas cuentas usuario/contraseña que Nazrin usa en HTTPS.

### Criterio de aceptación (biblioteca)
- Desde Nazrin: HTTPS + host + usuario + contraseña (nada más) → browse desde home → play Opus → cover + metadata.
- Sin API keys ni initial path en el cliente.
- Un FLAC subido aparece como track solo cuando Opus está `ready`.
- Scrobble `/v1/plays` puede seguir con su auth aparte; la **biblioteca** es Basic user/pass.

# Nazrin Flutter — mejoras de streaming (HTTPS)

Guía para el repo de la app Flutter. El backend `fuckspotify.vhoda.sh` ya optimizó el arranque del audio; el cuello de botella restante suele estar en **cómo el cliente abre y bufferiza** el stream.

---

## Qué ya hace el servidor

| Tema | Estado en API |
|------|----------------|
| Formato de stream | Opus en contenedor Ogg (`audio/ogg`), bitrate ~96k |
| Páginas Ogg chicas | `page_duration=20000` → el decoder puede empezar con pocos KB |
| HTTP Range | `Accept-Ranges: bytes` + respuestas `206` |
| Primer flush | ~64 KB inmediato, sin gzip/output buffering PHP |
| Auth en stream/cover | HTTP Basic **o** URL `https://user:pass@host/...` (mpv / engines sin headers) |
| Carátula | `GET /v1/library/tracks/{id}/cover` |

Endpoints relevantes:

```
GET /v1/library/browse?path=
GET /v1/library/tracks/{id}
GET /v1/library/tracks/{id}/stream
GET /v1/library/tracks/{id}/cover
```

Host: `https://fuckspotify.vhoda.sh`  
Auth: mismo usuario/contraseña del backoffice (Basic). Sin API key.

---

## Qué debe hacer la app Flutter

### 1. No bajar el archivo completo antes de reproducir

- Usar un player con **streaming HTTP** (`just_audio`, `media_kit` / mpv, etc.).
- Abrir la URL de `/stream` directamente; no `http.get` + temp file salvo offline/caché explícita.
- Preferir `AudioSource.uri` / equivalente con headers o userinfo embebido.

### 2. Buffer bajo al inicio (TTFB → first audio)

Objetivo: empezar a oír en **&lt; 1–2 s** en Wi‑Fi decente.

- Buffer inicial objetivo: **~1–2 s** de audio (no 10–15 s).
- Tras el primer frame de audio, se puede subir el buffer en segundo plano.
- Si usás `just_audio` + `audio_session`, evitá `preload` agresivo de toda la cola.
- Si usás `media_kit` / mpv: bajar `demuxer-readahead-secs` / cache inicial (p. ej. 1–2 s).

### 3. Auth compatible con el engine

Orden recomendado:

1. Headers `Authorization: Basic …` si el plugin los soporta en el request de audio.
2. Si el engine (mpv, ExoPlayer vía algunas capas) **no manda headers**:  
   `https://USER:PASS@fuckspotify.vhoda.sh/v1/library/tracks/{id}/stream`  
   (URL-encode user/pass).
3. Nunca loguear la URL con credenciales en claro en release.

### 4. Respetar Range / seek

- Seek debe reabrir o reusar Range (`bytes=N-`), no redescargar desde 0.
- Al cambiar de pista: cancelar el request anterior (`Abort` / dispose source) para no saturar la red.

### 5. Prefetch inteligente (opcional pero recomendado)

- Prefetch solo la **siguiente** pista (cover + primeros ~256–512 KB del stream), no toda la carpeta.
- Prefetch de cover en paralelo al stream actual (`/cover`).
- Si el usuario pausa o cambia álbum, cancelar prefetch pendiente.

### 6. UX de “cargando”

- Distinguir en UI: *conectando* → *bufferizando* → *reproduciendo*.
- Mostrar error claro si `401` (credenciales) vs `404` (track) vs timeout de red.
- Reintento suave (1–2 veces) ante corte de red en mid-stream con Range desde la posición actual.

### 7. Formato

- Tratar `format_stream: opus` / `Content-Type: audio/ogg` como caso normal HTTPS.
- No asumir MP3. Si el plugin falla con Ogg/Opus en algún OS, documentar y caer a otro engine (p. ej. `media_kit` en desktop/Android).

### 8. Browse y Now Playing

- Usar `browse` para listar álbumes/carpetas; el `id` del track es el de stream/cover.
- Rellenar Now Playing con `title` / `artist` / `album` del JSON (no parsear el filename).
- Mostrar carátula desde `/cover` (cache en disco por `track_id`).

---

## Checklist rápido (Nazrin Flutter)

- [x] Player en modo stream HTTP (no download-then-play) — mpv abre `/stream` directo
- [x] Buffer inicial ~1–2 s (`demuxer.readahead` 2s, cache corta)
- [x] Basic auth por header **o** userinfo en URL (mpv usa `https://user:pass@…`)
- [x] Cancelación al cambiar pista (`open` reemplaza el source; sin prefetch de audio HTTPS)
- [x] Prefetch solo cover de la siguiente pista (HTTPS)
- [x] Opus/Ogg como caso normal; 401/credenciales con mensaje claro en browse/test
- [x] Now Playing con metadata + cover de la API

---

## Prueba manual sugerida

1. Wi‑Fi: play de un track Opus → medir tiempo hasta primer audio (&lt; 2 s ideal).
2. Seek al 50 % → debe pegar Range, no reiniciar.
3. Skip a la siguiente → cancelar stream anterior; sin cola de requests colgados.
4. 4G / red lenta: buffer bajo sigue siendo usable; no spinear 10 s en “loading”.
5. Credencial mala → 401 visible, sin crash del player.

---

## Fuera de alcance de la app (backend futuro)

Si aún se siente lento con buffer bajo ya afinado, el siguiente salto en servidor sería:

- servir Opus por **archivo estático** / X-Sendfile / CDN (sin PHP en el hot path),
- HTTP/2 o HTTP/3 keep-alive estable.

La app no necesita esperar eso: con Range + buffer corto + cancelación ya debería notarse la mejora actual del API.

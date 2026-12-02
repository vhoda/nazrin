# Aura Player

Reproductor de audio para **iOS** y **Android** con codecs amplios (FFmpeg/mpv) y acceso a bibliotecas por **SMB 2/3**, **FTP**, **FTPS** y **SFTP**.

Diseño Material 3 Expressive con acentos de iOS. Pensado para instalarse en el iPhone con [SideStore](https://sidestore.io/), sin App Store.

## Funciones

- Reproducción de FLAC, ALAC, Opus, APE, WavPack, DSD y formatos comunes
- Exploración de shares SMB y carpetas FTP/SFTP
- Streaming SMB directo (`smb2://`) y proxy local con rangos para FTP/SFTP
- Mini player con blur, cola, shuffle y repeat
- Historial local listo para un Wrapped futuro
- Contraseñas solo en el llavero del dispositivo

## Desarrollo

```bash
flutter pub get
flutter run
```

En Windows se prueba sobre Android. El IPA de iOS se genera en GitHub Actions (macOS).

## IPA para SideStore

1. Push a `main` o dispará el workflow **iOS IPA**
2. Descargá el artefacto `AuraPlayer-ipa`
3. Abrilo en SideStore y firmalo con tu Apple ID

Con Apple ID gratis la app caduca a los 7 días; SideStore la renueva por Wi‑Fi.

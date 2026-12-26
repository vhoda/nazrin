import 'package:material_ui/material_ui.dart';

class AppStrings {
  const AppStrings._(this._es);

  final bool _es;

  static AppStrings of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode.toLowerCase();
    return AppStrings._(code.startsWith('es'));
  }

  static AppStrings fromLocale(Locale locale) {
    return AppStrings._(locale.languageCode.toLowerCase().startsWith('es'));
  }

  String get appName => 'Nazrin';
  String get tagline => _es
      ? 'Tu biblioteca remota y local, con codecs de verdad.'
      : 'Your remote and local library, with real codecs.';
  String get home => _es ? 'Inicio' : 'Home';
  String get servers => _es ? 'Servidores' : 'Servers';
  String get libraries => _es ? 'Bibliotecas' : 'Libraries';
  String get addRemoteServer => _es ? 'Servidor remoto' : 'Remote server';
  String get addRemoteServerHint => 'SMB, FTP, FTPS o SFTP';
  String get addLocalFolder => _es ? 'Carpeta local' : 'Local folder';
  String get addLocalFolderHint => _es
      ? 'Desde Files / En mi iPhone, Android o una carpeta de este equipo'
      : 'From Files / On My iPhone, Android, or a folder on this PC';
  String get pickLocalFolder =>
      _es ? 'Elegir carpeta' : 'Choose folder';
  String get localFolderSaved =>
      _es ? 'Carpeta agregada' : 'Folder added';
  String get localFolderMissing => _es
      ? 'No se eligió ninguna carpeta'
      : 'No folder was selected';
  String get changeLocalFolder =>
      _es ? 'Cambiar carpeta' : 'Change folder';
  String get settings => _es ? 'Ajustes' : 'Settings';
  String get nowPlaying => _es ? 'Reproduciendo' : 'Now Playing';
  String get queue => _es ? 'Cola' : 'Queue';
  String get add => _es ? 'Agregar' : 'Add';
  String get save => _es ? 'Guardar' : 'Save';
  String get edit => _es ? 'Editar' : 'Edit';
  String get delete => _es ? 'Eliminar' : 'Delete';
  String get cancel => _es ? 'Cancelar' : 'Cancel';
  String get confirm => _es ? 'Confirmar' : 'Confirm';
  String get areYouSure => _es ? '¿Estás seguro?' : 'Are you sure?';
  String get retry => _es ? 'Reintentar' : 'Retry';
  String get testConnection => _es ? 'Probar conexión' : 'Test connection';
  String get connectionOk => _es ? 'Conexión correcta' : 'Connection successful';
  String get testingConnection => _es ? 'Probando conexión…' : 'Testing connection…';
  String get newServer => _es ? 'Nuevo servidor' : 'New server';
  String get editServer => _es ? 'Editar servidor' : 'Edit server';
  String get protocol => _es ? 'Protocolo' : 'Protocol';
  String get name => _es ? 'Nombre' : 'Name';
  String get hostOrIp => _es ? 'Host o IP' : 'Host or IP';
  String get port => _es ? 'Puerto' : 'Port';
  String get username => _es ? 'Usuario' : 'Username';
  String get password => _es ? 'Contraseña' : 'Password';
  String get shareOptional => _es ? 'Share (opcional)' : 'Share (optional)';
  String get initialPathOptional => _es ? 'Ruta inicial (opcional)' : 'Initial path (optional)';
  String get required => _es ? 'Obligatorio' : 'Required';
  String get invalidPort => _es ? 'Puerto inválido' : 'Invalid port';
  String get shares => 'Shares';
  String get folder => _es ? 'Carpeta' : 'Folder';
  String get playAll => _es ? 'Reproducir todos' : 'Play all';
  String get playEverything => _es ? 'Reproducir todo' : 'Play everything';
  String get playAllHint => _es
      ? 'Desde el primero hasta el final de esta carpeta'
      : 'From the first track to the end of this folder';
  String get playEverythingHint => _es
      ? 'Álbum 1, luego 2, luego 3… en orden'
      : 'Album 1, then 2, then 3… in order';
  String get playEverythingChoose => _es
      ? '¿Cómo querés reproducir todo?'
      : 'How do you want to play everything?';
  String get playEverythingFolders => _es
      ? 'Carpeta completa → siguiente'
      : 'Full folder → next';
  String get playEverythingFoldersHint => _es
      ? 'Termina un álbum y sigue con el siguiente'
      : 'Finish one album, then the next';
  String get playEverythingShuffle => _es ? 'Aleatorio' : 'Shuffle';
  String get playEverythingShuffleHint => _es
      ? 'Mezcla pistas de todas las carpetas'
      : 'Mix tracks from every folder';
  String get buildingPlayAll =>
      _es ? 'Armando la cola…' : 'Building the queue…';
  String buildingPlayAllCount(int count) =>
      _es ? 'Agregando… $count' : 'Adding… $count';
  String get calculatingDuration =>
      _es ? 'Calculando duración…' : 'Calculating duration…';
  String trackCount(int count) => _es
      ? (count == 1 ? '1 pista' : '$count pistas')
      : (count == 1 ? '1 track' : '$count tracks');
  String durationHoursMinutes(int hours, int minutes) =>
      _es ? '${hours}h ${minutes}min' : '${hours}h ${minutes}min';
  String durationMinutesSeconds(int minutes, int seconds) =>
      '$minutes:${seconds.toString().padLeft(2, '0')}';
  String durationSeconds(int seconds) =>
      _es ? '${seconds}s' : '${seconds}s';
  String get noAudioInFolder =>
      _es ? 'No hay audio en esta carpeta' : 'No audio in this folder';
  String get emptyQueue => _es ? 'La cola está vacía' : 'The queue is empty';
  String get nothingPlaying => _es ? 'Nada en reproducción' : 'Nothing playing';
  String get unknownArtist => _es ? 'Artista desconocido' : 'Unknown artist';
  String get unknownAlbum => _es ? 'Álbum desconocido' : 'Unknown album';
  String get continueListening => _es ? 'Seguir escuchando' : 'Continue listening';
  String get recent => _es ? 'Recientes' : 'Recent';
  String get noHistoryYet => _es ? 'Todavía no hay historial' : 'No history yet';
  String get noHistoryHint => _es ? 'Cuando reproduzcas, aparecerá aquí' : 'It will show up here after you play something';
  String get noRecentPlays => _es ? 'Sin reproducciones recientes' : 'No recent plays';
  String get wrappedHint => _es ? 'El Wrapped futuro usará estos datos' : 'Future Wrapped will use this data';
  String get addServer => _es ? 'Agregar biblioteca' : 'Add library';
  String get addServerHint => _es
      ? 'SMB, FTP o una carpeta local'
      : 'SMB, FTP or a local folder';
  String get connectNas =>
      _es ? 'Agregá un servidor o carpeta' : 'Add a server or folder';
  String get connectNasHint => _es
      ? 'NAS por SMB/FTP, o música local de este dispositivo.'
      : 'NAS over SMB/FTP, or local music on this device.';
  String get localHistory => _es ? 'Historial local' : 'Local history';
  String historyReady(int count) => _es
      ? '$count eventos listos para un Wrapped futuro'
      : '$count events ready for a future Wrapped';
  String get codecs => 'Codecs';
  String get codecsHint => _es
      ? 'FLAC, módulos OpenMPT (xm/it/s3m/mptm), VGM y más vía FFmpeg/mpv'
      : 'FLAC, OpenMPT modules (xm/it/s3m/mptm), VGM and more via FFmpeg/mpv';
  String get iosInstall => _es ? 'Instalación iOS' : 'iOS install';
  String get iosInstallHint => _es
      ? 'IPA por GitHub Actions + SideStore, sin App Store'
      : 'IPA via GitHub Actions + SideStore, no App Store';
  String get refreshData => _es ? 'Actualizar datos' : 'Refresh data';
  String get refreshDataHint => _es ? 'Recargar servidores e historial' : 'Reload servers and history';
  String get languageSystem => _es ? 'Idioma del sistema' : 'System language';
  String get languageHint => _es
      ? 'Sigue el idioma del teléfono (ES / EN)'
      : 'Follows the phone language (ES / EN)';
  String get prefetch => _es ? 'Caché de cola' : 'Queue cache';
  String get prefetchHint => _es
      ? 'Siempre activa en SMB, FTP y HTTPS: precarga las siguientes pistas del directorio o del aleatorio, también con datos móviles. Las carpetas locales no la necesitan.'
      : 'Always on for SMB, FTP and HTTPS: prefetches the next directory or shuffle tracks, including on mobile data. Local folders do not need it.';
  String get settingsPlayback => _es ? 'Reproducción' : 'Playback';
  String get settingsLibrary => _es ? 'Biblioteca' : 'Library';
  String get settingsIntegrations =>
      _es ? 'Integraciones' : 'Integrations';
  String get settingsAbout => _es ? 'Acerca de' : 'About';
  String get discordRichPresence =>
      _es ? 'Discord Rich Presence' : 'Discord Rich Presence';
  String get discordRichPresenceHint => _es
      ? 'Muestra en Discord lo que estás escuchando (Windows; Discord abierto)'
      : 'Shows what you’re listening to on Discord (Windows; Discord open)';
  String get discordApplicationId =>
      _es ? 'Application ID de Discord' : 'Discord Application ID';
  String get discordApplicationIdHint => _es
      ? 'Creá una app en discord.com/developers y pegá el ID aquí'
      : 'Create an app at discord.com/developers and paste the ID here';
  String get discordEnabled => _es ? 'Activado' : 'Enabled';
  String get discordDisabled => _es ? 'Desactivado' : 'Disabled';
  String get discordNeedAppId => _es
      ? 'Primero configurá el Application ID'
      : 'Set the Application ID first';
  String get discordSaved => _es ? 'Discord actualizado' : 'Discord updated';
  String get discordNotSupported => _es
      ? 'Rich Presence solo en escritorio'
      : 'Rich Presence is desktop-only';
  String get appVersion => _es ? 'Versión' : 'Version';
  String get openmptSupport => _es ? 'Soporte OpenMPT' : 'OpenMPT support';
  String get openmptHint => _es
      ? 'OpenMPT/GME → PCM float en vivo; título interno del archivo'
      : 'OpenMPT/GME → live float PCM; uses embedded song title';
  String get openmptInterpolation =>
      _es ? 'Interpolación OpenMPT' : 'OpenMPT interpolation';
  String get openmptInterpolationHint => _es
      ? 'Resampling del mezclador (default / none / linear / cubic / sinc)'
      : 'Mixer resampling (default / none / linear / cubic / sinc)';
  String get openmptSampleRate =>
      _es ? 'Sample rate de módulos' : 'Module sample rate';
  String get openmptSampleRateHint => _es
      ? 'Calidad PCM en vivo (96 kHz recomendado)'
      : 'Live PCM quality (96 kHz recommended)';
  String get coverArt => _es ? 'Carátulas' : 'Cover art';
  String get coverArtHint => _es
      ? 'Lee cover/folder/front de la carpeta; si no hay, #19191A'
      : 'Reads cover/folder/front from the folder; else #19191A';
  String get playerView => _es ? 'Vista del reproductor' : 'Player view';
  String get viewArtwork => _es ? 'Original' : 'Artwork';
  String get viewArtworkHint => _es
      ? 'Carátula o placeholder con pill de formato'
      : 'Cover art or format-pill placeholder';
  String get viewOscilloscope => _es ? 'Osciloscopio' : 'Oscilloscope';
  String get viewOscilloscopeHint => _es
      ? 'Onda master estéreo en vivo (mix PCM)'
      : 'Live stereo master waveform (PCM mix)';
  String get viewOscilloscopeModuleHint => _es
      ? 'Una pista/canal del módulo = un osciloscopio independiente'
      : 'One module channel/track = one independent oscilloscope';
  String get playerMenu => _es ? 'Más' : 'More';
  String get shareToStories =>
      _es ? 'Compartir en historias' : 'Share to Stories';
  String get shareToStoriesHint => _es
      ? 'Carátula, título y artista en Instagram'
      : 'Cover, title and artist on Instagram';
  String get playerOptions => _es ? 'Opciones' : 'Options';
  String get playerOptionsHint => _es
      ? 'Vista del reproductor: original u osciloscopio'
      : 'Player view: artwork or oscilloscope';
  String get storyModeImage => _es ? 'Solo imagen' : 'Image only';
  String get storyModeImageHint => _es
      ? 'Fondo con la carátula y la tarjeta, sin audio'
      : 'Cover background and card, no audio';
  String get storyModeAudio => _es ? 'Con audio (10 s)' : 'With audio (10 s)';
  String get storyModeAudioHint => _es
      ? 'Video corto con el tramo que estás escuchando'
      : 'Short video with the part you are listening to';
  String get storiesPreparing => _es
      ? 'Preparando historia con audio…'
      : 'Preparing story with audio…';
  String storiesSharedWithoutAudio(String? detail) {
    final base = _es ? 'Historia sin audio' : 'Story shared without audio';
    final text = detail?.trim() ?? '';
    if (text.isEmpty) return base;
    return '$base: ${text.length > 180 ? '${text.substring(0, 180)}…' : text}';
  }
  String get storiesAppIdMissing => _es
      ? 'Falta configurar el App ID de Meta para Historias'
      : 'The Meta App ID for Stories is not configured';
  String get storiesInstagramMissing => _es
      ? 'Instagram no está instalado'
      : 'Instagram is not installed';
  String get storiesNothingPlaying => _es
      ? 'No hay nada en reproducción para compartir'
      : 'Nothing is playing to share';
  String get storiesShareFailed => _es
      ? 'No se pudo compartir en historias'
      : 'Could not share to Stories';
  String get storyBackgroundTitle =>
      _es ? 'Fondo de la historia' : 'Story background';
  String get storyBackgroundCover =>
      _es ? 'Carátula de la canción' : 'Song cover';
  String get storyBackgroundCoverHint => _es
      ? 'El fondo actual, con la carátula desenfocada'
      : 'The current look, with the blurred cover';
  String get storyBackgroundPhoto =>
      _es ? 'Foto del carrete' : 'Photo from the library';
  String get storyBackgroundPhotoHint => _es
      ? 'Elegí una imagen del teléfono; la canción sigue como sticker'
      : 'Pick a photo from the phone; the song stays as a sticker';
  String get storyPhotoFitTitle =>
      _es ? 'Cómo mostrar la foto' : 'How to show the photo';
  String get storyPhotoFitNormal => _es ? 'Imagen normal' : 'Normal image';
  String get storyPhotoFitNormalHint => _es
      ? 'Se ve la foto completa, sin recortar'
      : 'Shows the whole photo, without cropping';
  String get storyPhotoFitEnlarged =>
      _es ? 'Imagen ampliada' : 'Enlarged image';
  String get storyPhotoFitEnlargedHint => _es
      ? 'Llena la historia, recortando los bordes'
      : 'Fills the story and crops the edges';
  String get storyPhotoPickFailed => _es
      ? 'No se pudo usar esa foto; se usará la carátula'
      : 'Could not use that photo; the cover will be used';
  String get storyBackgroundFallback => _es
      ? 'No se pudo usar la foto; la historia salió con la carátula'
      : 'Could not use the photo; the story used the cover';
  String get clearCache => _es ? 'Limpiar caché' : 'Clear cache';
  String get clearCacheHint => _es
      ? 'Cola descargada, WAV de módulos y carátulas'
      : 'Queue downloads, module WAVs and cover art';
  String get cacheCleared => _es ? 'Caché limpiada' : 'Cache cleared';
  String get clearHistory => _es ? 'Borrar historial' : 'Clear history';
  String get clearHistoryHint => _es
      ? 'Recientes y Seguir escuchando'
      : 'Recent plays and Continue listening';
  String get historyCleared => _es ? 'Historial borrado' : 'History cleared';
  String get refreshCovers => _es ? 'Recargar carátulas' : 'Refresh covers';
  String get refreshCoversHint => _es
      ? 'Invalida misses y vuelve a buscar cover/folder'
      : 'Invalidates misses and re-fetches cover/folder';
  String get stopPlayback => _es ? 'Detener reproducción' : 'Stop playback';
  String get stopPlaybackHint => _es
      ? 'Limpia cola y sesión actual'
      : 'Clears the queue and current session';
  String get settingsStorage => _es ? 'Almacenamiento' : 'Storage';
  String get format => _es ? 'Formato' : 'Format';
  String get pathLabel => _es ? 'Ruta' : 'Path';
  String get serverNotFound => _es ? 'Servidor no encontrado' : 'Server not found';
  String get playbackError => _es ? 'Error de reproducción' : 'Playback error';
  String get saveFailed => _es ? 'No se pudo guardar' : 'Could not save';
  String get downloadFailed => _es ? 'No se pudo descargar el archivo' : 'Could not download the file';
  String get noShares => _es ? 'No se encontraron carpetas compartidas' : 'No shared folders found';
  String get localNetworkUsage => _es
      ? 'Nazrin necesita la red local para conectar a tus servidores SMB y FTP.'
      : 'Nazrin needs local network access to reach your SMB and FTP servers.';
  String get liked => _es ? 'Me gusta' : 'Liked';
  String get likedSongs => _es ? 'Canciones que te gustan' : 'Liked songs';
  String get like => _es ? 'Me gusta' : 'Like';
  String get unlike => _es ? 'Quitar me gusta' : 'Unlike';
  String get noLikedYet =>
      _es ? 'Todavía no hay me gusta' : 'No liked songs yet';
  String get noLikedHint => _es
      ? 'Tocá el corazón en cualquier canción. Se guarda solo en este dispositivo.'
      : 'Tap the heart on any song. It stays only on this device.';
  String get playlists => _es ? 'Playlists' : 'Playlists';
  String get newPlaylist => _es ? 'Nueva playlist' : 'New playlist';
  String get playlistName => _es ? 'Nombre de la playlist' : 'Playlist name';
  String get renamePlaylist => _es ? 'Renombrar playlist' : 'Rename playlist';
  String get deletePlaylist => _es ? 'Eliminar playlist' : 'Delete playlist';
  String get addToPlaylist => _es ? 'Agregar a playlist' : 'Add to playlist';
  String get removeFromPlaylist =>
      _es ? 'Quitar de la playlist' : 'Remove from playlist';
  String get noPlaylistsYet =>
      _es ? 'Todavía no hay playlists' : 'No playlists yet';
  String get noPlaylistsHint => _es
      ? 'Creá una lista. El nombre y las pistas se guardan solo en este teléfono.'
      : 'Create a list. The name and tracks stay only on this phone.';
  String get emptyPlaylist =>
      _es ? 'Esta playlist está vacía' : 'This playlist is empty';
  String get emptyPlaylistHint => _es
      ? 'Mantené pulsada una canción o usá Agregar a playlist.'
      : 'Long-press a song or use Add to playlist.';
  String get playlistCreated => _es ? 'Playlist creada' : 'Playlist created';
  String get addedToPlaylist =>
      _es ? 'Agregada a la playlist' : 'Added to playlist';
  String get alreadyInPlaylist =>
      _es ? 'Ya está en esa playlist' : 'Already in that playlist';
  String get playlistRenamed =>
      _es ? 'Playlist renombrada' : 'Playlist renamed';
  String get playlistDeleted =>
      _es ? 'Playlist eliminada' : 'Playlist deleted';
  String get create => _es ? 'Crear' : 'Create';
  String get trackActions => _es ? 'Canción' : 'Song';
  String get localOnlyHint => _es
      ? 'Solo en este dispositivo'
      : 'Only on this device';
  String playlistTrackCount(int count) => trackCount(count);
}

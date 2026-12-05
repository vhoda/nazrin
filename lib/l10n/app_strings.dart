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
      ? 'Desde Files / En mi iPhone o el gestor de Android'
      : 'From Files / On My iPhone or Android file manager';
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
  String get playAllHint => _es
      ? 'Desde el primero hasta el final de esta carpeta'
      : 'From the first track to the end of this folder';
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
      ? 'SMB, FTP o una carpeta del teléfono'
      : 'SMB, FTP or a folder on this phone';
  String get connectNas =>
      _es ? 'Agregá un servidor o carpeta' : 'Add a server or folder';
  String get connectNasHint => _es
      ? 'NAS por SMB/FTP, o música local desde Files / En mi iPhone.'
      : 'NAS over SMB/FTP, or local music from Files / On My iPhone.';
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
      ? 'Precarga las siguientes pistas para redes móviles'
      : 'Prefetches upcoming tracks for mobile networks';
  String get settingsPlayback => _es ? 'Reproducción' : 'Playback';
  String get settingsLibrary => _es ? 'Biblioteca' : 'Library';
  String get settingsAbout => _es ? 'Acerca de' : 'About';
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
}

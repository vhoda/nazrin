const audioExtensions = <String>{
  // Common
  'mp3', 'flac', 'm4a', 'aac', 'alac', 'wav', 'aiff', 'aif', 'ogg', 'opus',
  'wma', 'ape', 'wv', 'dsf', 'dff', 'mka', 'mp2', 'mp4', 'tak', 'tta', 'ofr',
  // OpenMPT / tracker modules
  'mod', 'xm', 'it', 's3m', 'mptm', 'stm', 'st26', 'mtm', 'umx', 'mo3', 'oxm',
  '669', 'amf', 'ams', 'dbm', 'dmf', 'dsm', 'far', 'gdm', 'imf', 'j2b', 'mdl',
  'med', 'mt2', 'okt', 'psm', 'ptm', 'ult', 'wow', 'plm', 'pt36', 'sfx', 'sfx2',
  'stk', 'stx', 'stp', 'symmod', 'xmf', 'ice', 'nst', 'digi', 'dtm', 'fmt',
  'fst', 'gt2', 'gtk', 'mms', 'mus', 'rtm', 'tcb', 'c67', 'dsym',
  // Game / chip (best-effort depending on FFmpeg build)
  'vgm', 'vgz', 'gym', 'nsf', 'nsfe', 'spc', 'gbs', 'ay', 'sap', 'hes', 'kss',
  'sid', 'mid', 'midi', 'rmi',
};

const coverNames = <String>{
  'cover.jpg',
  'cover.jpeg',
  'cover.png',
  'folder.jpg',
  'folder.jpeg',
  'folder.png',
  'front.jpg',
  'front.jpeg',
  'front.png',
  'album.jpg',
  'album.jpeg',
  'album.png',
};

String extensionOf(String name) {
  final index = name.lastIndexOf('.');
  if (index < 0 || index == name.length - 1) return '';
  return name.substring(index + 1).toLowerCase();
}

bool isAudioFile(String name) => audioExtensions.contains(extensionOf(name));

bool isModuleFile(String name) {
  const modules = {
    'mod', 'xm', 'it', 's3m', 'mptm', 'stm', 'mtm', 'umx', 'mo3', 'oxm', '669',
    'amf', 'ams', 'dbm', 'dmf', 'dsm', 'far', 'gdm', 'imf', 'j2b', 'mdl', 'med',
    'mt2', 'okt', 'psm', 'ptm', 'ult', 'wow',
  };
  return modules.contains(extensionOf(name));
}

/// Game/chip formats that mpv usually cannot demux — decode via FFmpeg/libgme.
bool isChipFile(String name) {
  const chips = {
    'vgm', 'vgz', 'gym', 'nsf', 'nsfe', 'spc', 'gbs', 'ay', 'sap', 'hes', 'kss',
    'sid',
  };
  return chips.contains(extensionOf(name));
}

/// Formats that must be converted to WAV before mpv playback.
bool needsWavTranscode(String name) =>
    isModuleFile(name) || isChipFile(name);

bool isCoverFile(String name) {
  final lower = name.toLowerCase();
  if (coverNames.contains(lower)) return true;
  final ext = extensionOf(name);
  const imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};
  if (!imageExts.contains(ext)) return false;
  final base = lower.contains('.')
      ? lower.substring(0, lower.lastIndexOf('.'))
      : lower;
  const stems = {
    'cover',
    'folder',
    'front',
    'album',
    'albumart',
    'album_art',
    'album-art',
    'artwork',
    'art',
  };
  return stems.contains(base);
}

String titleFromFileName(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0) return name;
  return name.substring(0, index);
}

/// Best-effort parse of `Artist - Title` (optional track number prefix).
({String title, String? artist}) parseTrackName(String fileName) {
  final base = titleFromFileName(fileName).trim();
  final cleaned = base.replaceFirst(RegExp(r'^\d{1,3}[\s.\-_]+'), '').trim();
  final parts = cleaned.split(RegExp(r'\s+[-–—]\s+'));
  if (parts.length >= 2) {
    final artist = parts.first.trim();
    final title = parts.sublist(1).join(' - ').trim();
    if (artist.isNotEmpty && title.isNotEmpty) {
      return (title: title, artist: artist);
    }
  }
  return (title: base, artist: null);
}

String joinRemotePath(String parent, String child) {
  if (parent.isEmpty || parent == '/' || parent == '\\') {
    return child.replaceAll('\\', '/');
  }
  final normalized =
      parent.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  return '$normalized/${child.replaceAll('\\', '/')}';
}

String parentRemotePath(String path) {
  final normalized = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final index = normalized.lastIndexOf('/');
  if (index <= 0) return '';
  return normalized.substring(0, index);
}

String fileNameOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  if (index < 0) return normalized;
  return normalized.substring(index + 1);
}

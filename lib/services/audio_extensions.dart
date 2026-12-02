const audioExtensions = <String>{
  'mp3',
  'flac',
  'm4a',
  'aac',
  'alac',
  'wav',
  'aiff',
  'aif',
  'ogg',
  'opus',
  'wma',
  'ape',
  'wv',
  'dsf',
  'dff',
  'mka',
  'mp2',
  'mp4',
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

bool isCoverFile(String name) => coverNames.contains(name.toLowerCase());

String titleFromFileName(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0) return name;
  return name.substring(0, index);
}

String joinRemotePath(String parent, String child) {
  if (parent.isEmpty || parent == '/' || parent == '\\') {
    return child.replaceAll('\\', '/');
  }
  final normalized = parent.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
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

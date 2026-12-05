enum RemoteEntryKind { directory, audio, cover, other }

class RemoteEntry {
  const RemoteEntry({
    required this.name,
    required this.path,
    required this.kind,
    this.size = 0,
    this.modified,
    this.title,
    this.artist,
    this.album,
  });

  final String name;
  final String path;
  final RemoteEntryKind kind;
  final int size;
  final DateTime? modified;
  final String? title;
  final String? artist;
  final String? album;

  bool get isDirectory => kind == RemoteEntryKind.directory;
  bool get isAudio => kind == RemoteEntryKind.audio;
  bool get isCover => kind == RemoteEntryKind.cover;
}

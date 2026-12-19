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
    this.durationMs,
    this.coverUrl,
  });

  final String name;
  final String path;
  final RemoteEntryKind kind;
  final int size;
  final DateTime? modified;
  final String? title;
  final String? artist;
  final String? album;
  final int? durationMs;

  /// Public HTTPS cover (`/v1/public/covers/{id}`) — no Basic auth.
  final String? coverUrl;

  bool get isDirectory => kind == RemoteEntryKind.directory;
  bool get isAudio => kind == RemoteEntryKind.audio;
  bool get isCover => kind == RemoteEntryKind.cover;

  RemoteEntry copyWith({
    String? name,
    String? path,
    RemoteEntryKind? kind,
    int? size,
    DateTime? modified,
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    String? coverUrl,
  }) {
    return RemoteEntry(
      name: name ?? this.name,
      path: path ?? this.path,
      kind: kind ?? this.kind,
      size: size ?? this.size,
      modified: modified ?? this.modified,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      coverUrl: coverUrl ?? this.coverUrl,
    );
  }
}

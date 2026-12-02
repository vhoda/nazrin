class PlaybackEvent {
  const PlaybackEvent({
    this.id,
    required this.serverId,
    required this.trackPath,
    required this.title,
    this.artist,
    this.album,
    required this.listenedMs,
    required this.playedAt,
  });

  final int? id;
  final String serverId;
  final String trackPath;
  final String title;
  final String? artist;
  final String? album;
  final int listenedMs;
  final DateTime playedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'server_id': serverId,
        'track_path': trackPath,
        'title': title,
        'artist': artist,
        'album': album,
        'listened_ms': listenedMs,
        'played_at': playedAt.toIso8601String(),
      };

  factory PlaybackEvent.fromMap(Map<String, Object?> map) {
    return PlaybackEvent(
      id: map['id'] as int?,
      serverId: map['server_id'] as String,
      trackPath: map['track_path'] as String,
      title: map['title'] as String,
      artist: map['artist'] as String?,
      album: map['album'] as String?,
      listenedMs: map['listened_ms'] as int? ?? 0,
      playedAt: DateTime.tryParse(map['played_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

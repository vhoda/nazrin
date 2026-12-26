class PlaylistInfo {
  const PlaylistInfo({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.trackCount = 0,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int trackCount;

  factory PlaylistInfo.fromMap(Map<String, Object?> map) {
    return PlaylistInfo(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '') ??
          DateTime.now(),
      trackCount: (map['track_count'] as int?) ?? 0,
    );
  }
}

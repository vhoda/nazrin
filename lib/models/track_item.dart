import 'server_config.dart';

class TrackItem {
  const TrackItem({
    required this.id,
    required this.serverId,
    required this.protocol,
    required this.title,
    required this.path,
    this.artist,
    this.album,
    this.share,
    this.folderCoverPath,
    this.durationMs,
    this.coverUrl,
  });

  final String id;
  final String serverId;
  final ServerProtocol protocol;
  final String title;
  final String path;
  final String? artist;
  final String? album;
  final String? share;
  final String? folderCoverPath;
  final int? durationMs;

  /// Public HTTPS cover for Discord / UI (`/v1/public/covers/{id}`).
  final String? coverUrl;

  String get displayArtist =>
      (artist == null || artist!.trim().isEmpty) ? '' : artist!.trim();

  String get displayAlbum =>
      (album == null || album!.trim().isEmpty) ? '' : album!.trim();

  TrackItem copyWith({
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    String? coverUrl,
  }) {
    return TrackItem(
      id: id,
      serverId: serverId,
      protocol: protocol,
      title: title ?? this.title,
      path: path,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      share: share,
      folderCoverPath: folderCoverPath,
      durationMs: durationMs ?? this.durationMs,
      coverUrl: coverUrl ?? this.coverUrl,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'serverId': serverId,
        'protocol': protocol.name,
        'title': title,
        'path': path,
        'artist': artist,
        'album': album,
        'share': share,
        'folderCoverPath': folderCoverPath,
        'durationMs': durationMs,
        'coverUrl': coverUrl,
      };

  factory TrackItem.fromJson(Map<String, Object?> json) {
    return TrackItem(
      id: json['id'] as String? ?? '',
      serverId: json['serverId'] as String? ?? '',
      protocol: ServerProtocol.values.firstWhere(
        (p) => p.name == json['protocol'],
        orElse: () => ServerProtocol.smb,
      ),
      title: json['title'] as String? ?? '',
      path: json['path'] as String? ?? '',
      artist: json['artist'] as String?,
      album: json['album'] as String?,
      share: json['share'] as String?,
      folderCoverPath: json['folderCoverPath'] as String?,
      durationMs: json['durationMs'] as int?,
      coverUrl: json['coverUrl'] as String?,
    );
  }
}

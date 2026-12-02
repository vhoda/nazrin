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

  String get displayArtist =>
      (artist == null || artist!.trim().isEmpty) ? 'Desconocido' : artist!;

  String get displayAlbum =>
      (album == null || album!.trim().isEmpty) ? 'Sin álbum' : album!;

  TrackItem copyWith({
    String? title,
    String? artist,
    String? album,
    int? durationMs,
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
    );
  }
}

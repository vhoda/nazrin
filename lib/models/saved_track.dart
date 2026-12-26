import 'server_config.dart';
import 'track_item.dart';

/// Compact local snapshot of a track (likes / playlists). No audio bytes.
class SavedTrack {
  const SavedTrack({
    required this.serverId,
    required this.path,
    required this.title,
    this.artist,
    this.album,
    required this.protocol,
    this.share,
    this.coverUrl,
    this.savedAt,
  });

  final String serverId;
  final String path;
  final String title;
  final String? artist;
  final String? album;
  final ServerProtocol protocol;
  final String? share;
  final String? coverUrl;
  final DateTime? savedAt;

  String get key => '$serverId|$path';

  factory SavedTrack.fromTrack(TrackItem track) {
    return SavedTrack(
      serverId: track.serverId,
      path: track.path,
      title: track.title,
      artist: track.artist,
      album: track.album,
      protocol: track.protocol,
      share: track.share,
      coverUrl: track.coverUrl,
    );
  }

  TrackItem toTrackItem({
    ServerProtocol? protocolOverride,
    String? shareOverride,
  }) {
    return TrackItem(
      id: '$serverId:$path',
      serverId: serverId,
      protocol: protocolOverride ?? protocol,
      title: title,
      path: path,
      artist: artist,
      album: album,
      share: shareOverride ?? share,
      coverUrl: coverUrl,
    );
  }

  Map<String, Object?> toMap() => {
        'server_id': serverId,
        'track_path': path,
        'title': title,
        'artist': artist,
        'album': album,
        'protocol': protocol.name,
        'share': share,
        'cover_url': coverUrl,
      };

  factory SavedTrack.fromMap(
    Map<String, Object?> map, {
    DateTime? savedAt,
  }) {
    return SavedTrack(
      serverId: map['server_id'] as String? ?? '',
      path: map['track_path'] as String? ?? '',
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String?,
      album: map['album'] as String?,
      protocol: ServerProtocol.fromName(map['protocol'] as String? ?? ''),
      share: map['share'] as String?,
      coverUrl: map['cover_url'] as String?,
      savedAt: savedAt,
    );
  }
}

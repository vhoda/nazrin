import '../models/server_config.dart';
import '../models/track_item.dart';
import 'ftp_range_proxy.dart';

class MediaUriBuilder {
  MediaUriBuilder(this._proxy);

  final FtpRangeProxy _proxy;

  Future<Uri> build({
    required ServerConfig server,
    required String password,
    required TrackItem track,
    int? size,
  }) async {
    if (server.protocol == ServerProtocol.local) {
      return Uri.file(track.path);
    }

    if (server.protocol == ServerProtocol.smb) {
      final share = track.share ?? server.share;
      if (share == null || share.isEmpty) {
        throw StateError('El share SMB es obligatorio para reproducir.');
      }
      final user = Uri.encodeComponent(server.username);
      final pass = Uri.encodeComponent(password);
      final pathSegments = <String>[
        share,
        ...track.path
            .replaceAll('\\', '/')
            .split('/')
            .where((part) => part.isNotEmpty),
      ];
      final encodedPath =
          pathSegments.map(Uri.encodeComponent).join('/');
      final auth = server.username.isEmpty ? '' : '$user:$pass@';
      return Uri.parse('smb2://$auth${server.host}/$encodedPath');
    }

    return _proxy.register(
      server: server,
      password: password,
      remotePath: track.path.startsWith('/') ? track.path : '/${track.path}',
      knownSize: size,
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:iosplayer/models/server_config.dart';
import 'package:iosplayer/services/audio_extensions.dart';

void main() {
  test('detecta archivos de audio y carátulas', () {
    expect(isAudioFile('tema.flac'), isTrue);
    expect(isAudioFile('tema.mp3'), isTrue);
    expect(isAudioFile('readme.txt'), isFalse);
    expect(isCoverFile('cover.jpg'), isTrue);
    expect(titleFromFileName('Album Song.flac'), 'Album Song');
  });

  test('protocolos tienen puertos por defecto', () {
    expect(ServerProtocol.smb.defaultPort, 445);
    expect(ServerProtocol.ftp.defaultPort, 21);
    expect(ServerProtocol.sftp.defaultPort, 22);
  });
}

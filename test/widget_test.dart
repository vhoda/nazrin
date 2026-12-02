import 'package:flutter_test/flutter_test.dart';
import 'package:iosplayer/models/server_config.dart';
import 'package:iosplayer/services/audio_extensions.dart';

void main() {
  test('detects audio, modules and covers', () {
    expect(isAudioFile('tema.flac'), isTrue);
    expect(isAudioFile('tune.xm'), isTrue);
    expect(isAudioFile('chip.vgm'), isTrue);
    expect(isModuleFile('song.it'), isTrue);
    expect(isAudioFile('readme.txt'), isFalse);
    expect(isCoverFile('cover.jpg'), isTrue);
    expect(titleFromFileName('Album Song.flac'), 'Album Song');
  });

  test('protocols have default ports', () {
    expect(ServerProtocol.smb.defaultPort, 445);
    expect(ServerProtocol.ftp.defaultPort, 21);
    expect(ServerProtocol.sftp.defaultPort, 22);
  });
}

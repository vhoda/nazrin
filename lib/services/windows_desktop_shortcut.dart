import 'dart:io';

import 'package:path/path.dart' as p;

/// Creates `%USERPROFILE%\Desktop\Nazrin.lnk` on first Windows launch.
class WindowsDesktopShortcut {
  WindowsDesktopShortcut._();

  static Future<void> ensureCreated() async {
    if (!Platform.isWindows) return;
    try {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile == null || userProfile.isEmpty) return;
      final linkPath = p.join(userProfile, 'Desktop', 'Nazrin.lnk');
      final linkFile = File(linkPath);
      if (await linkFile.exists()) return;

      final exe = Platform.resolvedExecutable;
      final workDir = p.dirname(exe);
      // Escape single quotes for PowerShell single-quoted strings.
      String q(String value) => value.replaceAll("'", "''");

      final script = '''
\$ws = New-Object -ComObject WScript.Shell
\$sc = \$ws.CreateShortcut('${q(linkPath)}')
\$sc.TargetPath = '${q(exe)}'
\$sc.WorkingDirectory = '${q(workDir)}'
\$sc.IconLocation = '${q(exe)},0'
\$sc.Description = 'Nazrin'
\$sc.Save()
''';
      final result = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', script],
        runInShell: false,
      );
      if (result.exitCode != 0) {
        // Ignore: desktop may be redirected or PowerShell blocked.
      }
    } catch (_) {
      // Never fail app start over a shortcut.
    }
  }
}

import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import 'nazrin_dialog.dart';

enum PlayAllMode {
  /// Finish each folder, then the next folder in order.
  foldersInOrder,

  /// Shuffle every track across all folders.
  shuffleAll,
}

Future<PlayAllMode?> showPlayAllModeSheet(BuildContext context) {
  return NazrinDialog.show<PlayAllMode>(
    context: context,
    builder: (ctx) => const _PlayAllModeDialog(),
  );
}

class _PlayAllModeDialog extends StatelessWidget {
  const _PlayAllModeDialog();

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return NazrinDialog(
      title: Text(s.playEverything),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.playEverythingChoose,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          _PlayAllOption(
            icon: Icons.library_music_rounded,
            title: s.playEverythingFolders,
            subtitle: s.playEverythingFoldersHint,
            onTap: () => Navigator.pop(context, PlayAllMode.foldersInOrder),
          ),
          _PlayAllOption(
            icon: Icons.shuffle_rounded,
            title: s.playEverythingShuffle,
            subtitle: s.playEverythingShuffleHint,
            onTap: () => Navigator.pop(context, PlayAllMode.shuffleAll),
          ),
        ],
      ),
    );
  }
}

class _PlayAllOption extends StatelessWidget {
  const _PlayAllOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        child: Icon(icon, color: scheme.onPrimaryContainer),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}

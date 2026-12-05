import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';

enum AddLibraryChoice { remote, local }

Future<AddLibraryChoice?> showAddLibrarySheet(BuildContext context) {
  final s = AppStrings.of(context);
  return showModalBottomSheet<AddLibraryChoice>(
    context: context,
    backgroundColor: AppTheme.missingCover,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.addServer,
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                  child: Icon(
                    Icons.dns_rounded,
                    color: Theme.of(ctx).colorScheme.onPrimaryContainer,
                  ),
                ),
                title: Text(s.addRemoteServer),
                subtitle: Text(s.addRemoteServerHint),
                onTap: () => Navigator.pop(ctx, AddLibraryChoice.remote),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: Theme.of(ctx).colorScheme.secondaryContainer,
                  child: Icon(
                    Icons.folder_rounded,
                    color: Theme.of(ctx).colorScheme.onSecondaryContainer,
                  ),
                ),
                title: Text(s.addLocalFolder),
                subtitle: Text(s.addLocalFolderHint),
                onTap: () => Navigator.pop(ctx, AddLibraryChoice.local),
              ),
            ],
          ),
        ),
      );
    },
  );
}

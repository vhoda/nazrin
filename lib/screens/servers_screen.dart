import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../services/local_folder_picker.dart';
import '../state/app_state.dart';
import '../widgets/add_library_sheet.dart';
import '../widgets/app_page_route.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import '../widgets/top_toast.dart';
import 'browser_screen.dart';
import 'server_editor_screen.dart';
import 'shell_screen.dart';

class ServersScreen extends StatelessWidget {
  const ServersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: () => _add(context),
        tooltip: s.add,
        child: const Icon(Icons.add),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: LargeTitle(s.libraries),
            ),
          ),
          if (state.servers.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.library_music_rounded,
                          size: 56, color: scheme.primary),
                      const SizedBox(height: 12),
                      Text(
                        s.connectNas,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.connectNasHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: InsetGroup(
                children: [
                  for (final server in state.servers)
                    InsetTile(
                      title: server.name,
                      subtitle: server.isLocal
                          ? '${server.protocol.label} · ${server.localRootPath}'
                          : server.isHttps
                              ? '${server.protocol.label} · ${server.host}'
                              : '${server.protocol.label} · ${server.host}:${server.port}',
                      leading: CircleAvatar(
                        backgroundColor: scheme.secondaryContainer,
                        child: Icon(
                          _iconFor(server.protocol),
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          appPageRoute(
                            builder: (_) => BrowserScreen(server: server),
                          ),
                        );
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: s.playEverything,
                            onPressed: () {
                              final shell = ShellController.maybeOf(context);
                              if (shell != null) {
                                shell.playLibraryEverything(server);
                              }
                            },
                            icon: const Icon(
                              Icons.play_circle_outline_rounded,
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'edit') {
                                final ok = await confirmAction(
                                  context,
                                  title: s.editServer,
                                  message: s.areYouSure,
                                );
                                if (!ok || !context.mounted) return;
                                await _edit(context, server: server);
                              } else if (value == 'delete') {
                                final ok = await confirmAction(
                                  context,
                                  title: s.delete,
                                  message: s.areYouSure,
                                );
                                if (!ok || !context.mounted) return;
                                await state.serverRepository
                                    .deleteServer(server.id);
                                await state.refresh();
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(s.edit),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(s.delete),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final choice = await showAddLibrarySheet(context);
    if (!context.mounted || choice == null) return;
    if (choice == AddLibraryChoice.local) {
      await _addLocal(context);
      return;
    }
    await _edit(context);
  }

  Future<void> _addLocal(
    BuildContext context, {
    ServerConfig? existing,
  }) async {
    final s = AppStrings.of(context);
    try {
      final saved = await LocalFolderPicker().pickAndSave(existing: existing);
      if (!context.mounted) return;
      if (saved == null) {
        TopToast.show(context, message: s.localFolderMissing, isError: false);
        return;
      }
      await context.read<AppState>().refresh();
      if (!context.mounted) return;
      TopToast.show(context, message: s.localFolderSaved, isError: false);
      Navigator.of(context).push(
        appPageRoute(builder: (_) => BrowserScreen(server: saved)),
      );
    } catch (error) {
      if (context.mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  Future<void> _edit(BuildContext context, {ServerConfig? server}) async {
    if (server?.isLocal == true) {
      await _addLocal(context, existing: server);
      return;
    }
    await Navigator.of(context).push(
      appPageRoute(
        builder: (_) => ServerEditorScreen(existing: server),
      ),
    );
    if (context.mounted) {
      await context.read<AppState>().refresh();
    }
  }

  IconData _iconFor(ServerProtocol protocol) {
    return switch (protocol) {
      ServerProtocol.smb => Icons.folder_shared_rounded,
      ServerProtocol.sftp => Icons.terminal_rounded,
      ServerProtocol.ftps => Icons.lock_rounded,
      ServerProtocol.ftp => Icons.cloud_rounded,
      ServerProtocol.https => Icons.cloud_done_rounded,
      ServerProtocol.local => Icons.folder_rounded,
    };
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/server_config.dart';
import '../state/app_state.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import 'browser_screen.dart';
import 'server_editor_screen.dart';

class ServersScreen extends StatelessWidget {
  const ServersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Agregar'),
      ),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: LargeTitle('Servidores'),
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
                      Icon(
                        Icons.dns_rounded,
                        size: 56,
                        color: scheme.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Conectá tu NAS o FTP',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'SMB 2/3, FTP, FTPS y SFTP. Las contraseñas viven en el llavero del teléfono.',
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
                      subtitle:
                          '${server.protocol.label} · ${server.host}:${server.port}',
                      leading: CircleAvatar(
                        backgroundColor: scheme.secondaryContainer,
                        child: Icon(
                          _iconFor(server.protocol),
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => BrowserScreen(server: server),
                          ),
                        );
                      },
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'edit') {
                            await _edit(context, server: server);
                          } else if (value == 'delete') {
                            await state.serverRepository.deleteServer(server.id);
                            await state.refresh();
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Editar')),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Eliminar'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const ContenedorEspacio(),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, {ServerConfig? server}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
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
    };
  }
}

class ContenedorEspacio extends StatelessWidget {
  const ContenedorEspacio({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(child: SizedBox(height: 120));
  }
}

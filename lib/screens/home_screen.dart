import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/playback_event.dart';
import '../models/server_config.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import 'browser_screen.dart';
import 'server_editor_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return CustomScrollView(
      slivers: [
        ContenedorHero(s: s, scheme: scheme),
        if (state.loading)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          SliverToBoxAdapter(child: _SectionHeader(title: s.servers)),
          SliverToBoxAdapter(
            child: InsetGroup(
              children: [
                if (state.servers.isEmpty)
                  InsetTile(
                    title: s.addServer,
                    subtitle: s.addServerHint,
                    leading: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(Icons.add, color: scheme.onPrimaryContainer),
                    ),
                    onTap: () => _openEditor(context),
                  )
                else
                  for (final server in state.servers.take(8))
                    InsetTile(
                      title: server.name,
                      subtitle: '${server.protocol.label} · ${server.host}',
                      leading: CircleAvatar(
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(
                          _iconFor(server.protocol),
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      onTap: () => _openBrowser(context, server),
                    ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: _SectionHeader(title: s.continueListening),
          ),
          SliverToBoxAdapter(
            child: state.continueListening.isEmpty
                ? InsetGroup(
                    children: [
                      InsetTile(
                        title: s.noHistoryYet,
                        subtitle: s.noHistoryHint,
                        leading: const Icon(Icons.headphones_rounded),
                        trailing: null,
                      ),
                    ],
                  )
                : SizedBox(
                    height: 150,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: state.continueListening.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        return _ContinueCard(
                          event: state.continueListening[index],
                          unknownArtist: s.unknownArtist,
                        );
                      },
                    ),
                  ),
          ),
          ContenedorRecientes(s: s),
          const ContenedorEspacioFinal(),
        ],
      ],
    );
  }

  static Future<void> _openEditor(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ServerEditorScreen()),
    );
    if (context.mounted) {
      await context.read<AppState>().refresh();
    }
  }

  static Future<void> _openBrowser(
    BuildContext context,
    ServerConfig server,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => BrowserScreen(server: server)),
    );
  }

  static IconData _iconFor(ServerProtocol protocol) {
    return switch (protocol) {
      ServerProtocol.smb => Icons.folder_shared_rounded,
      ServerProtocol.sftp => Icons.terminal_rounded,
      ServerProtocol.ftps => Icons.lock_rounded,
      ServerProtocol.ftp => Icons.cloud_rounded,
    };
  }
}

class ContenedorHero extends StatelessWidget {
  const ContenedorHero({super.key, required this.s, required this.scheme});

  final AppStrings s;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return ContenedorSafe(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LargeTitle(s.appName),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              s.tagline,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class ContenedorSafe extends StatelessWidget {
  const ContenedorSafe({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SafeArea(bottom: false, child: child),
    );
  }
}

class ContenedorEspacioFinal extends StatelessWidget {
  const ContenedorEspacioFinal({super.key});

  @override
  Widget build(BuildContext context) {
    return const ContenedorEspacio();
  }
}

class ContenedorEspacio extends StatelessWidget {
  const ContenedorEspacio({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(child: SizedBox(height: 120));
  }
}

class ContenedorRecientes extends StatelessWidget {
  const ContenedorRecientes({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final locale = Localizations.localeOf(context).toString();
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: s.recent),
          InsetGroup(
            children: state.recent.isEmpty
                ? [
                    InsetTile(
                      title: s.noRecentPlays,
                      subtitle: s.wrappedHint,
                      leading: const Icon(Icons.history_rounded),
                      trailing: null,
                    ),
                  ]
                : [
                    for (final event in state.recent.take(12))
                      InsetTile(
                        title: event.title,
                        subtitle:
                            '${event.artist ?? s.unknownArtist} · ${_formatDuration(event.listenedMs)}',
                        leading: const Icon(
                          Icons.graphic_eq_rounded,
                          color: AppTheme.nowPlayingAmber,
                        ),
                        trailing: Text(
                          DateFormat.MMMd(locale).format(event.playedAt),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                  ],
          ),
        ],
      ),
    );
  }

  static String _formatDuration(int ms) {
    final total = Duration(milliseconds: ms);
    final minutes = total.inMinutes;
    final seconds = total.inSeconds % 60;
    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.event,
    required this.unknownArtist,
  });

  final PlaybackEvent event;
  final String unknownArtist;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 160,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          colors: [
            scheme.primary.withValues(alpha: 0.35),
            scheme.tertiary.withValues(alpha: 0.28),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.album_rounded, color: AppTheme.nowPlayingAmber),
          const Spacer(),
          Text(
            event.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          Text(
            event.artist ?? unknownArtist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

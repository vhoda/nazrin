import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LargeTitle(s.settings),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    'Nazrin',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: _SectionLabel(s.settingsPlayback)),
        SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              InsetTile(
                title: s.codecs,
                subtitle: s.codecsHint,
                leading: const Icon(
                  Icons.audio_file_rounded,
                  color: AppTheme.playerPrimarySoft,
                ),
                trailing: null,
              ),
              InsetTile(
                title: s.openmptSupport,
                subtitle: s.openmptHint,
                leading: const Icon(
                  Icons.piano_rounded,
                  color: AppTheme.playerPrimarySoft,
                ),
                trailing: null,
              ),
              InsetTile(
                title: s.prefetch,
                subtitle: s.prefetchHint,
                leading: const Icon(Icons.cloud_download_rounded),
                trailing: null,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(child: _SectionLabel(s.settingsLibrary)),
        ContenedorLibrary(s: s, state: state),
        SliverToBoxAdapter(child: _SectionLabel(s.settingsAbout)),
        SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              InsetTile(
                title: s.languageSystem,
                subtitle:
                    '${s.languageHint} · ${locale.languageCode.toUpperCase()}',
                leading: const Icon(Icons.translate_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.iosInstall,
                subtitle: s.iosInstallHint,
                leading: const Icon(Icons.phone_iphone_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.appVersion,
                subtitle: '1.2.10',
                leading: CircleAvatar(
                  backgroundColor:
                      AppTheme.playerPrimary.withValues(alpha: 0.25),
                  child: const Text(
                    'N',
                    style: TextStyle(
                      color: AppTheme.playerPrimarySoft,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                trailing: null,
              ),
            ],
          ),
        ),
        const ContenedorBottomPad(),
      ],
    );
  }
}

class ContenedorLibrary extends StatelessWidget {
  const ContenedorLibrary({super.key, required this.s, required this.state});

  final AppStrings s;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: InsetGroup(
        children: [
          InsetTile(
            title: s.localHistory,
            subtitle: s.historyReady(state.recent.length),
            leading: const Icon(Icons.insights_rounded),
            trailing: null,
          ),
          InsetTile(
            title: s.coverArt,
            subtitle: s.coverArtHint,
            leading: const Icon(Icons.image_rounded),
            trailing: null,
          ),
          InsetTile(
            title: s.refreshData,
            subtitle: s.refreshDataHint,
            leading: const Icon(Icons.refresh_rounded),
            onTap: () => state.refresh(),
          ),
        ],
      ),
    );
  }
}

class ContenedorBottomPad extends StatelessWidget {
  const ContenedorBottomPad({super.key});

  @override
  Widget build(BuildContext context) {
    return const ContenedorPad();
  }
}

class ContenedorPad extends StatelessWidget {
  const ContenedorPad({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(child: SizedBox(height: 120));
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

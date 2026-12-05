import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/module_settings.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import '../widgets/top_toast.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final player = context.watch<PlayerController>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context);
    // ignore: discarded_futures
    ModuleSettings.instance.ensureLoaded();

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
        ContenedorPlayback(s: s, player: player),
        ContenedorStorage(s: s, state: state, player: player),
        SliverToBoxAdapter(child: _SectionLabel(s.settingsLibrary)),
        ContenedorLibrary(s: s, state: state, player: player),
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
                subtitle: '1.3.10',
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

class ContenedorPlayback extends StatelessWidget {
  const ContenedorPlayback({
    super.key,
    required this.s,
    required this.player,
  });

  final AppStrings s;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: ModuleSettings.instance,
        builder: (context, _) {
          final mods = ModuleSettings.instance;
          return InsetGroup(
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
                title: s.openmptInterpolation,
                subtitle: '${s.openmptInterpolationHint}\n${mods.interpolation.label}',
                leading: const Icon(Icons.graphic_eq_rounded),
                onTap: () => _pickInterpolation(context, mods),
              ),
              InsetTile(
                title: s.openmptSampleRate,
                subtitle:
                    '${s.openmptSampleRateHint}\n${mods.sampleRate} Hz',
                leading: const Icon(Icons.speed_rounded),
                onTap: () => _pickSampleRate(context, mods),
              ),
              InsetTile(
                title: s.prefetch,
                subtitle: s.prefetchHint,
                leading: const Icon(Icons.cloud_download_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.stopPlayback,
                subtitle: s.stopPlaybackHint,
                leading: const Icon(Icons.stop_circle_outlined),
                onTap: () async {
                  final ok = await confirmAction(
                    context,
                    title: s.stopPlayback,
                    message: s.areYouSure,
                  );
                  if (!ok || !context.mounted) return;
                  await player.stopAndClearQueue();
                  if (context.mounted) {
                    TopToast.show(
                      context,
                      message: s.stopPlayback,
                      isError: false,
                    );
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickInterpolation(
    BuildContext context,
    ModuleSettings mods,
  ) async {
    final chosen = await showModalBottomSheet<OpenmptInterpolation>(
      context: context,
      backgroundColor: AppTheme.missingCover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in OpenmptInterpolation.values)
                ListTile(
                  title: Text(opt.label),
                  trailing: mods.interpolation == opt
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppTheme.playerPrimarySoft,
                        )
                      : null,
                  onTap: () => Navigator.pop(ctx, opt),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (chosen != null) {
      await mods.setInterpolation(chosen);
      // Applies immediately to the live OpenMPT engine via ModuleSettings listener.
    }
  }

  Future<void> _pickSampleRate(
    BuildContext context,
    ModuleSettings mods,
  ) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppTheme.missingCover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final rate in const [96000, 48000])
                ListTile(
                  title: Text('$rate Hz'),
                  subtitle: Text(rate == 96000 ? 'Máxima calidad' : 'Equilibrado'),
                  trailing: mods.sampleRate == rate
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppTheme.playerPrimarySoft,
                        )
                      : null,
                  onTap: () => Navigator.pop(ctx, rate),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (chosen != null) await mods.setSampleRate(chosen);
  }
}

class ContenedorStorage extends StatelessWidget {
  const ContenedorStorage({
    super.key,
    required this.s,
    required this.state,
    required this.player,
  });

  final AppStrings s;
  final AppState state;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionLabel(s.settingsStorage),
          InsetGroup(
            children: [
              InsetTile(
                title: s.clearCache,
                subtitle: s.clearCacheHint,
                leading: const Icon(Icons.cleaning_services_rounded),
                onTap: () async {
                  final ok = await confirmAction(
                    context,
                    title: s.clearCache,
                    message: s.areYouSure,
                  );
                  if (!ok || !context.mounted) return;
                  await player.clearCaches();
                  if (context.mounted) {
                    TopToast.show(
                      context,
                      message: s.cacheCleared,
                      isError: false,
                    );
                  }
                },
              ),
              InsetTile(
                title: s.clearHistory,
                subtitle: s.clearHistoryHint,
                leading: const Icon(Icons.delete_outline_rounded),
                onTap: () async {
                  final ok = await confirmAction(
                    context,
                    title: s.clearHistory,
                    message: s.areYouSure,
                  );
                  if (!ok || !context.mounted) return;
                  await state.clearHistory();
                  if (context.mounted) {
                    TopToast.show(
                      context,
                      message: s.historyCleared,
                      isError: false,
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ContenedorLibrary extends StatelessWidget {
  const ContenedorLibrary({
    super.key,
    required this.s,
    required this.state,
    required this.player,
  });

  final AppStrings s;
  final AppState state;
  final PlayerController player;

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
            title: s.refreshCovers,
            subtitle: s.refreshCoversHint,
            leading: const Icon(Icons.image_search_rounded),
            onTap: () async {
              final ok = await confirmAction(
                context,
                title: s.refreshCovers,
                message: s.areYouSure,
              );
              if (!ok || !context.mounted) return;
              await player.refreshCovers();
              if (context.mounted) {
                TopToast.show(
                  context,
                  message: s.refreshCovers,
                  isError: false,
                );
              }
            },
          ),
          InsetTile(
            title: s.refreshData,
            subtitle: s.refreshDataHint,
            leading: const Icon(Icons.refresh_rounded),
            onTap: () async {
              final ok = await confirmAction(
                context,
                title: s.refreshData,
                message: s.areYouSure,
              );
              if (!ok || !context.mounted) return;
              await state.refresh();
            },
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

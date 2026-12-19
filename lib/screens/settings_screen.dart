import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/discord_presence_settings.dart';
import '../services/discord_rich_presence.dart';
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
        if (DiscordRichPresence.instance.isSupported) ...[
          ContenedorDiscord(s: s),
        ],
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
              await player.refreshCovers(force: true);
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

class ContenedorDiscord extends StatelessWidget {
  const ContenedorDiscord({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    // ignore: discarded_futures
    DiscordPresenceSettings.instance.ensureLoaded();
    return SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: DiscordPresenceSettings.instance,
        builder: (context, _) {
          final discord = DiscordPresenceSettings.instance;
          final idLabel = discord.hasApplicationId
              ? discord.applicationId
              : s.discordApplicationIdHint;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionLabel(s.settingsIntegrations),
              InsetGroup(
                children: [
                  InsetTile(
                    title: s.discordRichPresence,
                    subtitle:
                        '${s.discordRichPresenceHint}\n${discord.enabled ? s.discordEnabled : s.discordDisabled}',
                    leading: const Icon(Icons.headset_mic_rounded),
                    trailing: Switch(
                      value: discord.enabled,
                      onChanged: (value) async {
                        if (value && !discord.hasApplicationId) {
                          TopToast.show(
                            context,
                            message: s.discordNeedAppId,
                            isError: false,
                          );
                          await _editApplicationId(context, discord);
                          if (!discord.hasApplicationId) return;
                        }
                        await discord.setEnabled(value);
                        if (context.mounted) {
                          TopToast.show(
                            context,
                            message: s.discordSaved,
                            isError: false,
                          );
                        }
                      },
                    ),
                  ),
                  InsetTile(
                    title: s.discordApplicationId,
                    subtitle: idLabel,
                    leading: const Icon(Icons.vpn_key_rounded),
                    onTap: () => _editApplicationId(context, discord),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editApplicationId(
    BuildContext context,
    DiscordPresenceSettings discord,
  ) async {
    final controller = TextEditingController(text: discord.applicationId);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1A1624),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final bottom = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.discordApplicationId,
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                s.discordApplicationIdHint,
                style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                autofocus: true,
                style: const TextStyle(fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: '123456789012345678',
                  filled: true,
                  fillColor: const Color(0xFF121018),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: AppTheme.playerPrimary.withValues(alpha: 0.35),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: AppTheme.playerPrimarySoft,
                      width: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(s.cancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.playerPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(s.save),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (saved == true) {
      await discord.setApplicationId(controller.text);
      if (context.mounted) {
        TopToast.show(context, message: s.discordSaved, isError: false);
      }
    }
    controller.dispose();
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

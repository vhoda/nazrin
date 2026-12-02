import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../state/app_state.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: LargeTitle(s.settings),
          ),
        ),
        SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              InsetTile(
                title: s.localHistory,
                subtitle: s.historyReady(state.recent.length),
                leading: const Icon(Icons.insights_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.codecs,
                subtitle: s.codecsHint,
                leading: const Icon(Icons.audio_file_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.prefetch,
                subtitle: s.prefetchHint,
                leading: const Icon(Icons.cloud_download_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.iosInstall,
                subtitle: s.iosInstallHint,
                leading: const Icon(Icons.phone_iphone_rounded),
                trailing: null,
              ),
              InsetTile(
                title: s.languageSystem,
                subtitle: Localizations.localeOf(context).languageCode,
                leading: const Icon(Icons.translate_rounded),
                trailing: null,
              ),
            ],
          ),
        ),
        ContenedorRefresh(s: s, state: state),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

class ContenedorRefresh extends StatelessWidget {
  const ContenedorRefresh({super.key, required this.s, required this.state});

  final AppStrings s;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: InsetGroup(
        children: [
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

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return CustomScrollView(
      slivers: [
        const ContenedorTitulo(),
        SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              InsetTile(
                title: 'Historial local',
                subtitle:
                    '${state.recent.length} eventos listos para un Wrapped futuro',
                leading: const Icon(Icons.insights_rounded),
                trailing: null,
              ),
              const InsetTile(
                title: 'Codecs',
                subtitle: 'FLAC, ALAC, Opus, APE, WavPack, DSD y más vía FFmpeg',
                leading: Icon(Icons.audio_file_rounded),
                trailing: null,
              ),
              const InsetTile(
                title: 'Instalación iOS',
                subtitle: 'IPA por GitHub Actions + SideStore, sin App Store',
                leading: Icon(Icons.phone_iphone_rounded),
                trailing: null,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              InsetTile(
                title: 'Actualizar datos',
                subtitle: 'Recargar servidores e historial',
                leading: const Icon(Icons.refresh_rounded),
                onTap: () => state.refresh(),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

class ContenedorTitulo extends StatelessWidget {
  const ContenedorTitulo({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(
      child: SafeArea(
        bottom: false,
        child: LargeTitle('Ajustes'),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/inset_group.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.queue)),
      body: player.queue.isEmpty
          ? Center(child: Text(s.emptyQueue))
          : ListView(
              children: [
                InsetGroup(
                  children: [
                    for (var i = 0; i < player.queue.length; i++)
                      InsetTile(
                        title: player.queue[i].title,
                        subtitle: player.queue[i].artist?.trim().isNotEmpty ==
                                true
                            ? player.queue[i].artist!
                            : s.unknownArtist,
                        leading: Icon(
                          Icons.music_note_rounded,
                          color: i == player.index
                              ? AppTheme.nowPlayingAmber
                              : null,
                        ),
                        trailing: i == player.index
                            ? const Icon(
                                Icons.equalizer_rounded,
                                color: AppTheme.nowPlayingAmber,
                              )
                            : null,
                        onTap: () => player.jumpTo(i),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

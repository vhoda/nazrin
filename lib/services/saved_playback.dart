import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/saved_track.dart';
import '../state/app_state.dart';
import '../widgets/top_toast.dart';
import 'player_controller.dart';

Future<void> playSavedTracks(
  BuildContext context,
  List<SavedTrack> saved, {
  int startIndex = 0,
}) async {
  final s = AppStrings.of(context);
  final state = context.read<AppState>();
  if (saved.isEmpty) return;

  final tracks = state.resolveSavedTracks(saved);
  if (tracks.isEmpty) {
    TopToast.show(context, message: s.serverNotFound);
    return;
  }

  var start = 0;
  if (startIndex >= 0 && startIndex < saved.length) {
    final target = saved[startIndex];
    final idx = tracks.indexWhere(
      (t) => t.serverId == target.serverId && t.path == target.path,
    );
    start = idx < 0 ? 0 : idx;
  }

  try {
    await context.read<PlayerController>().playTracks(
          tracks,
          startIndex: start,
        );
  } catch (error) {
    if (context.mounted) {
      TopToast.show(context, message: '$error');
    }
  }
}

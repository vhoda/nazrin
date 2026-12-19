import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import 'nazrin_dialog.dart';

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
}) async {
  final s = AppStrings.of(context);
  final result = await NazrinDialog.show<bool>(
    context: context,
    builder: (ctx) {
      return NazrinDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.confirm),
          ),
        ],
        child: message == null || message.isEmpty ? null : Text(message),
      );
    },
  );
  return result == true;
}

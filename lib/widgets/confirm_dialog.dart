import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
}) async {
  final s = AppStrings.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: Text(title),
        content: message == null || message.isEmpty ? null : Text(message),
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
      );
    },
  );
  return result == true;
}

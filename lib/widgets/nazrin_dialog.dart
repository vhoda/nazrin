import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Shared Nazrin dialog chrome — rounded rect, never expressive organic blobs.
class NazrinDialog extends StatelessWidget {
  const NazrinDialog({
    super.key,
    this.title,
    this.child,
    this.actions,
    this.contentPadding =
        const EdgeInsets.fromLTRB(24, 12, 24, 20),
  });

  final Widget? title;
  final Widget? child;
  final List<Widget>? actions;
  final EdgeInsetsGeometry contentPadding;

  static const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(20)),
  );

  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.missingCover,
      surfaceTintColor: Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      title: title,
      content: child == null
          ? null
          : SizedBox(
              width: 420,
              child: child,
            ),
      contentPadding: contentPadding,
      actions: actions,
    );
  }
}

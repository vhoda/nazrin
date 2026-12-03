import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Soft bars shown while the next track's title/artist settle.
class MetaPlaceholder extends StatelessWidget {
  const MetaPlaceholder({
    super.key,
    this.widthFactor = 0.55,
    this.height = 18,
  });

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height + 6,
      width: double.infinity,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: widthFactor,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: AppTheme.playerPrimarySoft.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ),
    );
  }
}

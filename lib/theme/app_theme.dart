import 'package:google_fonts/google_fonts.dart';
import 'package:material_expressive/material_expressive.dart';
import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const seed = Color(0xFF6E56CF);
  static const nowPlayingAmber = Color(0xFFFFB454);
  static const playerPrimary = Color(0xFF9676A8);
  static const playerPrimaryDark = Color(0xFF6F557E);
  static const playerPrimarySoft = Color(0xFFB79BC4);
  static const missingCover = Color(0xFF19191A);
  static const dialogSurface = Color(0xFF1C1828);

  /// Dialogs / sheets: always a normal rounded rect (never organic blobs).
  static const dialogShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(20)),
  );

  static const sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  );

  static ExpressiveThemeData buildExpressive() {
    final fontFamily = GoogleFonts.outfit().fontFamily;
    final base = ExpressiveThemeData.fromSeed(
      seedColor: seed,
      shapeType: ExpressiveShapeType.organic,
      vibrancy: 0.22,
      vibrantDarkMode: true,
      fontFamily: fontFamily,
    );

    final dark = base.materialDarkTheme.copyWith(
      scaffoldBackgroundColor: const Color(0xFF121018),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 20,
          color: base.materialDarkTheme.colorScheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xEE1C1828),
        indicatorColor: seed.withValues(alpha: 0.28),
      ),
    );

    final appliedLight = ExpressiveComponentThemes.apply(base.materialTheme);
    final appliedDark = ExpressiveComponentThemes.apply(dark);

    // Re-assert rectangular dialogs after expressive component themes (organic
    // shapes otherwise leak into AlertDialog / ModalBottomSheet).
    final dialogTheme = const DialogThemeData(
      backgroundColor: dialogSurface,
      surfaceTintColor: Colors.transparent,
      shape: dialogShape,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
    );
    final sheetTheme = const BottomSheetThemeData(
      backgroundColor: dialogSurface,
      surfaceTintColor: Colors.transparent,
      shape: sheetShape,
      clipBehavior: Clip.antiAlias,
      showDragHandle: true,
    );

    return ExpressiveThemeData(
      colors: base.colors,
      typography: base.typography,
      spacing: base.spacing,
      radius: base.radius,
      elevation: base.elevation,
      motion: base.motion,
      opacity: base.opacity,
      state: base.state,
      shape: base.shape,
      materialTheme: appliedLight.copyWith(
        dialogTheme: dialogTheme,
        bottomSheetTheme: sheetTheme,
      ),
      materialDarkTheme: appliedDark.copyWith(
        dialogTheme: dialogTheme,
        bottomSheetTheme: sheetTheme,
      ),
    );
  }
}

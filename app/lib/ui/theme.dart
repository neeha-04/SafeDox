import 'package:flutter/material.dart';

// Palette shared with the web app (web/style.css) so both feel like one product.
const kAccent = Color(0xFF8B7CFF);
const kAccentDeep = Color(0xFF6C5CE7);
const kBg = Color(0xFF070B14);
const kSurface = Color(0xFF0E1424);
const kRaised = Color(0xFF161E33);
const kBorder = Color(0xFF232D47);
const kBorderStrong = Color(0xFF33415F);
const kText = Color(0xFFEEF0F8);
const kMuted = Color(0xFF9AA6C4);
const kOk = Color(0xFF3DD6A0);
const kWarn = Color(0xFFFFB454);
const kDanger = Color(0xFFFF6B7A);
const kGrad = LinearGradient(colors: [Color(0xFF7C6CFF), Color(0xFF4F7CFF)], begin: Alignment.topLeft, end: Alignment.bottomRight);

const String kFont = 'IBMPlexSans';
const String kSerif = 'SourceSerif4';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: kAccent, brightness: Brightness.dark, surface: kSurface).copyWith(
    primary: kAccent,
    error: kDanger,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: kFont);
  final shape14 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

  final tt = base.textTheme;
  final textTheme = tt.copyWith(
    headlineLarge: tt.headlineLarge?.copyWith(fontFamily: kSerif, fontWeight: FontWeight.w700, letterSpacing: -0.6, height: 1.1),
    headlineMedium: tt.headlineMedium?.copyWith(fontFamily: kSerif, fontWeight: FontWeight.w700, letterSpacing: -0.4),
    titleLarge: tt.titleLarge?.copyWith(fontFamily: kSerif, fontWeight: FontWeight.w700, letterSpacing: -0.2),
  );

  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor: kBg,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: ZoomPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    appBarTheme: const AppBarTheme(
      backgroundColor: kBg,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(fontFamily: kSerif, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: Colors.white),
    ),
    cardTheme: CardThemeData(
      color: kSurface,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: kBorder)),
    ),
    dividerTheme: const DividerThemeData(color: kBorder, space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(iconColor: kMuted, contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2)),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kSurface,
      height: 72,
      elevation: 0,
      indicatorColor: kAccent.withOpacity(0.2),
      indicatorShape: const StadiumBorder(),
      surfaceTintColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected) ? Colors.white : kMuted,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: kFont,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
            color: s.contains(WidgetState.selected) ? Colors.white : kMuted,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: kSurface,
      indicatorColor: kAccent.withOpacity(0.18),
      selectedIconTheme: const IconThemeData(color: Colors.white),
      unselectedIconTheme: const IconThemeData(color: kMuted),
      selectedLabelTextStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, color: Colors.white),
      unselectedLabelTextStyle: const TextStyle(fontFamily: kFont, color: kMuted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kAccentDeep,
        foregroundColor: Colors.white,
        disabledBackgroundColor: kRaised,
        elevation: 0,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontFamily: kFont, fontSize: 15, fontWeight: FontWeight.w600),
        shape: shape14,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        side: const BorderSide(color: kBorder),
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600),
        shape: shape14,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600))),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: kRaised,
        selectedBackgroundColor: kAccentDeep,
        selectedForegroundColor: Colors.white,
        foregroundColor: kMuted,
        side: const BorderSide(color: kBorder),
        shape: shape14,
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? kAccentDeep : kRaised),
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : kMuted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kRaised,
      labelStyle: const TextStyle(color: kMuted),
      helperStyle: const TextStyle(color: kMuted, fontSize: 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kAccent, width: 1.6)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: kRaised,
      contentTextStyle: const TextStyle(fontFamily: kFont, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: kBorder)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: kSurface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: kBorderStrong,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: kAccent),
    popupMenuTheme: PopupMenuThemeData(color: kRaised, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    dialogTheme: DialogThemeData(
      backgroundColor: kSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: kBorder)),
    ),
  );
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/ui/core/look.dart';

/// The system font, and ours for Persian and Arabic.
final _family = switch (defaultTargetPlatform) {
  TargetPlatform.iOS || TargetPlatform.macOS => 'CupertinoSystemDisplay',
  _ => 'Roboto',
};
const _persian = ['Vazirmatn Arabic'];
final _android = defaultTargetPlatform == TargetPlatform.android;

SystemUiOverlayStyle statusBar(Brightness brightness) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarBrightness: brightness,
  statusBarIconBrightness: brightness == Brightness.dark
      ? Brightness.light
      : Brightness.dark,
);
final _apart = _android ? .4 : 0.0;
final _letters = Typography.material2021(
  platform: defaultTargetPlatform,
  // Material's letter spacing doesn't fit the iPhone font.
  englishLike: Typography.englishLike2021.apply(letterSpacingFactor: _apart),
  dense: Typography.dense2021.apply(letterSpacingFactor: 0),
  tall: Typography.tall2021.apply(letterSpacingFactor: 0),
);

ThemeData gramixTheme([Brightness brightness = Brightness.dark]) {
  final look = brightness == Brightness.dark ? Look.dark : Look.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: look.fill,
    brightness: brightness,
    primary: look.accent,
    onPrimary: brightness == Brightness.dark ? look.paper : Colors.white,
    surface: look.paper,
    onSurface: look.text,
    onSurfaceVariant: look.muted,
    surfaceContainerLow: look.panel,
    outlineVariant: look.line,
  );
  final theme = ThemeData(
    splashFactory: NoSplash.splashFactory,
    highlightColor: look.text.withValues(alpha: .06),
    hoverColor: Colors.transparent,
    textButtonTheme: TextButtonThemeData(),
    brightness: brightness,
    typography: _letters,
    fontFamily: _family,
    fontFamilyFallback: _persian,
    colorScheme: scheme,
    extensions: [look],
    scaffoldBackgroundColor: look.paper,
    iconButtonTheme: IconButtonThemeData(),
    dividerTheme: DividerThemeData(color: look.line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      // The bar can be transparent, so set this by hand.
      systemOverlayStyle: statusBar(brightness),
      backgroundColor: look.paper,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: look.panel,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: look.muted,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: look.panel,
      elevation: 6,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: look.text.withValues(alpha: .13)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: look.panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: brightness == Brightness.dark
          ? null
          : OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: look.edge),
            ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(),
    filledButtonTheme: FilledButtonThemeData(),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      bodyColor: look.text,
      displayColor: look.text,
    ),
  );
}

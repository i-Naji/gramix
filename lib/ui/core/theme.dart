import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/press.dart';

/// The system font, and ours for Persian and Arabic.
final _family = switch (defaultTargetPlatform) {
  TargetPlatform.iOS || TargetPlatform.macOS => 'CupertinoSystemDisplay',
  _ => 'Roboto',
};
const _persian = ['Vazirmatn Arabic'];
final _android = defaultTargetPlatform == TargetPlatform.android;

/// Many Android phones have no extra bold.
final heavy = _android ? FontWeight.w700 : FontWeight.w800;
final firm = _android ? FontWeight.w500 : FontWeight.w700;

double spacing(double size) => !_android
    ? 0
    : size > 20
    ? -.3
    : size > 13
    ? .1
    : .2;

/// Makes Roboto a little smaller, as it looks bigger than the iPhone font.
class RobotoScaler extends TextScaler {
  const RobotoScaler(this.phone);
  final TextScaler phone;

  @override
  double scale(double size) =>
      phone.scale(size <= 14 ? size : (size * .94).clamp(14, size).toDouble());

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => phone.textScaleFactor;

  @override
  bool operator ==(Object other) =>
      other is RobotoScaler && other.phone == phone;
  @override
  int get hashCode => Object.hash(RobotoScaler, phone);
}

Widget fitText(BuildContext context, Widget child) => _android
    ? MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: RobotoScaler(MediaQuery.textScalerOf(context))),
        child: child,
      )
    : child;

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

TextStyle buttonText(double size) => TextStyle(
  fontFamily: _family,
  fontFamilyFallback: _persian,
  fontSize: size,
  height: 1.25,
  letterSpacing: spacing(size),
  fontWeight: _android ? FontWeight.w500 : FontWeight.w600,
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
  final press = givesWay(look.text);
  final theme = ThemeData(
    splashFactory: NoSplash.splashFactory,
    highlightColor: look.text.withValues(alpha: .06),
    hoverColor: Colors.transparent,
    textButtonTheme: TextButtonThemeData(style: press),
    brightness: brightness,
    typography: _letters,
    fontFamily: _family,
    fontFamilyFallback: _persian,
    colorScheme: scheme,
    extensions: [look],
    scaffoldBackgroundColor: look.paper,
    iconButtonTheme: IconButtonThemeData(
      style: press.merge(IconButton.styleFrom(foregroundColor: look.text)),
    ),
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
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: press.merge(
        OutlinedButton.styleFrom(
          side: BorderSide(color: look.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: press.merge(
        FilledButton.styleFrom(
          backgroundColor: look.fill,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          minimumSize: const Size(0, 54),
          textStyle: buttonText(16),
        ),
      ),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      bodyColor: look.text,
      displayColor: look.text,
    ),
  );
}

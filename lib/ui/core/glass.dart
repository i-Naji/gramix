import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/ui/core/look.dart';

const _strength = 1.5;
const _r = .2126 * (1 - _strength),
    _g = .7152 * (1 - _strength),
    _b = .0722 * (1 - _strength);
final _blur = ImageFilter.blur(sigmaX: 20, sigmaY: 20);
final _bright = ImageFilter.compose(
  outer: const ColorFilter.matrix([
    _r + _strength, _g, _b, 0, 0, //
    _r, _g + _strength, _b, 0, 0,
    _r, _g, _b + _strength, 0, 0,
    0, 0, 0, 1, 0,
  ]),
  inner: _blur,
);

/// Android skips the color filter, which is slow there.
ImageFilter _frost() =>
    defaultTargetPlatform == TargetPlatform.android ? _blur : _bright;

/// The colour of a pane.
Gradient _pane(BuildContext context, {bool strong = false}) {
  final look = context.look;
  final dark = Theme.brightnessOf(context) == Brightness.dark;
  final (top, bottom) = dark
      ? (strong ? (.8, .8) : (.7, .7))
      : (strong ? (.94, .9) : (.78, .7));
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      look.panel.withValues(alpha: top),
      (dark ? look.panel : look.sky[1]).withValues(alpha: bottom),
    ],
  );
}

/// Darker grey and blue for text on light glass.
class OnGlass extends StatelessWidget {
  const OnGlass({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      // Always there, or a new theme would rebuild the child.
      data: theme.brightness == Brightness.dark
          ? theme
          : theme.copyWith(extensions: [Look.lightGlass]),
      child: child,
    );
  }
}

/// The inside of a [Glass], for a shape that is clipped elsewhere.
class GlassFill extends ConsumerWidget {
  const GlassFill({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clear =
        ref.watch(glassProvider) && !MediaQuery.highContrastOf(context);
    final panel = context.look.panel;
    return BackdropFilter(
      filter: _frost(),
      enabled: clear,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: clear ? null : panel,
          gradient: clear ? _pane(context) : null,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// A pane of frosted glass, or a plain colour when glass is off.
class Glass extends ConsumerWidget {
  const Glass({
    super.key,
    required this.radius,
    this.strong = false,
    required this.child,
  });
  final BorderRadius radius;

  final bool strong;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final clear =
        ref.watch(glassProvider) && !MediaQuery.highContrastOf(context);
    final light = Theme.brightnessOf(context) == Brightness.light;
    final pane = DecoratedBox(
      decoration: BoxDecoration(
        color: clear ? null : look.panel,
        gradient: clear ? _pane(context, strong: strong) : null,
        borderRadius: radius,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: !clear
                ? look.line
                : light
                ? Colors.white
                : look.text.withValues(alpha: .13),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: strong ? child : OnGlass(child: child),
        ),
      ),
    );
    final glass = ClipRRect(
      borderRadius: radius,
      // Always there, or a text field inside would lose its text.
      child: BackdropFilter.grouped(
        filter: _frost(),
        enabled: clear,
        child: pane,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: light
            ? [
                BoxShadow(
                  color: look.text.withValues(alpha: .1),
                  offset: const Offset(0, 4),
                  blurRadius: 16,
                  blurStyle: BlurStyle.outer,
                ),
              ]
            : null,
      ),
      child: glass,
    );
  }
}

/// A round pane for a white button on a picture.
class PictureGlass extends ConsumerWidget {
  const PictureGlass({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ClipOval(
    // A shared blur is taken before the picture is drawn.
    child: BackdropFilter(
      filter: _frost(),
      enabled: ref.watch(glassProvider) && !MediaQuery.highContrastOf(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black38,
          border: Border.all(color: Colors.white24),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    ),
  );
}

class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    required this.title,
    this.content,
    this.actions = const [],
  });
  final Widget title;
  final Widget? content;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Glass(
        strong: true,
        radius: BorderRadius.circular(26),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                namesRoute: true,
                container: true,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontSize: 19,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                  ),
                  child: title,
                ),
              ),
              if (content case final content?) ...[
                const SizedBox(height: 10),
                DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: context.look.muted,
                  ),
                  child: content,
                ),
              ],
              const SizedBox(height: 12),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                overflowDirection: VerticalDirection.up,
                spacing: 6,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Glass behind what stays at the top of a list.
class Frost extends ConsumerWidget {
  const Frost({super.key, this.child});
  final Widget? child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clear =
        ref.watch(glassProvider) && !MediaQuery.highContrastOf(context);
    final light = Theme.brightnessOf(context) == Brightness.light;
    final paper = context.look.paper;
    return ClipRect(
      child: BackdropFilter.grouped(
        filter: _frost(),
        enabled: clear,
        child: Material(
          color: clear ? paper.withValues(alpha: light ? .66 : .68) : paper,
          child: child,
        ),
      ),
    );
  }
}

/// A sheet of glass from the bottom.
Future<T?> showSheet<T>(
  BuildContext context, {
  bool tall = true,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: tall,
  useSafeArea: true,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black38,
  elevation: 0,
  builder: (context) => Glass(
    strong: true,
    radius: const BorderRadius.vertical(top: Radius.circular(28)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A screen reader has no other way to close it.
        Semantics(
          label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
          button: true,
          container: true,
          onTap: () => Navigator.pop(context),
          child: SizedBox(
            width: 48,
            height: 30,
            child: Center(
              child: Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: context.look.muted.withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
        Flexible(child: Builder(builder: builder)),
      ],
    ),
  ),
);

/// Room at the end of a list for the bars or the keyboard.
class EndRoom extends StatelessWidget {
  const EndRoom({super.key});
  static double of(BuildContext context) =>
      20 +
      MediaQuery.paddingOf(context).bottom +
      MediaQuery.viewInsetsOf(context).bottom;
  @override
  Widget build(BuildContext context) => SizedBox(height: of(context));
}

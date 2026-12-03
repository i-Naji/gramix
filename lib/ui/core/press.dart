import 'package:flutter/material.dart';

/// Something to tap that shrinks a little under the finger.
class Press extends StatefulWidget {
  const Press({
    super.key,
    required this.onTap,
    this.radius = 14,
    required this.child,
  });
  final VoidCallback? onTap;

  final double radius;
  final Widget child;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.onTap,
    borderRadius: BorderRadius.circular(widget.radius),
    highlightColor: Colors.transparent,
    onHighlightChanged: (down) => setState(() => _down = down),
    child: GivesWay(down: _down, child: widget.child),
  );
}

class GivesWay extends StatelessWidget {
  const GivesWay({super.key, required this.down, required this.child});
  final bool down;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120);
    return AnimatedScale(
      scale: down ? .94 : 1,
      duration: time,
      curve: Curves.easeOut,
      child: AnimatedOpacity(
        opacity: down ? .6 : 1,
        duration: time,
        child: child,
      ),
    );
  }
}

/// The same effect for the buttons of the theme.
ButtonStyle givesWay(Color text) => ButtonStyle(
  splashFactory: NoSplash.splashFactory,
  overlayColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? text.withValues(alpha: .12)
        : Colors.transparent,
  ),
  foregroundBuilder: (_, states, child) => GivesWay(
    down: states.contains(WidgetState.pressed),
    child: child ?? const SizedBox.shrink(),
  ),
);

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';

/// Shows a short message above the player.
void say(
  BuildContext context,
  String text, {
  bool wrong = false,
  IconData? icon,
  NoticeAction? action,
}) {
  final route = ModalRoute.of(context);
  if (route is PopupRoute) {
    // A snack bar would be hidden behind the sheet.
    final media = MediaQuery.of(context);
    _overSheet?.call();
    late final OverlayEntry entry;
    void gone() {
      if (_overSheet != gone) return;
      _overSheet = null;
      entry.remove();
    }

    _overSheet = gone;
    route.popped.whenComplete(gone).ignore();
    entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 10,
        right: 10,
        bottom: 10 + max(media.padding.bottom, media.viewInsets.bottom),
        child: _Passing(
          time: _time(wrong, action),
          onGone: gone,
          child: _Notice(text, wrong: wrong, icon: icon, action: action),
        ),
      ),
    );
    return Overlay.of(context, rootOverlay: true).insert(entry);
  }
  sayWith(
    ScaffoldMessenger.of(context),
    text,
    wrong: wrong,
    icon: icon,
    action: action,
  );
}

VoidCallback? _overSheet;

Duration _time(bool wrong, NoticeAction? action) =>
    Duration(seconds: wrong || action != null ? 4 : 2);

typedef NoticeAction = ({String label, VoidCallback onTap});

/// For when the page is gone by the time there is an answer.
Future<void> sayWith(
  ScaffoldMessengerState messenger,
  String text, {
  bool wrong = false,
  IconData? icon,
  NoticeAction? action,
}) {
  messenger.hideCurrentSnackBar();
  return messenger
      .showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          duration: _time(wrong, action),
          content: _Notice(text, wrong: wrong, icon: icon, action: action),
        ),
      )
      .closed;
}

class _Passing extends StatefulWidget {
  const _Passing({
    required this.time,
    required this.onGone,
    required this.child,
  });
  final Duration time;
  final VoidCallback onGone;
  final Widget child;
  @override
  State<_Passing> createState() => _PassingState();
}

class _PassingState extends State<_Passing>
    with SingleTickerProviderStateMixin {
  late final _here = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..forward();
  late final _stay = Timer(widget.time, _leave);

  @override
  void initState() {
    super.initState();
    _stay;
  }

  Future<void> _leave() async {
    await _here.reverse().orCancel.catchError((Object _) {});
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _stay.cancel();
    _here.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _here,
    child: Semantics(liveRegion: true, container: true, child: widget.child),
  );
}

class _Notice extends StatefulWidget {
  const _Notice(this.text, {required this.wrong, this.icon, this.action});
  final String text;
  final bool wrong;
  final IconData? icon;
  final NoticeAction? action;
  @override
  State<_Notice> createState() => _NoticeState();
}

class _NoticeState extends State<_Notice> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final _Notice(:text, :wrong, :icon, :action) = widget;
    final look = context.look;
    return Glass(
      strong: true,
      radius: BorderRadius.circular(18),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 4, action == null ? 14 : 4, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Icon(
                icon ??
                    (wrong ? Icons.error_outline_rounded : Icons.check_rounded),
                size: 22,
                color: wrong ? look.danger : look.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: look.text,
                  ),
                ),
              ),
              if (action case (:final label, :final onTap))
                TextButton(
                  onPressed: () {
                    if (_done) return;
                    _done = true;
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    onTap();
                  },
                  child: Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

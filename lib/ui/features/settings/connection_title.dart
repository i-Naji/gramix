import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/settings/proxy_page.dart';

/// The title of a tab, or the state of the connection.
class ConnectionTitle extends ConsumerStatefulWidget {
  const ConnectionTitle(this.title, {super.key});
  final Widget title;

  @override
  ConsumerState<ConnectionTitle> createState() => _ConnectionTitleState();
}

class _ConnectionTitleState extends ConsumerState<ConnectionTitle> {
  /// Most interruptions are shorter than this.
  static const _patience = Duration(milliseconds: 400);
  Timer? _wait;
  String? _shown;

  @override
  void initState() {
    super.initState();
    _shown = ref.read(sessionProvider).trouble;
    ref.listenManual(sessionProvider.select((s) => s.trouble), (_, now) {
      if (now == null) {
        _wait?.cancel();
        _wait = null;
      }
      if (now == null || _shown != null) {
        setState(() => _shown = now);
      } else {
        _wait ??= Timer(_patience, () {
          _wait = null;
          setState(() => _shown = ref.read(sessionProvider).trouble);
        });
      }
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final time = still ? Duration.zero : const Duration(milliseconds: 220);
    final shown = _shown;
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        AnimatedSlide(
          offset: Offset(0, shown == null ? 0 : .4),
          duration: time,
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: shown == null ? 1 : 0,
            duration: time,
            child: widget.title,
          ),
        ),
        AnimatedSwitcher(
          duration: time,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (now, before) => Stack(
            alignment: Alignment.centerLeft,
            children: [
              for (final word in before)
                IgnorePointer(key: word.key, child: word),
              ?now,
            ],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, -.4),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: shown == null ? const SizedBox.shrink() : _Trouble(shown),
        ),
      ],
    );
  }
}

class _Trouble extends StatelessWidget {
  const _Trouble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    // Without a network another proxy doesn't help.
    final waits = text == SessionState.noNetwork;
    final busy = !waits && text != SessionState.notConnected;
    return Semantics(
      liveRegion: true,
      button: !waits,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: waits
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ProxyPage()),
              ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                if (busy)
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      strokeCap: StrokeCap.round,
                      color: look.accent,
                    ),
                  )
                else
                  Icon(
                    waits ? Icons.wifi_off_rounded : Icons.cloud_off_rounded,
                    size: 22,
                    color: look.muted,
                  ),
                const SizedBox(width: 10),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 21,
                    height: 1.3,
                    letterSpacing: spacing(21),
                    fontWeight: firm,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

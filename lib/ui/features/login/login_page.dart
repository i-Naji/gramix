import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/features/login/login_art.dart';
import 'package:gramix/ui/features/login/login_parts.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, required this.onPreview});
  final VoidCallback onPreview;
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  /// The user went back from a step that Telegram still waits for.
  bool _away = false;

  /// Another request ended that step.
  bool _over = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  /// Telegram waits for an answer to something we asked for here.
  bool _waits(SessionState now) =>
      now.connected &&
      !_over &&
      !const {
        '',
        'authorizationStateWaitPhoneNumber',
        'authorizationStateLoggingOut',
        'authorizationStateClosing',
        'authorizationStateClosed',
      }.contains(now.step);

  void _back() {
    final now = ref.read(sessionProvider);
    if (!_waits(now)) {
      FocusScope.of(context).unfocus();
    } else if (_away) {
      setState(() => _away = false);
    } else if (!now.busy) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    // A new code for the same step counts too.
    ref.listen(sessionProvider.select((s) => s.authorization), (was, now) {
      setState(() => _away = _over = false);
      final open = ModalRoute.of(context)?.isCurrent ?? true;
      final next = _waits(ref.read(sessionProvider));
      if (open && next && was?['@type'] != now['@type']) {
        FocusScope.of(context).focusedChild?.unfocus();
      }
    });
    final now = ref.watch(sessionProvider);
    final step = _waits(now) && !_away;
    final first = !step;
    return PopScope(
      canPop: first,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        body: LoginSky(
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (first)
                        IconButton(
                          tooltip: 'Try the player offline',
                          onPressed: widget.onPreview,
                          icon: const Icon(Icons.headphones_rounded, size: 24),
                        )
                      else
                        IconButton(
                          tooltip: 'Back',
                          onPressed: step && now.busy ? null : _back,
                          icon: const BackButtonIcon(),
                        ),
                      ShieldButton(now, onPressed: () => showProxies(context)),
                    ],
                  ),
                ),
                SizedBox(
                  height: 3,
                  child: now.busy
                      ? const LinearProgressIndicator(minHeight: 3)
                      : null,
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    layoutBuilder: (page, old) =>
                        Stack(fit: StackFit.expand, children: [...old, ?page]),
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

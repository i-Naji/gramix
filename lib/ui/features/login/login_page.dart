import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/features/login/challenge.dart';
import 'package:gramix/ui/features/login/login_art.dart';
import 'package:gramix/ui/features/login/login_parts.dart';
import 'package:gramix/ui/features/login/phone_number.dart';
import 'package:gramix/ui/features/login/phone_page.dart';
import 'package:gramix/ui/features/login/welcome.dart';
import 'package:gramix/ui/features/settings/proxy_list.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, required this.onPreview});
  final VoidCallback onPreview;
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  late final PhoneEntry _entry;

  bool _phone = false;

  /// The user went back from a step that Telegram still waits for.
  bool _away = false;

  /// Another request ended that step.
  bool _over = false;

  /// The QR code was asked for on this page.
  bool _scanning = false;

  bool _sending = false;

  SessionController get _session => ref.read(sessionProvider.notifier);

  @override
  void initState() {
    super.initState();
    final place =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? '';
    _entry = PhoneEntry(countryOf(place) ?? countryOf('IR'));
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  Future<void> _begin({String? number}) async {
    final now = ref.read(sessionProvider);
    if (_session.held && now.proxy == null) {
      if (!await mayGoDirect(context) || !mounted) return;
    }
    setState(() {
      _scanning = number == null;
      _over = _away;
    });
    _sending = number != null;
    final sent = await _session.startSignIn(number: number);
    _sending = false;
    if (sent && mounted) setState(() => _away = _over = false);
  }

  void _edited() {
    if (!_sending) return;
    _sending = false;
    _session.cancel();
  }

  void _changeNumber() {
    final now = ref.read(sessionProvider);
    if (now.busy && now.step == qrStep) return;
    final info = now.authorization['code_info'];
    final sentTo = info is Map ? info['phone_number'] as String? : null;
    if (_entry.number.text.isEmpty && sentTo != null) {
      _entry.take('+${sentTo.replaceAll('+', '')}');
    }
    setState(() {
      _phone = true;
      _away = now.step != qrStep;
      _scanning = false;
    });
    if (now.step == qrStep) _session.stopScanning();
  }

  /// Telegram waits for an answer to something we asked for here.
  bool _waits(SessionState now) =>
      now.connected &&
      !_over &&
      (now.step != qrStep || _scanning) &&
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
      setState(() => _phone = false);
    } else if (_away) {
      setState(() => _away = false);
    } else if (!now.busy || now.step != qrStep) {
      setState(() {
        _phone = false;
        _away = now.step != qrStep;
        _scanning = false;
      });
      if (now.step == qrStep) _session.stopScanning();
    }
  }

  void _openPhone() => setState(() {
    if (_away && _waits(ref.read(sessionProvider))) {
      _away = false;
    } else {
      _phone = true;
    }
  });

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
    final first = !step && !_phone;
    final trouble = LoginTrouble(
      now,
      small: !first,
      onCheck: _session.checkDirect,
      onProxy: () => showProxies(context),
    );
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
                          onPressed: step && now.busy && now.step == qrStep
                              ? null
                              : _back,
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
                    child: first
                        ? Welcome(
                            key: const ValueKey('first'),
                            busy: now.busy && _scanning,
                            trouble: trouble,
                            onPhone: _openPhone,
                            onQr: _begin,
                          )
                        : !step
                        ? PhonePage(
                            key: const ValueKey('phone'),
                            entry: _entry,
                            busy: now.busy,
                            trouble: trouble,
                            blocked:
                                now.proxy == null &&
                                now.direct == Direct.blocked,
                            onSend: (number) => _begin(number: number),
                            onEdit: _edited,
                            onCancel: _session.cancel,
                          )
                        : Challenge(
                            key: ValueKey(now.step),
                            data: now.authorization,
                            busy: now.busy,
                            issue: now.issue,
                            send: _session.send,
                            onPhone: _changeNumber,
                            onQr: _begin,
                          ),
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

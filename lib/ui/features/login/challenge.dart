import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/features/login/code_boxes.dart';
import 'package:gramix/ui/features/login/login_parts.dart';
import 'package:gramix/ui/features/login/phone_number.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// What Telegram asks after the number: a code, a password or more.
class Challenge extends StatefulWidget {
  const Challenge({
    super.key,
    required this.data,
    required this.busy,
    required this.issue,
    required this.send,
    required this.onPhone,
    required this.onQr,
  });
  final Json data;
  final bool busy;
  final String? issue;
  final Future<bool> Function(Json) send;
  final VoidCallback onPhone, onQr;
  @override
  State<Challenge> createState() => _ChallengeState();
}

class _ChallengeState extends State<Challenge> {
  final answer = TextEditingController(),
      replacement = TextEditingController(),
      confirm = TextEditingController();
  Timer? timer, _reset;
  bool _resetDue = false;

  /// When each step came, also when the page is opened again.
  static final _since = Expando<DateTime>();
  int remaining = 0;
  bool show = false;

  late bool recover = _recoveryMail.isNotEmpty;
  String get _recoveryMail =>
      widget.data['recovery_email_address_pattern'] as String? ?? '';
  String? invalid;
  String get step => widget.data['@type'] as String;
  Json get info => widget.data['code_info'] as Json? ?? {};
  Json get delivery => info['type'] as Json? ?? {};
  @override
  void initState() {
    super.initState();
    resetTimeout();
  }

  @override
  void didUpdateWidget(Challenge old) {
    super.didUpdateWidget(old);
    if (widget.data != old.data) {
      final late = old.data['recovery_email_address_pattern'] as String? ?? '';
      if (late.isEmpty && _recoveryMail.isNotEmpty && !recover) {
        recover = true;
        answer.clear();
      }
      resetTimeout();
    }
    if (widget.issue != old.issue) invalid = null;
    if (widget.data != old.data) _wrong = false;
  }

  void resetTimeout() {
    timer?.cancel();
    _reset?.cancel();
    _resetDue = false;
    final since = _since[widget.data] ??= DateTime.now();
    final gone = DateTime.now().difference(since);
    // Telegram doesn't tell when this time is over.
    final reset = widget.data['email_address_reset_state'] as Json?;
    if (reset?['reset_in'] case final int seconds) {
      _reset = Timer(
        Duration(seconds: seconds) - gone,
        () => setState(() => _resetDue = true),
      );
    }
    remaining = (info['timeout'] as int? ?? 0) - gone.inSeconds;
    if (remaining <= 0) return;
    final seconds = remaining;
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => remaining = math.max(0, seconds - timer.tick));
      if (remaining == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    _reset?.cancel();
    for (final c in [answer, replacement, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The digits of the code, or 0 when it isn't known.
  int get _digits {
    if (recover || !step.endsWith('Code')) return 0;
    final length = delivery['length'] ?? info['length'];
    return length is int && length >= 3 && length <= 8 ? length : 0;
  }

  bool _wrong = false;

  (String, String) get _where => switch (delivery['@type']) {
    'authenticationCodeTypeTelegramMessage' => (
      'Check Telegram',
      'Open the Telegram app on your other device to find your login code.',
    ),
    'authenticationCodeTypeCall' => (
      'Answer the call',
      'A call to your number tells you the code.',
    ),
    'authenticationCodeTypeMissedCall' => (
      'Check your calls',
      'Enter the last ${delivery["length"]} digits of the number that called you.',
    ),
    'authenticationCodeTypeSmsWord' => (
      'Check your messages',
      'Enter the word from the text message.',
    ),
    'authenticationCodeTypeSmsPhrase' => (
      'Check your messages',
      'Enter the phrase from the text message.',
    ),
    'authenticationCodeTypeFragment' => (
      'Check Fragment',
      'You find your login code on fragment.com.',
    ),
    _ => ('Check your messages', 'We sent the code as a text message.'),
  };

  Future<void> submit() async {
    if (widget.busy) return;
    final value = answer.text;
    if (value.isEmpty ||
        (step != 'authorizationStateWaitPassword' && value.trim().isEmpty)) {
      setState(() => invalid = 'Fill in the field to continue.');
      return;
    }
    setState(() => invalid = null);
    if (recover) {
      if (replacement.text.trim().isEmpty || replacement.text != confirm.text) {
        setState(() => invalid = 'Enter the same new password twice.');
        return;
      }
      widget.send({
        '@type': 'recoverAuthenticationPassword',
        'recovery_code': latinDigits(value.trim()),
        'new_password': replacement.text,
        'new_hint': '',
      });
    } else {
      final code = step.endsWith('Code') ? latinDigits(value) : value;
      final right = await widget.send(loginRequest(step, code));
      if (right || !mounted || _digits == 0) return;
      setState(() => _wrong = true);
      answer.selection = TextSelection(
        baseOffset: 0,
        extentOffset: answer.text.length,
      );
    }
  }

  /// Telegram can go back to a text message.
  Widget? _lostMail() {
    final reset = widget.data['email_address_reset_state'] as Json?;
    if (reset == null) return null;
    final wait = switch (reset['@type']) {
      'emailAddressResetStatePending' => reset['reset_in'],
      _ => reset['wait_period'],
    };
    final time = Duration(seconds: _resetDue ? 0 : wait as int? ?? 0);
    if (reset['@type'] == 'emailAddressResetStatePending' &&
        time > Duration.zero) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          'You can log in without this email in ${howLong(time)}.',
          textAlign: TextAlign.center,
          style: smallText(context),
        ),
      );
    }
    return Column(
      children: [
        LoginLink(
          'I can\'t open this email',
          onPressed: widget.busy
              ? null
              : () => widget.send({'@type': 'resetAuthenticationEmailAddress'}),
        ),
        if (time > Duration.zero)
          Text(
            'Telegram needs ${howLong(time)} for that.',
            textAlign: TextAlign.center,
            style: smallText(context),
          ),
      ],
    );
  }

  /// Blocks typing while Telegram answers.
  late final _whenFree = TextInputFormatter.withFunction(
    (old, now) => widget.busy ? old : now,
  );

  @override
  Widget build(BuildContext context) {
    final wrong = invalid ?? widget.issue;
    final error = wrong == null ? null : LoginError(wrong);
    final mail = step == 'authorizationStateWaitEmailAddress';
    final password = step == 'authorizationStateWaitPassword';
    final qr = step == 'authorizationStateWaitOtherDeviceConfirmation';
    final emailCode = step == 'authorizationStateWaitEmailCode';
    final phoneCode = step == 'authorizationStateWaitCode';
    final unsupported = !qr && !phoneCode && !password && !mail && !emailCode;
    final isWord = {
      'authenticationCodeTypeSmsWord',
      'authenticationCodeTypeSmsPhrase',
    }.contains(delivery['@type']);
    final hasRecovery = widget.data['has_recovery_email_address'] == true;
    final hint = widget.data['password_hint'] as String? ?? '';
    final title = switch (step) {
      'authorizationStateWaitOtherDeviceConfirmation' => 'Log in with QR code',
      'authorizationStateWaitCode' => _where.$1,
      'authorizationStateWaitPassword' =>
        recover ? 'Reset your password' : 'Two-step verification',
      'authorizationStateWaitEmailAddress' => 'Your email',
      'authorizationStateWaitEmailCode' => 'Check your email',
      'authorizationStateWaitRegistration' => 'Account not found',
      'authorizationStateWaitPremiumPurchase' =>
        'Verification payment required',
      _ => 'Sign-in unavailable',
    };
    final detail = switch (step) {
      'authorizationStateWaitOtherDeviceConfirmation' =>
        'On your other device, open Telegram and go to Settings → Devices → Link Desktop Device. Scan this code to sign in to Gramix.',
      'authorizationStateWaitCode' => _where.$2,
      'authorizationStateWaitPassword' =>
        recover
            ? 'Enter the code sent to ${_recoveryMail.isEmpty ? 'your email' : _recoveryMail} and choose a new Telegram password. This changes your password on all devices.'
            : hint.isEmpty
            ? 'Enter your Telegram password.'
            : 'Your password hint is “$hint”.',
      'authorizationStateWaitEmailAddress' =>
        'Telegram needs an email address to send your login code.',
      'authorizationStateWaitEmailCode' =>
        'Enter the code sent to ${info["email_address_pattern"] ?? "your email"}.',
      'authorizationStateWaitRegistration' =>
        'Gramix works with existing Telegram accounts. Check your number or register in Telegram first.',
      'authorizationStateWaitPremiumPurchase' =>
        'This build cannot take payments. Try QR login from a signed-in device.',
      _ =>
        'Telegram requested a step this build cannot complete. Try another sign-in method.',
    };
    final token = widget.data['link'] as String? ?? '';
    final validQr =
        token.startsWith('tg://login?') &&
        (Uri.tryParse(token)?.queryParameters['token']?.isNotEmpty ?? false);
    final resend = emailCode || (phoneCode && info['next_type'] != null);
    final codeInput = phoneCode || emailCode || recover;
    final digits = _digits;
    final name = mail
        ? 'Email address'
        : recover
        ? 'Recovery code'
        : password
        ? 'Password'
        : isWord
        ? 'Word or phrase'
        : 'Login code';
    final phone = phoneCode ? spaced('${info['phone_number'] ?? ''}') : '';
    return LoginStep(
      icon: qr && validQr
          ? null
          : password
          ? Icons.lock_rounded
          : qr
          ? Icons.qr_code_rounded
          : unsupported
          ? Icons.info_outline_rounded
          : mail || emailCode
          ? Icons.mail_rounded
          : Icons.chat_rounded,
      title: title,
      detail: qr && !validQr
          ? 'Code unavailable. Go back and try QR login again.'
          : detail,
      children: [
        if (qr && validQr) ...[
          Center(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: QrImageView(
                data: token,
                size: 210,
                padding: const EdgeInsets.all(8),
                semanticsLabel: 'Telegram sign-in QR code',
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (phone.isNotEmpty) ...[
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                phone,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.3,
                  letterSpacing: 0,
                  fontWeight: FontWeight.w600,
                ),
              ),
              LoginLink('Edit', onPressed: widget.onPhone),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (qr && validQr)
          Text(
            'The code refreshes automatically. Keep it private.',
            style: smallText(context),
            textAlign: TextAlign.center,
          ),
        if (!qr && !unsupported) ...[
          if (digits > 0)
            CodeBoxes(
              controller: answer,
              length: digits,
              wrong: _wrong,
              busy: widget.busy,
              onChanged: (code) {
                setState(() => _wrong = false);
                if (code.length == digits) submit();
              },
            )
          else
            Semantics(
              label: name,
              child: TextField(
                controller: answer,
                // A disabled field would close the keyboard.
                inputFormatters: [_whenFree],
                onEditingComplete: recover ? null : () {},
                style: fieldText,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                obscureText: password && !recover && !show,
                keyboardType: mail
                    ? TextInputType.emailAddress
                    : codeInput && !isWord
                    ? TextInputType.number
                    : TextInputType.text,
                autofillHints: codeInput
                    ? const [AutofillHints.oneTimeCode]
                    : null,
                textInputAction: recover
                    ? TextInputAction.next
                    : TextInputAction.done,
                onSubmitted: recover ? null : (_) => submit(),
                decoration: fieldLook(context, hint: name).copyWith(
                  suffixIcon: password && !recover
                      ? IconButton(
                          tooltip: show ? 'Hide password' : 'Show password',
                          icon: Icon(
                            show ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () => setState(() => show = !show),
                        )
                      : null,
                ),
              ),
            ),
          if (recover) ...[
            const SizedBox(height: 8),
            Semantics(
              label: 'New password',
              child: TextField(
                controller: replacement,
                inputFormatters: [_whenFree],
                style: fieldText,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                decoration: fieldLook(context, hint: 'New password'),
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              label: 'Confirm new password',
              child: TextField(
                controller: confirm,
                inputFormatters: [_whenFree],
                style: fieldText,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: fieldLook(context, hint: 'Confirm new password'),
                onSubmitted: (_) => submit(),
              ),
            ),
          ],
          ?error,
          const SizedBox(height: 16),
          // A full code is sent by itself.
          if (digits == 0 || _wrong)
            LoginButton(
              digits > 0
                  ? 'Try again'
                  : recover
                  ? 'Change password and sign in'
                  : 'Continue',
              onPressed: widget.busy ? null : submit,
            ),
          if (resend && remaining > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(
                        value: remaining / (info['timeout'] as int),
                        strokeWidth: 2.4,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Resend code in ${clock(remaining)}',
                      style: smallText(context),
                    ),
                  ),
                ],
              ),
            )
          else if (resend)
            LoginLink(
              'Resend code',
              onPressed: widget.busy
                  ? null
                  : () async {
                      final sent = await widget.send({
                        '@type': 'resendAuthenticationCode',
                      });
                      if (sent && mounted) answer.clear();
                    },
            ),
          if (emailCode) ?_lostMail(),
          if (password &&
              hasRecovery &&
              widget.data['has_passport_data'] != true)
            LoginLink(
              recover ? 'Use password instead' : 'Send a recovery code',
              onPressed: widget.busy
                  ? null
                  : () async {
                      final on = !recover;
                      if (on) {
                        final sent = await widget.send({
                          '@type': 'requestAuthenticationPasswordRecovery',
                        });
                        if (!sent) return;
                      }
                      if (!mounted) return;
                      setState(() {
                        recover = on;
                        invalid = null;
                        answer.clear();
                        replacement.clear();
                        confirm.clear();
                        show = false;
                      });
                    },
            ),
          if (password &&
              !recover &&
              (!hasRecovery || widget.data['has_passport_data'] == true))
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Forgot your password? Use Telegram on a signed-in device to manage two-step verification.',
                style: smallText(context),
              ),
            ),
        ],
        if (qr || unsupported) ?error,
        const SizedBox(height: 4),
        if (phone.isEmpty)
          LoginLink(
            qr ? 'Log in by phone' : 'Change phone number',
            onPressed: widget.busy && qr ? null : widget.onPhone,
          ),
        if (!qr && !password)
          LoginLink(
            'Log in with QR code',
            icon: Icons.qr_code_rounded,
            onPressed: widget.busy ? null : widget.onQr,
          ),
      ],
    );
  }
}

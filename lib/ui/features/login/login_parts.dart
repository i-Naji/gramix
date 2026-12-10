import 'package:flutter/material.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/login/login_art.dart';
import 'package:gramix/ui/features/settings/proxy_list.dart';

/// Sizes of the login pages, from the window without the keyboard.
class LoginSizes {
  LoginSizes._(double height, double width, double textSize)
    : large = textSize > 13,
      art = height >= 780
          ? 88
          : height >= 700
          ? 72
          : height >= 600
          ? 48
          : 0,
      roomy = height >= 700,
      loose =
          textSize > 13 ||
          // Larger text needs a higher screen.
          height < 640 + 50 * (textSize - 10) ||
          (height < 700 && width < 360),
      side = width < 360 ? 16 : 24;

  factory LoginSizes.of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return LoginSizes._(
      size.height,
      size.width,
      MediaQuery.textScalerOf(context).scale(10),
    );
  }

  final double art;

  final double side;

  /// There is room for everything, also with a keyboard.
  final bool roomy;

  final bool large;

  /// The picture and the title scroll with the rest.
  final bool loose;

  double get button => roomy ? 56 : 52;

  double get gap => roomy ? 24 : 12;

  double get inField => roomy ? 16 : 12;
}

TextStyle bodyText(BuildContext context) =>
    TextStyle(fontSize: 17, height: 1.4, color: context.look.muted);

TextStyle smallText(BuildContext context) =>
    TextStyle(fontSize: 15, height: 1.4, color: context.look.muted);

const fieldText = TextStyle(
  fontSize: 22,
  height: 1.25,
  letterSpacing: 0,
  fontWeight: FontWeight.w500,
);

final edge = BorderSide(color: Colors.white.withValues(alpha: .12));

/// The style of the input fields.
InputDecoration fieldLook(BuildContext context, {String? hint}) {
  final look = context.look;
  final box = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: edge,
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 17, color: look.muted),
    fillColor: look.panel,
    contentPadding: EdgeInsets.symmetric(
      horizontal: 16,
      vertical: LoginSizes.of(context).inField,
    ),
    enabledBorder: box,
    disabledBorder: box,
    focusedBorder: box.copyWith(
      borderSide: BorderSide(color: look.accent, width: 1.6),
    ),
  );
}

class LoginButton extends StatelessWidget {
  const LoginButton(
    this.text, {
    super.key,
    this.icon,
    this.waits = false,
    required this.onPressed,
  });
  final String text;
  final IconData? icon;

  final bool waits;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: context.look.accent,
      foregroundColor: context.look.paper,
      minimumSize: Size(0, LoginSizes.of(context).button),
      shape: const StadiumBorder(),
      textStyle: buttonText(17),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (waits) ...[
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: context.look.paper,
            ),
          ),
          const SizedBox(width: 10),
        ],
        if (icon != null) ...[Icon(icon, size: 22), const SizedBox(width: 8)],
        Flexible(child: Text(text, textAlign: TextAlign.center)),
      ],
    ),
  );
}

class LoginLink extends StatelessWidget {
  const LoginLink(
    this.text, {
    super.key,
    this.icon,
    this.color,
    required this.onPressed,
  });
  final String text;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: color,
      minimumSize: const Size(48, 48),
      textStyle: buttonText(16),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 8)],
        Flexible(child: Text(text, textAlign: TextAlign.center)),
      ],
    ),
  );
}

class LoginError extends StatelessWidget {
  const LoginError(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        message,
        style: smallText(
          context,
        ).copyWith(color: context.look.danger, fontWeight: FontWeight.w500),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

/// A step of the login. Only the part to fill in scrolls.
class LoginStep extends StatelessWidget {
  const LoginStep({
    super.key,
    this.icon,
    required this.title,
    this.detail,
    this.plain = false,
    required this.children,
  });
  final IconData? icon;
  final String title;
  final String? detail;

  /// Small phones leave out [detail].
  final bool plain;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final sizes = LoginSizes.of(context);
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (icon != null && sizes.art > 0) ...[
          SizedBox(height: sizes.art, child: StepArt(icon!)),
          SizedBox(height: sizes.roomy ? 12 : 8),
        ],
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -.5,
            ),
          ),
        ),
        if (detail != null && (sizes.roomy || !plain)) ...[
          const SizedBox(height: 8),
          Text(detail!, textAlign: TextAlign.center, style: bodyText(context)),
        ],
        SizedBox(height: sizes.gap),
      ],
    );
    final loose = sizes.loose;
    Widget middle(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: child,
      ),
    );
    final side = EdgeInsets.symmetric(horizontal: sizes.side);
    return Column(
      children: [
        if (!loose) Padding(padding: side, child: middle(head)),
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: side.copyWith(
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
            ),
            child: middle(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [if (loose) head, ...children],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The reason why the login can't go on.
class LoginTrouble extends StatelessWidget {
  const LoginTrouble(
    this.now, {
    super.key,
    this.small = false,
    required this.onCheck,
    required this.onProxy,
  });
  final SessionState now;

  final bool small;
  final VoidCallback onCheck, onProxy;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    if (now.proxy != null || now.direct != Direct.blocked) {
      if (now.issue == null) return const SizedBox.shrink();
      return Column(
        children: [
          LoginError(now.issue!),
          if (now.proxy != null && !now.connected)
            LoginLink('Proxy settings', onPressed: onProxy),
        ],
      );
    }
    const title = Text(
      'Telegram can\'t be reached',
      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, height: 1.3),
    );
    final proxy = LoginLink('Use a proxy', onPressed: onProxy);
    final small = this.small && !LoginSizes.of(context).large;
    return Container(
      margin: EdgeInsets.only(top: small ? 8 : 12),
      padding: small
          ? const EdgeInsetsDirectional.only(start: 16, end: 4)
          : const EdgeInsets.fromLTRB(16, 14, 8, 4),
      decoration: BoxDecoration(
        color: look.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: look.danger.withValues(alpha: .5)),
      ),
      child: small
          ? Row(
              children: [
                Expanded(child: Semantics(liveRegion: true, child: title)),
                proxy,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 4),
                      Text(
                        'Check your internet. If Telegram is blocked where you are, use a proxy.',
                        style: smallText(context),
                      ),
                    ],
                  ),
                ),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: [
                    LoginLink(
                      'Try again',
                      onPressed: now.busy ? null : onCheck,
                    ),
                    proxy,
                  ],
                ),
              ],
            ),
    );
  }
}

/// Opens the proxies.
class ShieldButton extends StatelessWidget {
  const ShieldButton(this.now, {super.key, required this.onPressed});
  final SessionState now;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final (color, words) = now.proxy == null
        ? now.direct == Direct.blocked
              ? (look.danger, 'Telegram can\'t be reached')
              : (null, 'Off')
        : now.online
        ? (goodColor(context), 'Connected')
        : now.busy || now.connected
        ? (look.muted, 'Connecting')
        : (look.danger, 'Not connected');
    return Semantics(
      value: words,
      child: IconButton(
        tooltip: 'Proxy settings',
        onPressed: onPressed,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(48),
          backgroundColor: Colors.white.withValues(alpha: .07),
          side: const BorderSide(color: Colors.white12),
        ),
        icon: Badge(
          isLabelVisible: color != null,
          backgroundColor: color,
          smallSize: 9,
          child: const Icon(Icons.shield_outlined, size: 24),
        ),
      ),
    );
  }
}

Future<void> showProxies(BuildContext context) {
  FocusScope.of(context).unfocus();
  return showSheet<void>(
    context,
    builder: (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text(
                    'Proxy settings',
                    style: TextStyle(
                      fontSize: 22,
                      height: 1.25,
                      letterSpacing: -.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const ProxyList(),
          const EndRoom(),
        ],
      ),
    ),
  );
}

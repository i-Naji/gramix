import 'package:flutter/material.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/logo.dart';
import 'package:gramix/ui/features/login/login_art.dart';
import 'package:gramix/ui/features/login/login_parts.dart';

class Welcome extends StatelessWidget {
  const Welcome({
    super.key,
    required this.busy,
    required this.trouble,
    required this.onPhone,
    required this.onQr,
  });
  final bool busy;
  final Widget trouble;
  final VoidCallback onPhone, onQr;

  @override
  Widget build(BuildContext context) {
    final sizes = LoginSizes.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 170),
                      child: const CoversArt(),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      sizes.side,
                      16,
                      sizes.side,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: GramixName(height: 68),
                        ),
                        const Text(
                          'Play the music you\'ve saved\nin your Telegram chats.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 19, height: 1.35),
                        ),
                        trouble,
                        const SizedBox(height: 24),
                        LoginButton(
                          'Continue with phone',
                          icon: Icons.phone_iphone_rounded,
                          onPressed: onPhone,
                        ),
                        const SizedBox(height: 8),
                        LoginLink(
                          'Log in with QR code',
                          icon: Icons.qr_code_rounded,
                          color: context.look.text,
                          onPressed: busy ? null : onQr,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Gramix is an unofficial Telegram client. Signing in gives it access to your account.',
                          textAlign: TextAlign.center,
                          style: smallText(context).copyWith(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

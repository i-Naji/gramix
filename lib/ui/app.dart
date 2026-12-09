import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/login/login_page.dart';

class Gramix extends ConsumerWidget {
  const Gramix({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Gramix',
    debugShowCheckedModeBanner: false,
    theme: gramixTheme(Brightness.light),
    darkTheme: gramixTheme(),
    builder: (context, child) => AnnotatedRegion(
      value: statusBar(Theme.brightnessOf(context)),
      child: fitText(context, child!),
    ),
    home: const Home(),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  bool _waiting = true;

  @override
  void initState() {
    super.initState();
    // Keeps the launch screen until we know if there is an account.
    WidgetsBinding.instance.deferFirstFrame();
  }

  @override
  void dispose() {
    _show();
    super.dispose();
  }

  void _show() {
    if (!_waiting) return;
    _waiting = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  @override
  Widget build(BuildContext context) {
    _show();
    ref.listen(sessionProvider.select((s) => s.stage), (_, now) {
      if (now != SessionStage.ready) return;
      unawaited(ref.read(playbackProvider).stop());
    });
    // The sign-in pages are always dark.
    return Theme(
      data: gramixTheme(),
      child: AnnotatedRegion(
        value: statusBar(Brightness.dark),
        child: LoginPage(
          onPreview: () {
            FocusScope.of(context).unfocus();
          },
        ),
      ),
    );
  }
}

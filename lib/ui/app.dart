import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/login/login_page.dart';
import 'package:gramix/ui/features/preview/preview_page.dart';
import 'package:gramix/ui/features/shell/shell.dart';

class Gramix extends ConsumerWidget {
  const Gramix({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Gramix',
    debugShowCheckedModeBanner: false,
    theme: gramixTheme(Brightness.light),
    darkTheme: gramixTheme(),
    themeMode: ref.watch(themeModeProvider),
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
  bool preview = false;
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
    final (stage, home) = ref.watch(
      sessionProvider.select((s) => (s.stage, s.library != null)),
    );
    if (stage == SessionStage.restoring) return const Opening();
    _show();
    ref.listen(sessionProvider.select((s) => s.stage), (_, now) {
      if (!preview || now != SessionStage.ready) return;
      unawaited(ref.read(playbackProvider).stop());
      setState(() => preview = false);
    });
    // Closes sheets that lie on top of this page.
    ref.listen(sessionProvider.select((s) => s.library != null), (was, now) {
      if (was == true && !now) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    if (preview) {
      return PreviewPage(onClose: () => setState(() => preview = false));
    }
    if (home || stage == SessionStage.ready) return const Shell();
    // The sign-in pages are always dark.
    return Theme(
      data: gramixTheme(),
      child: AnnotatedRegion(
        value: statusBar(Brightness.dark),
        child: LoginPage(
          onPreview: () {
            FocusScope.of(context).unfocus();
            setState(() => preview = true);
          },
        ),
      ),
    );
  }
}

/// Shown when the library takes long to open, as after an update.
class Opening extends StatefulWidget {
  const Opening({super.key});
  @override
  State<Opening> createState() => _OpeningState();
}

class _OpeningState extends State<Opening> {
  bool _long = false;
  late final _timer = Timer(
    const Duration(milliseconds: 1500),
    () => setState(() => _long = true),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: !_long
        ? null
        : Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 22),
                  Text(
                    'Getting your songs ready',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: heavy),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'After an update this can take up to a minute.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.look.muted, fontSize: 15),
                  ),
                ],
              ),
            ),
          ),
  );
}

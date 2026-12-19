import 'package:flutter/material.dart';
import 'package:gramix/playback/sleep_timer.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';

Future<void> askSleep(BuildContext context, SleepTimer timer) async {
  final minutes = await showSheet<int>(
    context,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Heading('Stop the music in'),
            for (final m in const [15, 30, 45, 60, 90])
              ListTile(
                title: Text('$m minutes'),
                onTap: () => Navigator.pop(context, m),
              ),
            if (timer.value != null)
              ListTile(
                title: const Text('Turn the timer off'),
                textColor: context.look.accent,
                onTap: () => Navigator.pop(context, 0),
              ),
          ],
        ),
      ),
    ),
  );
  if (minutes == null) return;
  minutes == 0 ? timer.cancel() : timer.start(Duration(minutes: minutes));
}

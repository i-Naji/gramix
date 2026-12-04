import 'dart:async';

import 'package:drift/drift.dart';

Future<void> testExecutable(FutureOr<void> Function() run) async {
  // Every test opens its own database in memory.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  await run();
}

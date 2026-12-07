import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

final foldersProvider =
    Provider<Future<({String data, String cache})> Function()>(
      (_) =>
          () async => (
            data: (await getApplicationSupportDirectory()).path,
            cache: (await getApplicationCacheDirectory()).path,
          ),
    );

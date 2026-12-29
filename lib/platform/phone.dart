import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gramix/data/telegram/links.dart';

const _phone = MethodChannel('sh.naji.gramix/phone');

/// Opens a link in Telegram, or in the browser. False if neither works.
Future<bool> openLink(Uri link) async {
  // Android opens t.me in the browser, so use tg:// first.
  if (defaultTargetPlatform == TargetPlatform.android) {
    final app = appLink(link);
    if (app != null && await _ask('open', '$app')) return true;
  }
  return _ask('open', '$link');
}

Future<bool> pickOutput() => _ask('output');

/// Leaves a folder out of iCloud backups.
Future<bool> keepOutOfBackup(String folder) => _ask('noBackup', folder);

/// The folder for songs that other apps can see, or null.
Future<String?> musicFolder({bool ask = false}) async {
  try {
    return await _phone.invokeMethod<String>('musicFolder', ask);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// Tells the phone about a song that was added there or deleted.
void musicChanged(String path) => _ask('musicChanged', path).ignore();

Future<bool> openMusicFolder(String path) => _ask('openFolder', path);

/// The characters this phone has no font for, as sorted ranges.
Future<List<int>> missingLetters() async {
  try {
    return await _phone
            .invokeListMethod<int>('missingLetters')
            .timeout(const Duration(seconds: 1)) ??
        const [];
  } catch (_) {
    return const [];
  }
}

Future<bool> _ask(String what, [Object? detail]) async {
  try {
    return await _phone.invokeMethod<bool>(what, detail) ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

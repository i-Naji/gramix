import 'package:flutter/services.dart';

const _phone = MethodChannel('sh.naji.gramix/phone');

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

Future<bool> _ask(String what, [Object? detail]) async {
  try {
    return await _phone.invokeMethod<bool>(what, detail) ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

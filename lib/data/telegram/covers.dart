import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// Sharp covers from Telegram. TDLib caches them on disk.
class Covers {
  const Covers(this.call);
  final Invoke call;

  /// Null when the song has no cover or it can't be loaded now.
  Future<Uri?> file(Song song) => download(
    song.coverFrom == null || song.coverFrom == call ? song.coverFileId : null,
  );

  Future<Uri?> download(int? id) async {
    if (id == null) return null;
    try {
      final file = await call({
        '@type': 'downloadFile',
        'file_id': id,
        'priority': 1,
        'offset': 0,
        'limit': 0,
        'synchronous': true,
      });
      final local = file['local'];
      final path = local['path'] as String? ?? '';
      final done = local['is_downloading_completed'] == true;
      return done && path.isNotEmpty ? Uri.file(path) : null;
    } catch (_) {
      return null;
    }
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/tint.dart';
import 'package:gramix/ui/core/look.dart';

/// Loads sharp pictures a few at a time, the last request first.
class Pictures {
  final _found = <String, Uri>{};
  final _missing = <String>{};
  final _jobs = <Future<void> Function()>[];
  int _running = 0;
  static const _most = 3;

  Uri? known(String name) => _found[name];

  /// Null when there is none, or when nobody is [wanting] it any more.
  Future<Uri?> load(
    String name,
    Future<Uri?> Function() find,
    bool Function() wanting,
  ) {
    final known = _found[name];
    if (known != null || _missing.contains(name)) return Future.value(known);
    final result = Completer<Uri?>();
    _jobs.add(() async {
      if (!wanting()) return result.complete();
      Uri? file;
      try {
        file = await find();
        file == null ? _missing.add(name) : _found[name] = file;
      } catch (_) {
        // It is asked for again the next time it is on screen.
      }
      result.complete(file);
    });
    _next();
    return result.future;
  }

  void _next() {
    while (_running < _most && _jobs.isNotEmpty) {
      _running++;
      unawaited(
        _jobs.removeLast()().whenComplete(() {
          _running--;
          _next();
        }),
      );
    }
  }
}

/// A new one whenever we come online, to retry missing pictures.
final picturesProvider = Provider<Pictures>((ref) {
  ref.listen(
    sessionProvider.select((s) => s.stage == SessionStage.ready && s.online),
    (_, online) {
      if (online) ref.invalidateSelf();
    },
  );
  return Pictures();
});

class SongArt extends StatelessWidget {
  const SongArt(
    this.song, {
    super.key,
    this.file,
    this.size = 46,
    this.radius = 5,
  });
  final Song song;

  final Uri? file;
  final double size, radius;

  @override
  Widget build(BuildContext context) => _Picture(
    name: song.uniqueId.isEmpty ? song.key : song.uniqueId,
    file: file,
    tiny: song.tinyCover,
    find: (session) => session.cover(song),
    icon: Icons.music_note_rounded,
    size: size,
    radius: radius,
  );
}

/// The photo of a chat. Round, unless a [radius] is given.
class ChatArt extends StatelessWidget {
  const ChatArt(this.chat, {super.key, this.size = 46, double? radius})
    : radius = radius ?? size / 2;
  final Chat chat;
  final double size, radius;

  @override
  Widget build(BuildContext context) => chat.kind == ChatKind.saved
      ? IconArt(
          Icons.bookmark_rounded,
          context.look.fill,
          size: size,
          radius: radius,
        )
      : _Picture(
          name: 'chat ${chat.id}',
          tiny: chat.photo,
          find: (session) =>
              session.client?.chatPhoto(chat.id) ?? Future.value(),
          letter: drawable(chat.title).characters.firstOrNull,
          always: true,
          size: size,
          radius: radius,
        );
}

/// A coloured square with an icon, for our own lists.
class IconArt extends StatelessWidget {
  const IconArt(
    this.icon,
    this.color, {
    super.key,
    this.size = 46,
    this.radius = 8,
  });
  final IconData icon;
  final Color color;
  final double size, radius;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, color: Colors.white, size: size * .48),
    ),
  );
}

class _Picture extends ConsumerStatefulWidget {
  const _Picture({
    required this.name,
    this.file,
    required this.tiny,
    required this.find,
    this.icon,
    this.letter,
    this.always = false,
    required this.size,
    required this.radius,
  });
  final String name;
  final Uri? file;
  final Uint8List? tiny;
  final Future<Uri?> Function(SessionController) find;
  final IconData? icon;
  final String? letter;

  /// Look for a sharp one even without a [tiny] one.
  final bool always;
  final double size, radius;
  @override
  ConsumerState<_Picture> createState() => _PictureState();
}

class _PictureState extends ConsumerState<_Picture> {
  Uri? _file;

  /// Kept while the picture is the same, or it would be decoded again.
  late Uint8List? _tiny = widget.tiny;
  Timer? _soon;
  Pictures? _asked;

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Picture old) {
    super.didUpdateWidget(old);
    if (!listEquals(_tiny, widget.tiny)) _tiny = widget.tiny;
    if (old.name != widget.name) {
      _soon?.cancel();
      _soon = null;
      _file = null;
    }
  }

  void _load(Pictures pictures) {
    final name = widget.name;
    if (_asked != pictures) {
      _asked = pictures;
      _soon?.cancel();
      _soon = null;
    }
    // Not for rows that scroll by.
    _soon ??= Timer(const Duration(milliseconds: 250), () async {
      if (!mounted) return;
      final session = ref.read(sessionProvider.notifier);
      final file = await pictures.load(
        name,
        () => widget.find(session),
        () => mounted && widget.name == name,
      );
      if (file == null || !mounted || widget.name != name) return;
      setState(() => _file = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pictures = ref.watch(picturesProvider);
    final online = ref.watch(
      sessionProvider.select((s) => s.stage == SessionStage.ready),
    );
    final file = widget.file ?? _file ?? pictures.known(widget.name);
    // A song without a tiny cover has no sharp one either.
    if (file == null && online && (widget.tiny != null || widget.always)) {
      _load(pictures);
    }
    final blurry = _tiny == null
        ? _plain()
        : Image.memory(
            _tiny!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => _plain(),
          );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox.square(
          dimension: widget.size,
          child: file == null
              ? blurry
              : Image.file(
                  File.fromUri(file),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth:
                      (widget.size * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  frameBuilder: (_, image, frame, now) =>
                      now || frame != null ? image : blurry,
                  errorBuilder: (_, _, _) => blurry,
                ),
        ),
      ),
    );
  }

  Widget _plain() => ColoredBox(
    color: plainTint(widget.name),
    child: Center(
      child: widget.letter == null
          ? Icon(
              widget.icon ?? Icons.group_rounded,
              color: Colors.white70,
              size: widget.size * .46,
            )
          : Text(
              widget.letter!,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: widget.size * .42,
                fontWeight: FontWeight.w700,
              ),
            ),
    ),
  );
}

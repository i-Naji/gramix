import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// The bytes of one song. Offsets are absolute and [read]'s end is exclusive.
abstract interface class SongBytes {
  int get length;
  String get mime;

  /// Returns 1 to `end - start` bytes. Only the [newest] reader may seek.
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  });
  Future<void> cancel();
}

typedef Span = ({int start, int end});

Span? byteRange(String? range, int length) {
  if (length <= 0) return null;
  if (range == null) return (start: 0, end: length);
  final m = RegExp(
    r'^bytes=(\d*)-(\d*)$',
    caseSensitive: false,
  ).firstMatch(range.trim());
  if (m == null) return null;
  if (m[1]!.isEmpty) {
    final suffix = int.tryParse(m[2]!);
    if (suffix == null || suffix <= 0) return null;
    return (start: max(length - suffix, 0), end: length);
  }
  final start = int.tryParse(m[1]!);
  final last = m[2]!.isEmpty ? length - 1 : int.tryParse(m[2]!);
  if (start == null || start >= length || last == null || last < start) {
    return null;
  }
  return (start: start, end: min(last, length - 1) + 1);
}

class _Entry {
  _Entry(this.source, this.onOffset, this.onError);
  final SongBytes source;
  final void Function(int)? onOffset;
  final void Function(Object)? onError;

  /// Requests being answered, oldest first. Old ones can be long dead.
  final open = <Object>[];
  bool failing = false;
  bool removed = false;
}

/// Serves songs to the native players over 127.0.0.1.
class RangeServer {
  RangeServer._(this._http);
  final HttpServer _http;
  final _songs = <String, _Entry>{};
  final _random = Random.secure();
  static const firstChunk = 64 * 1024;
  static const chunk = 256 * 1024;

  /// Per song. Players open a few connections while probing a file.
  static const maxRequests = 6;
  bool _closed = false;

  static Future<RangeServer> open() async {
    final server = RangeServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    server._http.listen(server._serve, onError: (Object _) {});
    return server;
  }

  /// [onError] is called when [source] itself fails.
  Uri add(
    SongBytes source, {
    void Function(int)? onOffset,
    void Function(Object error)? onError,
  }) {
    if (_closed) throw StateError('The server is closed');
    if (source.length < 1) throw ArgumentError('Unknown file size');
    final token = base64Url.encode(
      List.generate(24, (_) => _random.nextInt(256)),
    );
    _songs['/$token'] = _Entry(source, onOffset, onError);
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _http.port,
      path: '/$token',
    );
  }

  Future<void> remove(Uri uri) async {
    final entry = _songs.remove(uri.path);
    if (entry == null) return;
    entry.removed = true;
    await entry.source.cancel();
  }

  /// iOS can take the port away while the app is suspended.
  Future<bool> get alive async {
    if (_closed) return false;
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _http.port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
      return true;
    } on SocketException {
      return false;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final entries = _songs.values.toList();
    _songs.clear();
    for (final entry in entries) {
      entry.removed = true;
    }
    await _http.close(force: true);
    await Future.wait([for (final entry in entries) entry.source.cancel()]);
  }

  Future<void> _serve(HttpRequest request) async {
    final res = request.response;
    var disconnected = false;
    var reading = false;
    unawaited(
      res.done.then<void>(
        (_) {
          disconnected = true;
        },
        onError: (Object _) {
          disconnected = true;
        },
      ),
    );
    res.persistentConnection = false;
    final entry = _songs[request.uri.path];
    try {
      if (entry == null ||
          request.uri.hasQuery ||
          request.headers.host != '127.0.0.1' ||
          request.headers.port != _http.port) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      if (!{'HEAD', 'GET'}.contains(request.method)) {
        res.statusCode = HttpStatus.methodNotAllowed;
        res.headers.set('Allow', 'GET, HEAD');
        return;
      }
      final source = entry.source;
      final length = source.length;
      final range = request.headers['range']?.join(',');
      final span = byteRange(range, length);
      res.headers.set('Accept-Ranges', 'bytes');
      res.headers.set('Cache-Control', 'private, no-store');
      if (span == null) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set('Content-Range', 'bytes */$length');
        res.contentLength = 0;
        return;
      }
      if (range != null) {
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(
          'Content-Range',
          'bytes ${span.start}-${span.end - 1}/$length',
        );
      }
      res.headers.set('Content-Type', source.mime);
      res.contentLength = span.end - span.start;
      if (request.method == 'HEAD') return;
      reading = true;
      if (entry.open.length >= maxRequests) entry.open.removeAt(0);
      entry.open.add(res);
      bool current() =>
          !entry.removed && !disconnected && entry.open.contains(res);
      bool newest() => entry.open.isNotEmpty && entry.open.last == res;
      entry.onOffset?.call(span.start);
      res.bufferOutput = false;
      for (var at = span.start; at < span.end && current();) {
        final size = at == span.start ? firstChunk : chunk;
        final next = min(span.end, at + size);
        final Uint8List data;
        try {
          data = await source.read(at, next, current, newest: newest);
          if (data.isEmpty || data.length > next - at) {
            throw const FileSystemException('Wrong number of bytes');
          }
        } catch (error) {
          if (current()) {
            if (!entry.failing) entry.onError?.call(error);
            entry.failing = true;
          }
          rethrow;
        }
        if (!current()) break;
        entry.failing = false;
        res.add(data);
        await res.flush();
        at += data.length;
      }
    } catch (_) {
      // A seek can close the socket while a block is in flight.
      try {
        res.statusCode = HttpStatus.badGateway;
        res.headers.removeAll('Content-Range');
        res.contentLength = 0;
      } catch (_) {}
    } finally {
      if (reading) entry!.open.remove(res);
      try {
        await res.close();
      } catch (_) {}
    }
  }
}

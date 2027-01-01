import 'dart:async';
import 'dart:io';

/// Starts TDLib's receiver again when it stopped. All clients of an engine
/// share one, as two receivers at once would break TDLib.
class Receiver {
  Receiver({
    required this.on,
    required this.start,
    this.patience = const Duration(seconds: 10),
  });
  final bool Function() on;
  final Future<void> Function() start;

  /// How long to wait for a start. It goes on after that, so there is still
  /// only one.
  final Duration patience;

  Future<void>? _starting;
  Future<void> listen() => on()
      ? Future.value()
      : (_starting ??= start().whenComplete(
          () => _starting = null,
        )).timeout(patience);
}

/// Keeps TDLib listening and connected.
class Upkeep {
  Upkeep({
    required this.receiver,
    required this.connection,
    required this.redial,
    this.note,
    Future<Set<String>> Function()? networks,
    this.every = const Duration(seconds: 5),
    this.patience = const Duration(seconds: 15),
  }) : _networks = networks ?? _addresses;

  final Receiver receiver;
  final String Function() connection;

  /// Drops all connections and makes new ones.
  final Future<void> Function() redial;
  final void Function(String what)? note;
  final Future<Set<String>> Function() _networks;
  final Duration every;

  /// How long it may try to connect before it is told to start over.
  final Duration patience;

  /// The way to Telegram is set. Connecting before that would go around the
  /// proxy.
  bool routed = false;

  static const _limit = Duration(seconds: 10);

  Timer? _timer;
  void start() => _timer ??= Timer.periodic(every, (_) => unawaited(look()));
  void stop() {
    _timer?.cancel();
    _timer = null;
    routed = false;
  }

  bool _looking = false;

  /// The networks when it last connected.
  Set<String>? _last;

  /// When it connected again for another network. An address that comes and
  /// goes must not break off every download.
  final _moves = <DateTime>[];
  static const _mostMoves = 5;
  static const _calm = Duration(minutes: 10);

  /// Since when it is not connected. A stopwatch would stand still while the
  /// phone sleeps.
  DateTime? _since;
  int _tries = 0;

  static const _trying = {
    'connectionStateWaitingForNetwork',
    'connectionStateConnectingToProxy',
    'connectionStateConnecting',
  };

  Future<void> look() async {
    if (_looking) return;
    _looking = true;
    try {
      if (!receiver.on()) {
        await receiver.listen();
        note?.call('the receiver runs again');
      }
      if (!routed) return;
      Set<String>? now;
      try {
        now = await _networks().timeout(_limit);
      } catch (_) {
        // Then only the time tells that it is stuck.
      }
      if (!routed) return;
      final offline = now != null && now.isEmpty;
      if (offline || !_trying.contains(connection())) {
        _since = null;
        _tries = 0;
      } else {
        _since ??= DateTime.now();
      }
      if (offline) {
        _last = now;
        return;
      }
      final moved = _moved(now);
      // Longer each time, as a slow proxy must be able to finish.
      final wait = patience * (1 << _tries);
      final since = _since;
      if (moved || since != null && DateTime.now().difference(since) >= wait) {
        note?.call(
          moved ? 'another network, connects again' : 'stuck, connects again',
        );
        if (now != null) _last = now;
        if (moved) _moves.add(DateTime.now());
        if (since != null) _since = DateTime.now();
        if (!moved && _tries < 3) _tries++;
        await redial().timeout(_limit);
      }
    } catch (_) {
      // The next look tries it again.
    } finally {
      _looking = false;
    }
  }

  bool _moved(Set<String>? now) {
    if (now == null) return false;
    final last = _last ??= now;
    if (last.length == now.length && last.containsAll(now)) return false;
    // Nothing is left of the old connection.
    if (last.intersection(now).isEmpty) return true;
    final old = DateTime.now().subtract(_calm);
    _moves.removeWhere((time) => time.isBefore(old));
    return _moves.length < _mostMoves;
  }

  /// The networks the phone is in. The second half of an IPv6 address changes
  /// all the time.
  static Future<Set<String>> _addresses() async => {
    for (final i in await NetworkInterface.list())
      for (final a in i.addresses)
        '${i.name} ${a.type == InternetAddressType.IPv6 ? a.rawAddress.take(8).join('.') : a.address}',
  };
}

import 'dart:async';
import 'dart:io';

/// Keeps TDLib listening and connected.
class Upkeep {
  Upkeep({
    required this.receiving,
    required this.resume,
    required this.connection,
    required this.redial,
    this.note,
    Future<Set<String>> Function()? networks,
    this.every = const Duration(seconds: 5),
    this.patience = const Duration(seconds: 15),
  }) : _networks = networks ?? _addresses;

  final bool Function() receiving;
  final Future<void> Function() resume;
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

  Future<void>? _resuming;

  /// Receives again if that stopped. Two receivers at once would break TDLib.
  Future<void> listen() => receiving()
      ? Future.value()
      : _resuming ??= resume()
            .then((_) => note?.call('the receiver runs again'))
            .whenComplete(() => _resuming = null);

  bool _looking = false;
  Set<String>? _last;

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
      await listen();
      if (!routed) return;
      final now = await _networks().timeout(_limit);
      if (!routed) return;
      final last = _last;
      _last = now;
      if (now.isEmpty || !_trying.contains(connection())) {
        _since = null;
        _tries = 0;
      } else {
        _since ??= DateTime.now();
      }
      if (now.isEmpty) return;
      final moved =
          last != null && (last.length != now.length || !last.containsAll(now));
      // Longer each time, as a slow proxy must be able to finish.
      final wait = patience * (1 << _tries);
      final since = _since;
      if (moved || since != null && DateTime.now().difference(since) >= wait) {
        note?.call(
          moved ? 'another network, connects again' : 'stuck, connects again',
        );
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

  /// The networks the phone is in. The second half of an IPv6 address changes
  /// all the time.
  static Future<Set<String>> _addresses() async => {
    for (final i in await NetworkInterface.list())
      for (final a in i.addresses)
        '${i.name} ${a.type == InternetAddressType.IPv6 ? a.rawAddress.take(8).join('.') : a.address}',
  };
}

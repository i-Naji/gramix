import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:path_provider/path_provider.dart';

enum SessionStage {
  restoring,
  signedOut,

  /// Signed in, but without a client.
  offline,
  connecting,
  signingIn,
  ready,
}

/// Whether Telegram can be reached without a proxy.
enum Direct { unknown, checking, works, blocked }

class SessionState {
  const SessionState({
    this.stage = SessionStage.restoring,
    this.busy = false,
    this.proxy,
    this.proxies = const [],
    this.authorization = const {},
    this.connection = '',
    this.ping,
    this.issue,
    this.direct = Direct.unknown,
  });
  final SessionStage stage;
  final bool busy;

  final ProxySettings? proxy;

  final List<ProxySettings> proxies;
  final Json authorization;
  final String connection;
  final int? ping;
  final String? issue;
  final Direct direct;

  String get step => authorization['@type'] as String? ?? '';

  SessionState copyWith({
    SessionStage? stage,
    bool? busy,
    ProxySettings? Function()? proxy,
    List<ProxySettings>? proxies,
    Json? authorization,
    String? connection,
    int? Function()? ping,
    String? Function()? issue,
    Direct? direct,
  }) => SessionState(
    stage: stage ?? this.stage,
    busy: busy ?? this.busy,
    proxy: proxy == null ? this.proxy : proxy(),
    proxies: proxies ?? this.proxies,
    authorization: authorization ?? this.authorization,
    connection: connection ?? this.connection,
    ping: ping == null ? this.ping : ping(),
    issue: issue == null ? this.issue : issue(),
    direct: direct ?? this.direct,
  );
}

final credentialsProvider = Provider<({String id, String hash})>(
  (_) => (
    id: const String.fromEnvironment('API_ID'),
    hash: const String.fromEnvironment('API_HASH'),
  ),
);

final foldersProvider =
    Provider<Future<({String data, String cache})> Function()>(
      (_) =>
          () async => (
            data: (await getApplicationSupportDirectory()).path,
            cache: (await getApplicationCacheDirectory()).path,
          ),
    );

final telegramOpenerProvider = Provider<Future<TelegramClient> Function()>(
  (_) => Telegram.open,
);

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

/// A readable text for anything a request can throw.
String describe(Object error) => switch (error) {
  Problem(:final message) => message,
  TimeoutException() => 'Timed out. Check your connection and try again.',
  _ => 'The request failed. Check your connection and try again.',
};

class SessionController extends Notifier<SessionState> {
  /// By default Android deletes everything when it can't read one value.
  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  TelegramClient? _client;

  /// Grows on every disconnect, so a slow connect can tell it was cancelled.
  int _attempt = 0;

  /// Grows with every [run].
  int _run = 0;

  Future<Object?>? _checking;

  Future<void>? _running;

  bool _cancelling = false;
  Future<void>? _connecting;

  late final Future<({String data, String cache})> _folders = ref.read(
    foldersProvider,
  )();

  bool _held = false;

  @override
  SessionState build() {
    ref.onDispose(() {
      final old = _client;
      _client = null;
      old?.changed = null;
      unawaited(old?.close());
    });
    unawaited(_restore());
    return const SessionState(busy: true);
  }

  Future<void> _restore() async {
    ProxySettings? proxy;
    String? issue;
    try {
      proxy = await _savedProxy();
    } on Problem catch (error) {
      issue = error.message;
    }
    final proxies = await _savedProxies(proxy);
    try {
      _held = await _store.read(key: 'held') != null;
    } catch (_) {
      _held = true;
    }
    if (!ref.mounted) return;
    state = SessionState(proxy: proxy, proxies: proxies, issue: issue);
    if (issue != null || _held) return;
    try {
      _halfway = await _store.read(key: 'halfway') != null;
    } catch (_) {}
    if (!ref.mounted) return;
    if (_halfway || proxy != null) return _resume();
    unawaited(checkDirect());
  }

  static const _shut =
      'Your songs could not be opened. This phone may have no space left.';

  /// Whether a sign in still waits for its code or password.
  bool _halfway = false;
  Future<void> _noting = Future.value();

  void _noteStep() {
    final now =
        state.stage == SessionStage.signingIn &&
        !const {
          '',
          'authorizationStateWaitTdlibParameters',
          'authorizationStateWaitPhoneNumber',
        }.contains(state.step);
    if (now == _halfway) return;
    _halfway = now;
    _noting = _noting
        .then(
          (_) => now
              ? _store.write(key: 'halfway', value: '1')
              : _store.delete(key: 'halfway'),
        )
        .then((_) {}, onError: (Object _) {});
  }

  /// Connects a known account in the background.
  Future<void> _resume() async {
    final attempt = _attempt;
    try {
      await _connect();
      if (ref.mounted && state.issue == _shut) {
        state = state.copyWith(issue: () => null);
      }
    } catch (error) {
      if (attempt == _attempt && ref.mounted) {
        state = state.copyWith(issue: () => describe(error));
      }
    }
  }

  /// Runs one request at a time and keeps its error in [SessionState.issue].
  Future<bool> run(
    Future<void> Function() task, {
    bool now = false,
    bool over = false,
  }) async {
    if (over && state.busy) await cancel();
    if (!ref.mounted || state.busy) return false;
    final done = Completer<void>();
    _running = done.future;
    try {
      return await _do(task, now: now);
    } finally {
      done.complete();
    }
  }

  Future<void> cancel() async {
    final running = _running;
    if (running == null || !state.busy) return;
    _cancelling = true;
    try {
      await _letGo();
      await running;
    } finally {
      _cancelling = false;
    }
  }

  Future<bool> _do(Future<void> Function() task, {required bool now}) async {
    final mine = ++_run;
    final attempt = _attempt;
    state = state.copyWith(busy: true, issue: () => null);
    String? issue;
    var dropped = false;
    try {
      if (!now) {
        final failed = await _checking;
        if (!ref.mounted) return false;
        dropped = attempt != _attempt;
        if (!dropped && failed is Unreachable) throw failed;
      }
      if (!dropped) await task();
    } catch (error) {
      issue = error is TimeoutException && state.proxy == null
          ? 'Telegram stopped answering. Try again, or add a proxy.'
          : describe(error);
    }
    if (!ref.mounted || mine != _run) return false;
    if (attempt != _attempt && !state.busy) return false;
    final gone = dropped || _cancelling;
    state = state.copyWith(busy: false, issue: () => gone ? null : issue);
    return !gone && issue == null;
  }

  /// Tries Telegram without a proxy and stays connected if that works.
  Future<void> checkDirect() async {
    if (state.busy ||
        _held ||
        state.proxy != null ||
        _client != null ||
        _checking != null) {
      return;
    }
    state = state.copyWith(direct: Direct.checking, issue: () => null);
    final attempt = _attempt;
    final check = _checking = _connect().then<Object?>(
      (_) => null,
      onError: (Object error) => error,
    );
    await check;
    if (attempt != _attempt || !ref.mounted) return;
    _checking = null;
    // The user sees any other error when they sign in.
    if (state.direct == Direct.checking) {
      state = state.copyWith(direct: Direct.unknown);
    }
  }

  Future<bool> connect() => run(() async {
    await _release();
    await _connect();
  });

  Future<void> _hold() async {
    _held = true;
    await _store.write(key: 'held', value: '1');
  }

  /// Saves the proxy first, or the next launch would go without it.
  Future<void> _release() async {
    if (!_held) return;
    if (state.proxy case final proxy?) {
      await _store.write(key: 'proxy', value: proxy.link);
    }
    await _store.delete(key: 'held');
    _held = false;
  }

  Future<bool> useProxy(ProxySettings proxy) =>
      run(now: true, over: true, () async {
        await Future.wait([_hold(), _letGo()]);
        state = state.copyWith(proxy: () => proxy);
        await _keepProxies([
          ...state.proxies,
          if (!state.proxies.any((p) => p.link == proxy.link)) proxy,
        ]);
        await _release();
        await _connect();
      });

  Future<void> _letGo() async {
    final opening = _client == null ? _connecting : null;
    if (_client != null || opening != null) await _close();
    await opening?.then((_) {}, onError: (Object _) {});
  }

  Future<bool> removeProxy(ProxySettings proxy) async {
    if (state.proxy?.link == proxy.link && !await forgetProxy()) return false;
    try {
      await _keepProxies([
        for (final p in state.proxies)
          if (p.link != proxy.link) p,
      ]);
      return true;
    } catch (error) {
      if (ref.mounted) state = state.copyWith(issue: () => describe(error));
      return false;
    }
  }

  Future<void> _keepProxies(List<ProxySettings> proxies) async {
    state = state.copyWith(proxies: proxies);
    await _store.write(
      key: 'proxies',
      value: jsonEncode([for (final p in proxies) p.link]),
    );
  }

  /// The saved proxies, with the one [inUse] always among them.
  Future<List<ProxySettings>> _savedProxies(ProxySettings? inUse) async {
    final found = <ProxySettings>[];
    try {
      final saved = await _store.read(key: 'proxies');
      if (saved != null) {
        for (final link in jsonDecode(saved) as List) {
          found.add(ProxySettings.parse(link as String));
        }
      }
    } catch (_) {
      // The one in use is saved on its own, so only the others are lost.
    }
    return [
      ...found,
      if (inUse != null && !found.any((p) => p.link == inUse.link)) inUse,
    ];
  }

  /// Stops using the proxy and goes offline. It stays in the list.
  Future<bool> forgetProxy() => run(over: true, () async {
    await Future.wait([_hold(), _letGo()]);
    await _store.delete(key: 'proxy');
    state = state.copyWith(proxy: () => null);
  });

  Future<bool> send(Json request) => run(() async {
    final client = _client;
    if (client == null) throw const Problem('Connect to Telegram first.');
    await client.call(request);
  });

  Future<void> disconnect() async {
    final run = _run;
    try {
      await _close();
    } finally {
      if (ref.mounted && run == _run) {
        state = state.copyWith(busy: false, issue: () => null);
      }
    }
  }

  /// Calls during a connect share it.
  Future<void> _connect() {
    if (_connecting case final running?) return running;
    late final Future<void> mine;
    mine = _open().whenComplete(() {
      if (identical(_connecting, mine)) _connecting = null;
    });
    return _connecting = mine;
  }

  Future<void> _open() async {
    if (_cancelling || _client != null) return;
    final attempt = _attempt;
    bool stale() => attempt != _attempt || !ref.mounted;
    final (:id, :hash) = ref.read(credentialsProvider);
    final apiId = int.tryParse(id);
    if (apiId == null ||
        apiId < 1 ||
        apiId > 2147483647 ||
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(hash)) {
      throw const Problem(
        'This build has no Telegram API ID and hash. The README says how to add them.',
      );
    }
    final proxy = state.proxy ?? await _savedProxy();
    if (stale()) return;
    state = state.copyWith(stage: SessionStage.connecting, ping: () => null);
    TelegramClient? client;
    try {
      final folders = await _folders;
      var key = await _store.read(key: 'key');
      if (key == null) {
        key = newKey();
        await _store.write(key: 'key', value: key);
      }
      if (stale()) return;
      client = await ref.read(telegramOpenerProvider)();
      if (stale()) return await client.close();
      _client = client;
      client.changed = _update;
      final ping = await client.connect(
        apiId: apiId,
        hash: hash,
        key: key,
        directory: folders.data,
        cache: folders.cache,
        proxy: proxy?.parameters,
        wait: true,
      );
      if (stale()) return;
      state = state.copyWith(
        proxy: () => proxy,
        direct: proxy == null ? Direct.works : Direct.unknown,
        stage: _stageOf(client),
        authorization: client.authorization,
        connection: client.connection,
        ping: () => ping,
      );
      _noteStep();
    } catch (error) {
      if (stale()) return;
      _client = null;
      state = state.copyWith(
        stage: SessionStage.signedOut,
        ping: () => null,
        direct: error is Unreachable ? Direct.blocked : null,
      );
      try {
        await client?.close();
      } on TimeoutException {
        // It closes by itself. The first error is the one to show.
      }
      rethrow;
    }
  }

  /// The ping of [proxy] in milliseconds.
  Future<int> ping(ProxySettings? proxy) async {
    final client = _client;
    if (client == null) throw const Problem('Connect to Telegram first.');
    final ping = await client.ping(proxy?.parameters);
    if (client == _client && ref.mounted && proxy?.link == state.proxy?.link) {
      state = state.copyWith(ping: () => ping);
    }
    return ping;
  }

  Future<void> _measure(TelegramClient client) async {
    try {
      final ping = await client.ping(state.proxy?.parameters);
      if (client == _client && ref.mounted) {
        state = state.copyWith(ping: () => ping);
      }
    } catch (_) {
      // The connection state says enough.
    }
  }

  /// An unreadable proxy throws, because going without would show the IP.
  Future<ProxySettings?> _savedProxy() async {
    try {
      final saved = await _store.read(key: 'proxy');
      if (saved == null || saved.isEmpty) return null;
      return ProxySettings.parse(saved);
    } catch (_) {
      throw const Problem('The saved proxy could not be read. Add it again.');
    }
  }

  SessionStage _stageOf(TelegramClient client) =>
      client.state == 'authorizationStateReady'
      ? SessionStage.ready
      : SessionStage.signingIn;

  void _update() {
    final client = _client;
    if (client == null || !ref.mounted) return;
    // Updates during connect only matter once the connection has been checked.
    if (state.stage == SessionStage.connecting) return;
    if (client.state == 'authorizationStateClosed') {
      return;
    }
    final moved = !identical(client.authorization, state.authorization);
    final back =
        client.connection == 'connectionStateReady' &&
        state.connection != client.connection;
    state = state.copyWith(
      stage: _stageOf(client),
      authorization: client.authorization,
      connection: client.connection,
      issue: moved ? () => null : null,
    );
    _noteStep();
    if (back) {
      if (state.ping == null) unawaited(_measure(client));
    }
  }

  /// Closes Telegram.
  Future<void> _close() async {
    _attempt++;
    final client = _client;
    // The app can go away while we wait, and ref with it.
    final audio = ref.read(playbackProvider);
    _client = null;
    _connecting = null;
    client?.changed = null;
    state = SessionState(
      busy: state.busy,
      proxy: state.proxy,
      proxies: state.proxies,
    );
    try {
      await audio.park();
    } finally {
      try {
        await client?.close();
      } on TimeoutException {
        // It closes by itself.
      }
    }
  }
}

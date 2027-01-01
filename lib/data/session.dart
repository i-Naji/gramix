import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gramix/data/library/backup.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/embedded_cover.dart';
import 'package:gramix/data/library/far_list.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart' hide Downloads;
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/event_log.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/platform/phone.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/queue_keeper.dart';
import 'package:gramix/playback/queue_store.dart';
import 'package:gramix/playback/saved_bytes.dart';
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
    this.leaving = false,
    this.proxy,
    this.proxies = const [],
    this.authorization = const {},
    this.connection = '',
    this.ping,
    this.issue,
    this.direct = Direct.unknown,
    this.library,
  });
  final SessionStage stage;
  final bool busy;

  /// A sign out is running.
  final bool leaving;
  final ProxySettings? proxy;

  final List<ProxySettings> proxies;
  final Json authorization;
  final String connection;
  final int? ping;
  final String? issue;
  final Direct direct;

  /// Set while there is an account, connected or not.
  final LibrarySync? library;

  String get step => authorization['@type'] as String? ?? '';
  bool get connected =>
      stage == SessionStage.signingIn || stage == SessionStage.ready;

  bool get online =>
      connected &&
      switch (connection) {
        'connectionStateReady' || 'connectionStateUpdating' => true,
        '' => ping != null,
        _ => false,
      };

  static const _signingOut = 'Signing out…';

  String get status => switch (connection) {
    _ when leaving => _signingOut,
    _ when stage == SessionStage.offline => 'Offline',
    'connectionStateWaitingForNetwork' => 'Offline',
    'connectionStateConnectingToProxy' ||
    'connectionStateConnecting' => 'Connecting…',
    'connectionStateUpdating' => 'Updating…',
    '' when ping == null => 'Connecting…',
    _ => ping == null ? 'Online' : '$ping ms',
  };

  static const noNetwork = 'Waiting for network…';
  static const notConnected = 'Not connected';

  /// The connection state for the title of a tab. Null when all is well.
  String? get trouble => switch (connection) {
    _ when leaving => _signingOut,
    _ when stage == SessionStage.offline => notConnected,
    'connectionStateWaitingForNetwork' => noNetwork,
    'connectionStateConnectingToProxy' => 'Connecting to proxy…',
    'connectionStateConnecting' => 'Connecting…',
    'connectionStateUpdating' => 'Updating…',
    '' when ping == null => 'Connecting…',
    _ => null,
  };

  SessionState copyWith({
    SessionStage? stage,
    bool? busy,
    bool? leaving,
    ProxySettings? Function()? proxy,
    List<ProxySettings>? proxies,
    Json? authorization,
    String? connection,
    int? Function()? ping,
    String? Function()? issue,
    Direct? direct,
    LibrarySync? library,
  }) => SessionState(
    stage: stage ?? this.stage,
    busy: busy ?? this.busy,
    leaving: leaving ?? this.leaving,
    proxy: proxy == null ? this.proxy : proxy(),
    proxies: proxies ?? this.proxies,
    authorization: authorization ?? this.authorization,
    connection: connection ?? this.connection,
    ping: ping == null ? this.ping : ping(),
    issue: issue == null ? this.issue : issue(),
    direct: direct ?? this.direct,
    library: library ?? this.library,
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
  (ref) =>
      () => Telegram.open(log: ref.read(eventLogProvider)),
);

final eventLogProvider = Provider<EventLog>((ref) {
  final folders = ref.read(foldersProvider);
  final log = EventLog(() async => File('${(await folders()).cache}/log.txt'));
  ref.onDispose(log.dispose);
  return log;
});

final libraryOpenerProvider = Provider<Library Function(String folder)>(
  (_) =>
      (folder) => Library(LibraryDb.open(folder)),
);

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

/// Waiting for another device to scan the QR code.
const qrStep = 'authorizationStateWaitOtherDeviceConfirmation';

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
  QueueKeeper? _keeper;
  LibrarySync? _library;

  /// Grows on every disconnect, so a slow connect can tell it was cancelled.
  int _attempt = 0;

  /// Grows with every [run].
  int _run = 0;

  Future<Object?>? _checking;

  Future<void>? _running;

  /// The last [run] that was given up.
  int _given = 0;

  bool _cancelling = false;
  Future<void>? _connecting;

  /// A new account must not start while the old files are being deleted.
  Future<void>? _ending;

  Future<void>? _finishing;

  late final Future<({String data, String cache})> _folders = ref.read(
    foldersProvider,
  )();

  Library? get songs => _library?.library;
  TelegramClient? get client => _client;

  /// The proxy was removed, so nothing connects until the user says how.
  bool get held => _held;
  bool _held = false;

  bool get keepsQueue => _keeper?.watching ?? false;

  @override
  SessionState build() {
    ref.onDispose(() {
      final old = _client;
      _client = null;
      unawaited(_keeper?.end());
      unawaited(_library?.close());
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
    LibrarySync? library;
    var known = false;
    try {
      await _finishLeaving();
      known = await _hasLibrary();
      if (known) library = await _savedLibrary();
    } on Problem catch (error) {
      issue = error.message;
    }
    if (!ref.mounted) return unawaited(library?.close());
    if (library != null) {
      _library = library;
      await _keepQueue();
      if (!ref.mounted) return;
    }
    state = SessionState(
      stage: library == null ? SessionStage.signedOut : SessionStage.offline,
      proxy: proxy,
      proxies: proxies,
      issue: issue ?? (known && library == null ? _shut : null),
      library: library,
    );
    if (issue != null || _held) return;
    try {
      _halfway = !known && await _store.read(key: 'halfway') != null;
    } catch (_) {}
    if (!ref.mounted) return;
    final goesOn = known || _halfway && proxy != null;
    unawaited(goesOn ? _resume() : checkDirect());
  }

  /// There while a sign out runs. Has [_asked] once Telegram was told.
  Future<File> get _leaving async => File('${(await _folders).data}/leaving');
  static const _asked = 'asked';

  bool _wasAsked(File mark) =>
      mark.existsSync() && mark.readAsStringSync() == _asked;

  /// Finishes a sign out that was cut off when the app closed.
  Future<void> _finishLeaving() async {
    final mark = await _leaving;
    if (!mark.existsSync()) return;
    try {
      // Telegram may not know yet, and only the session can tell it.
      await ref.read(eventLogProvider).clear();
      if (_wasAsked(mark)) return await _deleteAccount();
      await _deleteSession();
      await _store.delete(key: 'key');
      await _deleteAccount();
      await mark.delete();
    } catch (_) {
      throw const Problem(
        'The last sign out isn\'t finished. Open Gramix again to go on.',
      );
    }
  }

  /// There is a library from the first sign in until the sign out.
  Future<bool> _hasLibrary() async {
    try {
      return File('${(await _folders).data}/library.sqlite').existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Also true when that can't be told, so that no songs are ever deleted by
  /// mistake.
  Future<bool> _mayHaveLibrary() async {
    try {
      final files = Directory((await _folders).data).listSync();
      return files.any((file) => file.path.endsWith('/library.sqlite'));
    } catch (_) {
      return true;
    }
  }

  // Without the songs there are no settings to sign out from.
  static const _allShut =
      'Your songs and your login could not be opened. Free some space on this phone, then open Gramix again.';

  static const _shut =
      'Your songs could not be opened. This phone may have no space left.';

  /// Null if it can't be opened.
  Future<LibrarySync?> _savedLibrary() async {
    final folder = (await _folders).data;
    for (var tries = 0; tries < 2; tries++) {
      final library = _sync(folder);
      try {
        await library.library.point();
        return library;
      } catch (error) {
        library.library.failed(error);
        if (library.library.damaged.value) return library;
      }
      await library.close().then((_) {}, onError: (Object _) {});
    }
    return null;
  }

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

  /// The client once the account is open. Connects if it has to.
  Future<TelegramClient> _online() async {
    if (_held) {
      throw const NoConnection(
        'Gramix is offline. Connect again in the settings.',
      );
    }
    if (_client == null || state.stage != SessionStage.ready) {
      try {
        await _connect();
      } catch (error) {
        throw NoConnection(describe(error));
      }
    }
    final client = _client;
    if (client == null || state.stage != SessionStage.ready) {
      throw const NoConnection('Connect to Telegram first.');
    }
    if (state.issue != null) state = state.copyWith(issue: () => null);
    return client;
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
    _given = _run;
    if (state.leaving) return;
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
    if (state.leaving) return false;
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

  /// Asks for a login code, or for a QR code when [number] is null.
  Future<bool> startSignIn({String? number}) => run(over: true, () async {
    final mine = _run;
    await _release();
    await _connect();
    if (_cancelling) return;
    if (number != null) await _endScan();
    final client = _client;
    if (_cancelling || mine == _given || client == null) return;
    if (client.state == 'authorizationStateReady') return;
    if (number == null) {
      if (client.state == qrStep) return;
      await client.call({
        '@type': 'requestQrCodeAuthentication',
        'other_user_ids': <int>[],
      });
    } else {
      await client.call(
        loginRequest('authorizationStateWaitPhoneNumber', number),
      );
    }
  });

  /// Telegram takes no number while it waits for a scan, so start again.
  Future<void> _endScan() async {
    if (_client?.state != qrStep) return;
    await _close(logout: true);
    await _connect();
  }

  Future<bool> stopScanning() => run(_endScan);

  Future<void> disconnect({bool forget = false}) async {
    final run = _run;
    try {
      await _close(forget: forget);
    } finally {
      if (ref.mounted && run == _run) {
        state = state.copyWith(busy: false, issue: () => null);
      }
    }
  }

  /// Sends your likes and playlists to your Saved Messages.
  Future<void> backUp() {
    final before = _backingUp;
    final done = () async {
      await before;
      final client = await _online(), folder = (await _folders).cache;
      await sendBackup(client, _openSongs, folder);
    }();
    _backingUp = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  Future<void>? _backingUp;

  Future<FoundBackup?> findBackup() async => lastBackup(await _online());

  Future<void> restore(FoundBackup backup) async {
    final client = await _online();
    await restoreBackup(client, _openSongs, backup.kept);
  }

  Library get _openSongs =>
      songs ?? (throw const Problem('Your songs are not open yet.'));

  /// Without a connection the account only leaves this phone.
  Future<bool> signOut() => run(now: true, over: true, () async {
    final held = _held;
    _held = true;
    try {
      await _close(logout: true);
    } finally {
      _held = held;
    }
  });

  /// Calls during a connect share it.
  Future<void> _connect() {
    if (_connecting case final running?) return running;
    late final Future<void> mine;
    mine = _open().whenComplete(() {
      if (identical(_connecting, mine)) _connecting = null;
    });
    return _connecting = mine;
  }

  Future<void> _open({bool again = false}) async {
    if (_cancelling) return;
    final attempt = _attempt;
    bool stale() => attempt != _attempt || !ref.mounted;
    while ((_ending ?? _finishing) != null) {
      await (_ending ?? _finishing);
      if (stale()) return;
    }
    if (_client != null) return;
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
    if (_library == null) await _finishLeaving();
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
      int? ping;
      try {
        ping = await client.connect(
          apiId: apiId,
          hash: hash,
          key: key,
          directory: folders.data,
          cache: folders.cache,
          proxy: proxy?.parameters,
          wait: _library == null,
        );
      } catch (error) {
        // Without songs there is no account yet, only the start of a sign in.
        final locked = error is WrongKey;
        final empty = locked && !await _mayHaveLibrary() && _library == null;
        if (locked && !empty && _library == null) throw const Problem(_allShut);
        if (again || !empty && !_isEnding(client)) rethrow;
        // There is nobody to tell, so the old session just goes.
        if (!stale()) await _replace(client, tell: false);
        client = null;
        if (!empty) rethrow;
        if (stale()) return;
        return await _open(again: true);
      }
      if (stale()) return;
      final left = _library == null && _wasAsked(await _leaving);
      if (stale()) return;
      if (!again &&
          (_isEnding(client) ||
              left && client.state == 'authorizationStateReady')) {
        await _replace(client);
        if (stale()) return;
        return await _open(again: true);
      }
      if (client.state == 'authorizationStateWaitPhoneNumber') {
        await _forgetAccount();
        if (stale()) return;
      }
      final mark = await _leaving;
      if (stale()) return;
      // A sign out that timed out either failed or is complete by now.
      final sure = const {
        'authorizationStateReady',
        'authorizationStateWaitPhoneNumber',
      }.contains(client.state);
      if (sure && mark.existsSync()) await mark.delete();
      if (stale()) return;
      state = state.copyWith(
        proxy: () => proxy,
        direct: proxy == null ? Direct.works : Direct.unknown,
        stage: _stageOf(client),
        authorization: client.authorization,
        connection: client.connection,
        ping: () => ping,
      );
      if (ping == null) unawaited(_measure(client));
      _noteStep();
      unawaited(_keepQueue());
      unawaited(_openLibrary(client));
    } catch (error) {
      if (stale()) return;
      _client = null;
      state = state.copyWith(
        stage: _library == null ? SessionStage.signedOut : SessionStage.offline,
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

  static bool _isEnding(TelegramClient client) => const {
    'authorizationStateLoggingOut',
    'authorizationStateClosing',
    'authorizationStateClosed',
  }.contains(client.state);

  /// Nothing else connects until the old session and its key are gone.
  Future<void> _replace(TelegramClient client, {bool tell = true}) async {
    final done = Completer<void>();
    final mine = _finishing = done.future;
    try {
      await _finishSession(client, tell: tell);
    } finally {
      if (_finishing == mine) _finishing = null;
      done.complete();
    }
  }

  /// Gives Telegram a few seconds to hear about an earlier sign out.
  Future<void> _finishSession(TelegramClient client, {bool tell = true}) async {
    client.changed = null;
    try {
      if (tell) {
        _isEnding(client) ? await client.ended() : await client.logout();
      }
    } catch (_) {
      // Telegram still lists this phone then, under Settings, Devices.
    }
    try {
      await client.close();
    } finally {
      if (_client == client) _client = null;
    }
    if (_library != null) await _forgetAccount();
    await _deleteSession();
    await _store.delete(key: 'key');
    final mark = await _leaving;
    if (mark.existsSync()) await mark.delete();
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
      unawaited(_signedOutElsewhere());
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
    unawaited(_keepQueue());
    unawaited(_openLibrary(client));
    if (back) {
      _library?.online();
      ref.read(playbackProvider).online();
      if (state.ping == null) unawaited(_measure(client));
    }
  }

  Future<void> _signedOutElsewhere() async {
    await disconnect(forget: true);
    if (!ref.mounted || state.stage != SessionStage.signedOut) return;
    state = state.copyWith(
      issue: () => 'You were signed out on another device.',
    );
  }

  Future<QueueStore> _queueStore() async =>
      QueueStore(File('${(await _folders).data}/queue.json'));

  Future<void> _keepQueue() async {
    if (_keeper != null ||
        (_library == null && state.stage != SessionStage.ready)) {
      return;
    }
    final audio = ref.read(playbackProvider)
      ..sharpCover = _coverInside
      ..speedOf = (song) => ref.mounted
          ? savedSpeed(ref.read(settingsProvider), song.chatId)
          : null;
    final attempt = _attempt;
    await ref.read(settingsProvider.notifier).loaded;
    final store = await _queueStore();
    if (attempt != _attempt || !ref.mounted || _keeper != null) return;
    final keeper = _keeper = QueueKeeper(audio, store);
    await keeper.begin(playableFrom, source: sourceOf);
  }

  /// Grows when an account leaves.
  int _account = 0;

  /// Takes the cover out of a song file and caches it.
  Future<Uri?> _coverInside(Song song, String path) async {
    final name = song.uniqueId, account = _account;
    if (!RegExp(r'^[\w-]+$').hasMatch(name)) return null;
    final folder = '${(await _folders).cache}/covers';
    final file = File('$folder/$name');
    if (file.existsSync()) return file.uri;
    final picture = await _search(path);
    if (picture == null || !await _isBig(picture)) return null;
    if (account != _account) return null;
    await _makeRoom(folder);
    final part = File('$folder/$name.part');
    await part.writeAsBytes(picture);
    await part.rename(file.path);
    if (account != _account) {
      await file.delete();
      return null;
    }
    return file.uri;
  }

  // Static, or the isolate would get a copy of this object.
  static Future<Uint8List?> _search(String path) =>
      Isolate.run(() => coverInside(path));

  /// Whether a picture is too large to decode safely.
  Future<bool> _isBig(Uint8List picture) async {
    ui.ImmutableBuffer? data;
    ui.ImageDescriptor? image;
    try {
      data = await ui.ImmutableBuffer.fromUint8List(picture);
      image = await ui.ImageDescriptor.encoded(data);
      return image.width > 320 && image.width <= 4000 && image.height <= 4000;
    } catch (_) {
      return false;
    } finally {
      image?.dispose();
      data?.dispose();
    }
  }

  /// Keeps the newest covers.
  Future<void> _makeRoom(String path) async {
    final folder = await Directory(path).create(recursive: true);
    final files = await folder.list().toList();
    if (files.length < 200) return;
    final dated = [
      for (final file in files) (file, (await file.stat()).modified),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in dated.take(100)) {
      await file.delete();
    }
  }

  /// The sharp cover, if we are online.
  Future<Uri?> cover(Song song) async {
    final saved = await _library?.downloads?.cover(song);
    if (saved != null) return saved.uri;
    final now = client;
    if (now == null || state.stage != SessionStage.ready) return null;
    if (song.messageId < 0) return null;
    return _playable(() => now, song).cover!();
  }

  /// The rest of a list, for the queue.
  SongSource sourceOf(SongList list) =>
      (after, {required shuffled, required backwards}) async {
        if (list.far) {
          final client = this.client;
          if (client == null) {
            throw const NoConnection('You are not connected.');
          }
          return [
            for (final song in await farSongs(
              client,
              list,
              after,
              shuffled: shuffled,
              backwards: backwards,
            ))
              playableFrom(song),
          ];
        }
        final library = songs;
        if (library == null) throw const Problem('The library is closed.');
        Future<List<Song>> next() => nextSongs(
          library,
          client,
          list,
          after,
          shuffled: shuffled,
          backwards: backwards,
        );
        return [
          for (final song in await (_library?.first(next) ?? next()))
            playableFrom(song),
        ];
      };

  /// A song the player can open. Connects only if it isn't saved.
  Playable playableFrom(Song song) {
    final remote = _playable(_online, song);
    return (
      song: song,
      open: () async {
        final file = await _library?.downloads?.song(song);
        if (file == null) return remote.open();
        return SavedBytes(file, length: await file.length(), mime: song.mime);
      },
      cover: () async {
        final file = await _library?.downloads?.cover(song);
        if (file != null || song.messageId < 0) return file?.uri;
        return remote.cover!();
      },
    );
  }

  Playable _playable(FutureOr<TelegramClient> Function() connect, Song song) =>
      playable(
        connect,
        // Its file id can be from an earlier connection.
        song.withFile(0),
        onGone: () => unawaited(
          _library?.library
              .remove(song.chatId, [song.messageId])
              .onError((_, _) {}),
        ),
      );

  LibrarySync _sync(String folder) {
    final audio = ref.read(playbackProvider);
    final library = ref.read(libraryOpenerProvider)(folder);
    bool busy() =>
        audio.loading.value ||
        audio.playbackState.value.processingState ==
            AudioProcessingState.buffering;
    final downloads = offlineSaving
        ? Downloads(
            library,
            '$folder/songs',
            shared: musicFolder,
            changed: musicChanged,
            busy: busy,
          )
        : null;
    unawaited(downloads?.ready.then((_) => keepOutOfBackup(downloads.folder)));
    return LibrarySync(library, busy: busy, downloads: downloads);
  }

  Future<void> _openLibrary(TelegramClient client) async {
    if (state.stage != SessionStage.ready) return;
    if (_library == null) {
      final attempt = _attempt;
      final folder = (await _folders).data;
      if (attempt != _attempt || !ref.mounted) return;
      state = state.copyWith(library: _library ??= _sync(folder));
    }
    _library?.start(client);
  }

  /// Starts over with an empty library when the file is damaged.
  Future<void> replaceLibrary() async {
    final old = _library;
    if (old == null) return;
    final folder = (await _folders).data;
    await old.close();
    if (_library != old || !ref.mounted) return;
    _deleteLibrary(folder);
    final now = _library = _sync(folder);
    state = state.copyWith(library: now);
    if (_client case final client? when state.stage == SessionStage.ready) {
      now.start(client);
    }
  }

  void _deleteLibrary(String folder) {
    for (final end in ['', '-wal', '-shm', '-journal']) {
      final file = File('$folder/library.sqlite$end');
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Deletes TDLib's files.
  Future<void> _deleteSession() async {
    final folders = await _folders;
    for (final path in ['${folders.data}/session', '${folders.cache}/media']) {
      final folder = Directory(path);
      if (folder.existsSync()) await folder.delete(recursive: true);
    }
  }

  /// Removes everything that belongs to the account.
  Future<void> _forgetAccount() async {
    final keeper = _keeper;
    final library = _library;
    _keeper = null;
    _library = null;
    _account++;
    if (ref.mounted) {
      state = SessionState(
        stage: _client == null ? SessionStage.signedOut : state.stage,
        busy: state.busy,
        leaving: state.leaving,
        proxy: state.proxy,
        proxies: state.proxies,
      );
    }
    final audio = library == null ? null : ref.read(playbackProvider);
    audio?.forgetClosed();
    await keeper?.end();
    await library?.close();
    await audio?.stop();
    await _deleteAccount();
    // Without an account it tells why the sign in didn't work.
    if (library != null && ref.mounted) {
      await ref.read(eventLogProvider).clear();
    }
  }

  Future<void> _deleteAccount() async {
    await (await _queueStore()).clear();
    final folder = (await _folders).data;
    _deleteLibrary(folder);
    final songs = Directory('$folder/songs');
    if (songs.existsSync()) await songs.delete(recursive: true);
    for (final name in ['covers', 'mixes']) {
      final old = Directory('${(await _folders).cache}/$name');
      if (old.existsSync()) await old.delete(recursive: true);
    }
    if (ref.mounted) {
      final settings = ref.read(settingsProvider.notifier);
      await settings.forget('order ');
      await settings.forget('speed ');
      await settings.forget('searches');
    }
  }

  /// Closes Telegram. The library stays, unless we sign out or [forget] it.
  Future<void> _close({bool logout = false, bool forget = false}) async {
    _attempt++;
    final client = _client;
    final library = _library;
    final opening = _connecting;
    // The app can go away while we wait, and ref with it.
    final audio = ref.read(playbackProvider);
    _client = null;
    _checking = null;
    _connecting = null;
    client?.changed = null;
    state = SessionState(
      stage: library == null ? SessionStage.signedOut : SessionStage.offline,
      busy: state.busy,
      leaving: state.leaving || logout || forget,
      proxy: state.proxy,
      proxies: state.proxies,
      library: library,
    );
    final leaves = logout || forget;
    var told = true, gone = false;
    final ended = Completer<void>();
    if (leaves) {
      audio.forgetClosed();
      _ending = ended.future;
    }
    try {
      final mark = await _leaving;
      // If the app is closed from here on, the next start does the rest.
      if (leaves) {
        try {
          await mark.create(recursive: true);
        } on FileSystemException {
          // A full disk must not stop the sign out.
        }
      }
      await library?.detach();
      await (library == null ? audio.stop() : audio.park());
      if (!leaves) return;
      if (logout) {
        if (client != null) {
          try {
            if (mark.existsSync()) await mark.writeAsString(_asked);
            // Telegram's servers have to answer, which takes forever offline.
            final online = const {
              'connectionStateReady',
              'connectionStateUpdating',
            }.contains(client.connection);
            await client.logout().timeout(Duration(seconds: online ? 15 : 4));
          } on TimeoutException {
            told = !mark.existsSync();
          } catch (_) {
            if (mark.existsSync()) await mark.delete();
            rethrow;
          }
        } else {
          await opening?.then((_) {}, onError: (Object _) {});
          await _deleteSession();
        }
        if (told) await _store.delete(key: 'key');
      }
      await _forgetAccount();
      gone = true;
      if (told && mark.existsSync()) await mark.delete();
    } finally {
      try {
        await client?.close();
      } on TimeoutException {
        // It closes by itself.
      } finally {
        // It may have noted something until now.
        if (gone && library != null && ref.mounted) {
          await ref.read(eventLogProvider).clear();
        }
        if (_ending == ended.future) {
          _ending = null;
          if (ref.mounted) state = state.copyWith(leaving: false);
        }
        ended.complete();
      }
    }
  }
}

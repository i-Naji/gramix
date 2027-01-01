import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:tdlib/td_raw.dart' as td;

import 'package:gramix/data/telegram/covers.dart';
import 'package:gramix/data/telegram/event_log.dart';
import 'package:gramix/data/telegram/folders.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/post.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/data/telegram/upkeep.dart';

export 'actions.dart';
export 'folders.dart';
export 'post.dart';
export 'request.dart';
export 'search.dart';
export 'song.dart';

String newKey() {
  final random = Random.secure();
  return base64Encode(List.generate(32, (_) => random.nextInt(256)));
}

Json parseProxy(String text) => ProxySettings.parse(text).parameters;

/// Drops all connections and makes new ones. TDLib alone can take long to see
/// that the old ones are dead.
Future<void> redial(Invoke call) => Future.wait([
  // Both are sent at once, so it is never left without a network.
  for (final kind in ['networkTypeNone', 'networkTypeOther'])
    call({
      '@type': 'setNetworkType',
      'type': {'@type': kind},
    }),
]);

/// Connects through [proxy], or directly when it is null. Returns the ping.
Future<int?> startRoute(
  Invoke call,
  Json? proxy,
  Json parameters, {
  bool wait = true,
}) async {
  Future<Json> network(String kind) => call({
    '@type': 'setNetworkType',
    'type': {'@type': kind},
  });
  try {
    final replies = await Future.wait([
      network('networkTypeNone'),
      call(
        proxy == null
            ? {'@type': 'disableProxy'}
            : {
                '@type': 'addProxy',
                'proxy': proxy,
                'enable': true,
                'comment': 'Gramix',
              },
      ),
      call(parameters),
    ], eagerError: true);
    final added = replies[1];
    if (proxy != null && (added['is_enabled'] != true || added['id'] is! int)) {
      throw const Problem('TDLib could not activate the selected proxy.');
    }
    final proxies = (await call({'@type': 'getProxies'}))['proxies'] as List;
    final active = proxies.where((row) => row['is_enabled'] == true);
    if (proxy == null && active.isNotEmpty) {
      throw const Problem('The old proxy is still active. Try again.');
    }
    if (proxy != null && !active.any((row) => row['id'] == added['id'])) {
      throw const Problem('The selected proxy is inactive.');
    }
    await network('networkTypeOther');
    return wait ? await pingRoute(call, proxy) : null;
  } catch (_) {
    try {
      await network('networkTypeNone').timeout(const Duration(seconds: 2));
    } catch (_) {}
    rethrow;
  }
}

Future<int> pingRoute(Invoke call, Json? proxy) async {
  try {
    final ping = await call({
      '@type': 'pingProxy',
      'proxy': proxy,
    }).timeout(const Duration(seconds: 16));
    return ((ping['seconds'] as num) * 1000).round();
  } catch (_) {
    if (proxy != null) rethrow;
    throw const Unreachable();
  }
}

typedef AudioPage = ({List<Song> songs, String next});

abstract interface class TelegramClient {
  Json get authorization;
  String get state;
  String get connection;
  set changed(void Function()? listener);

  /// Opens the account. Gives the ping, or null when told not to [wait].
  Future<int?> connect({
    required int apiId,
    required String hash,
    required String key,
    required String directory,
    required String cache,
    required Json? proxy,
    bool wait = true,
  });
  Future<int> ping(Json? proxy);
  Future<Json> call(Json request);

  Stream<Json> fileUpdates(int fileId);

  /// Audio messages from all chats, newest first, back to [minDate].
  Future<AudioPage> audio({String offset = '', int minDate = 0});

  /// One page of a chat's audio, newest first. See [chatAudioPage].
  Future<ChatAudioPage> chatAudio(
    int chatId, {
    int from = 0,
    bool newer = false,
    String query = '',
  });

  /// Every chat of the account, also the archived ones.
  Future<List<int>> everyChat();

  /// Null for a secret chat.
  Future<Chat?> chat(int chatId);

  /// Null until Telegram told us. See `updateChatFolders`.
  List<Folder>? get folders;
  Future<List<int>> folderChats(int folder);
  Future<List<int>> archivedChats();

  Future<Uri?> chatPhoto(int chatId);

  Future<Post?> postOf(Song song);

  Future<Uri?> linkTo(Song song);

  /// New, edited and deleted messages, from all chats.
  Stream<Json> get messageUpdates;

  /// The song with a file id for this session, or null if it was deleted.
  Future<Song?> refresh(Song song);
  Future<void> logout();

  Future<void> ended();
  Future<void> close();
}

/// Declines Telegram's check for official apps, or requests would hang.
Json? declineCheck(Json event) => switch (event['@type']) {
  'updateApplicationVerificationRequired' ||
  'updateApplicationRecaptchaVerificationRequired' => {
    '@type': 'setApplicationVerificationToken',
    'verification_id': event['verification_id'],
    'token': '',
  },
  _ => null,
};

class Telegram implements TelegramClient {
  static const _postTypes = {
    'updateNewMessage',
    'updateMessageSendSucceeded',
    'updateMessageSendFailed',
    'updateMessageContent',
    'updateMessageInteractionInfo',
    'updateDeleteMessages',
    'updateChatFolders',
    'updateChatAddedToList',
    'updateChatRemovedFromList',
  };

  /// Updates we need. All others are dropped before they are decoded.
  static const wanted = {
    'updateFile',
    ..._postTypes,
    'updateApplicationVerificationRequired',
    'updateApplicationRecaptchaVerificationRequired',
  };

  Telegram._(this.client, this._log);
  final td.TdClient client;
  final EventLog? _log;
  StreamSubscription<Json>? _updates;
  StreamSubscription<Object>? _stops;
  late final _upkeep = Upkeep(
    receiver: _receiverOf(client.tdlib),
    connection: () => connection,
    redial: () => redial(client.raw.invoke),
    note: _log?.add,
  );

  static final _receivers = Expando<Receiver>();
  static Receiver _receiverOf(td.Tdlib engine) => _receivers[engine] ??=
      Receiver(on: () => engine.isReceiving, start: engine.resume);

  bool _closing = false;
  final _files = StreamController<Json>.broadcast();
  final _posts = StreamController<Json>.broadcast();
  @override
  Json authorization = {};
  @override
  String get state => authorization['@type'] as String? ?? '';
  @override
  String connection = '';
  @override
  void Function()? changed;

  @override
  List<Folder>? folders;
  @override
  Future<List<int>> folderChats(int folder) => chatsIn(call, folder);
  @override
  Future<List<int>> archivedChats() => chatsInArchive(call);

  static Future<Telegram> open({
    Duration patience = const Duration(seconds: 20),
    EventLog? log,
  }) async {
    final engine = await td.Tdlib.start(logVerbosityLevel: 0);
    await _receiverOf(engine).listen();
    // Two clients can't share a folder, and the last one may be slow.
    final wait = Stopwatch()..start();
    while (engine.clients.isNotEmpty) {
      final left = patience - wait.elapsed;
      await engine.clients.first.done.timeout(
        left.isNegative ? Duration.zero : left,
        onTimeout: () => throw const Problem(
          'The last connection is still closing. Try again in a moment.',
        ),
      );
    }
    engine.setUpdateFilter(wanted);
    final tg = Telegram._(engine.createClient(), log);
    tg._updates = tg.client.raw.updates.listen((event) {
      if (event['@type'] == 'updateAuthorizationState') {
        tg.authorization = event['authorization_state'] as Json;
        tg.changed?.call();
      } else if (event['@type'] == 'updateConnectionState') {
        tg.connection = event['state']['@type'] as String;
        log?.add(tg.connection.replaceFirst('connectionState', 'connection: '));
        tg.changed?.call();
      } else if (event['@type'] == 'updateFile') {
        tg._files.add(event['file'] as Json);
      } else if (_postTypes.contains(event['@type'])) {
        if (event['@type'] == 'updateChatFolders') {
          tg.folders = foldersFrom(event);
        }
        if (event['chat_list'] == null || movesArchive(event)) {
          tg._posts.add(event);
        }
      } else if (declineCheck(event) case final answer?) {
        unawaited(tg.call(answer).then((_) {}, onError: (Object _) {}));
      }
    });
    tg._stops = engine.errors.listen((_) {
      log?.add('the receiver stopped');
      unawaited(tg._upkeep.look());
    });
    tg._upkeep.start();
    return tg;
  }

  @override
  Future<Json> call(Json request) async {
    if (_closing) throw td.TdClientClosedException(client.id);
    await _upkeep.receiver.listen();
    // What was given up meanwhile must not be sent anymore.
    if (_closing) throw td.TdClientClosedException(client.id);
    final watch = Stopwatch()..start();
    int? code;
    String? lost;
    try {
      return await checked((request) async {
        final answer = await client.raw.invoke(request);
        if (answer['@type'] == 'error') code = answer['code'] as int?;
        return answer;
      }, request);
    } on td.TdTransportException {
      lost = 'answer lost';
      // It may have been done, so it is not sent again from here.
      throw TimeoutException('The answer got lost.');
    } on TimeoutException {
      lost = 'no answer';
      rethrow;
    } finally {
      if (!_closing) {
        _log?.request(
          request['@type'] as String,
          watch.elapsed,
          code: code,
          lost: lost,
        );
      }
    }
  }

  @override
  Stream<Json> fileUpdates(int fileId) =>
      _files.stream.where((file) => file['id'] == fileId);
  @override
  Future<int> ping(Json? proxy) => pingRoute(call, proxy);
  @override
  Future<int?> connect({
    required int apiId,
    required String hash,
    required String key,
    required String directory,
    required String cache,
    required Json? proxy,
    bool wait = true,
  }) async {
    _log?.add(proxy == null ? 'opens' : 'opens with a proxy');
    final ms = await startRoute(call, proxy, {
      '@type': 'setTdlibParameters',
      'database_directory': '$directory/session',
      'files_directory': '$cache/media',
      'database_encryption_key': key,
      'use_file_database': true,
      'use_chat_info_database': true,
      'use_message_database': false,
      'use_secret_chats': false,
      'api_id': apiId,
      'api_hash': hash,
      'system_language_code': 'en',
      'device_model': Platform.isIOS ? 'iPhone' : 'Android',
      'application_version': '0.1.0',
    }, wait: wait);
    authorization = await call({'@type': 'getAuthorizationState'});
    _upkeep.routed = true;
    return ms;
  }

  @override
  Future<void> close() async {
    changed = null;
    _closing = true;
    _upkeep.stop();
    final quiet = [?_stops?.cancel(), ?_updates?.cancel()];
    // Only the answer needs the receiver. Without this, a receiver that
    // doesn't start would keep the client, and the next one from opening.
    final closed = client.close().timeout(const Duration(seconds: 12))
      ..ignore();
    await Future.wait(quiet);
    await _files.close();
    await _posts.close();
    await _upkeep.receiver.listen().then((_) {}, onError: (Object _) {});
    await closed;
  }

  @override
  Future<void> logout() async {
    await call({'@type': 'logOut'});
    await client.done.timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> ended() => client.done.timeout(const Duration(seconds: 6));

  @override
  Future<AudioPage> audio({String offset = '', int minDate = 0}) =>
      audioPage(call, offset: offset, minDate: minDate);

  @override
  Future<ChatAudioPage> chatAudio(
    int chatId, {
    int from = 0,
    bool newer = false,
    String query = '',
  }) => chatAudioPage(call, chatId, from: from, newer: newer, query: query);

  @override
  Future<List<int>> everyChat() => allChats(call);

  Future<int>? _me;

  @override
  Future<Chat?> chat(int chatId) async {
    await loadChat(call, chatId);
    final chat = await call({'@type': 'getChat', 'chat_id': chatId});
    final me = _me ??= call({'@type': 'getMe'}).then((me) => me['id'] as int);
    try {
      return chatFrom(chat, me: await me);
    } catch (_) {
      _me = null;
      rethrow;
    }
  }

  @override
  Future<Uri?> chatPhoto(int chatId) async {
    try {
      await loadChat(call, chatId);
      final chat = await call({'@type': 'getChat', 'chat_id': chatId});
      return await Covers(call).download(chat['photo']?['big']?['id'] as int?);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _plainEmoji(List<String> ids) async {
    if (ids.isEmpty) return const {};
    try {
      final found = await call({
        '@type': 'getCustomEmojiStickers',
        'custom_emoji_ids': ids,
      }).timeout(const Duration(seconds: 3));
      return {
        for (final sticker in found['stickers'] as List)
          if (sticker['full_type']?['custom_emoji_id'] case final id?)
            '$id': sticker['emoji'] as String,
      };
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<Post?> postOf(Song song) async {
    try {
      await loadChat(call, song.chatId);
      final post = await call({
        '@type': 'getMessage',
        'chat_id': song.chatId,
        'message_id': song.messageId,
      });
      return postFrom(post, emoji: await _plainEmoji(customEmoji(post)));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uri?> linkTo(Song song) async {
    if (!canLink(song.chatId)) return null;
    try {
      await loadChat(call, song.chatId);
      final link = await call({
        '@type': 'getMessageLink',
        'chat_id': song.chatId,
        'message_id': song.messageId,
      });
      return Uri.tryParse(link['link'] as String);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<Json> get messageUpdates => _posts.stream;

  @override
  Future<Song?> refresh(Song song) => refreshSong(call, song);
}

Json loginRequest(String state, String value) => switch (state) {
  'authorizationStateWaitPhoneNumber' => {
    '@type': 'setAuthenticationPhoneNumber',
    'phone_number': value.trim(),
  },
  'authorizationStateWaitCode' => {
    '@type': 'checkAuthenticationCode',
    'code': value.trim(),
  },
  'authorizationStateWaitPassword' => {
    '@type': 'checkAuthenticationPassword',
    'password': value,
  },
  'authorizationStateWaitEmailAddress' => {
    '@type': 'setAuthenticationEmailAddress',
    'email_address': value.trim(),
  },
  'authorizationStateWaitEmailCode' => {
    '@type': 'checkAuthenticationEmailCode',
    'code': {'@type': 'emailAddressAuthenticationCode', 'code': value.trim()},
  },
  _ => throw const Problem(
    'This account requires another authentication step.',
  ),
};

Future<AudioPage> audioPage(
  Invoke call, {
  String offset = '',
  int minDate = 0,
}) async {
  final page = await call({
    '@type': 'searchMessages',
    'chat_list': null,
    'query': '',
    'offset': offset,
    'limit': 100,
    'filter': {'@type': 'searchMessagesFilterAudio'},
    'chat_type_filter': null,
    'min_date': minDate,
    'max_date': 0,
  });
  return (
    songs: songsFrom((page['messages'] as List).cast<Json>(), copies: true),
    next: page['next_offset'] as String? ?? '',
  );
}

/// The songs of a chat before the post [from], or after it with [newer].
Future<ChatAudioPage> chatAudioPage(
  Invoke call,
  int chatId, {
  int from = 0,
  bool newer = false,
  String query = '',
}) async {
  await loadChat(call, chatId);
  final page = await call({
    '@type': 'searchChatMessages',
    'chat_id': chatId,
    'query': query,
    'from_message_id': from,
    'offset': newer ? -99 : 0,
    'limit': 100,
    'filter': {'@type': 'searchMessagesFilterAudio'},
  });
  return songPage(page, newerThan: newer ? from : null);
}

import 'dart:async';

import 'package:gramix/data/telegram/telegram.dart';

class FakeClient implements TelegramClient {
  @override
  Json authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
  @override
  String get state => authorization['@type'] as String;
  @override
  String connection = '';
  @override
  void Function()? changed;
  final log = <String>[];
  Completer<int>? connecting;
  Completer<void>? loggingOut;
  Object? failure;
  Json? proxy;
  String? key;
  final proxies = <Json?>[];

  final replies = <String, Json>{};

  /// Answers that depend on the request. An error is thrown.
  final answers = <String, Object Function(Json)>{};

  final late = <String, Future<Json>>{};
  final requests = <Json>[];
  Iterable<Json> asked(String type) =>
      requests.where((r) => r['@type'] == type);

  /// Thrown by every plain request.
  Object? answer;

  void step(String name) {
    authorization = {'@type': name};
    changed?.call();
  }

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
    log.add('connect');
    waited = wait;
    this.proxy = proxy;
    this.key = key;
    proxies.add(proxy);
    if (failure != null) throw failure!;
    if (!wait) return null;
    if (hanging case final hang? when !hang.isCompleted) return hang.future;
    return await connecting?.future ?? 42;
  }

  bool? waited;
  final pinged = <Json?>[];
  bool silent = false;
  @override
  Future<int> ping(Json? proxy) async {
    pinged.add(proxy);
    if (silent) throw const Unreachable();
    return 42;
  }

  @override
  Future<Json> call(Json request) async {
    log.add(request['@type'] as String);
    requests.add(request);
    if (answer != null) throw answer!;
    if (late[request['@type']] case final reply?) return reply;
    if (answers[request['@type']] case final reply?) {
      final result = reply(request);
      return result is Json ? result : throw result;
    }
    return replies[request['@type']] ?? {'@type': 'ok'};
  }

  @override
  Stream<Json> fileUpdates(int fileId) => const Stream.empty();

  @override
  Future<void> logout() async {
    log.add('logout');
    await loggingOut?.future;
  }

  /// Telegram never says that a sign out is complete.
  bool stuck = false;
  Completer<void>? ending;
  @override
  Future<void> ended() async {
    log.add('gone');
    await ending?.future;
    if (stuck) throw TimeoutException('slow');
  }

  @override
  Future<void> close() async {
    log.add('close');
    // TDLib gives up open requests when it closes.
    if (hanging case final hang? when !hang.isCompleted) {
      hang.completeError(const Problem('Closed.'));
    }
    if (state == 'authorizationStateLoggingOut') {
      authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
    }
    await closing?.future;
  }

  Completer<int>? hanging;

  Completer<void>? closing;
  @override
  Future<Uri?> chatPhoto(int chatId) async => null;

  Uri? link;
  @override
  Future<Uri?> linkTo(Song song) async => link;

  Post? post;
  @override
  Future<Post?> postOf(Song song) async => post;

  /// What [audio] answers for each offset: a page or an error to throw.
  final pages = <String, List<Object>>{};
  final askedPages = <({String offset, int minDate})>[];
  Completer<void>? paging;
  @override
  Future<AudioPage> audio({String offset = '', int minDate = 0}) async {
    askedPages.add((offset: offset, minDate: minDate));
    await paging?.future;
    final answers = pages[offset];
    if (answers == null) return (songs: const <Song>[], next: '');
    final answer = answers.length > 1 ? answers.removeAt(0) : answers.first;
    if (answer is! AudioPage) throw answer;
    return answer;
  }

  @override
  Future<Chat?> chat(int chatId) async {
    log.add('title $chatId');
    if (nameless.contains(chatId)) throw const Problem('no chat');
    return secret.contains(chatId)
        ? null
        : Chat(chatId, 'Chat $chatId', kind: ChatKind.channel);
  }

  final secret = <int>{}, nameless = <int>{};

  /// What [chatAudio] answers, by chat and start.
  final history = <int, Map<int, Object>>{};
  @override
  Future<ChatAudioPage> chatAudio(
    int chatId, {
    int from = 0,
    bool newer = false,
    String query = '',
  }) async {
    final words = query.isEmpty ? '' : ' $query';
    log.add('history $chatId $from${newer ? ' newer' : ''}$words');
    final answer = query.isEmpty
        ? (history[chatId] ?? const {})[newer ? -from : from]
        : matches[(chatId, query, from)];
    if (answer == null) return (songs: const <Song>[], next: 0, total: 0);
    if (answer is! ChatAudioPage) throw answer;
    return answer;
  }

  /// Search answers, by chat, words and start.
  final matches = <(int, String, int), Object>{};

  @override
  Future<List<int>> everyChat() async {
    await listing?.future;
    return [...chatList ?? (throw const Problem('no answer')), ...?archived];
  }

  Completer<void>? listing;

  /// Null when Telegram does not answer.
  List<int>? chatList = [];

  void has(List<Song> songs) {
    final chat = songs.first.chatId;
    chatList = [...?chatList, chat];
    history[chat] = {0: (songs: songs, next: 0, total: songs.length)};
  }

  @override
  List<Folder>? folders;
  final inFolder = <int, List<int>>{};
  @override
  Future<List<int>> folderChats(int folder) async => inFolder[folder]!;

  /// Null when Telegram does not answer.
  List<int>? archived = [];
  @override
  Future<List<int>> archivedChats() async =>
      archived ?? (throw const Problem('no answer'));

  final posts = StreamController<Json>.broadcast();
  @override
  Stream<Json> get messageUpdates => posts.stream;

  Song? fresh;

  bool finds = false;
  @override
  Future<Song?> refresh(Song song) async {
    log.add('refresh');
    return finds ? song.withFile(9) : fresh;
  }
}

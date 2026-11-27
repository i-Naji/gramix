import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

export 'request.dart';
export 'song.dart';

String newKey() {
  final random = Random.secure();
  return base64Encode(List.generate(32, (_) => random.nextInt(256)));
}

Json parseProxy(String text) => ProxySettings.parse(text).parameters;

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

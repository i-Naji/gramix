import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

export 'request.dart';
export 'song.dart';

String newKey() {
  final random = Random.secure();
  return base64Encode(List.generate(32, (_) => random.nextInt(256)));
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

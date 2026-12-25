import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/post.dart';
import 'package:gramix/data/telegram/song.dart';

void main() {
  test('a post has its words, reactions and comments', () {
    final post = postFrom(
      {
        'content': {
          '@type': 'messageAudio',
          'caption': {'text': ' Recorded in one take. '},
        },
        'interaction_info': {
          'view_count': 12400,
          'reply_info': {'reply_count': 38},
          'reactions': {
            'reactions': [
              {
                'type': {'@type': 'reactionTypeEmoji', 'emoji': '❤'},
                'total_count': 412,
                'is_chosen': true,
              },
              {
                'type': {
                  '@type': 'reactionTypeCustomEmoji',
                  'custom_emoji_id': '77',
                },
                'total_count': 3,
              },
              {
                'type': {
                  '@type': 'reactionTypeCustomEmoji',
                  'custom_emoji_id': '78',
                },
                'total_count': 1,
              },
              {
                'type': {'@type': 'reactionTypePaid'},
                'total_count': 5,
              },
            ],
          },
        },
      },
      emoji: {'77': '🔥'},
    );
    expect(post.text, 'Recorded in one take.');
    expect(post.views, 12400);
    expect((post.comments, post.open), (38, true));
    expect(post.reactions, [
      (emoji: '❤', count: 412, mine: true, plain: true),
      (emoji: '🔥', count: 3, mine: false, plain: false),
      (emoji: '⭐', count: 5, mine: false, plain: false),
    ]);
  });

  test('a link that says another place is noticed', () {
    bool hidden(String text, String to) =>
        hides((text: text, link: Uri.parse(to), at: null));
    expect(hidden('site.com', 'https://site.com'), isFalse);
    expect(hidden('@raha', 'https://t.me/raha'), isFalse);
    expect(hidden('here', 'https://a.b/c'), isTrue);
    expect(hidden('https://good.com', 'https://bad.com'), isTrue);
    expect(hidden('@bank', 'https://bad.com'), isTrue);
  });

  test('links and times in a caption can be used', () {
    Map<String, Object> mark(
      int offset,
      int length,
      String type, [
      Map<String, Object>? more,
    ]) {
      return {
        'offset': offset,
        'length': length,
        'type': {'@type': 'textEntityType$type', ...?more},
      };
    }

    final post = postFrom({
      'content': {
        'caption': {
          'text': '🎵 1:05 drop, by @raha on site.com or here',
          'entities': [
            mark(3, 4, 'MediaTimestamp', {'media_timestamp': 65}),
            mark(8, 4, 'Bold'),
            mark(17, 5, 'Mention'),
            mark(26, 8, 'Url'),
            mark(38, 4, 'TextUrl', {'url': 'https://a.b/c'}),
          ],
        },
      },
    });
    expect(post.parts, [
      (text: '🎵 ', link: null, at: null),
      (text: '1:05', link: null, at: const Duration(seconds: 65)),
      (text: ' drop, by ', link: null, at: null),
      (text: '@raha', link: Uri.parse('https://t.me/raha'), at: null),
      (text: ' on ', link: null, at: null),
      (text: 'site.com', link: Uri.parse('https://site.com'), at: null),
      (text: ' or ', link: null, at: null),
      (text: 'here', link: Uri.parse('https://a.b/c'), at: null),
    ]);
  });

  test('a bare post has nothing', () {
    final post = postFrom({'content': <String, Object>{}});
    expect((post.text, post.comments, post.open), ('', 0, false));
    expect(post.reactions, isEmpty);
  });

  test('chats know what they are', () {
    Chat? from(Map<String, Object?> type, {int id = 5}) =>
        chatFrom({'id': id, 'title': 'T', 'type': type}, me: 7);
    expect(
      from({'@type': 'chatTypeSupergroup', 'is_channel': true})?.kind,
      ChatKind.channel,
    );
    expect(
      from({'@type': 'chatTypeSupergroup', 'is_channel': false})?.kind,
      ChatKind.group,
    );
    expect(from({'@type': 'chatTypeBasicGroup'})?.kind, ChatKind.group);
    expect(from({'@type': 'chatTypePrivate'})?.kind, ChatKind.person);
    final saved = from({'@type': 'chatTypePrivate'}, id: 7);
    expect((saved?.kind, saved?.title), (ChatKind.saved, 'Saved Messages'));
    expect(from({'@type': 'chatTypeSecret'}), isNull);
  });
}

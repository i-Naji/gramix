import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/links.dart';
import 'package:gramix/platform/phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('links of posts, people and invites have a form for the app', () {
    const links = {
      'https://t.me/tapes/12': 'tg://resolve?domain=tapes&post=12',
      'https://t.me/tapes/12?single&comment=4':
          'tg://resolve?single&comment=4&domain=tapes&post=12',
      'https://t.me/tapes/3/12': 'tg://resolve?domain=tapes&thread=3&post=12',
      'https://t.me/c/1234567/12': 'tg://privatepost?channel=1234567&post=12',
      'https://t.me/c/1234567/3/12?t=65':
          'tg://privatepost?t=65&channel=1234567&thread=3&post=12',
      'https://t.me/tapes': 'tg://resolve?domain=tapes',
      'http://telegram.me/tapes/': 'tg://resolve?domain=tapes',
      'https://t.me/+AbC_d-9': 'tg://join?invite=AbC_d-9',
      'https://t.me/joinchat/AbC': 'tg://join?invite=AbC',
    };
    for (final MapEntry(key: web, value: app) in links.entries) {
      final made = appLink(Uri.parse(web))!, wanted = Uri.parse(app);
      expect((made.scheme, made.host), (wanted.scheme, wanted.host));
      expect(made.queryParameters, wanted.queryParameters, reason: web);
    }
  });

  test('other links stay as they are', () {
    for (final link in [
      'https://example.com/tapes/12',
      'https://t.me.example.com/tapes/12',
      'https://t.me/',
      'https://t.me/addstickers/Cats',
      'https://t.me/proxy?server=a&port=1',
      'https://t.me/s/tapes',
      'https://t.me/tapes/s/4',
      'tg://resolve?domain=tapes',
    ]) {
      expect(appLink(Uri.parse(link)), isNull, reason: link);
    }
  });

  group('opening', () {
    const channel = MethodChannel('sh.naji.gramix/phone');
    late List<Object?> asked;
    late bool telegram;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() {
      asked = [];
      telegram = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call.arguments);
        return telegram || !'${call.arguments}'.startsWith('tg:');
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final post = Uri.parse('https://t.me/tapes/12');

    test('Android goes to the app', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(await openLink(post), isTrue);
      expect(asked, ['tg://resolve?domain=tapes&post=12']);
    });

    test('Android without the app gets the page', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      telegram = false;
      expect(await openLink(post), isTrue);
      expect(asked.last, 'https://t.me/tapes/12');
    });

    test('an iPhone finds the app by the web link', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await openLink(post), isTrue);
      expect(asked, ['https://t.me/tapes/12']);
    });
  });
}

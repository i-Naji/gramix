<p align="center">
  <img src="screenshots/banner.jpg" alt="Gramix" width="100%">
</p>

Gramix plays the music that's already in your Telegram chats and channels. It
runs on Android and iPhone.

<p align="center">
  <img src="screenshots/home.png" width="24%" alt="Home">
  <img src="screenshots/chat.png" width="24%" alt="The songs of a channel">
  <img src="screenshots/player.png" width="24%" alt="The player">
  <img src="screenshots/library.png" width="24%" alt="The library">
</p>

It goes through your chats, archived ones too, and puts the songs it finds into
one library. A song starts playing while it's still downloading.

- Browse by chat, artist or Telegram folder.
- Search your library. When you're online, you also get results from Telegram.
- Like songs, and make playlists with songs from different chats.
- Change what plays next, set a sleep timer, or pick a speed for one chat.
- Save songs for offline listening, if the chat allows it.
- Open the post a song came from, or read its caption and comments.
- Back up your likes and playlists to Saved Messages.
- Connect through a SOCKS5, HTTP or MTProto proxy.

To try the player without logging in, tap the headphones on the first page.

## Build

You need [Flutter](https://flutter.dev), and an API ID and hash of your own from
[my.telegram.org](https://my.telegram.org).

```sh
cp config.example.json config.local.json   # put your ID and hash in here
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

For an iPhone, first open `ios/Runner.xcworkspace` in Xcode and choose your
signing team. Don't share the app you build, because your ID and hash are in it.

## About

Gramix is an unofficial app. Telegram didn't make it. It uses
[TDLib](https://github.com/tdlib/td) to talk to Telegram.

The code is under the [GPL-3.0](LICENSE), and the Vazirmatn font is under the
[SIL Open Font License](assets/fonts/OFL.txt). Songs are mixed with the help of
[Beat This!](https://github.com/CPJKU/beat_this), under the
[MIT license](assets/beats/beats.txt).

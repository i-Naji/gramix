import 'package:gramix/data/telegram/request.dart';

typedef Folder = ({int id, String name});

/// The folders in an `updateChatFolders`, in Telegram's order.
List<Folder> foldersFrom(Json update) => [
  for (final folder in update['chat_folders'] as List)
    (
      id: folder['id'] as int,
      name: folder['name']?['text']?['text'] as String? ?? '',
    ),
];

Future<List<int>> chatsIn(Invoke call, int folder) =>
    _chatsIn(call, {'@type': 'chatListFolder', 'chat_folder_id': folder});

Future<List<int>> chatsInArchive(Invoke call) =>
    _chatsIn(call, const {'@type': _archive});

Future<List<int>> allChats(Invoke call) async => [
  ...await _chatsIn(call, const {'@type': 'chatListMain'}),
  ...await chatsInArchive(call),
];

const _archive = 'chatListArchive';

/// Whether an update moves a chat into the archive or out of it.
bool movesArchive(Json update) => switch (update) {
  {
    '@type': 'updateChatAddedToList' || 'updateChatRemovedFromList',
    'chat_list': {'@type': _archive},
  } =>
    true,
  _ => false,
};

Future<List<int>> _chatsIn(Invoke call, Json list) async {
  try {
    // A limit, so it can't go on forever.
    for (var part = 0; part < 100; part++) {
      await call({'@type': 'loadChats', 'chat_list': list, 'limit': 100});
    }
  } on NotFound {
    // All chats are loaded.
  }
  final chats = await call({
    '@type': 'getChats',
    'chat_list': list,
    'limit': 10000,
  });
  return (chats['chat_ids'] as List).cast<int>();
}

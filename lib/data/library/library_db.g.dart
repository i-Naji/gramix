// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'library_db.dart';

// ignore_for_file: type=lint
class $SongsTable extends Songs with TableInfo<$SongsTable, SongRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SongsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  @override
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _messageMeta = const VerificationMeta(
    'message',
  );
  @override
  late final GeneratedColumn<int> message = GeneratedColumn<int>(
    'message',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _uniqueIdMeta = const VerificationMeta(
    'uniqueId',
  );
  @override
  late final GeneratedColumn<String> uniqueId = GeneratedColumn<String>(
    'unique_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _remoteIdMeta = const VerificationMeta(
    'remoteId',
  );
  @override
  late final GeneratedColumn<String> remoteId = GeneratedColumn<String>(
    'remote_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistMeta = const VerificationMeta('artist');
  @override
  late final GeneratedColumn<String> artist = GeneratedColumn<String>(
    'artist',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _whoMeta = const VerificationMeta('who');
  @override
  late final GeneratedColumn<String> who = GeneratedColumn<String>(
    'who',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _mimeMeta = const VerificationMeta('mime');
  @override
  late final GeneratedColumn<String> mime = GeneratedColumn<String>(
    'mime',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMeta = const VerificationMeta(
    'duration',
  );
  @override
  late final GeneratedColumn<int> duration = GeneratedColumn<int>(
    'duration',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<int> date = GeneratedColumn<int>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverMeta = const VerificationMeta('cover');
  @override
  late final GeneratedColumn<Uint8List> cover = GeneratedColumn<Uint8List>(
    'cover',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _wordsMeta = const VerificationMeta('words');
  @override
  late final GeneratedColumn<String> words = GeneratedColumn<String>(
    'words',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _listedMeta = const VerificationMeta('listed');
  @override
  late final GeneratedColumn<bool> listed = GeneratedColumn<bool>(
    'listed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("listed" IN (0, 1))',
    ),
  );
  static const VerificationMeta _viewsMeta = const VerificationMeta('views');
  @override
  late final GeneratedColumn<int> views = GeneratedColumn<int>(
    'views',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _reactionsMeta = const VerificationMeta(
    'reactions',
  );
  @override
  late final GeneratedColumn<int> reactions = GeneratedColumn<int>(
    'reactions',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _emojiMeta = const VerificationMeta('emoji');
  @override
  late final GeneratedColumn<String> emoji = GeneratedColumn<String>(
    'emoji',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    chat,
    message,
    uniqueId,
    remoteId,
    title,
    artist,
    who,
    mime,
    size,
    duration,
    date,
    cover,
    words,
    listed,
    views,
    reactions,
    emoji,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'songs';
  @override
  VerificationContext validateIntegrity(
    Insertable<SongRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    if (data.containsKey('message')) {
      context.handle(
        _messageMeta,
        message.isAcceptableOrUnknown(data['message']!, _messageMeta),
      );
    } else if (isInserting) {
      context.missing(_messageMeta);
    }
    if (data.containsKey('unique_id')) {
      context.handle(
        _uniqueIdMeta,
        uniqueId.isAcceptableOrUnknown(data['unique_id']!, _uniqueIdMeta),
      );
    } else if (isInserting) {
      context.missing(_uniqueIdMeta);
    }
    if (data.containsKey('remote_id')) {
      context.handle(
        _remoteIdMeta,
        remoteId.isAcceptableOrUnknown(data['remote_id']!, _remoteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_remoteIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist')) {
      context.handle(
        _artistMeta,
        artist.isAcceptableOrUnknown(data['artist']!, _artistMeta),
      );
    } else if (isInserting) {
      context.missing(_artistMeta);
    }
    if (data.containsKey('who')) {
      context.handle(
        _whoMeta,
        who.isAcceptableOrUnknown(data['who']!, _whoMeta),
      );
    }
    if (data.containsKey('mime')) {
      context.handle(
        _mimeMeta,
        mime.isAcceptableOrUnknown(data['mime']!, _mimeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeMeta);
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('duration')) {
      context.handle(
        _durationMeta,
        duration.isAcceptableOrUnknown(data['duration']!, _durationMeta),
      );
    } else if (isInserting) {
      context.missing(_durationMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('cover')) {
      context.handle(
        _coverMeta,
        cover.isAcceptableOrUnknown(data['cover']!, _coverMeta),
      );
    }
    if (data.containsKey('words')) {
      context.handle(
        _wordsMeta,
        words.isAcceptableOrUnknown(data['words']!, _wordsMeta),
      );
    } else if (isInserting) {
      context.missing(_wordsMeta);
    }
    if (data.containsKey('listed')) {
      context.handle(
        _listedMeta,
        listed.isAcceptableOrUnknown(data['listed']!, _listedMeta),
      );
    } else if (isInserting) {
      context.missing(_listedMeta);
    }
    if (data.containsKey('views')) {
      context.handle(
        _viewsMeta,
        views.isAcceptableOrUnknown(data['views']!, _viewsMeta),
      );
    }
    if (data.containsKey('reactions')) {
      context.handle(
        _reactionsMeta,
        reactions.isAcceptableOrUnknown(data['reactions']!, _reactionsMeta),
      );
    }
    if (data.containsKey('emoji')) {
      context.handle(
        _emojiMeta,
        emoji.isAcceptableOrUnknown(data['emoji']!, _emojiMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {chat, message};
  @override
  SongRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SongRow(
      chat: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat'],
      )!,
      message: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}message'],
      )!,
      uniqueId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unique_id'],
      )!,
      remoteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remote_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist'],
      )!,
      who: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}who'],
      )!,
      mime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime'],
      )!,
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      duration: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date'],
      )!,
      cover: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}cover'],
      ),
      words: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}words'],
      )!,
      listed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}listed'],
      )!,
      views: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}views'],
      )!,
      reactions: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reactions'],
      )!,
      emoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}emoji'],
      )!,
    );
  }

  @override
  $SongsTable createAlias(String alias) {
    return $SongsTable(attachedDatabase, alias);
  }
}

class SongRow extends DataClass implements Insertable<SongRow> {
  final int chat;
  final int message;

  /// The same for every copy of a file.
  final String uniqueId;
  final String remoteId;
  final String title;
  final String artist;

  /// The artist as [artistKey] has it.
  final String who;
  final String mime;
  final int size;
  final int duration;

  /// Unix seconds.
  final int date;
  final Uint8List? cover;

  /// Title and artist, folded for searching.
  final String words;

  /// Only the newest copy shows up in the list of all songs, and none from an
  /// archived chat while those are hidden.
  final bool listed;

  /// See [Fame].
  final int views;
  final int reactions;
  final String emoji;
  const SongRow({
    required this.chat,
    required this.message,
    required this.uniqueId,
    required this.remoteId,
    required this.title,
    required this.artist,
    required this.who,
    required this.mime,
    required this.size,
    required this.duration,
    required this.date,
    this.cover,
    required this.words,
    required this.listed,
    required this.views,
    required this.reactions,
    required this.emoji,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['chat'] = Variable<int>(chat);
    map['message'] = Variable<int>(message);
    map['unique_id'] = Variable<String>(uniqueId);
    map['remote_id'] = Variable<String>(remoteId);
    map['title'] = Variable<String>(title);
    map['artist'] = Variable<String>(artist);
    map['who'] = Variable<String>(who);
    map['mime'] = Variable<String>(mime);
    map['size'] = Variable<int>(size);
    map['duration'] = Variable<int>(duration);
    map['date'] = Variable<int>(date);
    if (!nullToAbsent || cover != null) {
      map['cover'] = Variable<Uint8List>(cover);
    }
    map['words'] = Variable<String>(words);
    map['listed'] = Variable<bool>(listed);
    map['views'] = Variable<int>(views);
    map['reactions'] = Variable<int>(reactions);
    map['emoji'] = Variable<String>(emoji);
    return map;
  }

  SongsCompanion toCompanion(bool nullToAbsent) {
    return SongsCompanion(
      chat: Value(chat),
      message: Value(message),
      uniqueId: Value(uniqueId),
      remoteId: Value(remoteId),
      title: Value(title),
      artist: Value(artist),
      who: Value(who),
      mime: Value(mime),
      size: Value(size),
      duration: Value(duration),
      date: Value(date),
      cover: cover == null && nullToAbsent
          ? const Value.absent()
          : Value(cover),
      words: Value(words),
      listed: Value(listed),
      views: Value(views),
      reactions: Value(reactions),
      emoji: Value(emoji),
    );
  }

  factory SongRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SongRow(
      chat: serializer.fromJson<int>(json['chat']),
      message: serializer.fromJson<int>(json['message']),
      uniqueId: serializer.fromJson<String>(json['uniqueId']),
      remoteId: serializer.fromJson<String>(json['remoteId']),
      title: serializer.fromJson<String>(json['title']),
      artist: serializer.fromJson<String>(json['artist']),
      who: serializer.fromJson<String>(json['who']),
      mime: serializer.fromJson<String>(json['mime']),
      size: serializer.fromJson<int>(json['size']),
      duration: serializer.fromJson<int>(json['duration']),
      date: serializer.fromJson<int>(json['date']),
      cover: serializer.fromJson<Uint8List?>(json['cover']),
      words: serializer.fromJson<String>(json['words']),
      listed: serializer.fromJson<bool>(json['listed']),
      views: serializer.fromJson<int>(json['views']),
      reactions: serializer.fromJson<int>(json['reactions']),
      emoji: serializer.fromJson<String>(json['emoji']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'chat': serializer.toJson<int>(chat),
      'message': serializer.toJson<int>(message),
      'uniqueId': serializer.toJson<String>(uniqueId),
      'remoteId': serializer.toJson<String>(remoteId),
      'title': serializer.toJson<String>(title),
      'artist': serializer.toJson<String>(artist),
      'who': serializer.toJson<String>(who),
      'mime': serializer.toJson<String>(mime),
      'size': serializer.toJson<int>(size),
      'duration': serializer.toJson<int>(duration),
      'date': serializer.toJson<int>(date),
      'cover': serializer.toJson<Uint8List?>(cover),
      'words': serializer.toJson<String>(words),
      'listed': serializer.toJson<bool>(listed),
      'views': serializer.toJson<int>(views),
      'reactions': serializer.toJson<int>(reactions),
      'emoji': serializer.toJson<String>(emoji),
    };
  }

  SongRow copyWith({
    int? chat,
    int? message,
    String? uniqueId,
    String? remoteId,
    String? title,
    String? artist,
    String? who,
    String? mime,
    int? size,
    int? duration,
    int? date,
    Value<Uint8List?> cover = const Value.absent(),
    String? words,
    bool? listed,
    int? views,
    int? reactions,
    String? emoji,
  }) => SongRow(
    chat: chat ?? this.chat,
    message: message ?? this.message,
    uniqueId: uniqueId ?? this.uniqueId,
    remoteId: remoteId ?? this.remoteId,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    who: who ?? this.who,
    mime: mime ?? this.mime,
    size: size ?? this.size,
    duration: duration ?? this.duration,
    date: date ?? this.date,
    cover: cover.present ? cover.value : this.cover,
    words: words ?? this.words,
    listed: listed ?? this.listed,
    views: views ?? this.views,
    reactions: reactions ?? this.reactions,
    emoji: emoji ?? this.emoji,
  );
  SongRow copyWithCompanion(SongsCompanion data) {
    return SongRow(
      chat: data.chat.present ? data.chat.value : this.chat,
      message: data.message.present ? data.message.value : this.message,
      uniqueId: data.uniqueId.present ? data.uniqueId.value : this.uniqueId,
      remoteId: data.remoteId.present ? data.remoteId.value : this.remoteId,
      title: data.title.present ? data.title.value : this.title,
      artist: data.artist.present ? data.artist.value : this.artist,
      who: data.who.present ? data.who.value : this.who,
      mime: data.mime.present ? data.mime.value : this.mime,
      size: data.size.present ? data.size.value : this.size,
      duration: data.duration.present ? data.duration.value : this.duration,
      date: data.date.present ? data.date.value : this.date,
      cover: data.cover.present ? data.cover.value : this.cover,
      words: data.words.present ? data.words.value : this.words,
      listed: data.listed.present ? data.listed.value : this.listed,
      views: data.views.present ? data.views.value : this.views,
      reactions: data.reactions.present ? data.reactions.value : this.reactions,
      emoji: data.emoji.present ? data.emoji.value : this.emoji,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SongRow(')
          ..write('chat: $chat, ')
          ..write('message: $message, ')
          ..write('uniqueId: $uniqueId, ')
          ..write('remoteId: $remoteId, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('who: $who, ')
          ..write('mime: $mime, ')
          ..write('size: $size, ')
          ..write('duration: $duration, ')
          ..write('date: $date, ')
          ..write('cover: $cover, ')
          ..write('words: $words, ')
          ..write('listed: $listed, ')
          ..write('views: $views, ')
          ..write('reactions: $reactions, ')
          ..write('emoji: $emoji')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    chat,
    message,
    uniqueId,
    remoteId,
    title,
    artist,
    who,
    mime,
    size,
    duration,
    date,
    $driftBlobEquality.hash(cover),
    words,
    listed,
    views,
    reactions,
    emoji,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SongRow &&
          other.chat == this.chat &&
          other.message == this.message &&
          other.uniqueId == this.uniqueId &&
          other.remoteId == this.remoteId &&
          other.title == this.title &&
          other.artist == this.artist &&
          other.who == this.who &&
          other.mime == this.mime &&
          other.size == this.size &&
          other.duration == this.duration &&
          other.date == this.date &&
          $driftBlobEquality.equals(other.cover, this.cover) &&
          other.words == this.words &&
          other.listed == this.listed &&
          other.views == this.views &&
          other.reactions == this.reactions &&
          other.emoji == this.emoji);
}

class SongsCompanion extends UpdateCompanion<SongRow> {
  final Value<int> chat;
  final Value<int> message;
  final Value<String> uniqueId;
  final Value<String> remoteId;
  final Value<String> title;
  final Value<String> artist;
  final Value<String> who;
  final Value<String> mime;
  final Value<int> size;
  final Value<int> duration;
  final Value<int> date;
  final Value<Uint8List?> cover;
  final Value<String> words;
  final Value<bool> listed;
  final Value<int> views;
  final Value<int> reactions;
  final Value<String> emoji;
  final Value<int> rowid;
  const SongsCompanion({
    this.chat = const Value.absent(),
    this.message = const Value.absent(),
    this.uniqueId = const Value.absent(),
    this.remoteId = const Value.absent(),
    this.title = const Value.absent(),
    this.artist = const Value.absent(),
    this.who = const Value.absent(),
    this.mime = const Value.absent(),
    this.size = const Value.absent(),
    this.duration = const Value.absent(),
    this.date = const Value.absent(),
    this.cover = const Value.absent(),
    this.words = const Value.absent(),
    this.listed = const Value.absent(),
    this.views = const Value.absent(),
    this.reactions = const Value.absent(),
    this.emoji = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SongsCompanion.insert({
    required int chat,
    required int message,
    required String uniqueId,
    required String remoteId,
    required String title,
    required String artist,
    this.who = const Value.absent(),
    required String mime,
    required int size,
    required int duration,
    required int date,
    this.cover = const Value.absent(),
    required String words,
    required bool listed,
    this.views = const Value.absent(),
    this.reactions = const Value.absent(),
    this.emoji = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : chat = Value(chat),
       message = Value(message),
       uniqueId = Value(uniqueId),
       remoteId = Value(remoteId),
       title = Value(title),
       artist = Value(artist),
       mime = Value(mime),
       size = Value(size),
       duration = Value(duration),
       date = Value(date),
       words = Value(words),
       listed = Value(listed);
  static Insertable<SongRow> custom({
    Expression<int>? chat,
    Expression<int>? message,
    Expression<String>? uniqueId,
    Expression<String>? remoteId,
    Expression<String>? title,
    Expression<String>? artist,
    Expression<String>? who,
    Expression<String>? mime,
    Expression<int>? size,
    Expression<int>? duration,
    Expression<int>? date,
    Expression<Uint8List>? cover,
    Expression<String>? words,
    Expression<bool>? listed,
    Expression<int>? views,
    Expression<int>? reactions,
    Expression<String>? emoji,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (chat != null) 'chat': chat,
      if (message != null) 'message': message,
      if (uniqueId != null) 'unique_id': uniqueId,
      if (remoteId != null) 'remote_id': remoteId,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (who != null) 'who': who,
      if (mime != null) 'mime': mime,
      if (size != null) 'size': size,
      if (duration != null) 'duration': duration,
      if (date != null) 'date': date,
      if (cover != null) 'cover': cover,
      if (words != null) 'words': words,
      if (listed != null) 'listed': listed,
      if (views != null) 'views': views,
      if (reactions != null) 'reactions': reactions,
      if (emoji != null) 'emoji': emoji,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SongsCompanion copyWith({
    Value<int>? chat,
    Value<int>? message,
    Value<String>? uniqueId,
    Value<String>? remoteId,
    Value<String>? title,
    Value<String>? artist,
    Value<String>? who,
    Value<String>? mime,
    Value<int>? size,
    Value<int>? duration,
    Value<int>? date,
    Value<Uint8List?>? cover,
    Value<String>? words,
    Value<bool>? listed,
    Value<int>? views,
    Value<int>? reactions,
    Value<String>? emoji,
    Value<int>? rowid,
  }) {
    return SongsCompanion(
      chat: chat ?? this.chat,
      message: message ?? this.message,
      uniqueId: uniqueId ?? this.uniqueId,
      remoteId: remoteId ?? this.remoteId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      who: who ?? this.who,
      mime: mime ?? this.mime,
      size: size ?? this.size,
      duration: duration ?? this.duration,
      date: date ?? this.date,
      cover: cover ?? this.cover,
      words: words ?? this.words,
      listed: listed ?? this.listed,
      views: views ?? this.views,
      reactions: reactions ?? this.reactions,
      emoji: emoji ?? this.emoji,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (message.present) {
      map['message'] = Variable<int>(message.value);
    }
    if (uniqueId.present) {
      map['unique_id'] = Variable<String>(uniqueId.value);
    }
    if (remoteId.present) {
      map['remote_id'] = Variable<String>(remoteId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artist.present) {
      map['artist'] = Variable<String>(artist.value);
    }
    if (who.present) {
      map['who'] = Variable<String>(who.value);
    }
    if (mime.present) {
      map['mime'] = Variable<String>(mime.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (duration.present) {
      map['duration'] = Variable<int>(duration.value);
    }
    if (date.present) {
      map['date'] = Variable<int>(date.value);
    }
    if (cover.present) {
      map['cover'] = Variable<Uint8List>(cover.value);
    }
    if (words.present) {
      map['words'] = Variable<String>(words.value);
    }
    if (listed.present) {
      map['listed'] = Variable<bool>(listed.value);
    }
    if (views.present) {
      map['views'] = Variable<int>(views.value);
    }
    if (reactions.present) {
      map['reactions'] = Variable<int>(reactions.value);
    }
    if (emoji.present) {
      map['emoji'] = Variable<String>(emoji.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SongsCompanion(')
          ..write('chat: $chat, ')
          ..write('message: $message, ')
          ..write('uniqueId: $uniqueId, ')
          ..write('remoteId: $remoteId, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('who: $who, ')
          ..write('mime: $mime, ')
          ..write('size: $size, ')
          ..write('duration: $duration, ')
          ..write('date: $date, ')
          ..write('cover: $cover, ')
          ..write('words: $words, ')
          ..write('listed: $listed, ')
          ..write('views: $views, ')
          ..write('reactions: $reactions, ')
          ..write('emoji: $emoji, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChatsTable extends Chats with TableInfo<$ChatsTable, ChatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _olderMeta = const VerificationMeta('older');
  @override
  late final GeneratedColumn<int> older = GeneratedColumn<int>(
    'older',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<int> total = GeneratedColumn<int>(
    'total',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _keepAllMeta = const VerificationMeta(
    'keepAll',
  );
  @override
  late final GeneratedColumn<bool> keepAll = GeneratedColumn<bool>(
    'keep_all',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("keep_all" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  late final GeneratedColumnWithTypeConverter<ChatKind, int> kind =
      GeneratedColumn<int>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      ).withConverter<ChatKind>($ChatsTable.$converterkind);
  static const VerificationMeta _photoMeta = const VerificationMeta('photo');
  @override
  late final GeneratedColumn<Uint8List> photo = GeneratedColumn<Uint8List>(
    'photo',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    older,
    total,
    keepAll,
    kind,
    photo,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('older')) {
      context.handle(
        _olderMeta,
        older.isAcceptableOrUnknown(data['older']!, _olderMeta),
      );
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    }
    if (data.containsKey('keep_all')) {
      context.handle(
        _keepAllMeta,
        keepAll.isAcceptableOrUnknown(data['keep_all']!, _keepAllMeta),
      );
    }
    if (data.containsKey('photo')) {
      context.handle(
        _photoMeta,
        photo.isAcceptableOrUnknown(data['photo']!, _photoMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ChatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      older: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}older'],
      ),
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total'],
      ),
      keepAll: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}keep_all'],
      )!,
      kind: $ChatsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}kind'],
        )!,
      ),
      photo: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}photo'],
      ),
    );
  }

  @override
  $ChatsTable createAlias(String alias) {
    return $ChatsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ChatKind, int, int> $converterkind =
      const EnumIndexConverter<ChatKind>(ChatKind.values);
}

class ChatRow extends DataClass implements Insertable<ChatRow> {
  final int id;
  final String title;

  /// All songs from this message on are here, and the search for older ones goes
  /// on before it. 0 when we have not looked yet, null once we have every song,
  /// and -1 for a chat you are not in.
  final int? older;

  /// How many songs Telegram says it has.
  final int? total;

  /// Every song belongs on the phone, and not only the newest.
  final bool keepAll;
  final ChatKind kind;
  final Uint8List? photo;
  const ChatRow({
    required this.id,
    required this.title,
    this.older,
    this.total,
    required this.keepAll,
    required this.kind,
    this.photo,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || older != null) {
      map['older'] = Variable<int>(older);
    }
    if (!nullToAbsent || total != null) {
      map['total'] = Variable<int>(total);
    }
    map['keep_all'] = Variable<bool>(keepAll);
    {
      map['kind'] = Variable<int>($ChatsTable.$converterkind.toSql(kind));
    }
    if (!nullToAbsent || photo != null) {
      map['photo'] = Variable<Uint8List>(photo);
    }
    return map;
  }

  ChatsCompanion toCompanion(bool nullToAbsent) {
    return ChatsCompanion(
      id: Value(id),
      title: Value(title),
      older: older == null && nullToAbsent
          ? const Value.absent()
          : Value(older),
      total: total == null && nullToAbsent
          ? const Value.absent()
          : Value(total),
      keepAll: Value(keepAll),
      kind: Value(kind),
      photo: photo == null && nullToAbsent
          ? const Value.absent()
          : Value(photo),
    );
  }

  factory ChatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatRow(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      older: serializer.fromJson<int?>(json['older']),
      total: serializer.fromJson<int?>(json['total']),
      keepAll: serializer.fromJson<bool>(json['keepAll']),
      kind: $ChatsTable.$converterkind.fromJson(
        serializer.fromJson<int>(json['kind']),
      ),
      photo: serializer.fromJson<Uint8List?>(json['photo']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'older': serializer.toJson<int?>(older),
      'total': serializer.toJson<int?>(total),
      'keepAll': serializer.toJson<bool>(keepAll),
      'kind': serializer.toJson<int>($ChatsTable.$converterkind.toJson(kind)),
      'photo': serializer.toJson<Uint8List?>(photo),
    };
  }

  ChatRow copyWith({
    int? id,
    String? title,
    Value<int?> older = const Value.absent(),
    Value<int?> total = const Value.absent(),
    bool? keepAll,
    ChatKind? kind,
    Value<Uint8List?> photo = const Value.absent(),
  }) => ChatRow(
    id: id ?? this.id,
    title: title ?? this.title,
    older: older.present ? older.value : this.older,
    total: total.present ? total.value : this.total,
    keepAll: keepAll ?? this.keepAll,
    kind: kind ?? this.kind,
    photo: photo.present ? photo.value : this.photo,
  );
  ChatRow copyWithCompanion(ChatsCompanion data) {
    return ChatRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      older: data.older.present ? data.older.value : this.older,
      total: data.total.present ? data.total.value : this.total,
      keepAll: data.keepAll.present ? data.keepAll.value : this.keepAll,
      kind: data.kind.present ? data.kind.value : this.kind,
      photo: data.photo.present ? data.photo.value : this.photo,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('older: $older, ')
          ..write('total: $total, ')
          ..write('keepAll: $keepAll, ')
          ..write('kind: $kind, ')
          ..write('photo: $photo')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    older,
    total,
    keepAll,
    kind,
    $driftBlobEquality.hash(photo),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.older == this.older &&
          other.total == this.total &&
          other.keepAll == this.keepAll &&
          other.kind == this.kind &&
          $driftBlobEquality.equals(other.photo, this.photo));
}

class ChatsCompanion extends UpdateCompanion<ChatRow> {
  final Value<int> id;
  final Value<String> title;
  final Value<int?> older;
  final Value<int?> total;
  final Value<bool> keepAll;
  final Value<ChatKind> kind;
  final Value<Uint8List?> photo;
  const ChatsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.older = const Value.absent(),
    this.total = const Value.absent(),
    this.keepAll = const Value.absent(),
    this.kind = const Value.absent(),
    this.photo = const Value.absent(),
  });
  ChatsCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    this.older = const Value.absent(),
    this.total = const Value.absent(),
    this.keepAll = const Value.absent(),
    this.kind = const Value.absent(),
    this.photo = const Value.absent(),
  }) : title = Value(title);
  static Insertable<ChatRow> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<int>? older,
    Expression<int>? total,
    Expression<bool>? keepAll,
    Expression<int>? kind,
    Expression<Uint8List>? photo,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (older != null) 'older': older,
      if (total != null) 'total': total,
      if (keepAll != null) 'keep_all': keepAll,
      if (kind != null) 'kind': kind,
      if (photo != null) 'photo': photo,
    });
  }

  ChatsCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<int?>? older,
    Value<int?>? total,
    Value<bool>? keepAll,
    Value<ChatKind>? kind,
    Value<Uint8List?>? photo,
  }) {
    return ChatsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      older: older ?? this.older,
      total: total ?? this.total,
      keepAll: keepAll ?? this.keepAll,
      kind: kind ?? this.kind,
      photo: photo ?? this.photo,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (older.present) {
      map['older'] = Variable<int>(older.value);
    }
    if (total.present) {
      map['total'] = Variable<int>(total.value);
    }
    if (keepAll.present) {
      map['keep_all'] = Variable<bool>(keepAll.value);
    }
    if (kind.present) {
      map['kind'] = Variable<int>($ChatsTable.$converterkind.toSql(kind.value));
    }
    if (photo.present) {
      map['photo'] = Variable<Uint8List>(photo.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('older: $older, ')
          ..write('total: $total, ')
          ..write('keepAll: $keepAll, ')
          ..write('kind: $kind, ')
          ..write('photo: $photo')
          ..write(')'))
        .toString();
  }
}

class $LikesTable extends Likes with TableInfo<$LikesTable, Like> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LikesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<int> date = GeneratedColumn<int>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [file, date];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'likes';
  @override
  VerificationContext validateIntegrity(
    Insertable<Like> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('file')) {
      context.handle(
        _fileMeta,
        file.isAcceptableOrUnknown(data['file']!, _fileMeta),
      );
    } else if (isInserting) {
      context.missing(_fileMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {file};
  @override
  Like map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Like(
      file: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date'],
      )!,
    );
  }

  @override
  $LikesTable createAlias(String alias) {
    return $LikesTable(attachedDatabase, alias);
  }
}

class Like extends DataClass implements Insertable<Like> {
  final String file;
  final int date;
  const Like({required this.file, required this.date});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['file'] = Variable<String>(file);
    map['date'] = Variable<int>(date);
    return map;
  }

  LikesCompanion toCompanion(bool nullToAbsent) {
    return LikesCompanion(file: Value(file), date: Value(date));
  }

  factory Like.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Like(
      file: serializer.fromJson<String>(json['file']),
      date: serializer.fromJson<int>(json['date']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'file': serializer.toJson<String>(file),
      'date': serializer.toJson<int>(date),
    };
  }

  Like copyWith({String? file, int? date}) =>
      Like(file: file ?? this.file, date: date ?? this.date);
  Like copyWithCompanion(LikesCompanion data) {
    return Like(
      file: data.file.present ? data.file.value : this.file,
      date: data.date.present ? data.date.value : this.date,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Like(')
          ..write('file: $file, ')
          ..write('date: $date')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(file, date);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Like && other.file == this.file && other.date == this.date);
}

class LikesCompanion extends UpdateCompanion<Like> {
  final Value<String> file;
  final Value<int> date;
  final Value<int> rowid;
  const LikesCompanion({
    this.file = const Value.absent(),
    this.date = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LikesCompanion.insert({
    required String file,
    required int date,
    this.rowid = const Value.absent(),
  }) : file = Value(file),
       date = Value(date);
  static Insertable<Like> custom({
    Expression<String>? file,
    Expression<int>? date,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (file != null) 'file': file,
      if (date != null) 'date': date,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LikesCompanion copyWith({
    Value<String>? file,
    Value<int>? date,
    Value<int>? rowid,
  }) {
    return LikesCompanion(
      file: file ?? this.file,
      date: date ?? this.date,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (date.present) {
      map['date'] = Variable<int>(date.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LikesCompanion(')
          ..write('file: $file, ')
          ..write('date: $date, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlaysTable extends Plays with TableInfo<$PlaysTable, Play> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [file, at];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'plays';
  @override
  VerificationContext validateIntegrity(
    Insertable<Play> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('file')) {
      context.handle(
        _fileMeta,
        file.isAcceptableOrUnknown(data['file']!, _fileMeta),
      );
    } else if (isInserting) {
      context.missing(_fileMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {file};
  @override
  Play map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Play(
      file: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $PlaysTable createAlias(String alias) {
    return $PlaysTable(attachedDatabase, alias);
  }
}

class Play extends DataClass implements Insertable<Play> {
  final String file;
  final int at;
  const Play({required this.file, required this.at});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['file'] = Variable<String>(file);
    map['at'] = Variable<int>(at);
    return map;
  }

  PlaysCompanion toCompanion(bool nullToAbsent) {
    return PlaysCompanion(file: Value(file), at: Value(at));
  }

  factory Play.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Play(
      file: serializer.fromJson<String>(json['file']),
      at: serializer.fromJson<int>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'file': serializer.toJson<String>(file),
      'at': serializer.toJson<int>(at),
    };
  }

  Play copyWith({String? file, int? at}) =>
      Play(file: file ?? this.file, at: at ?? this.at);
  Play copyWithCompanion(PlaysCompanion data) {
    return Play(
      file: data.file.present ? data.file.value : this.file,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Play(')
          ..write('file: $file, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(file, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Play && other.file == this.file && other.at == this.at);
}

class PlaysCompanion extends UpdateCompanion<Play> {
  final Value<String> file;
  final Value<int> at;
  final Value<int> rowid;
  const PlaysCompanion({
    this.file = const Value.absent(),
    this.at = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlaysCompanion.insert({
    required String file,
    required int at,
    this.rowid = const Value.absent(),
  }) : file = Value(file),
       at = Value(at);
  static Insertable<Play> custom({
    Expression<String>? file,
    Expression<int>? at,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (file != null) 'file': file,
      if (at != null) 'at': at,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlaysCompanion copyWith({
    Value<String>? file,
    Value<int>? at,
    Value<int>? rowid,
  }) {
    return PlaysCompanion(
      file: file ?? this.file,
      at: at ?? this.at,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaysCompanion(')
          ..write('file: $file, ')
          ..write('at: $at, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ListensTable extends Listens with TableInfo<$ListensTable, ListenRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ListensTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, file, at];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'listens';
  @override
  VerificationContext validateIntegrity(
    Insertable<ListenRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('file')) {
      context.handle(
        _fileMeta,
        file.isAcceptableOrUnknown(data['file']!, _fileMeta),
      );
    } else if (isInserting) {
      context.missing(_fileMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ListenRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ListenRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      file: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $ListensTable createAlias(String alias) {
    return $ListensTable(attachedDatabase, alias);
  }
}

class ListenRow extends DataClass implements Insertable<ListenRow> {
  final int id;
  final String file;
  final int at;
  const ListenRow({required this.id, required this.file, required this.at});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['file'] = Variable<String>(file);
    map['at'] = Variable<int>(at);
    return map;
  }

  ListensCompanion toCompanion(bool nullToAbsent) {
    return ListensCompanion(id: Value(id), file: Value(file), at: Value(at));
  }

  factory ListenRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ListenRow(
      id: serializer.fromJson<int>(json['id']),
      file: serializer.fromJson<String>(json['file']),
      at: serializer.fromJson<int>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'file': serializer.toJson<String>(file),
      'at': serializer.toJson<int>(at),
    };
  }

  ListenRow copyWith({int? id, String? file, int? at}) =>
      ListenRow(id: id ?? this.id, file: file ?? this.file, at: at ?? this.at);
  ListenRow copyWithCompanion(ListensCompanion data) {
    return ListenRow(
      id: data.id.present ? data.id.value : this.id,
      file: data.file.present ? data.file.value : this.file,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ListenRow(')
          ..write('id: $id, ')
          ..write('file: $file, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, file, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ListenRow &&
          other.id == this.id &&
          other.file == this.file &&
          other.at == this.at);
}

class ListensCompanion extends UpdateCompanion<ListenRow> {
  final Value<int> id;
  final Value<String> file;
  final Value<int> at;
  const ListensCompanion({
    this.id = const Value.absent(),
    this.file = const Value.absent(),
    this.at = const Value.absent(),
  });
  ListensCompanion.insert({
    this.id = const Value.absent(),
    required String file,
    required int at,
  }) : file = Value(file),
       at = Value(at);
  static Insertable<ListenRow> custom({
    Expression<int>? id,
    Expression<String>? file,
    Expression<int>? at,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (file != null) 'file': file,
      if (at != null) 'at': at,
    });
  }

  ListensCompanion copyWith({
    Value<int>? id,
    Value<String>? file,
    Value<int>? at,
  }) {
    return ListensCompanion(
      id: id ?? this.id,
      file: file ?? this.file,
      at: at ?? this.at,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ListensCompanion(')
          ..write('id: $id, ')
          ..write('file: $file, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }
}

class $PlaylistsTable extends Playlists
    with TableInfo<$PlaylistsTable, PlaylistRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlists';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PlaylistRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
    );
  }

  @override
  $PlaylistsTable createAlias(String alias) {
    return $PlaylistsTable(attachedDatabase, alias);
  }
}

class PlaylistRow extends DataClass implements Insertable<PlaylistRow> {
  final int id;
  final String name;
  const PlaylistRow({required this.id, required this.name});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    return map;
  }

  PlaylistsCompanion toCompanion(bool nullToAbsent) {
    return PlaylistsCompanion(id: Value(id), name: Value(name));
  }

  factory PlaylistRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
    };
  }

  PlaylistRow copyWith({int? id, String? name}) =>
      PlaylistRow(id: id ?? this.id, name: name ?? this.name);
  PlaylistRow copyWithCompanion(PlaylistsCompanion data) {
    return PlaylistRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistRow(')
          ..write('id: $id, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistRow && other.id == this.id && other.name == this.name);
}

class PlaylistsCompanion extends UpdateCompanion<PlaylistRow> {
  final Value<int> id;
  final Value<String> name;
  const PlaylistsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
  });
  PlaylistsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
  }) : name = Value(name);
  static Insertable<PlaylistRow> custom({
    Expression<int>? id,
    Expression<String>? name,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
    });
  }

  PlaylistsCompanion copyWith({Value<int>? id, Value<String>? name}) {
    return PlaylistsCompanion(id: id ?? this.id, name: name ?? this.name);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }
}

class $PlaylistSongsTable extends PlaylistSongs
    with TableInfo<$PlaylistSongsTable, PlaylistSong> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistSongsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _playlistMeta = const VerificationMeta(
    'playlist',
  );
  @override
  late final GeneratedColumn<int> playlist = GeneratedColumn<int>(
    'playlist',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [playlist, file, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlist_songs';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistSong> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('playlist')) {
      context.handle(
        _playlistMeta,
        playlist.isAcceptableOrUnknown(data['playlist']!, _playlistMeta),
      );
    } else if (isInserting) {
      context.missing(_playlistMeta);
    }
    if (data.containsKey('file')) {
      context.handle(
        _fileMeta,
        file.isAcceptableOrUnknown(data['file']!, _fileMeta),
      );
    } else if (isInserting) {
      context.missing(_fileMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {playlist, file};
  @override
  PlaylistSong map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistSong(
      playlist: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}playlist'],
      )!,
      file: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $PlaylistSongsTable createAlias(String alias) {
    return $PlaylistSongsTable(attachedDatabase, alias);
  }
}

class PlaylistSong extends DataClass implements Insertable<PlaylistSong> {
  final int playlist;
  final String file;

  /// Its place in the playlist, from low to high.
  final int position;
  const PlaylistSong({
    required this.playlist,
    required this.file,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['playlist'] = Variable<int>(playlist);
    map['file'] = Variable<String>(file);
    map['position'] = Variable<int>(position);
    return map;
  }

  PlaylistSongsCompanion toCompanion(bool nullToAbsent) {
    return PlaylistSongsCompanion(
      playlist: Value(playlist),
      file: Value(file),
      position: Value(position),
    );
  }

  factory PlaylistSong.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistSong(
      playlist: serializer.fromJson<int>(json['playlist']),
      file: serializer.fromJson<String>(json['file']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'playlist': serializer.toJson<int>(playlist),
      'file': serializer.toJson<String>(file),
      'position': serializer.toJson<int>(position),
    };
  }

  PlaylistSong copyWith({int? playlist, String? file, int? position}) =>
      PlaylistSong(
        playlist: playlist ?? this.playlist,
        file: file ?? this.file,
        position: position ?? this.position,
      );
  PlaylistSong copyWithCompanion(PlaylistSongsCompanion data) {
    return PlaylistSong(
      playlist: data.playlist.present ? data.playlist.value : this.playlist,
      file: data.file.present ? data.file.value : this.file,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistSong(')
          ..write('playlist: $playlist, ')
          ..write('file: $file, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(playlist, file, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistSong &&
          other.playlist == this.playlist &&
          other.file == this.file &&
          other.position == this.position);
}

class PlaylistSongsCompanion extends UpdateCompanion<PlaylistSong> {
  final Value<int> playlist;
  final Value<String> file;
  final Value<int> position;
  final Value<int> rowid;
  const PlaylistSongsCompanion({
    this.playlist = const Value.absent(),
    this.file = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlaylistSongsCompanion.insert({
    required int playlist,
    required String file,
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : playlist = Value(playlist),
       file = Value(file);
  static Insertable<PlaylistSong> custom({
    Expression<int>? playlist,
    Expression<String>? file,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (playlist != null) 'playlist': playlist,
      if (file != null) 'file': file,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlaylistSongsCompanion copyWith({
    Value<int>? playlist,
    Value<String>? file,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return PlaylistSongsCompanion(
      playlist: playlist ?? this.playlist,
      file: file ?? this.file,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (playlist.present) {
      map['playlist'] = Variable<int>(playlist.value);
    }
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistSongsCompanion(')
          ..write('playlist: $playlist, ')
          ..write('file: $file, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FoldersTable extends Folders with TableInfo<$FoldersTable, FolderRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FoldersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _placeMeta = const VerificationMeta('place');
  @override
  late final GeneratedColumn<int> place = GeneratedColumn<int>(
    'place',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, place];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'folders';
  @override
  VerificationContext validateIntegrity(
    Insertable<FolderRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('place')) {
      context.handle(
        _placeMeta,
        place.isAcceptableOrUnknown(data['place']!, _placeMeta),
      );
    } else if (isInserting) {
      context.missing(_placeMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FolderRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FolderRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      place: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}place'],
      )!,
    );
  }

  @override
  $FoldersTable createAlias(String alias) {
    return $FoldersTable(attachedDatabase, alias);
  }
}

class FolderRow extends DataClass implements Insertable<FolderRow> {
  final int id;
  final String name;
  final int place;
  const FolderRow({required this.id, required this.name, required this.place});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['place'] = Variable<int>(place);
    return map;
  }

  FoldersCompanion toCompanion(bool nullToAbsent) {
    return FoldersCompanion(
      id: Value(id),
      name: Value(name),
      place: Value(place),
    );
  }

  factory FolderRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FolderRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      place: serializer.fromJson<int>(json['place']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'place': serializer.toJson<int>(place),
    };
  }

  FolderRow copyWith({int? id, String? name, int? place}) => FolderRow(
    id: id ?? this.id,
    name: name ?? this.name,
    place: place ?? this.place,
  );
  FolderRow copyWithCompanion(FoldersCompanion data) {
    return FolderRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      place: data.place.present ? data.place.value : this.place,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FolderRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('place: $place')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, place);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FolderRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.place == this.place);
}

class FoldersCompanion extends UpdateCompanion<FolderRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<int> place;
  const FoldersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.place = const Value.absent(),
  });
  FoldersCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    required int place,
  }) : name = Value(name),
       place = Value(place);
  static Insertable<FolderRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<int>? place,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (place != null) 'place': place,
    });
  }

  FoldersCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<int>? place,
  }) {
    return FoldersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      place: place ?? this.place,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (place.present) {
      map['place'] = Variable<int>(place.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FoldersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('place: $place')
          ..write(')'))
        .toString();
  }
}

class $FolderChatsTable extends FolderChats
    with TableInfo<$FolderChatsTable, FolderChat> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FolderChatsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _folderMeta = const VerificationMeta('folder');
  @override
  late final GeneratedColumn<int> folder = GeneratedColumn<int>(
    'folder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  @override
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [folder, chat];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'folder_chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<FolderChat> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('folder')) {
      context.handle(
        _folderMeta,
        folder.isAcceptableOrUnknown(data['folder']!, _folderMeta),
      );
    } else if (isInserting) {
      context.missing(_folderMeta);
    }
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {folder, chat};
  @override
  FolderChat map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FolderChat(
      folder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}folder'],
      )!,
      chat: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat'],
      )!,
    );
  }

  @override
  $FolderChatsTable createAlias(String alias) {
    return $FolderChatsTable(attachedDatabase, alias);
  }
}

class FolderChat extends DataClass implements Insertable<FolderChat> {
  final int folder;
  final int chat;
  const FolderChat({required this.folder, required this.chat});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['folder'] = Variable<int>(folder);
    map['chat'] = Variable<int>(chat);
    return map;
  }

  FolderChatsCompanion toCompanion(bool nullToAbsent) {
    return FolderChatsCompanion(folder: Value(folder), chat: Value(chat));
  }

  factory FolderChat.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FolderChat(
      folder: serializer.fromJson<int>(json['folder']),
      chat: serializer.fromJson<int>(json['chat']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'folder': serializer.toJson<int>(folder),
      'chat': serializer.toJson<int>(chat),
    };
  }

  FolderChat copyWith({int? folder, int? chat}) =>
      FolderChat(folder: folder ?? this.folder, chat: chat ?? this.chat);
  FolderChat copyWithCompanion(FolderChatsCompanion data) {
    return FolderChat(
      folder: data.folder.present ? data.folder.value : this.folder,
      chat: data.chat.present ? data.chat.value : this.chat,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FolderChat(')
          ..write('folder: $folder, ')
          ..write('chat: $chat')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(folder, chat);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FolderChat &&
          other.folder == this.folder &&
          other.chat == this.chat);
}

class FolderChatsCompanion extends UpdateCompanion<FolderChat> {
  final Value<int> folder;
  final Value<int> chat;
  final Value<int> rowid;
  const FolderChatsCompanion({
    this.folder = const Value.absent(),
    this.chat = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FolderChatsCompanion.insert({
    required int folder,
    required int chat,
    this.rowid = const Value.absent(),
  }) : folder = Value(folder),
       chat = Value(chat);
  static Insertable<FolderChat> custom({
    Expression<int>? folder,
    Expression<int>? chat,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (folder != null) 'folder': folder,
      if (chat != null) 'chat': chat,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FolderChatsCompanion copyWith({
    Value<int>? folder,
    Value<int>? chat,
    Value<int>? rowid,
  }) {
    return FolderChatsCompanion(
      folder: folder ?? this.folder,
      chat: chat ?? this.chat,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (folder.present) {
      map['folder'] = Variable<int>(folder.value);
    }
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FolderChatsCompanion(')
          ..write('folder: $folder, ')
          ..write('chat: $chat, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadsTable extends Downloads
    with TableInfo<$DownloadsTable, DownloadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverMeta = const VerificationMeta('cover');
  @override
  late final GeneratedColumn<String> cover = GeneratedColumn<String>(
    'cover',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _problemMeta = const VerificationMeta(
    'problem',
  );
  @override
  late final GeneratedColumn<String> problem = GeneratedColumn<String>(
    'problem',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [file, at, name, cover, size, problem];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'downloads';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('file')) {
      context.handle(
        _fileMeta,
        file.isAcceptableOrUnknown(data['file']!, _fileMeta),
      );
    } else if (isInserting) {
      context.missing(_fileMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('cover')) {
      context.handle(
        _coverMeta,
        cover.isAcceptableOrUnknown(data['cover']!, _coverMeta),
      );
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    }
    if (data.containsKey('problem')) {
      context.handle(
        _problemMeta,
        problem.isAcceptableOrUnknown(data['problem']!, _problemMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {file};
  @override
  DownloadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadRow(
      file: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      cover: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover'],
      ),
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      ),
      problem: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}problem'],
      ),
    );
  }

  @override
  $DownloadsTable createAlias(String alias) {
    return $DownloadsTable(attachedDatabase, alias);
  }
}

class DownloadRow extends DataClass implements Insertable<DownloadRow> {
  final String file;
  final int at;

  /// The names on the phone. Null until the song is there.
  final String? name;
  final String? cover;

  /// How big the file is. One of another size isn't this song.
  final int? size;

  /// Why it can't be saved.
  final String? problem;
  const DownloadRow({
    required this.file,
    required this.at,
    this.name,
    this.cover,
    this.size,
    this.problem,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['file'] = Variable<String>(file);
    map['at'] = Variable<int>(at);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    if (!nullToAbsent || cover != null) {
      map['cover'] = Variable<String>(cover);
    }
    if (!nullToAbsent || size != null) {
      map['size'] = Variable<int>(size);
    }
    if (!nullToAbsent || problem != null) {
      map['problem'] = Variable<String>(problem);
    }
    return map;
  }

  DownloadsCompanion toCompanion(bool nullToAbsent) {
    return DownloadsCompanion(
      file: Value(file),
      at: Value(at),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      cover: cover == null && nullToAbsent
          ? const Value.absent()
          : Value(cover),
      size: size == null && nullToAbsent ? const Value.absent() : Value(size),
      problem: problem == null && nullToAbsent
          ? const Value.absent()
          : Value(problem),
    );
  }

  factory DownloadRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadRow(
      file: serializer.fromJson<String>(json['file']),
      at: serializer.fromJson<int>(json['at']),
      name: serializer.fromJson<String?>(json['name']),
      cover: serializer.fromJson<String?>(json['cover']),
      size: serializer.fromJson<int?>(json['size']),
      problem: serializer.fromJson<String?>(json['problem']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'file': serializer.toJson<String>(file),
      'at': serializer.toJson<int>(at),
      'name': serializer.toJson<String?>(name),
      'cover': serializer.toJson<String?>(cover),
      'size': serializer.toJson<int?>(size),
      'problem': serializer.toJson<String?>(problem),
    };
  }

  DownloadRow copyWith({
    String? file,
    int? at,
    Value<String?> name = const Value.absent(),
    Value<String?> cover = const Value.absent(),
    Value<int?> size = const Value.absent(),
    Value<String?> problem = const Value.absent(),
  }) => DownloadRow(
    file: file ?? this.file,
    at: at ?? this.at,
    name: name.present ? name.value : this.name,
    cover: cover.present ? cover.value : this.cover,
    size: size.present ? size.value : this.size,
    problem: problem.present ? problem.value : this.problem,
  );
  DownloadRow copyWithCompanion(DownloadsCompanion data) {
    return DownloadRow(
      file: data.file.present ? data.file.value : this.file,
      at: data.at.present ? data.at.value : this.at,
      name: data.name.present ? data.name.value : this.name,
      cover: data.cover.present ? data.cover.value : this.cover,
      size: data.size.present ? data.size.value : this.size,
      problem: data.problem.present ? data.problem.value : this.problem,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadRow(')
          ..write('file: $file, ')
          ..write('at: $at, ')
          ..write('name: $name, ')
          ..write('cover: $cover, ')
          ..write('size: $size, ')
          ..write('problem: $problem')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(file, at, name, cover, size, problem);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadRow &&
          other.file == this.file &&
          other.at == this.at &&
          other.name == this.name &&
          other.cover == this.cover &&
          other.size == this.size &&
          other.problem == this.problem);
}

class DownloadsCompanion extends UpdateCompanion<DownloadRow> {
  final Value<String> file;
  final Value<int> at;
  final Value<String?> name;
  final Value<String?> cover;
  final Value<int?> size;
  final Value<String?> problem;
  final Value<int> rowid;
  const DownloadsCompanion({
    this.file = const Value.absent(),
    this.at = const Value.absent(),
    this.name = const Value.absent(),
    this.cover = const Value.absent(),
    this.size = const Value.absent(),
    this.problem = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadsCompanion.insert({
    required String file,
    required int at,
    this.name = const Value.absent(),
    this.cover = const Value.absent(),
    this.size = const Value.absent(),
    this.problem = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : file = Value(file),
       at = Value(at);
  static Insertable<DownloadRow> custom({
    Expression<String>? file,
    Expression<int>? at,
    Expression<String>? name,
    Expression<String>? cover,
    Expression<int>? size,
    Expression<String>? problem,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (file != null) 'file': file,
      if (at != null) 'at': at,
      if (name != null) 'name': name,
      if (cover != null) 'cover': cover,
      if (size != null) 'size': size,
      if (problem != null) 'problem': problem,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadsCompanion copyWith({
    Value<String>? file,
    Value<int>? at,
    Value<String?>? name,
    Value<String?>? cover,
    Value<int?>? size,
    Value<String?>? problem,
    Value<int>? rowid,
  }) {
    return DownloadsCompanion(
      file: file ?? this.file,
      at: at ?? this.at,
      name: name ?? this.name,
      cover: cover ?? this.cover,
      size: size ?? this.size,
      problem: problem ?? this.problem,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (cover.present) {
      map['cover'] = Variable<String>(cover.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (problem.present) {
      map['problem'] = Variable<String>(problem.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadsCompanion(')
          ..write('file: $file, ')
          ..write('at: $at, ')
          ..write('name: $name, ')
          ..write('cover: $cover, ')
          ..write('size: $size, ')
          ..write('problem: $problem, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncStateTable extends SyncState
    with TableInfo<$SyncStateTable, SyncRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nextMeta = const VerificationMeta('next');
  @override
  late final GeneratedColumn<String> next = GeneratedColumn<String>(
    'next',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _sinceMeta = const VerificationMeta('since');
  @override
  late final GeneratedColumn<int> since = GeneratedColumn<int>(
    'since',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _startedMeta = const VerificationMeta(
    'started',
  );
  @override
  late final GeneratedColumn<int> started = GeneratedColumn<int>(
    'started',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _syncedMeta = const VerificationMeta('synced');
  @override
  late final GeneratedColumn<int> synced = GeneratedColumn<int>(
    'synced',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hideArchiveMeta = const VerificationMeta(
    'hideArchive',
  );
  @override
  late final GeneratedColumn<bool> hideArchive = GeneratedColumn<bool>(
    'hide_archive',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("hide_archive" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    next,
    since,
    started,
    synced,
    hideArchive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('next')) {
      context.handle(
        _nextMeta,
        next.isAcceptableOrUnknown(data['next']!, _nextMeta),
      );
    }
    if (data.containsKey('since')) {
      context.handle(
        _sinceMeta,
        since.isAcceptableOrUnknown(data['since']!, _sinceMeta),
      );
    }
    if (data.containsKey('started')) {
      context.handle(
        _startedMeta,
        started.isAcceptableOrUnknown(data['started']!, _startedMeta),
      );
    }
    if (data.containsKey('synced')) {
      context.handle(
        _syncedMeta,
        synced.isAcceptableOrUnknown(data['synced']!, _syncedMeta),
      );
    }
    if (data.containsKey('hide_archive')) {
      context.handle(
        _hideArchiveMeta,
        hideArchive.isAcceptableOrUnknown(
          data['hide_archive']!,
          _hideArchiveMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      next: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}next'],
      )!,
      since: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}since'],
      )!,
      started: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}started'],
      )!,
      synced: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced'],
      )!,
      hideArchive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}hide_archive'],
      )!,
    );
  }

  @override
  $SyncStateTable createAlias(String alias) {
    return $SyncStateTable(attachedDatabase, alias);
  }
}

class SyncRow extends DataClass implements Insertable<SyncRow> {
  final int id;

  /// Where Telegram's search goes on. Empty at the start.
  final String next;

  /// The run only looks at messages from this time on.
  final int since;

  /// When the current run started. Zero while none is running.
  final int started;

  /// When the last finished run started. Zero before the first one.
  final int synced;

  /// Songs from archived chats stay out of the lists.
  final bool hideArchive;
  const SyncRow({
    required this.id,
    required this.next,
    required this.since,
    required this.started,
    required this.synced,
    required this.hideArchive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['next'] = Variable<String>(next);
    map['since'] = Variable<int>(since);
    map['started'] = Variable<int>(started);
    map['synced'] = Variable<int>(synced);
    map['hide_archive'] = Variable<bool>(hideArchive);
    return map;
  }

  SyncStateCompanion toCompanion(bool nullToAbsent) {
    return SyncStateCompanion(
      id: Value(id),
      next: Value(next),
      since: Value(since),
      started: Value(started),
      synced: Value(synced),
      hideArchive: Value(hideArchive),
    );
  }

  factory SyncRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncRow(
      id: serializer.fromJson<int>(json['id']),
      next: serializer.fromJson<String>(json['next']),
      since: serializer.fromJson<int>(json['since']),
      started: serializer.fromJson<int>(json['started']),
      synced: serializer.fromJson<int>(json['synced']),
      hideArchive: serializer.fromJson<bool>(json['hideArchive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'next': serializer.toJson<String>(next),
      'since': serializer.toJson<int>(since),
      'started': serializer.toJson<int>(started),
      'synced': serializer.toJson<int>(synced),
      'hideArchive': serializer.toJson<bool>(hideArchive),
    };
  }

  SyncRow copyWith({
    int? id,
    String? next,
    int? since,
    int? started,
    int? synced,
    bool? hideArchive,
  }) => SyncRow(
    id: id ?? this.id,
    next: next ?? this.next,
    since: since ?? this.since,
    started: started ?? this.started,
    synced: synced ?? this.synced,
    hideArchive: hideArchive ?? this.hideArchive,
  );
  SyncRow copyWithCompanion(SyncStateCompanion data) {
    return SyncRow(
      id: data.id.present ? data.id.value : this.id,
      next: data.next.present ? data.next.value : this.next,
      since: data.since.present ? data.since.value : this.since,
      started: data.started.present ? data.started.value : this.started,
      synced: data.synced.present ? data.synced.value : this.synced,
      hideArchive: data.hideArchive.present
          ? data.hideArchive.value
          : this.hideArchive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncRow(')
          ..write('id: $id, ')
          ..write('next: $next, ')
          ..write('since: $since, ')
          ..write('started: $started, ')
          ..write('synced: $synced, ')
          ..write('hideArchive: $hideArchive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, next, since, started, synced, hideArchive);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncRow &&
          other.id == this.id &&
          other.next == this.next &&
          other.since == this.since &&
          other.started == this.started &&
          other.synced == this.synced &&
          other.hideArchive == this.hideArchive);
}

class SyncStateCompanion extends UpdateCompanion<SyncRow> {
  final Value<int> id;
  final Value<String> next;
  final Value<int> since;
  final Value<int> started;
  final Value<int> synced;
  final Value<bool> hideArchive;
  const SyncStateCompanion({
    this.id = const Value.absent(),
    this.next = const Value.absent(),
    this.since = const Value.absent(),
    this.started = const Value.absent(),
    this.synced = const Value.absent(),
    this.hideArchive = const Value.absent(),
  });
  SyncStateCompanion.insert({
    this.id = const Value.absent(),
    this.next = const Value.absent(),
    this.since = const Value.absent(),
    this.started = const Value.absent(),
    this.synced = const Value.absent(),
    this.hideArchive = const Value.absent(),
  });
  static Insertable<SyncRow> custom({
    Expression<int>? id,
    Expression<String>? next,
    Expression<int>? since,
    Expression<int>? started,
    Expression<int>? synced,
    Expression<bool>? hideArchive,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (next != null) 'next': next,
      if (since != null) 'since': since,
      if (started != null) 'started': started,
      if (synced != null) 'synced': synced,
      if (hideArchive != null) 'hide_archive': hideArchive,
    });
  }

  SyncStateCompanion copyWith({
    Value<int>? id,
    Value<String>? next,
    Value<int>? since,
    Value<int>? started,
    Value<int>? synced,
    Value<bool>? hideArchive,
  }) {
    return SyncStateCompanion(
      id: id ?? this.id,
      next: next ?? this.next,
      since: since ?? this.since,
      started: started ?? this.started,
      synced: synced ?? this.synced,
      hideArchive: hideArchive ?? this.hideArchive,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (next.present) {
      map['next'] = Variable<String>(next.value);
    }
    if (since.present) {
      map['since'] = Variable<int>(since.value);
    }
    if (started.present) {
      map['started'] = Variable<int>(started.value);
    }
    if (synced.present) {
      map['synced'] = Variable<int>(synced.value);
    }
    if (hideArchive.present) {
      map['hide_archive'] = Variable<bool>(hideArchive.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateCompanion(')
          ..write('id: $id, ')
          ..write('next: $next, ')
          ..write('since: $since, ')
          ..write('started: $started, ')
          ..write('synced: $synced, ')
          ..write('hideArchive: $hideArchive')
          ..write(')'))
        .toString();
  }
}

abstract class _$LibraryDb extends GeneratedDatabase {
  _$LibraryDb(QueryExecutor e) : super(e);
  $LibraryDbManager get managers => $LibraryDbManager(this);
  late final $SongsTable songs = $SongsTable(this);
  late final $ChatsTable chats = $ChatsTable(this);
  late final $LikesTable likes = $LikesTable(this);
  late final $PlaysTable plays = $PlaysTable(this);
  late final $ListensTable listens = $ListensTable(this);
  late final $PlaylistsTable playlists = $PlaylistsTable(this);
  late final $PlaylistSongsTable playlistSongs = $PlaylistSongsTable(this);
  late final $FoldersTable folders = $FoldersTable(this);
  late final $FolderChatsTable folderChats = $FolderChatsTable(this);
  late final $DownloadsTable downloads = $DownloadsTable(this);
  late final $SyncStateTable syncState = $SyncStateTable(this);
  late final Index songsAll = Index(
    'songs_all',
    'CREATE INDEX songs_all ON songs (listed, date, chat, message, words)',
  );
  late final Index songsChat = Index(
    'songs_chat',
    'CREATE INDEX songs_chat ON songs (chat, date, message, duration)',
  );
  late final Index songsCopies = Index(
    'songs_copies',
    'CREATE INDEX songs_copies ON songs (unique_id, date, chat, message)',
  );
  late final Index songsArtists = Index(
    'songs_artists',
    'CREATE INDEX songs_artists ON songs (artist, who, listed) WHERE listed = 1',
  );
  late final Index songsWho = Index(
    'songs_who',
    'CREATE INDEX songs_who ON songs (who, date, chat, message, listed) WHERE listed = 1',
  );
  late final Index listensFile = Index(
    'listens_file',
    'CREATE INDEX listens_file ON listens (file, at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    songs,
    chats,
    likes,
    plays,
    listens,
    playlists,
    playlistSongs,
    folders,
    folderChats,
    downloads,
    syncState,
    songsAll,
    songsChat,
    songsCopies,
    songsArtists,
    songsWho,
    listensFile,
  ];
}

typedef $$SongsTableCreateCompanionBuilder =
    SongsCompanion Function({
      required int chat,
      required int message,
      required String uniqueId,
      required String remoteId,
      required String title,
      required String artist,
      Value<String> who,
      required String mime,
      required int size,
      required int duration,
      required int date,
      Value<Uint8List?> cover,
      required String words,
      required bool listed,
      Value<int> views,
      Value<int> reactions,
      Value<String> emoji,
      Value<int> rowid,
    });
typedef $$SongsTableUpdateCompanionBuilder =
    SongsCompanion Function({
      Value<int> chat,
      Value<int> message,
      Value<String> uniqueId,
      Value<String> remoteId,
      Value<String> title,
      Value<String> artist,
      Value<String> who,
      Value<String> mime,
      Value<int> size,
      Value<int> duration,
      Value<int> date,
      Value<Uint8List?> cover,
      Value<String> words,
      Value<bool> listed,
      Value<int> views,
      Value<int> reactions,
      Value<String> emoji,
      Value<int> rowid,
    });

class $$SongsTableFilterComposer extends Composer<_$LibraryDb, $SongsTable> {
  $$SongsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get chat => $composableBuilder(
    column: $table.chat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get message => $composableBuilder(
    column: $table.message,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uniqueId => $composableBuilder(
    column: $table.uniqueId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remoteId => $composableBuilder(
    column: $table.remoteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get who => $composableBuilder(
    column: $table.who,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get duration => $composableBuilder(
    column: $table.duration,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get cover => $composableBuilder(
    column: $table.cover,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get words => $composableBuilder(
    column: $table.words,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get listed => $composableBuilder(
    column: $table.listed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get views => $composableBuilder(
    column: $table.views,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reactions => $composableBuilder(
    column: $table.reactions,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SongsTableOrderingComposer extends Composer<_$LibraryDb, $SongsTable> {
  $$SongsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get chat => $composableBuilder(
    column: $table.chat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get message => $composableBuilder(
    column: $table.message,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uniqueId => $composableBuilder(
    column: $table.uniqueId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remoteId => $composableBuilder(
    column: $table.remoteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get who => $composableBuilder(
    column: $table.who,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get duration => $composableBuilder(
    column: $table.duration,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get cover => $composableBuilder(
    column: $table.cover,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get words => $composableBuilder(
    column: $table.words,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get listed => $composableBuilder(
    column: $table.listed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get views => $composableBuilder(
    column: $table.views,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reactions => $composableBuilder(
    column: $table.reactions,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SongsTableAnnotationComposer
    extends Composer<_$LibraryDb, $SongsTable> {
  $$SongsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get chat =>
      $composableBuilder(column: $table.chat, builder: (column) => column);

  GeneratedColumn<int> get message =>
      $composableBuilder(column: $table.message, builder: (column) => column);

  GeneratedColumn<String> get uniqueId =>
      $composableBuilder(column: $table.uniqueId, builder: (column) => column);

  GeneratedColumn<String> get remoteId =>
      $composableBuilder(column: $table.remoteId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artist =>
      $composableBuilder(column: $table.artist, builder: (column) => column);

  GeneratedColumn<String> get who =>
      $composableBuilder(column: $table.who, builder: (column) => column);

  GeneratedColumn<String> get mime =>
      $composableBuilder(column: $table.mime, builder: (column) => column);

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<int> get duration =>
      $composableBuilder(column: $table.duration, builder: (column) => column);

  GeneratedColumn<int> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<Uint8List> get cover =>
      $composableBuilder(column: $table.cover, builder: (column) => column);

  GeneratedColumn<String> get words =>
      $composableBuilder(column: $table.words, builder: (column) => column);

  GeneratedColumn<bool> get listed =>
      $composableBuilder(column: $table.listed, builder: (column) => column);

  GeneratedColumn<int> get views =>
      $composableBuilder(column: $table.views, builder: (column) => column);

  GeneratedColumn<int> get reactions =>
      $composableBuilder(column: $table.reactions, builder: (column) => column);

  GeneratedColumn<String> get emoji =>
      $composableBuilder(column: $table.emoji, builder: (column) => column);
}

class $$SongsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $SongsTable,
          SongRow,
          $$SongsTableFilterComposer,
          $$SongsTableOrderingComposer,
          $$SongsTableAnnotationComposer,
          $$SongsTableCreateCompanionBuilder,
          $$SongsTableUpdateCompanionBuilder,
          (SongRow, BaseReferences<_$LibraryDb, $SongsTable, SongRow>),
          SongRow,
          PrefetchHooks Function()
        > {
  $$SongsTableTableManager(_$LibraryDb db, $SongsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SongsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SongsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SongsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> chat = const Value.absent(),
                Value<int> message = const Value.absent(),
                Value<String> uniqueId = const Value.absent(),
                Value<String> remoteId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> artist = const Value.absent(),
                Value<String> who = const Value.absent(),
                Value<String> mime = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<int> duration = const Value.absent(),
                Value<int> date = const Value.absent(),
                Value<Uint8List?> cover = const Value.absent(),
                Value<String> words = const Value.absent(),
                Value<bool> listed = const Value.absent(),
                Value<int> views = const Value.absent(),
                Value<int> reactions = const Value.absent(),
                Value<String> emoji = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SongsCompanion(
                chat: chat,
                message: message,
                uniqueId: uniqueId,
                remoteId: remoteId,
                title: title,
                artist: artist,
                who: who,
                mime: mime,
                size: size,
                duration: duration,
                date: date,
                cover: cover,
                words: words,
                listed: listed,
                views: views,
                reactions: reactions,
                emoji: emoji,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int chat,
                required int message,
                required String uniqueId,
                required String remoteId,
                required String title,
                required String artist,
                Value<String> who = const Value.absent(),
                required String mime,
                required int size,
                required int duration,
                required int date,
                Value<Uint8List?> cover = const Value.absent(),
                required String words,
                required bool listed,
                Value<int> views = const Value.absent(),
                Value<int> reactions = const Value.absent(),
                Value<String> emoji = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SongsCompanion.insert(
                chat: chat,
                message: message,
                uniqueId: uniqueId,
                remoteId: remoteId,
                title: title,
                artist: artist,
                who: who,
                mime: mime,
                size: size,
                duration: duration,
                date: date,
                cover: cover,
                words: words,
                listed: listed,
                views: views,
                reactions: reactions,
                emoji: emoji,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SongsTable, SongRow>(table),
                  BaseReferences<_$LibraryDb, $SongsTable, SongRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SongsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $SongsTable,
      SongRow,
      $$SongsTableFilterComposer,
      $$SongsTableOrderingComposer,
      $$SongsTableAnnotationComposer,
      $$SongsTableCreateCompanionBuilder,
      $$SongsTableUpdateCompanionBuilder,
      (SongRow, BaseReferences<_$LibraryDb, $SongsTable, SongRow>),
      SongRow,
      PrefetchHooks Function()
    >;
typedef $$ChatsTableCreateCompanionBuilder =
    ChatsCompanion Function({
      Value<int> id,
      required String title,
      Value<int?> older,
      Value<int?> total,
      Value<bool> keepAll,
      Value<ChatKind> kind,
      Value<Uint8List?> photo,
    });
typedef $$ChatsTableUpdateCompanionBuilder =
    ChatsCompanion Function({
      Value<int> id,
      Value<String> title,
      Value<int?> older,
      Value<int?> total,
      Value<bool> keepAll,
      Value<ChatKind> kind,
      Value<Uint8List?> photo,
    });

class $$ChatsTableFilterComposer extends Composer<_$LibraryDb, $ChatsTable> {
  $$ChatsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get older => $composableBuilder(
    column: $table.older,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get keepAll => $composableBuilder(
    column: $table.keepAll,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ChatKind, ChatKind, int> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<Uint8List> get photo => $composableBuilder(
    column: $table.photo,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ChatsTableOrderingComposer extends Composer<_$LibraryDb, $ChatsTable> {
  $$ChatsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get older => $composableBuilder(
    column: $table.older,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get keepAll => $composableBuilder(
    column: $table.keepAll,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get photo => $composableBuilder(
    column: $table.photo,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ChatsTableAnnotationComposer
    extends Composer<_$LibraryDb, $ChatsTable> {
  $$ChatsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get older =>
      $composableBuilder(column: $table.older, builder: (column) => column);

  GeneratedColumn<int> get total =>
      $composableBuilder(column: $table.total, builder: (column) => column);

  GeneratedColumn<bool> get keepAll =>
      $composableBuilder(column: $table.keepAll, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ChatKind, int> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<Uint8List> get photo =>
      $composableBuilder(column: $table.photo, builder: (column) => column);
}

class $$ChatsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $ChatsTable,
          ChatRow,
          $$ChatsTableFilterComposer,
          $$ChatsTableOrderingComposer,
          $$ChatsTableAnnotationComposer,
          $$ChatsTableCreateCompanionBuilder,
          $$ChatsTableUpdateCompanionBuilder,
          (ChatRow, BaseReferences<_$LibraryDb, $ChatsTable, ChatRow>),
          ChatRow,
          PrefetchHooks Function()
        > {
  $$ChatsTableTableManager(_$LibraryDb db, $ChatsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int?> older = const Value.absent(),
                Value<int?> total = const Value.absent(),
                Value<bool> keepAll = const Value.absent(),
                Value<ChatKind> kind = const Value.absent(),
                Value<Uint8List?> photo = const Value.absent(),
              }) => ChatsCompanion(
                id: id,
                title: title,
                older: older,
                total: total,
                keepAll: keepAll,
                kind: kind,
                photo: photo,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                Value<int?> older = const Value.absent(),
                Value<int?> total = const Value.absent(),
                Value<bool> keepAll = const Value.absent(),
                Value<ChatKind> kind = const Value.absent(),
                Value<Uint8List?> photo = const Value.absent(),
              }) => ChatsCompanion.insert(
                id: id,
                title: title,
                older: older,
                total: total,
                keepAll: keepAll,
                kind: kind,
                photo: photo,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChatsTable, ChatRow>(table),
                  BaseReferences<_$LibraryDb, $ChatsTable, ChatRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ChatsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $ChatsTable,
      ChatRow,
      $$ChatsTableFilterComposer,
      $$ChatsTableOrderingComposer,
      $$ChatsTableAnnotationComposer,
      $$ChatsTableCreateCompanionBuilder,
      $$ChatsTableUpdateCompanionBuilder,
      (ChatRow, BaseReferences<_$LibraryDb, $ChatsTable, ChatRow>),
      ChatRow,
      PrefetchHooks Function()
    >;
typedef $$LikesTableCreateCompanionBuilder =
    LikesCompanion Function({
      required String file,
      required int date,
      Value<int> rowid,
    });
typedef $$LikesTableUpdateCompanionBuilder =
    LikesCompanion Function({
      Value<String> file,
      Value<int> date,
      Value<int> rowid,
    });

class $$LikesTableFilterComposer extends Composer<_$LibraryDb, $LikesTable> {
  $$LikesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LikesTableOrderingComposer extends Composer<_$LibraryDb, $LikesTable> {
  $$LikesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LikesTableAnnotationComposer
    extends Composer<_$LibraryDb, $LikesTable> {
  $$LikesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);
}

class $$LikesTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $LikesTable,
          Like,
          $$LikesTableFilterComposer,
          $$LikesTableOrderingComposer,
          $$LikesTableAnnotationComposer,
          $$LikesTableCreateCompanionBuilder,
          $$LikesTableUpdateCompanionBuilder,
          (Like, BaseReferences<_$LibraryDb, $LikesTable, Like>),
          Like,
          PrefetchHooks Function()
        > {
  $$LikesTableTableManager(_$LibraryDb db, $LikesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LikesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LikesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LikesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> file = const Value.absent(),
                Value<int> date = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LikesCompanion(file: file, date: date, rowid: rowid),
          createCompanionCallback:
              ({
                required String file,
                required int date,
                Value<int> rowid = const Value.absent(),
              }) => LikesCompanion.insert(file: file, date: date, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LikesTable, Like>(table),
                  BaseReferences<_$LibraryDb, $LikesTable, Like>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LikesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $LikesTable,
      Like,
      $$LikesTableFilterComposer,
      $$LikesTableOrderingComposer,
      $$LikesTableAnnotationComposer,
      $$LikesTableCreateCompanionBuilder,
      $$LikesTableUpdateCompanionBuilder,
      (Like, BaseReferences<_$LibraryDb, $LikesTable, Like>),
      Like,
      PrefetchHooks Function()
    >;
typedef $$PlaysTableCreateCompanionBuilder =
    PlaysCompanion Function({
      required String file,
      required int at,
      Value<int> rowid,
    });
typedef $$PlaysTableUpdateCompanionBuilder =
    PlaysCompanion Function({
      Value<String> file,
      Value<int> at,
      Value<int> rowid,
    });

class $$PlaysTableFilterComposer extends Composer<_$LibraryDb, $PlaysTable> {
  $$PlaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaysTableOrderingComposer extends Composer<_$LibraryDb, $PlaysTable> {
  $$PlaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaysTableAnnotationComposer
    extends Composer<_$LibraryDb, $PlaysTable> {
  $$PlaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$PlaysTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $PlaysTable,
          Play,
          $$PlaysTableFilterComposer,
          $$PlaysTableOrderingComposer,
          $$PlaysTableAnnotationComposer,
          $$PlaysTableCreateCompanionBuilder,
          $$PlaysTableUpdateCompanionBuilder,
          (Play, BaseReferences<_$LibraryDb, $PlaysTable, Play>),
          Play,
          PrefetchHooks Function()
        > {
  $$PlaysTableTableManager(_$LibraryDb db, $PlaysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> file = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaysCompanion(file: file, at: at, rowid: rowid),
          createCompanionCallback:
              ({
                required String file,
                required int at,
                Value<int> rowid = const Value.absent(),
              }) => PlaysCompanion.insert(file: file, at: at, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlaysTable, Play>(table),
                  BaseReferences<_$LibraryDb, $PlaysTable, Play>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaysTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $PlaysTable,
      Play,
      $$PlaysTableFilterComposer,
      $$PlaysTableOrderingComposer,
      $$PlaysTableAnnotationComposer,
      $$PlaysTableCreateCompanionBuilder,
      $$PlaysTableUpdateCompanionBuilder,
      (Play, BaseReferences<_$LibraryDb, $PlaysTable, Play>),
      Play,
      PrefetchHooks Function()
    >;
typedef $$ListensTableCreateCompanionBuilder =
    ListensCompanion Function({
      Value<int> id,
      required String file,
      required int at,
    });
typedef $$ListensTableUpdateCompanionBuilder =
    ListensCompanion Function({
      Value<int> id,
      Value<String> file,
      Value<int> at,
    });

class $$ListensTableFilterComposer
    extends Composer<_$LibraryDb, $ListensTable> {
  $$ListensTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ListensTableOrderingComposer
    extends Composer<_$LibraryDb, $ListensTable> {
  $$ListensTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ListensTableAnnotationComposer
    extends Composer<_$LibraryDb, $ListensTable> {
  $$ListensTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$ListensTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $ListensTable,
          ListenRow,
          $$ListensTableFilterComposer,
          $$ListensTableOrderingComposer,
          $$ListensTableAnnotationComposer,
          $$ListensTableCreateCompanionBuilder,
          $$ListensTableUpdateCompanionBuilder,
          (ListenRow, BaseReferences<_$LibraryDb, $ListensTable, ListenRow>),
          ListenRow,
          PrefetchHooks Function()
        > {
  $$ListensTableTableManager(_$LibraryDb db, $ListensTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ListensTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ListensTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ListensTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> file = const Value.absent(),
                Value<int> at = const Value.absent(),
              }) => ListensCompanion(id: id, file: file, at: at),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String file,
                required int at,
              }) => ListensCompanion.insert(id: id, file: file, at: at),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ListensTable, ListenRow>(table),
                  BaseReferences<_$LibraryDb, $ListensTable, ListenRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ListensTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $ListensTable,
      ListenRow,
      $$ListensTableFilterComposer,
      $$ListensTableOrderingComposer,
      $$ListensTableAnnotationComposer,
      $$ListensTableCreateCompanionBuilder,
      $$ListensTableUpdateCompanionBuilder,
      (ListenRow, BaseReferences<_$LibraryDb, $ListensTable, ListenRow>),
      ListenRow,
      PrefetchHooks Function()
    >;
typedef $$PlaylistsTableCreateCompanionBuilder =
    PlaylistsCompanion Function({Value<int> id, required String name});
typedef $$PlaylistsTableUpdateCompanionBuilder =
    PlaylistsCompanion Function({Value<int> id, Value<String> name});

class $$PlaylistsTableFilterComposer
    extends Composer<_$LibraryDb, $PlaylistsTable> {
  $$PlaylistsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistsTableOrderingComposer
    extends Composer<_$LibraryDb, $PlaylistsTable> {
  $$PlaylistsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistsTableAnnotationComposer
    extends Composer<_$LibraryDb, $PlaylistsTable> {
  $$PlaylistsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);
}

class $$PlaylistsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $PlaylistsTable,
          PlaylistRow,
          $$PlaylistsTableFilterComposer,
          $$PlaylistsTableOrderingComposer,
          $$PlaylistsTableAnnotationComposer,
          $$PlaylistsTableCreateCompanionBuilder,
          $$PlaylistsTableUpdateCompanionBuilder,
          (
            PlaylistRow,
            BaseReferences<_$LibraryDb, $PlaylistsTable, PlaylistRow>,
          ),
          PlaylistRow,
          PrefetchHooks Function()
        > {
  $$PlaylistsTableTableManager(_$LibraryDb db, $PlaylistsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
              }) => PlaylistsCompanion(id: id, name: name),
          createCompanionCallback:
              ({Value<int> id = const Value.absent(), required String name}) =>
                  PlaylistsCompanion.insert(id: id, name: name),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlaylistsTable, PlaylistRow>(table),
                  BaseReferences<_$LibraryDb, $PlaylistsTable, PlaylistRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $PlaylistsTable,
      PlaylistRow,
      $$PlaylistsTableFilterComposer,
      $$PlaylistsTableOrderingComposer,
      $$PlaylistsTableAnnotationComposer,
      $$PlaylistsTableCreateCompanionBuilder,
      $$PlaylistsTableUpdateCompanionBuilder,
      (PlaylistRow, BaseReferences<_$LibraryDb, $PlaylistsTable, PlaylistRow>),
      PlaylistRow,
      PrefetchHooks Function()
    >;
typedef $$PlaylistSongsTableCreateCompanionBuilder =
    PlaylistSongsCompanion Function({
      required int playlist,
      required String file,
      Value<int> position,
      Value<int> rowid,
    });
typedef $$PlaylistSongsTableUpdateCompanionBuilder =
    PlaylistSongsCompanion Function({
      Value<int> playlist,
      Value<String> file,
      Value<int> position,
      Value<int> rowid,
    });

class $$PlaylistSongsTableFilterComposer
    extends Composer<_$LibraryDb, $PlaylistSongsTable> {
  $$PlaylistSongsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get playlist => $composableBuilder(
    column: $table.playlist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistSongsTableOrderingComposer
    extends Composer<_$LibraryDb, $PlaylistSongsTable> {
  $$PlaylistSongsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get playlist => $composableBuilder(
    column: $table.playlist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistSongsTableAnnotationComposer
    extends Composer<_$LibraryDb, $PlaylistSongsTable> {
  $$PlaylistSongsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get playlist =>
      $composableBuilder(column: $table.playlist, builder: (column) => column);

  GeneratedColumn<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$PlaylistSongsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $PlaylistSongsTable,
          PlaylistSong,
          $$PlaylistSongsTableFilterComposer,
          $$PlaylistSongsTableOrderingComposer,
          $$PlaylistSongsTableAnnotationComposer,
          $$PlaylistSongsTableCreateCompanionBuilder,
          $$PlaylistSongsTableUpdateCompanionBuilder,
          (
            PlaylistSong,
            BaseReferences<_$LibraryDb, $PlaylistSongsTable, PlaylistSong>,
          ),
          PlaylistSong,
          PrefetchHooks Function()
        > {
  $$PlaylistSongsTableTableManager(_$LibraryDb db, $PlaylistSongsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistSongsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistSongsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistSongsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> playlist = const Value.absent(),
                Value<String> file = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistSongsCompanion(
                playlist: playlist,
                file: file,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int playlist,
                required String file,
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistSongsCompanion.insert(
                playlist: playlist,
                file: file,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlaylistSongsTable, PlaylistSong>(table),
                  BaseReferences<
                    _$LibraryDb,
                    $PlaylistSongsTable,
                    PlaylistSong
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistSongsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $PlaylistSongsTable,
      PlaylistSong,
      $$PlaylistSongsTableFilterComposer,
      $$PlaylistSongsTableOrderingComposer,
      $$PlaylistSongsTableAnnotationComposer,
      $$PlaylistSongsTableCreateCompanionBuilder,
      $$PlaylistSongsTableUpdateCompanionBuilder,
      (
        PlaylistSong,
        BaseReferences<_$LibraryDb, $PlaylistSongsTable, PlaylistSong>,
      ),
      PlaylistSong,
      PrefetchHooks Function()
    >;
typedef $$FoldersTableCreateCompanionBuilder =
    FoldersCompanion Function({
      Value<int> id,
      required String name,
      required int place,
    });
typedef $$FoldersTableUpdateCompanionBuilder =
    FoldersCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<int> place,
    });

class $$FoldersTableFilterComposer
    extends Composer<_$LibraryDb, $FoldersTable> {
  $$FoldersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get place => $composableBuilder(
    column: $table.place,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FoldersTableOrderingComposer
    extends Composer<_$LibraryDb, $FoldersTable> {
  $$FoldersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get place => $composableBuilder(
    column: $table.place,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FoldersTableAnnotationComposer
    extends Composer<_$LibraryDb, $FoldersTable> {
  $$FoldersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get place =>
      $composableBuilder(column: $table.place, builder: (column) => column);
}

class $$FoldersTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $FoldersTable,
          FolderRow,
          $$FoldersTableFilterComposer,
          $$FoldersTableOrderingComposer,
          $$FoldersTableAnnotationComposer,
          $$FoldersTableCreateCompanionBuilder,
          $$FoldersTableUpdateCompanionBuilder,
          (FolderRow, BaseReferences<_$LibraryDb, $FoldersTable, FolderRow>),
          FolderRow,
          PrefetchHooks Function()
        > {
  $$FoldersTableTableManager(_$LibraryDb db, $FoldersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FoldersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FoldersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FoldersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> place = const Value.absent(),
              }) => FoldersCompanion(id: id, name: name, place: place),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                required int place,
              }) => FoldersCompanion.insert(id: id, name: name, place: place),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FoldersTable, FolderRow>(table),
                  BaseReferences<_$LibraryDb, $FoldersTable, FolderRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FoldersTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $FoldersTable,
      FolderRow,
      $$FoldersTableFilterComposer,
      $$FoldersTableOrderingComposer,
      $$FoldersTableAnnotationComposer,
      $$FoldersTableCreateCompanionBuilder,
      $$FoldersTableUpdateCompanionBuilder,
      (FolderRow, BaseReferences<_$LibraryDb, $FoldersTable, FolderRow>),
      FolderRow,
      PrefetchHooks Function()
    >;
typedef $$FolderChatsTableCreateCompanionBuilder =
    FolderChatsCompanion Function({
      required int folder,
      required int chat,
      Value<int> rowid,
    });
typedef $$FolderChatsTableUpdateCompanionBuilder =
    FolderChatsCompanion Function({
      Value<int> folder,
      Value<int> chat,
      Value<int> rowid,
    });

class $$FolderChatsTableFilterComposer
    extends Composer<_$LibraryDb, $FolderChatsTable> {
  $$FolderChatsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get folder => $composableBuilder(
    column: $table.folder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chat => $composableBuilder(
    column: $table.chat,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FolderChatsTableOrderingComposer
    extends Composer<_$LibraryDb, $FolderChatsTable> {
  $$FolderChatsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get folder => $composableBuilder(
    column: $table.folder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chat => $composableBuilder(
    column: $table.chat,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FolderChatsTableAnnotationComposer
    extends Composer<_$LibraryDb, $FolderChatsTable> {
  $$FolderChatsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get folder =>
      $composableBuilder(column: $table.folder, builder: (column) => column);

  GeneratedColumn<int> get chat =>
      $composableBuilder(column: $table.chat, builder: (column) => column);
}

class $$FolderChatsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $FolderChatsTable,
          FolderChat,
          $$FolderChatsTableFilterComposer,
          $$FolderChatsTableOrderingComposer,
          $$FolderChatsTableAnnotationComposer,
          $$FolderChatsTableCreateCompanionBuilder,
          $$FolderChatsTableUpdateCompanionBuilder,
          (
            FolderChat,
            BaseReferences<_$LibraryDb, $FolderChatsTable, FolderChat>,
          ),
          FolderChat,
          PrefetchHooks Function()
        > {
  $$FolderChatsTableTableManager(_$LibraryDb db, $FolderChatsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FolderChatsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FolderChatsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FolderChatsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> folder = const Value.absent(),
                Value<int> chat = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FolderChatsCompanion(
                folder: folder,
                chat: chat,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int folder,
                required int chat,
                Value<int> rowid = const Value.absent(),
              }) => FolderChatsCompanion.insert(
                folder: folder,
                chat: chat,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FolderChatsTable, FolderChat>(table),
                  BaseReferences<_$LibraryDb, $FolderChatsTable, FolderChat>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FolderChatsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $FolderChatsTable,
      FolderChat,
      $$FolderChatsTableFilterComposer,
      $$FolderChatsTableOrderingComposer,
      $$FolderChatsTableAnnotationComposer,
      $$FolderChatsTableCreateCompanionBuilder,
      $$FolderChatsTableUpdateCompanionBuilder,
      (FolderChat, BaseReferences<_$LibraryDb, $FolderChatsTable, FolderChat>),
      FolderChat,
      PrefetchHooks Function()
    >;
typedef $$DownloadsTableCreateCompanionBuilder =
    DownloadsCompanion Function({
      required String file,
      required int at,
      Value<String?> name,
      Value<String?> cover,
      Value<int?> size,
      Value<String?> problem,
      Value<int> rowid,
    });
typedef $$DownloadsTableUpdateCompanionBuilder =
    DownloadsCompanion Function({
      Value<String> file,
      Value<int> at,
      Value<String?> name,
      Value<String?> cover,
      Value<int?> size,
      Value<String?> problem,
      Value<int> rowid,
    });

class $$DownloadsTableFilterComposer
    extends Composer<_$LibraryDb, $DownloadsTable> {
  $$DownloadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cover => $composableBuilder(
    column: $table.cover,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get problem => $composableBuilder(
    column: $table.problem,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DownloadsTableOrderingComposer
    extends Composer<_$LibraryDb, $DownloadsTable> {
  $$DownloadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get file => $composableBuilder(
    column: $table.file,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cover => $composableBuilder(
    column: $table.cover,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get problem => $composableBuilder(
    column: $table.problem,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DownloadsTableAnnotationComposer
    extends Composer<_$LibraryDb, $DownloadsTable> {
  $$DownloadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get cover =>
      $composableBuilder(column: $table.cover, builder: (column) => column);

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get problem =>
      $composableBuilder(column: $table.problem, builder: (column) => column);
}

class $$DownloadsTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $DownloadsTable,
          DownloadRow,
          $$DownloadsTableFilterComposer,
          $$DownloadsTableOrderingComposer,
          $$DownloadsTableAnnotationComposer,
          $$DownloadsTableCreateCompanionBuilder,
          $$DownloadsTableUpdateCompanionBuilder,
          (
            DownloadRow,
            BaseReferences<_$LibraryDb, $DownloadsTable, DownloadRow>,
          ),
          DownloadRow,
          PrefetchHooks Function()
        > {
  $$DownloadsTableTableManager(_$LibraryDb db, $DownloadsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DownloadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DownloadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DownloadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> file = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<String?> cover = const Value.absent(),
                Value<int?> size = const Value.absent(),
                Value<String?> problem = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion(
                file: file,
                at: at,
                name: name,
                cover: cover,
                size: size,
                problem: problem,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String file,
                required int at,
                Value<String?> name = const Value.absent(),
                Value<String?> cover = const Value.absent(),
                Value<int?> size = const Value.absent(),
                Value<String?> problem = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion.insert(
                file: file,
                at: at,
                name: name,
                cover: cover,
                size: size,
                problem: problem,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DownloadsTable, DownloadRow>(table),
                  BaseReferences<_$LibraryDb, $DownloadsTable, DownloadRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DownloadsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $DownloadsTable,
      DownloadRow,
      $$DownloadsTableFilterComposer,
      $$DownloadsTableOrderingComposer,
      $$DownloadsTableAnnotationComposer,
      $$DownloadsTableCreateCompanionBuilder,
      $$DownloadsTableUpdateCompanionBuilder,
      (DownloadRow, BaseReferences<_$LibraryDb, $DownloadsTable, DownloadRow>),
      DownloadRow,
      PrefetchHooks Function()
    >;
typedef $$SyncStateTableCreateCompanionBuilder =
    SyncStateCompanion Function({
      Value<int> id,
      Value<String> next,
      Value<int> since,
      Value<int> started,
      Value<int> synced,
      Value<bool> hideArchive,
    });
typedef $$SyncStateTableUpdateCompanionBuilder =
    SyncStateCompanion Function({
      Value<int> id,
      Value<String> next,
      Value<int> since,
      Value<int> started,
      Value<int> synced,
      Value<bool> hideArchive,
    });

class $$SyncStateTableFilterComposer
    extends Composer<_$LibraryDb, $SyncStateTable> {
  $$SyncStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get next => $composableBuilder(
    column: $table.next,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get since => $composableBuilder(
    column: $table.since,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get synced => $composableBuilder(
    column: $table.synced,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hideArchive => $composableBuilder(
    column: $table.hideArchive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncStateTableOrderingComposer
    extends Composer<_$LibraryDb, $SyncStateTable> {
  $$SyncStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get next => $composableBuilder(
    column: $table.next,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get since => $composableBuilder(
    column: $table.since,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get synced => $composableBuilder(
    column: $table.synced,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hideArchive => $composableBuilder(
    column: $table.hideArchive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncStateTableAnnotationComposer
    extends Composer<_$LibraryDb, $SyncStateTable> {
  $$SyncStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get next =>
      $composableBuilder(column: $table.next, builder: (column) => column);

  GeneratedColumn<int> get since =>
      $composableBuilder(column: $table.since, builder: (column) => column);

  GeneratedColumn<int> get started =>
      $composableBuilder(column: $table.started, builder: (column) => column);

  GeneratedColumn<int> get synced =>
      $composableBuilder(column: $table.synced, builder: (column) => column);

  GeneratedColumn<bool> get hideArchive => $composableBuilder(
    column: $table.hideArchive,
    builder: (column) => column,
  );
}

class $$SyncStateTableTableManager
    extends
        RootTableManager<
          _$LibraryDb,
          $SyncStateTable,
          SyncRow,
          $$SyncStateTableFilterComposer,
          $$SyncStateTableOrderingComposer,
          $$SyncStateTableAnnotationComposer,
          $$SyncStateTableCreateCompanionBuilder,
          $$SyncStateTableUpdateCompanionBuilder,
          (SyncRow, BaseReferences<_$LibraryDb, $SyncStateTable, SyncRow>),
          SyncRow,
          PrefetchHooks Function()
        > {
  $$SyncStateTableTableManager(_$LibraryDb db, $SyncStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> next = const Value.absent(),
                Value<int> since = const Value.absent(),
                Value<int> started = const Value.absent(),
                Value<int> synced = const Value.absent(),
                Value<bool> hideArchive = const Value.absent(),
              }) => SyncStateCompanion(
                id: id,
                next: next,
                since: since,
                started: started,
                synced: synced,
                hideArchive: hideArchive,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> next = const Value.absent(),
                Value<int> since = const Value.absent(),
                Value<int> started = const Value.absent(),
                Value<int> synced = const Value.absent(),
                Value<bool> hideArchive = const Value.absent(),
              }) => SyncStateCompanion.insert(
                id: id,
                next: next,
                since: since,
                started: started,
                synced: synced,
                hideArchive: hideArchive,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncStateTable, SyncRow>(table),
                  BaseReferences<_$LibraryDb, $SyncStateTable, SyncRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncStateTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDb,
      $SyncStateTable,
      SyncRow,
      $$SyncStateTableFilterComposer,
      $$SyncStateTableOrderingComposer,
      $$SyncStateTableAnnotationComposer,
      $$SyncStateTableCreateCompanionBuilder,
      $$SyncStateTableUpdateCompanionBuilder,
      (SyncRow, BaseReferences<_$LibraryDb, $SyncStateTable, SyncRow>),
      SyncRow,
      PrefetchHooks Function()
    >;

class $LibraryDbManager {
  final _$LibraryDb _db;
  $LibraryDbManager(this._db);
  $$SongsTableTableManager get songs =>
      $$SongsTableTableManager(_db, _db.songs);
  $$ChatsTableTableManager get chats =>
      $$ChatsTableTableManager(_db, _db.chats);
  $$LikesTableTableManager get likes =>
      $$LikesTableTableManager(_db, _db.likes);
  $$PlaysTableTableManager get plays =>
      $$PlaysTableTableManager(_db, _db.plays);
  $$ListensTableTableManager get listens =>
      $$ListensTableTableManager(_db, _db.listens);
  $$PlaylistsTableTableManager get playlists =>
      $$PlaylistsTableTableManager(_db, _db.playlists);
  $$PlaylistSongsTableTableManager get playlistSongs =>
      $$PlaylistSongsTableTableManager(_db, _db.playlistSongs);
  $$FoldersTableTableManager get folders =>
      $$FoldersTableTableManager(_db, _db.folders);
  $$FolderChatsTableTableManager get folderChats =>
      $$FolderChatsTableTableManager(_db, _db.folderChats);
  $$DownloadsTableTableManager get downloads =>
      $$DownloadsTableTableManager(_db, _db.downloads);
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db, _db.syncState);
}

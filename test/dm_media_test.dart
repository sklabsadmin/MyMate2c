// Photos and stickers a personality sends (dm_media.dart, backend/src/media.js):
// parsing what the worker sends, keeping it on the message across a restart,
// and never letting a [send:...] tag reach a bubble.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mythos_live/src/core/data/remote_catalogue.dart';
import 'package:mythos_live/src/core/models/chat_message.dart';
import 'package:mythos_live/src/core/services/delivery_log.dart';
import 'package:mythos_live/src/core/services/storage_service.dart';
import 'package:mythos_live/src/features/chat/presentation/dm_media.dart';

const _selfie = {
  'id': 'selfie',
  'kind': 'photo',
  'url': 'https://staging.yourfriend.club/media/characters/aphrodite/photos/23.jpg',
  'label': 'A photo from Aphrodite',
  'fallback': 'A photo from Aphrodite',
  'aspect': 928 / 1152,
};

void main() {
  group('DmMedia.fromJson', () {
    test('reads what the worker sends', () {
      final m = DmMedia.fromJson(_selfie)!;
      expect(m.id, 'selfie');
      expect(m.kind, 'photo');
      expect(m.url, _selfie['url']);
      expect(m.label, 'A photo from Aphrodite');
      expect(m.aspect, closeTo(0.8056, 0.001));
      expect(m.drawable, isTrue);
      expect(m.isSticker, isFalse);
    });

    test('a sticker is square and drawn as a sticker', () {
      final m = DmMedia.fromJson({
        'id': 'emoji_wave',
        'kind': 'photo',
        'url': 'https://staging.yourfriend.club/media/characters/aphrodite/emoji/07.png',
        'fallback': 'A sticker from Aphrodite',
        'aspect': 1,
      })!;
      expect(m.isSticker, isTrue);
      expect(m.aspect, 1);
      expect(m.label, 'A sticker from Aphrodite', reason: 'fallback stands in for label');
    });

    test('rejects what it cannot safely draw', () {
      expect(DmMedia.fromJson(null), isNull);
      expect(DmMedia.fromJson('selfie'), isNull);
      expect(DmMedia.fromJson({..._selfie, 'url': 'http://x/a.jpg'}), isNull,
          reason: 'https only');
      expect(DmMedia.fromJson({..._selfie, 'url': 'assets/a.jpg'}), isNull);
      expect(DmMedia.fromJson({..._selfie}..remove('id')), isNull);
      expect(DmMedia.fromJson({..._selfie, 'kind': 'video'})!.drawable, isFalse,
          reason: 'this build draws photos only');
      expect(DmMedia.fromJson({..._selfie, 'aspect': -1})!.aspect, 1);
    });

    test('round-trips through toJson', () {
      final m = DmMedia.fromJson(DmMedia.fromJson(_selfie)!.toJson())!;
      expect(m.url, _selfie['url']);
      expect(m.aspect, closeTo(0.8056, 0.001));
    });
  });

  test('a media tag never reaches a bubble', () {
    expect(stripMediaTags('Here I am.\n[send:selfie]'), 'Here I am.');
    expect(stripMediaTags('Hello [send:none]'), 'Hello');
    expect(stripMediaTags('[SEND: emoji_wave ]'), '');
    expect(stripMediaTags('A [photo:x] and [sticker:y] too'), 'A and too');
    expect(stripMediaTags('I said [this] on purpose'), 'I said [this] on purpose');
  });

  test('the photo is still there after the chat is closed and reopened', () async {
    SharedPreferences.setMockInitialValues({});
    final at = DateTime(2026, 12, 12, 9);
    await StorageService().saveMessages([
      ChatMessage(id: '1', text: 'What do you look like?', isUser: true, timestamp: at),
      ChatMessage(
        id: 'media_1',
        text: 'A photo from Aphrodite',
        isUser: false,
        timestamp: at,
        media: DmMedia.fromJson(_selfie)!.toJson(),
      ),
    ], chatId: 'aphrodite');

    final back = await StorageService().loadMessages(chatId: 'aphrodite');
    expect(back.first.media, isNull);
    final m = DmMedia.fromJson(back.last.media)!;
    expect(m.id, 'selfie');
    expect(m.url, _selfie['url']);
  });

  test('an older saved message without media still loads', () {
    final m = ChatMessage.fromJson({
      'id': '1',
      'text': 'hi',
      'isUser': false,
      'timestamp': DateTime(2026).toIso8601String(),
    });
    expect(m.media, isNull);
    expect(m.toJson().containsKey('media'), isFalse);
  });

  test('server_media is a delivery origin the worker accepts', () {
    expect(DeliveryOrigin.serverMedia.wireName, 'server_media');
  });

  test('media_characters is read from the catalogue, ids only', () {
    final c = RemoteCatalogue.tryParse({
      'schema': 1,
      'media_characters': ['aphrodite', 'Not An Id', 3],
    })!;
    expect(c.mediaCharacters, {'aphrodite'});
    expect(RemoteCatalogue.tryParse({'schema': 1})!.mediaCharacters, isEmpty);
  });

  testWidgets('a photo that will not load shows its label and a way to retry',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: DmMediaUnavailable(label: 'A photo from Aphrodite\nTap to try again'),
    ));
    expect(find.textContaining('Tap to try again'), findsOneWidget);
  });
}

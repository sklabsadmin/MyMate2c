// Photos and stickers a personality sends (dm_media.dart, backend/src/media.js):
// parsing what the worker sends, keeping it on the message across a restart,
// and never letting a [send:...] tag reach a bubble.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:mythos_live/src/core/data/remote_catalogue.dart';
import 'package:mythos_live/src/core/models/chat_message.dart';
import 'package:mythos_live/src/core/services/delivery_log.dart';
import 'package:mythos_live/src/core/services/storage_service.dart';
import 'package:mythos_live/src/features/chat/presentation/dm_media.dart';

const _selfie = {
  'id': 'selfie',
  'kind': 'photo',
  'url': 'https://chat.deeploveechoes.com/media/characters/aphrodite/photos/23.jpg',
  'label': 'A photo from Aphrodite',
  'fallback': 'A photo from Aphrodite',
  'aspect': 928 / 1152,
};

const _clip = {
  'id': 'you_can_do_it',
  'kind': 'video',
  'url': 'https://chat.deeploveechoes.com/media/characters/aphrodite/clips/c11.mp4',
  'poster': 'https://chat.deeploveechoes.com/media/characters/aphrodite/clips/c11.jpg',
  'label': 'A video from Aphrodite',
  'aspect': 9 / 16,
  'sound': true,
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
        'url': 'https://chat.deeploveechoes.com/media/characters/aphrodite/emoji/07.png',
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
      expect(DmMedia.fromJson({..._selfie, 'kind': 'audio'})!.drawable, isFalse,
          reason: 'this build has no voice notes');
      expect(DmMedia.fromJson({..._clip, 'poster': 'file:///x.jpg'})!.poster, isNull);
      expect(DmMedia.fromJson({..._selfie, 'aspect': -1})!.aspect, 1);
    });

    test('a clip keeps its poster and sound through toJson', () {
      final m = DmMedia.fromJson(DmMedia.fromJson(_clip)!.toJson())!;
      expect(m.kind, 'video');
      expect(m.drawable, isTrue);
      expect(m.poster, _clip['poster']);
      expect(m.sound, isTrue);
    });

    test('round-trips through toJson', () {
      final m = DmMedia.fromJson(DmMedia.fromJson(_selfie)!.toJson())!;
      expect(m.url, _selfie['url']);
      expect(m.aspect, closeTo(0.8056, 0.001));
    });
  });

  group('a clip', () {
    late _FakeVideo video;
    setUp(() => VideoPlayerPlatform.instance = video = _FakeVideo());

    Future<void> show(WidgetTester tester, {required bool autoplay}) async {
      // No poster: image loading needs plugins a widget test has not got.
      final media = DmMedia.fromJson({..._clip}..remove('poster'))!;
      await tester.pumpWidget(MaterialApp(
        home: Center(child: DmVideoView(media: media, autoplay: autoplay)),
      ));
      await tester.pump();
      await tester.pump();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }

    testWidgets('that just arrived plays by itself, muted', (tester) async {
      await show(tester, autoplay: true);
      expect(video.plays, 1);
      expect(video.volume, 0);
      await close(tester);
    });

    testWidgets('from history is not even loaded until it is tapped', (tester) async {
      await show(tester, autoplay: false);
      expect(video.created, 0);
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump();
      expect(video.created, 1);
      expect(video.plays, 1);
      expect(video.volume, 0);
      await close(tester);
    });

    testWidgets('restarts from the top when sound is turned on', (tester) async {
      await show(tester, autoplay: true);
      await tester.tap(find.byIcon(Icons.volume_off_rounded));
      await tester.pump();
      expect(video.volume, 1);
      expect(video.seeks.last, Duration.zero);
      expect(video.plays, 2);
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      await close(tester);
    });

    testWidgets('from history can be started with sound', (tester) async {
      await show(tester, autoplay: false);
      await tester.tap(find.byIcon(Icons.volume_off_rounded));
      await tester.pump();
      await tester.pump();
      expect(video.created, 1);
      expect(video.volume, 1);
      expect(video.plays, 1);
      await close(tester);
    });

    testWidgets('that failed to load is loaded again on a tap', (tester) async {
      video.fail = true;
      await show(tester, autoplay: true);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      video.fail = false;
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump();
      expect(video.created, 2);
      expect(video.plays, 1);
      await close(tester);
    });

    testWidgets('that breaks part way through goes back to a play button', (tester) async {
      await show(tester, autoplay: true);
      expect(video.plays, 1);
      video.events.addError(PlatformException(code: 'VideoError', message: 'lost'));
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump();
      expect(video.created, 2);
      expect(video.plays, 2);
      expect(video.disposed, 1, reason: 'the broken player was let go');
      await close(tester);
    });
  });

  test('a photo saved with the old TwinDM staging address is drawn from our own worker', () {
    const old = 'https://staging.yourfriend.club/media/characters/aphrodite/photos/23.jpg';
    const own = 'https://chat.deeploveechoes.com';
    expect(ownMediaUrl(old, workerUrl: own),
        'https://chat.deeploveechoes.com/media/characters/aphrodite/photos/23.jpg');
    expect(ownMediaUrl('$old?v=2', workerUrl: '$own/'), endsWith('/media/characters/aphrodite/photos/23.jpg?v=2'));
    expect(ownMediaUrl(_selfie['url'] as String, workerUrl: own), _selfie['url'],
        reason: 'an address that is already ours is left alone');
    expect(ownMediaUrl('https://yourfriend.club/media/x.jpg', workerUrl: own),
        'https://yourfriend.club/media/x.jpg', reason: 'only the staging address we used');
    expect(ownMediaUrl(old, workerUrl: ''), old, reason: 'no worker address: nothing better to offer');
    expect(ownMediaUrl(old, workerUrl: 'http://localhost:8787'), old);

    // Through the app's own configuration, as a saved message is read.
    dotenv.loadFromString(envString: 'WORKER_URL=https://chat.deeploveechoes.com');
    final m = DmMedia.fromJson({..._selfie, 'url': old})!;
    expect(m.url, 'https://chat.deeploveechoes.com/media/characters/aphrodite/photos/23.jpg');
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

/// A video player with no video in it: counts what the widget asks for.
class _FakeVideo extends VideoPlayerPlatform {
  bool fail = false;
  int created = 0;
  int plays = 0;
  int disposed = 0;
  double? volume;
  final List<Duration> seeks = [];

  /// The events of the player made last; a test can add an error to it.
  late StreamController<VideoEvent> events;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => ++created;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    // onCancel gives cancel() a future from the test's zone; without it the
    // controller's dispose never finishes under the test clock.
    events = StreamController<VideoEvent>(onCancel: () async {});
    if (fail) {
      events.addError(PlatformException(code: 'VideoError', message: '404'));
    } else {
      events.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 5),
        size: const Size(720, 1280),
      ));
    }
    return events.stream;
  }

  @override
  Future<void> play(int playerId) async => plays++;
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double v) async => volume = v;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setAllowBackgroundPlayback(bool allow) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async => seeks.add(position);
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> dispose(int playerId) async => disposed++;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

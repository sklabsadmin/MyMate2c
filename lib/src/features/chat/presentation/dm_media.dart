// Photos and stickers a personality sends in a chat reply, from URLs the
// worker hands over (backend/src/media.js). Ported from TwinDM's dm_media.dart,
// photos only: no video, voice notes or gift clips. Nothing here knows which
// personality has what: the worker decides, the app draws. A kind this build
// does not know is dropped before it gets here (OpenAIService.lastMedia).
//
// The files are TwinDM's public ones (staging.yourfriend.club/media/...). If one is
// renamed or removed there, the bubble shows its label instead of a photo.
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The kinds this build can draw. Sent to the worker as `x-media`.
const List<String> kDmMediaKinds = ['photo'];

/// A media tag the worker should have stripped: `[send:selfie]`, `[send:none]`.
final RegExp kMediaTag = RegExp(
  r'\s*\[(?:send|photo|video|voice|audio|sticker)\s*:\s*[a-z0-9_]+\s*\]',
  caseSensitive: false,
);

/// [text] without any media tag, so one never shows in a bubble.
String stripMediaTags(String text) => text.replaceAll(kMediaTag, '').trim();

/// One item as the worker sends it: { id, kind, url, label, fallback, aspect? }
class DmMedia {
  final String id;
  final String kind;
  final String url;
  final String label;
  final double aspect;

  const DmMedia({
    required this.id,
    required this.kind,
    required this.url,
    required this.label,
    this.aspect = 1,
  });

  static DmMedia? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final kind = raw['kind'];
    final url = raw['url'];
    if (id is! String || kind is! String || url is! String) return null;
    if (!url.startsWith('https://')) return null;
    final label = raw['label'] ?? raw['fallback'];
    final aspect = raw['aspect'];
    return DmMedia(
      id: id,
      kind: kind,
      url: url,
      label: label is String && label.isNotEmpty ? label : 'A photo',
      aspect: aspect is num && aspect > 0 ? aspect.toDouble() : 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'url': url,
        'label': label,
        'aspect': aspect,
      };

  bool get drawable => kDmMediaKinds.contains(kind);

  /// A sticker: square, drawn small and without a frame. TwinDM's stickers
  /// are its `emoji_*` items.
  bool get isSticker => id.startsWith('emoji_');
}

/// The bubble for [media], sized for a chat column: a framed photo, or a
/// small unframed sticker. [isUser] only picks the side the tail is on.
Widget dmMediaBubble(
  BuildContext context,
  DmMedia media, {
  required bool isUser,
  required double bottomGap,
  Color? borderColor,
}) {
  final screen = MediaQuery.of(context).size.width;
  final photo = Semantics(
    label: media.label,
    image: true,
    child: AspectRatio(
      aspectRatio: media.aspect,
      child: DmPhotoView(url: media.url, label: media.label),
    ),
  );
  if (media.isSticker) {
    // TwinDM draws stickers at the photo width (62% of the screen), which on
    // a desktop browser is a sticker the size of a poster. A fixed small box
    // reads as a sticker everywhere.
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(bottom: bottomGap),
        width: (screen * 0.36).clamp(96.0, 150.0),
        child: photo,
      ),
    );
  }
  return Align(
    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: EdgeInsets.only(bottom: bottomGap),
      constraints: BoxConstraints(maxWidth: (screen * 0.62).clamp(0.0, 320.0)),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: Radius.circular(isUser ? 20 : 4),
          bottomRight: Radius.circular(isUser ? 4 : 20),
        ),
        border: borderColor == null ? null : Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: photo,
    ),
  );
}

/// A photo that tries again by itself when a load fails, then offers a tap.
class DmPhotoView extends StatefulWidget {
  final String url;
  final String label;

  /// Waits before each automatic retry; after the last, a tap retries.
  final List<Duration> retryAfter;

  /// The app's default image cache unless a test hands in its own.
  final BaseCacheManager? cacheManager;

  const DmPhotoView({
    super.key,
    required this.url,
    required this.label,
    this.retryAfter = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 12),
    ],
    this.cacheManager,
  });

  @override
  State<DmPhotoView> createState() => _DmPhotoViewState();
}

class _DmPhotoViewState extends State<DmPhotoView> {
  int _attempt = 0; // automatic retries used
  int _load = 0; // every fresh load, so the image widget is rebuilt
  bool _waiting = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _retry({bool byHand = false}) {
    if (!mounted) return;
    // A failed load can stay in the image cache; drop it so the retry fetches.
    unawaited(CachedNetworkImage.evictFromCache(widget.url,
            cacheManager: widget.cacheManager)
        .catchError((_) => false));
    setState(() {
      _attempt = byHand ? 0 : _attempt + 1;
      _load++;
      _waiting = false;
    });
  }

  void _failed() {
    if (_waiting || _attempt >= widget.retryAfter.length) return;
    _waiting = true;
    _timer?.cancel();
    _timer = Timer(widget.retryAfter[_attempt], _retry);
  }

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      key: ValueKey(_load),
      imageUrl: widget.url,
      cacheManager: widget.cacheManager,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => const ColoredBox(color: Color(0x14000000)),
      errorWidget: (_, _, _) {
        if (_attempt < widget.retryAfter.length) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _failed());
          return const ColoredBox(color: Color(0x14000000));
        }
        return GestureDetector(
          onTap: () => _retry(byHand: true),
          child: DmMediaUnavailable(label: '${widget.label}\nTap to try again'),
        );
      },
    );
  }
}

/// What a photo that will not load shows instead: its label, quietly.
class DmMediaUnavailable extends StatelessWidget {
  final String label;
  const DmMediaUnavailable({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      color: const Color(0x14000000),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0x99000000), fontSize: 13),
      ),
    );
  }
}

// Photos, stickers and video clips a personality sends in a chat reply, from
// URLs the worker hands over (backend/src/media.js). Ported from TwinDM's
// dm_media.dart, without its voice notes and gift clips. Nothing here knows which
// personality has what: the worker decides, the app draws. A kind this build
// does not know is dropped before it gets here (OpenAIService.lastMedia).
//
// The files are TwinDM's public ones (staging.yourfriend.club/media/...). If one is
// renamed or removed there, the bubble shows its label instead of a photo.
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:video_player/video_player.dart';

/// The kinds this build can draw. Sent to the worker as `x-media`.
const List<String> kDmMediaKinds = ['photo', 'video'];

/// A media tag the worker should have stripped: `[send:selfie]`, `[send:none]`.
final RegExp kMediaTag = RegExp(
  r'\s*\[(?:send|photo|video|voice|audio|sticker)\s*:\s*[a-z0-9_]+\s*\]',
  caseSensitive: false,
);

/// [text] without any media tag, so one never shows in a bubble.
String stripMediaTags(String text) => text.replaceAll(kMediaTag, '').trim();

/// One item as the worker sends it:
/// { id, kind, url, label, fallback, aspect?, poster?, sound? }
class DmMedia {
  final String id;
  final String kind;
  final String url;
  final String label;
  final double aspect;

  /// Videos only: the still shown until the clip plays.
  final String? poster;

  /// Videos only: whether there is sound worth a speaker button.
  final bool sound;

  const DmMedia({
    required this.id,
    required this.kind,
    required this.url,
    required this.label,
    this.aspect = 1,
    this.poster,
    this.sound = false,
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
    final poster = raw['poster'];
    return DmMedia(
      id: id,
      kind: kind,
      url: url,
      label: label is String && label.isNotEmpty
          ? label
          : (kind == 'video' ? 'A video' : 'A photo'),
      aspect: aspect is num && aspect > 0 ? aspect.toDouble() : 1,
      poster: poster is String && poster.startsWith('https://') ? poster : null,
      sound: raw['sound'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'url': url,
        'label': label,
        'aspect': aspect,
        if (poster != null) 'poster': poster,
        if (sound) 'sound': true,
      };

  bool get drawable => kDmMediaKinds.contains(kind);

  /// A sticker: square, drawn small and without a frame. TwinDM's stickers
  /// are its `emoji_*` items.
  bool get isSticker => id.startsWith('emoji_');
}

/// The bubble for [media], sized for a chat column: a framed photo or clip, or
/// a small unframed sticker. [isUser] only picks the side the tail is on. A
/// clip plays by itself (muted) only when it was [sentAt] less than a minute
/// ago; one reopened from history waits for a tap.
Widget dmMediaBubble(
  BuildContext context,
  DmMedia media, {
  required bool isUser,
  required double bottomGap,
  required DateTime sentAt,
  Color? borderColor,
}) {
  final screen = MediaQuery.of(context).size.width;
  final fresh = DateTime.now().difference(sentAt) < const Duration(minutes: 1);
  final content = Semantics(
    label: media.label,
    image: true,
    child: media.kind == 'video'
        ? DmVideoView(media: media, autoplay: fresh)
        : AspectRatio(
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
        child: content,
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
      child: content,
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

/// A clip that shows its poster, starts muted, and goes back to a play button
/// when it ends. Tap to play, pause or replay. A clip with sound gets a
/// speaker button; turning it on restarts from the top so the music is heard
/// from the beginning.
///
/// A clip that will not load keeps its poster and play button; a tap loads it
/// again. (TwinDM's copy spins forever on that tap.)
class DmVideoView extends StatefulWidget {
  final DmMedia media;
  final bool autoplay;
  const DmVideoView({super.key, required this.media, this.autoplay = false});

  @override
  State<DmVideoView> createState() => _DmVideoViewState();
}

class _DmVideoViewState extends State<DmVideoView> {
  /// Fixed width: at 9:16 a share of a desktop browser would be taller than
  /// the window. A squarer clip gets a little more.
  double get _width => widget.media.aspect > 0.8 ? 260 : 220;

  late VideoPlayerController _controller;
  bool _ready = false;
  bool _failed = false;
  bool _startWhenReady = false;
  bool _playing = false;
  bool _soundOn = false;

  @override
  void initState() {
    super.initState();
    _startWhenReady = widget.autoplay;
    _load();
  }

  void _load() {
    final controller = _controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.media.url),
      videoPlayerOptions: VideoPlayerOptions(
        mixWithOthers: true,
        allowBackgroundPlayback: !widget.media.sound,
      ),
    )..addListener(_onTick);
    controller.setVolume(_soundOn ? 1 : 0);
    controller.initialize().then((_) {
      if (!mounted || controller != _controller) return;
      setState(() => _ready = true);
      if (_startWhenReady) _play();
    }).catchError((Object e) {
      debugPrint('DmVideoView: ${widget.media.url} failed to load: $e');
      if (!mounted || controller != _controller) return;
      setState(() {
        _failed = true;
        _startWhenReady = false;
      });
    });
  }

  /// Plays as soon as the clip is ready, loading it again if it failed.
  void _playWhenReady() {
    setState(() => _startWhenReady = true);
    if (!_failed) return;
    _failed = false;
    _controller.removeListener(_onTick);
    _controller.dispose();
    _load();
  }

  void _onTick() {
    final playing = _controller.value.isPlaying;
    if (playing != _playing && mounted) {
      setState(() {
        _playing = playing;
        if (playing) _startWhenReady = false;
      });
    }
  }

  void _play() {
    final v = _controller.value;
    if (v.position >= v.duration - const Duration(milliseconds: 100)) {
      _controller.seekTo(Duration.zero);
    }
    _controller.play();
  }

  void _toggle() {
    if (!_ready) {
      _playWhenReady();
    } else if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      _play();
    }
  }

  void _toggleSound() {
    final on = !_soundOn;
    setState(() => _soundOn = on);
    _controller.setVolume(on ? 1 : 0);
    if (on && _ready && !_controller.value.isPlaying) {
      _controller.seekTo(Duration.zero);
      _controller.play();
    } else if (on && !_ready) {
      _playWhenReady();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final poster = widget.media.poster;
    return GestureDetector(
      onTap: _toggle,
      child: SizedBox(
        width: _width,
        child: AspectRatio(
          aspectRatio: widget.media.aspect,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (poster != null)
                CachedNetworkImage(
                  imageUrl: poster,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      const ColoredBox(color: Colors.black),
                )
              else
                const ColoredBox(color: Colors.black),
              if (_ready) VideoPlayer(_controller),
              if (!_playing && !_startWhenReady)
                Center(child: _roundIcon(Icons.play_arrow_rounded, 56, 36)),
              if (_startWhenReady && !_ready)
                const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.5, color: Colors.white),
                  ),
                ),
              if (widget.media.sound)
                Positioned(
                  top: 8,
                  right: 8,
                  child: GestureDetector(
                    onTap: _toggleSound,
                    child: _roundIcon(
                      _soundOn
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      36,
                      20,
                      label: _soundOn ? 'Mute' : 'Play with sound',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _roundIcon(IconData icon, double box, double size, {String? label}) {
  return Container(
    width: box,
    height: box,
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.45),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: Colors.white, size: size, semanticLabel: label),
  );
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

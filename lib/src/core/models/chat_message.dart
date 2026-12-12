class ChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isSystem;

  /// Asset path when this message *is* an image — the character's portrait,
  /// "sent" as the opening of a new conversation. [text] is still set and is
  /// used as the accessibility label, so nothing that reads messages as
  /// strings (history, logging) has to know about images.
  final String? imageAsset;

  /// Asset path for a gift this message *hands over* — distinct from
  /// [imageAsset], which replaces the bubble with a photo. A gift keeps its
  /// bubble and its words and puts the artwork beside them, because the point
  /// is the gesture, not the picture. Persisted, so reopening a conversation
  /// still shows what was given.
  final String? giftAsset;

  /// A photo or sticker the worker sent (backend/src/media.js), exactly as it
  /// arrived: { id, kind, url, label, aspect }. Kept as a map, not a DmMedia,
  /// so this model stays free of widget code; dm_media.dart parses it. When
  /// set, the bubble is the image and [text] is its accessibility label.
  /// Persisted, so the photo is still there when the chat is reopened.
  final Map<String, dynamic>? media;

  ChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isSystem = false,
    this.imageAsset,
    this.giftAsset,
    this.media,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'isUser': isUser,
      'timestamp': timestamp.toIso8601String(),
      'isSystem': isSystem,
      if (imageAsset != null) 'imageAsset': imageAsset,
      if (giftAsset != null) 'giftAsset': giftAsset,
      if (media != null) 'media': media,
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String,
      text: json['text'] as String,
      isUser: json['isUser'] as bool,
      timestamp: DateTime.parse(json['timestamp'] as String),
      isSystem: json['isSystem'] ?? false,
      imageAsset: json['imageAsset'] as String?,
      giftAsset: json['giftAsset'] as String?,
      media: json['media'] is Map
          ? Map<String, dynamic>.from(json['media'] as Map)
          : null,
    );
  }
}

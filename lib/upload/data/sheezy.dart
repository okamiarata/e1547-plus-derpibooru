import 'dart:convert';

import 'package:e1547/upload/data/content_type.dart';

/// §646 Sheezy.Art submit types (Okami captures,
/// 2026-12-16): Post a Journal, Post Literature and
/// Upload Artwork. The Sheezy upload route is not wired
/// and no route is invented: these prepare and validate
/// exactly what the forms ask and keep it in the draft
/// for manual posting, until a sanitized HAR of each
/// submit flow wires it.
enum SheezyPostType {
  journal('Journal', 'Journal post.'),
  literature('Literature', 'Literature post.'),
  artwork('Artwork', 'Artwork upload.');

  const SheezyPostType(this.label, this.description);
  final String label;
  final String description;

  UploadContentType get contentType => switch (this) {
    SheezyPostType.journal ||
    SheezyPostType.literature => UploadContentType.writing,
    SheezyPostType.artwork => UploadContentType.artwork,
  };

  static SheezyPostType fromName(String? name) => SheezyPostType.values
      .firstWhere((t) => t.name == name, orElse: () => SheezyPostType.journal);
}

/// §646 Sheezy rating: G General (visible 13+), M Mature,
/// X Explicit, as the Journal form shows.
enum SheezyRating {
  general('G', 'General'),
  mature('M', 'Mature'),
  explicit('X', 'Explicit');

  const SheezyRating(this.code, this.label);
  final String code;
  final String label;

  static SheezyRating fromName(String? name) => SheezyRating.values.firstWhere(
    (r) => r.name == name,
    orElse: () => SheezyRating.general,
  );

  static SheezyRating fromUploadRating(String rating) => switch (rating) {
    'explicit' => SheezyRating.explicit,
    'questionable' || 'suggestive' => SheezyRating.mature,
    _ => SheezyRating.general,
  };
}

/// §646 Tagging Settings groups on the Sheezy form.
enum SheezyTagGroup {
  accessibility('Accessibility'),
  goreViolence('Gore & Violence'),
  nudity('Nudity'),
  sensitiveTopics('Sensitive Topics'),
  sexualContent('Sexual Content'),
  substances('Substances');

  const SheezyTagGroup(this.label);
  final String label;

  static SheezyTagGroup? fromName(String name) {
    for (final SheezyTagGroup group in SheezyTagGroup.values) {
      if (group.name == name) return group;
    }
    return null;
  }
}

/// Journal content cap shown on the form (0 / 25,000).
const int sheezyJournalContentMax = 25000;

/// At least one custom tag is required ("1 more tag
/// required" on the empty form).
const int sheezyMinCustomTags = 1;

/// Literature/Artwork ask at least 3 custom tags.
const int sheezyMinCustomTagsWork = 3;

/// Literature/Artwork text cap, same 25,000 as Journal.
const int sheezyWorkTextMax = 25000;

/// Artwork description: required, at most 300.
const int sheezyArtworkDescriptionMax = 300;

const List<String> sheezyVisibilityOptions = [
  'Only me',
  'Everyone',
  'Members',
  'Select people',
];

const List<String> sheezyCommentOptions = [
  'Disabled',
  'Followers',
  'Mutuals',
  'Friends',
  'Only me',
  'Everyone',
];

/// Literature/artwork upload limit shown on the form:
/// 5 artworks every 24 hours, with the uploaded count.
const int sheezyUploadLimitPer24h = 5;

/// Artwork main-file formats: all image formats plus
/// Procreate, PSD, MP3, MP4 and SWF.
const Set<String> sheezyArtworkExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'apng',
  'bmp',
  'avif',
  'svg',
  'tif',
  'tiff',
  'procreate',
  'psd',
  'mp3',
  'mp4',
  'swf',
};

String? validateSheezyArtworkFileName(String fileName) {
  final String name = fileName.trim();
  if (name.isEmpty || !name.contains('.')) return null;
  final String ext = name.split('.').last.toLowerCase();
  if (sheezyArtworkExtensions.contains(ext)) return null;
  return 'Sheezy.Art Artwork takes image formats, '
      'Procreate, PSD, MP3, MP4 or SWF — not .$ext.';
}

class SheezySubmissionDetails {
  const SheezySubmissionDetails({
    this.type = SheezyPostType.journal,
    this.title = '',
    this.content = '',
    this.attributes = '',
    this.tagGroups = const {},
    this.customTags = '',
    this.rating = SheezyRating.general,
    this.visibility = 'Visible to Everyone',
    this.comments = 'Open to Everyone',
    this.uploadedLast24h = 0,
    this.mainFile = '',
    this.thumbnail = '',
    this.account = '',
  });

  final SheezyPostType type;

  /// Required on Journal (and Literature).
  final String title;

  /// Required on Journal, at most
  /// [sheezyJournalContentMax] characters there.
  final String content;

  /// Attributes rows, one per line (the + on the form).
  final String attributes;

  /// Tagging Settings groups switched on.
  final Set<SheezyTagGroup> tagGroups;

  /// Custom tags; at least [sheezyMinCustomTags].
  final String customTags;
  final SheezyRating rating;

  /// Publishing Settings: visibility and comments, kept
  /// as the form's own words until a wired route can
  /// list the account's options.
  final String visibility;
  final String comments;

  /// Artworks already uploaded in the last 24 hours, as
  /// the form counts them against the limit of 5.
  final int uploadedLast24h;

  /// Literature/Artwork main file (file name/URL text);
  /// the picked Submit file also satisfies it.
  final String mainFile;

  /// Literature/Artwork thumbnail, required there
  /// (file/URL/post text; the shared Submit thumbnail
  /// also satisfies it).
  final String thumbnail;

  /// Account the work posts under, as written.
  final String account;

  List<String> get customTagList => [
    for (final String raw in customTags.split(RegExp(r'[\s,]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get attributeList => [
    for (final String line in attributes.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  bool get uploadLimitReached => uploadedLast24h >= sheezyUploadLimitPer24h;

  int get minCustomTags => type == SheezyPostType.journal
      ? sheezyMinCustomTags
      : sheezyMinCustomTagsWork;

  List<String> problemsFor({
    bool mainFileAttached = false,
    bool thumbnailAttached = false,
  }) => [
    if (title.trim().isEmpty) 'Sheezy.Art ${type.label} requires a title.',
    if (type == SheezyPostType.artwork && content.trim().isEmpty)
      'Sheezy.Art Artwork requires a description.',
    if (type == SheezyPostType.journal && content.trim().isEmpty)
      'Sheezy.Art Journal requires some content.',
    if (content.length >
        switch (type) {
          SheezyPostType.journal => sheezyJournalContentMax,
          SheezyPostType.literature => sheezyWorkTextMax,
          SheezyPostType.artwork => sheezyArtworkDescriptionMax,
        })
      'Sheezy.Art ${type.label} '
          '${type == SheezyPostType.artwork ? 'description' : 'text'} '
          'is at most '
          '${type == SheezyPostType.artwork ? sheezyArtworkDescriptionMax : sheezyWorkTextMax} '
          'characters (${content.length} written).',
    if (type != SheezyPostType.journal &&
        mainFile.trim().isEmpty &&
        !mainFileAttached)
      'Sheezy.Art ${type.label} requires a main file.',
    if (type == SheezyPostType.artwork)
      if (validateSheezyArtworkFileName(mainFile)
          case final String formatProblem)
        formatProblem,
    if (type != SheezyPostType.journal &&
        thumbnail.trim().isEmpty &&
        !thumbnailAttached)
      'Sheezy.Art ${type.label} requires a thumbnail.',
    if (customTagList.length < minCustomTags)
      'Sheezy.Art requires at least $minCustomTags '
          'custom tags (${minCustomTags - customTagList.length} '
          'more required).',
    if (type != SheezyPostType.journal && uploadLimitReached)
      'Sheezy.Art allows $sheezyUploadLimitPer24h artworks '
          'every 24 hours and $uploadedLast24h are already '
          'uploaded — wait for the limit to reset.',
    'Sheezy.Art upload is not wired in the app yet — a '
        'sanitized HAR of the ${type.label} submit flow '
        'wires it. The draft keeps these details for '
        'posting manually on Sheezy.Art; nothing is sent.',
  ];

  List<String> get problems => problemsFor();

  SheezySubmissionDetails copyWith({
    SheezyPostType? type,
    String? title,
    String? content,
    String? attributes,
    Set<SheezyTagGroup>? tagGroups,
    String? customTags,
    SheezyRating? rating,
    String? visibility,
    String? comments,
    int? uploadedLast24h,
    String? mainFile,
    String? thumbnail,
    String? account,
  }) => SheezySubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    content: content ?? this.content,
    attributes: attributes ?? this.attributes,
    tagGroups: tagGroups ?? this.tagGroups,
    customTags: customTags ?? this.customTags,
    rating: rating ?? this.rating,
    visibility: visibility ?? this.visibility,
    comments: comments ?? this.comments,
    uploadedLast24h: uploadedLast24h ?? this.uploadedLast24h,
    mainFile: mainFile ?? this.mainFile,
    thumbnail: thumbnail ?? this.thumbnail,
    account: account ?? this.account,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'content': content,
    'attributes': attributes,
    'tag_groups': [for (final SheezyTagGroup g in tagGroups) g.name],
    'custom_tags': customTags,
    'rating': rating.name,
    'visibility': visibility,
    'comments': comments,
    'uploaded_last_24h': uploadedLast24h,
    'main_file': mainFile,
    'thumbnail': thumbnail,
    'account': account,
  };

  factory SheezySubmissionDetails.fromJson(Map<String, dynamic> json) =>
      SheezySubmissionDetails(
        type: SheezyPostType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        content: json['content'] as String? ?? '',
        attributes: json['attributes'] as String? ?? '',
        tagGroups: {
          for (final Object? raw in (json['tag_groups'] as List? ?? const []))
            if (raw is String)
              if (SheezyTagGroup.fromName(raw) case final SheezyTagGroup g) g,
        },
        customTags: json['custom_tags'] as String? ?? '',
        rating: SheezyRating.fromName(json['rating'] as String?),
        visibility: json['visibility'] as String? ?? 'Visible to Everyone',
        comments: json['comments'] as String? ?? 'Open to Everyone',
        uploadedLast24h: json['uploaded_last_24h'] as int? ?? 0,
        mainFile: json['main_file'] as String? ?? '',
        thumbnail: json['thumbnail'] as String? ?? '',
        account: json['account'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static SheezySubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return SheezySubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

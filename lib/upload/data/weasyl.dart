import 'dart:convert';

/// §642 Weasyl submission types/details (Okami captures
/// 2026-12-16): Visual, Literary (document or Google Docs
/// embed), Multimedia (music/flash/embed), Character and
/// Journal. The Weasyl upload route is not wired in the app
/// yet (sanitized HAR of the submit flow wires it), so these
/// prepare and validate exactly what its forms ask, like
/// SoFurry/Inkbunny in §642.
enum WeasylSubmissionType {
  visual('Visual'),
  literary('Literary'),
  multimedia('Multimedia'),
  character('Character'),
  journal('Journal');

  const WeasylSubmissionType(this.label);
  final String label;

  static WeasylSubmissionType fromName(String? name) =>
      WeasylSubmissionType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => WeasylSubmissionType.visual,
      );
}

/// Multimedia flavour: music file, flash, or embed link.
enum WeasylMultimediaKind {
  music('Music'),
  flash('Flash'),
  embed('Embed');

  const WeasylMultimediaKind(this.label);
  final String label;

  static WeasylMultimediaKind fromName(String? name) =>
      WeasylMultimediaKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => WeasylMultimediaKind.music,
      );
}

/// Literary source: uploaded document or Google Docs embed.
enum WeasylLiterarySource {
  document('Document'),
  googleDocs('Google Docs embed');

  const WeasylLiterarySource(this.label);
  final String label;

  static WeasylLiterarySource fromName(String? name) =>
      WeasylLiterarySource.values.firstWhere(
        (s) => s.name == name,
        orElse: () => WeasylLiterarySource.document,
      );
}

enum WeasylRating {
  general('General'),
  mature('Mature'),
  explicit('Explicit');

  const WeasylRating(this.label);
  final String label;

  static WeasylRating fromName(String? name) => WeasylRating.values.firstWhere(
    (r) => r.name == name,
    orElse: () => WeasylRating.general,
  );

  /// The shared rating picker adapted: safe→General,
  /// suggestive/questionable→Mature, explicit→Explicit.
  static WeasylRating fromRatingWord(String ratingWord) => switch (ratingWord) {
    'explicit' => WeasylRating.explicit,
    'suggestive' || 'questionable' => WeasylRating.mature,
    _ => WeasylRating.general,
  };
}

/// Visual: JPEG/PNG/GIF/WebP up to 50 MB, with thumbnail.
const Set<String> weasylVisualExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
};
const int weasylVisualMaxMb = 50;

/// Literary document: MD/TXT up to 2 MB, PDF up to 10 MB;
/// cover up to 10 MB, with thumbnail.
const Map<String, int> weasylLiteraryLimitsMb = {'md': 2, 'txt': 2, 'pdf': 10};
const int weasylCoverMaxMb = 10;

String? validateWeasylVisualFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!weasylVisualExtensions.contains(extension)) {
    return 'Weasyl Visual accepts JPEG/PNG/GIF/WebP, not .$extension.';
  }
  if (fileSize > weasylVisualMaxMb * 1024 * 1024) {
    return 'Weasyl Visual caps files at $weasylVisualMaxMb MB '
        'and this file is larger.';
  }
  return null;
}

String? validateWeasylLiteraryFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  final int? capMb = weasylLiteraryLimitsMb[extension];
  if (capMb == null) {
    return 'Weasyl Literary accepts MD/TXT (2 MB) or PDF '
        '(10 MB), not .$extension — or embed a Google Doc.';
  }
  if (fileSize > capMb * 1024 * 1024) {
    return 'Weasyl Literary caps .$extension at $capMb MB '
        'and this file is larger.';
  }
  return null;
}

String? validateWeasylCoverFile({
  required String fileName,
  required int fileSize,
}) {
  if (fileSize > weasylCoverMaxMb * 1024 * 1024) {
    return 'Weasyl cover caps at $weasylCoverMaxMb MB and '
        'this file is larger.';
  }
  return null;
}

/// The shared info/options block every Weasyl type carries:
/// title, subcategory, folder, rating, description, tags
/// (spaces separate, underscores inside), custom thumbnail,
/// critique welcome, friends only, no notifications.
class WeasylSubmissionDetails {
  const WeasylSubmissionDetails({
    this.type = WeasylSubmissionType.visual,
    this.multimediaKind = WeasylMultimediaKind.music,
    this.literarySource = WeasylLiterarySource.document,
    this.googleDocsEmbed = '',
    this.embedLink = '',
    this.title = '',
    this.subcategory = '',
    this.folder = '',
    this.rating = WeasylRating.general,
    this.description = '',
    this.tags = '',
    this.customThumbnail = false,
    this.critiqueWelcome = false,
    this.friendsOnly = false,
    this.noNotifications = false,
    this.characterName = '',
    this.characterAge = '',
    this.characterGender = '',
    this.characterHeight = '',
    this.characterWeight = '',
    this.characterSpecies = '',
    this.journalContent = '',
  });

  final WeasylSubmissionType type;
  final WeasylMultimediaKind multimediaKind;
  final WeasylLiterarySource literarySource;

  /// Google Docs embed link for Literary embeds.
  final String googleDocsEmbed;

  /// Multimedia embed link (Bandcamp/Sketchfab/SoundCloud/
  /// Vimeo/YouTube); embeds get no auto thumbnail there.
  final String embedLink;
  final String title;
  final String subcategory;
  final String folder;
  final WeasylRating rating;
  final String description;

  /// Space-separated, underscores inside a tag.
  final String tags;
  final bool customThumbnail;
  final bool critiqueWelcome;
  final bool friendsOnly;
  final bool noNotifications;

  /// Character bio: name/age/gender/height/weight/species
  /// (picture 50 MB with thumbnail, rating, description,
  /// tags and friends-only are the shared block above).
  final String characterName;
  final String characterAge;
  final String characterGender;
  final String characterHeight;
  final String characterWeight;
  final String characterSpecies;

  /// Journal body (title/rating/tags/friends-only shared).
  final String journalContent;

  List<String> get problems => [
    if (title.trim().isEmpty) 'Weasyl asks a title.',
    if (type == WeasylSubmissionType.literary &&
        literarySource == WeasylLiterarySource.googleDocs &&
        !googleDocsEmbed.trim().contains('docs.google.com'))
      'Paste the Google Docs embed link (docs.google.com).',
    if (type == WeasylSubmissionType.character && characterName.trim().isEmpty)
      'Weasyl Character asks the character name.',
    if (type == WeasylSubmissionType.journal && journalContent.trim().isEmpty)
      'Weasyl Journal asks the journal content.',
    if (type == WeasylSubmissionType.multimedia &&
        multimediaKind == WeasylMultimediaKind.embed &&
        validateWeasylEmbedLink(embedLink) != null)
      validateWeasylEmbedLink(embedLink)!,
  ];

  WeasylSubmissionDetails copyWith({
    WeasylSubmissionType? type,
    WeasylMultimediaKind? multimediaKind,
    WeasylLiterarySource? literarySource,
    String? googleDocsEmbed,
    String? embedLink,
    String? title,
    String? subcategory,
    String? folder,
    WeasylRating? rating,
    String? description,
    String? tags,
    bool? customThumbnail,
    bool? critiqueWelcome,
    bool? friendsOnly,
    bool? noNotifications,
    String? characterName,
    String? characterAge,
    String? characterGender,
    String? characterHeight,
    String? characterWeight,
    String? characterSpecies,
    String? journalContent,
  }) => WeasylSubmissionDetails(
    type: type ?? this.type,
    multimediaKind: multimediaKind ?? this.multimediaKind,
    literarySource: literarySource ?? this.literarySource,
    googleDocsEmbed: googleDocsEmbed ?? this.googleDocsEmbed,
    embedLink: embedLink ?? this.embedLink,
    title: title ?? this.title,
    subcategory: subcategory ?? this.subcategory,
    folder: folder ?? this.folder,
    rating: rating ?? this.rating,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    customThumbnail: customThumbnail ?? this.customThumbnail,
    critiqueWelcome: critiqueWelcome ?? this.critiqueWelcome,
    friendsOnly: friendsOnly ?? this.friendsOnly,
    noNotifications: noNotifications ?? this.noNotifications,
    characterName: characterName ?? this.characterName,
    characterAge: characterAge ?? this.characterAge,
    characterGender: characterGender ?? this.characterGender,
    characterHeight: characterHeight ?? this.characterHeight,
    characterWeight: characterWeight ?? this.characterWeight,
    characterSpecies: characterSpecies ?? this.characterSpecies,
    journalContent: journalContent ?? this.journalContent,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'multimedia_kind': multimediaKind.name,
    'literary_source': literarySource.name,
    'google_docs_embed': googleDocsEmbed,
    'embed_link': embedLink,
    'title': title,
    'subcategory': subcategory,
    'folder': folder,
    'rating': rating.name,
    'description': description,
    'tags': tags,
    'custom_thumbnail': customThumbnail,
    'critique_welcome': critiqueWelcome,
    'friends_only': friendsOnly,
    'no_notifications': noNotifications,
    'character_name': characterName,
    'character_age': characterAge,
    'character_gender': characterGender,
    'character_height': characterHeight,
    'character_weight': characterWeight,
    'character_species': characterSpecies,
    'journal_content': journalContent,
  };

  factory WeasylSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      WeasylSubmissionDetails(
        type: WeasylSubmissionType.fromName(json['type'] as String?),
        multimediaKind: WeasylMultimediaKind.fromName(
          json['multimedia_kind'] as String?,
        ),
        literarySource: WeasylLiterarySource.fromName(
          json['literary_source'] as String?,
        ),
        googleDocsEmbed: json['google_docs_embed'] as String? ?? '',
        embedLink: json['embed_link'] as String? ?? '',
        title: json['title'] as String? ?? '',
        subcategory: json['subcategory'] as String? ?? '',
        folder: json['folder'] as String? ?? '',
        rating: WeasylRating.fromName(json['rating'] as String?),
        description: json['description'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        customThumbnail: json['custom_thumbnail'] as bool? ?? false,
        critiqueWelcome: json['critique_welcome'] as bool? ?? false,
        friendsOnly: json['friends_only'] as bool? ?? false,
        noNotifications: json['no_notifications'] as bool? ?? false,
        characterName: json['character_name'] as String? ?? '',
        characterAge: json['character_age'] as String? ?? '',
        characterGender: json['character_gender'] as String? ?? '',
        characterHeight: json['character_height'] as String? ?? '',
        characterWeight: json['character_weight'] as String? ?? '',
        characterSpecies: json['character_species'] as String? ?? '',
        journalContent: json['journal_content'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static WeasylSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return WeasylSubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

/// Multimedia file caps: MP3 15 MB, SWF 50 MB.
const Map<String, int> weasylMultimediaLimitsMb = {'mp3': 15, 'swf': 50};

String? validateWeasylMultimediaFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  final int? capMb = weasylMultimediaLimitsMb[extension];
  if (capMb == null) {
    return 'Weasyl Multimedia accepts MP3 (15 MB) or SWF '
        '(50 MB), not .$extension — or embed Bandcamp, '
        'Sketchfab, SoundCloud, Vimeo or YouTube.';
  }
  if (fileSize > capMb * 1024 * 1024) {
    return 'Weasyl Multimedia caps .$extension at $capMb MB '
        'and this file is larger.';
  }
  return null;
}

/// Embed providers Weasyl Multimedia accepts.
const List<String> weasylEmbedProviders = [
  'bandcamp.com',
  'sketchfab.com',
  'soundcloud.com',
  'vimeo.com',
  'youtube.com',
  'youtu.be',
];

String? validateWeasylEmbedLink(String link) {
  final String trimmed = link.trim().toLowerCase();
  if (weasylEmbedProviders.any(trimmed.contains)) return null;
  return 'Weasyl Multimedia embeds Bandcamp, Sketchfab, '
      'SoundCloud, Vimeo or YouTube links.';
}

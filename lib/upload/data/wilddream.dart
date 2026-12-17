import 'dart:convert';

import 'package:e1547/upload/data/content_type.dart';

/// §644 WildDream submit types (Okami, 2026-12-16):
/// Artwork, Collection Comic, Article and Video. The
/// WildDream upload route is not wired in the app and no
/// route is invented: these prepare and validate the
/// type choice and keep it in the draft for manual
/// posting, until a sanitized HAR of the submit flow
/// wires it.
enum WildDreamSubmissionType {
  artwork('Artwork', 'Single artwork image.'),
  collectionComic('Collection Comic', 'Comic collection / series.'),
  article('Article', 'Written article.'),
  video('Video', 'Video post.');

  const WildDreamSubmissionType(this.label, this.description);
  final String label;
  final String description;

  bool get isMulti => this == WildDreamSubmissionType.collectionComic;

  /// The shared Submit content type this type reads as.
  UploadContentType get contentType => switch (this) {
    WildDreamSubmissionType.artwork => UploadContentType.artwork,
    WildDreamSubmissionType.collectionComic => UploadContentType.comic,
    WildDreamSubmissionType.article => UploadContentType.writing,
    WildDreamSubmissionType.video => UploadContentType.video,
  };

  static WildDreamSubmissionType fromName(String? name) =>
      WildDreamSubmissionType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => WildDreamSubmissionType.artwork,
      );
}

/// §644 WildDream Artwork limits (Okami capture):
/// multi up to 10 images, 16 MB each, JPG/PNG/GIF,
/// all ages (no R18).
const int wildDreamArtworkMaxFiles = 10;
const int wildDreamArtworkMaxFileMb = 16;
const Set<String> wildDreamArtworkExtensions = {'jpg', 'jpeg', 'png', 'gif'};

String? validateWildDreamArtworkFiles(
  List<({String fileName, int fileSize})> files,
) {
  if (files.length > wildDreamArtworkMaxFiles) {
    return 'WildDream Artwork takes at most '
        '$wildDreamArtworkMaxFiles images; this has '
        '${files.length}.';
  }
  for (final file in files) {
    final String extension = file.fileName.split('.').last.toLowerCase();
    if (!wildDreamArtworkExtensions.contains(extension)) {
      return '${file.fileName}: WildDream Artwork takes '
          'JPG/PNG/GIF only.';
    }
    if (file.fileSize > wildDreamArtworkMaxFileMb * 1024 * 1024) {
      return '${file.fileName}: WildDream Artwork caps '
          'images at $wildDreamArtworkMaxFileMb MB.';
    }
  }
  return null;
}

/// §644 WildDream Video is a Bilibili repost only.
bool isWildDreamBilibiliUrl(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  return host == 'bilibili.com' ||
      host.endsWith('.bilibili.com') ||
      host == 'b23.tv';
}

class WildDreamSubmissionDetails {
  const WildDreamSubmissionDetails({
    this.type = WildDreamSubmissionType.artwork,
    this.title = '',
    this.description = '',
    this.tags = '',
    this.cover = '',
    this.pages = '',
    this.articleText = '',
    this.videoUrl = '',
    this.original = true,
    this.aiGenerated = false,
    this.allAges = true,
    this.species = '',
    this.category = '',
    this.copyright = '',
    this.rating = '',
    this.collection = '',
    this.recentTags = '',
    this.saveForbidden = false,
    this.watermark = false,
    this.fullDownload = true,
    this.timestamp = '',
    this.aiConfusion = false,
    this.mist = false,
    this.collectionTitle = '',
    this.isComic = true,
    this.firstAsCover = true,
    this.showNavigation = true,
    this.defaultSort = 'filename',
    this.translation = '',
    this.collectionDescription = '',
    this.articleKind = 'original',
    this.articleSource = '',
    this.articleAuthorization = '',
    this.videoUid = '',
    this.videoProfile = '',
    this.animal = false,
  });

  final WildDreamSubmissionType type;
  final String title;
  final String description;
  final String tags;

  /// Cover as file/URL/post text (Collection Comic/Video).
  final String cover;

  /// Collection Comic pages, one per line (file/URL/post),
  /// in reading order.
  final String pages;

  /// Article body.
  final String articleText;

  /// Video file/URL text.
  final String videoUrl;

  /// §644 Artwork: original work, AI disclosure (never
  /// default), all ages with no R18, species/category/
  /// copyright (copyright not editable after posting),
  /// rating, collection, recent tags, save-forbidden,
  /// watermark, full download, timestamp, AI-confusion
  /// and Mist marks.
  final bool original;
  final bool aiGenerated;
  final bool allAges;
  final String species;
  final String category;
  final String copyright;
  final String rating;
  final String collection;
  final String recentTags;
  final bool saveForbidden;
  final bool watermark;
  final bool fullDownload;
  final String timestamp;
  final bool aiConfusion;
  final bool mist;

  /// §644 Collection: its own title, is-comic mark,
  /// first page/image as cover, show navigation,
  /// default sort (filename), translation note and the
  /// collection description editor text.
  final String collectionTitle;
  final bool isComic;
  final bool firstAsCover;
  final bool showNavigation;
  final String defaultSort;
  final String translation;
  final String collectionDescription;

  /// §644 Article: original or reprint, with source and
  /// authorization for reprints, no R18, title, content
  /// editor and rating not editable after posting
  /// (shared [title]/[articleText]/[rating]/[allAges]).
  final String articleKind;
  final String articleSource;
  final String articleAuthorization;

  bool get isReprint => articleKind == 'reprint';

  /// §644 Video: Bilibili repost only, own uid/profile,
  /// original, animal, all ages (shared
  /// [original]/[allAges]).
  final String videoUid;
  final String videoProfile;
  final bool animal;

  /// Collection title, falling back to the shared title.
  String get effectiveCollectionTitle =>
      collectionTitle.trim().isNotEmpty ? collectionTitle : title;

  /// Cover actually used: the first page when
  /// [firstAsCover] is on, else the cover field.
  String get effectiveCover =>
      firstAsCover && pageList.isNotEmpty ? pageList.first : cover;

  /// Pages in the collection default sort order:
  /// filename sorts by base name, anything else keeps
  /// reading order.
  List<String> get sortedCollectionPages {
    final List<String> pages = pageList;
    if (defaultSort.trim().toLowerCase() != 'filename') return pages;
    final List<String> sorted = [...pages]
      ..sort(
        (a, b) => a
            .split('/')
            .last
            .toLowerCase()
            .compareTo(b.split('/').last.toLowerCase()),
      );
    return sorted;
  }

  List<String> get pageList => [
    for (final String line in pages.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  List<String> get problems => [
    if (type == WildDreamSubmissionType.collectionComic && pageList.isEmpty)
      'WildDream Collection Comic needs its pages, '
          'one per line in reading order.',
    if (type == WildDreamSubmissionType.collectionComic &&
        effectiveCollectionTitle.trim().isEmpty)
      'WildDream Collection needs its title.',
    if (type == WildDreamSubmissionType.collectionComic &&
        defaultSort.trim().isEmpty)
      'WildDream Collection needs a default sort '
          '(filename by default).',
    if (type == WildDreamSubmissionType.article && articleText.trim().isEmpty)
      'WildDream Article needs its text.',
    if (type == WildDreamSubmissionType.video && videoUrl.trim().isEmpty)
      'WildDream Video needs the Bilibili repost URL.',
    if (type == WildDreamSubmissionType.video &&
        videoUrl.trim().isNotEmpty &&
        !isWildDreamBilibiliUrl(videoUrl))
      'WildDream Video is a Bilibili repost only '
          '(bilibili.com / b23.tv).',
    if (type == WildDreamSubmissionType.video && videoUid.trim().isEmpty)
      'WildDream Video needs your own Bilibili uid.',
    if (type == WildDreamSubmissionType.article &&
        isReprint &&
        articleSource.trim().isEmpty)
      'WildDream Article reprint needs its source.',
    if (type == WildDreamSubmissionType.article &&
        isReprint &&
        articleAuthorization.trim().isEmpty)
      'WildDream Article reprint needs its authorization.',
    if (!allAges) 'WildDream here is all ages — no R18 in this form.',
    if (aiGenerated && original)
      'WildDream: AI-generated work is not marked '
          'original; untick one of the two.',
    'WildDream upload is not wired in the app yet — a '
        'sanitized HAR of the submit flow wires it. The '
        'draft keeps these ${type.label} details for '
        'posting manually on WildDream; nothing is sent.',
  ];

  WildDreamSubmissionDetails copyWith({
    WildDreamSubmissionType? type,
    String? title,
    String? description,
    String? tags,
    String? cover,
    String? pages,
    String? articleText,
    String? videoUrl,
    bool? original,
    bool? aiGenerated,
    bool? allAges,
    String? species,
    String? category,
    String? copyright,
    String? rating,
    String? collection,
    String? recentTags,
    bool? saveForbidden,
    bool? watermark,
    bool? fullDownload,
    String? timestamp,
    bool? aiConfusion,
    bool? mist,
    String? collectionTitle,
    bool? isComic,
    bool? firstAsCover,
    bool? showNavigation,
    String? defaultSort,
    String? translation,
    String? collectionDescription,
    String? articleKind,
    String? articleSource,
    String? articleAuthorization,
    String? videoUid,
    String? videoProfile,
    bool? animal,
  }) => WildDreamSubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    cover: cover ?? this.cover,
    pages: pages ?? this.pages,
    articleText: articleText ?? this.articleText,
    videoUrl: videoUrl ?? this.videoUrl,
    original: original ?? this.original,
    aiGenerated: aiGenerated ?? this.aiGenerated,
    allAges: allAges ?? this.allAges,
    species: species ?? this.species,
    category: category ?? this.category,
    copyright: copyright ?? this.copyright,
    rating: rating ?? this.rating,
    collection: collection ?? this.collection,
    recentTags: recentTags ?? this.recentTags,
    saveForbidden: saveForbidden ?? this.saveForbidden,
    watermark: watermark ?? this.watermark,
    fullDownload: fullDownload ?? this.fullDownload,
    timestamp: timestamp ?? this.timestamp,
    aiConfusion: aiConfusion ?? this.aiConfusion,
    mist: mist ?? this.mist,
    collectionTitle: collectionTitle ?? this.collectionTitle,
    isComic: isComic ?? this.isComic,
    firstAsCover: firstAsCover ?? this.firstAsCover,
    showNavigation: showNavigation ?? this.showNavigation,
    defaultSort: defaultSort ?? this.defaultSort,
    translation: translation ?? this.translation,
    collectionDescription: collectionDescription ?? this.collectionDescription,
    articleKind: articleKind ?? this.articleKind,
    articleSource: articleSource ?? this.articleSource,
    articleAuthorization: articleAuthorization ?? this.articleAuthorization,
    videoUid: videoUid ?? this.videoUid,
    videoProfile: videoProfile ?? this.videoProfile,
    animal: animal ?? this.animal,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'description': description,
    'tags': tags,
    'cover': cover,
    'pages': pages,
    'article_text': articleText,
    'video_url': videoUrl,
    'original': original,
    'ai_generated': aiGenerated,
    'all_ages': allAges,
    'species': species,
    'category': category,
    'copyright': copyright,
    'rating': rating,
    'collection': collection,
    'recent_tags': recentTags,
    'save_forbidden': saveForbidden,
    'watermark': watermark,
    'full_download': fullDownload,
    'timestamp': timestamp,
    'ai_confusion': aiConfusion,
    'mist': mist,
    'collection_title': collectionTitle,
    'is_comic': isComic,
    'first_as_cover': firstAsCover,
    'show_navigation': showNavigation,
    'default_sort': defaultSort,
    'translation': translation,
    'collection_description': collectionDescription,
    'article_kind': articleKind,
    'article_source': articleSource,
    'article_authorization': articleAuthorization,
    'video_uid': videoUid,
    'video_profile': videoProfile,
    'animal': animal,
  };

  factory WildDreamSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        cover: json['cover'] as String? ?? '',
        pages: json['pages'] as String? ?? '',
        articleText: json['article_text'] as String? ?? '',
        videoUrl: json['video_url'] as String? ?? '',
        original: json['original'] as bool? ?? true,
        aiGenerated: json['ai_generated'] as bool? ?? false,
        allAges: json['all_ages'] as bool? ?? true,
        species: json['species'] as String? ?? '',
        category: json['category'] as String? ?? '',
        copyright: json['copyright'] as String? ?? '',
        rating: json['rating'] as String? ?? '',
        collection: json['collection'] as String? ?? '',
        recentTags: json['recent_tags'] as String? ?? '',
        saveForbidden: json['save_forbidden'] as bool? ?? false,
        watermark: json['watermark'] as bool? ?? false,
        fullDownload: json['full_download'] as bool? ?? true,
        timestamp: json['timestamp'] as String? ?? '',
        aiConfusion: json['ai_confusion'] as bool? ?? false,
        mist: json['mist'] as bool? ?? false,
        collectionTitle: json['collection_title'] as String? ?? '',
        isComic: json['is_comic'] as bool? ?? true,
        firstAsCover: json['first_as_cover'] as bool? ?? true,
        showNavigation: json['show_navigation'] as bool? ?? true,
        defaultSort: json['default_sort'] as String? ?? 'filename',
        translation: json['translation'] as String? ?? '',
        collectionDescription: json['collection_description'] as String? ?? '',
        articleKind: json['article_kind'] as String? ?? 'original',
        articleSource: json['article_source'] as String? ?? '',
        articleAuthorization: json['article_authorization'] as String? ?? '',
        videoUid: json['video_uid'] as String? ?? '',
        videoProfile: json['video_profile'] as String? ?? '',
        animal: json['animal'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  static WildDreamSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return WildDreamSubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

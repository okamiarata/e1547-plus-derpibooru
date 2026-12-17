import 'dart:convert';

/// §643 Pixiv submit types (Okami, 2026-12-16):
/// Illustrations, Manga, Novels and Collections. Pixiv has
/// no official upload API for third-party apps, so nothing
/// is sent and no route is invented: these prepare the
/// equivalent form (Explicit = R-18 etc., see adaptation)
/// and keep it in the draft for manual posting.
enum PixivSubmissionType {
  illustrations('Illustrations', 'Single or multi-page illustration.'),
  manga('Manga', 'Multi-page manga work.'),
  novels('Novels', 'Text novel.'),
  collections('Collections', 'A collection of works.');

  const PixivSubmissionType(this.label, this.description);
  final String label;
  final String description;

  bool get isMulti =>
      this == PixivSubmissionType.manga ||
      this == PixivSubmissionType.collections;

  static PixivSubmissionType fromName(String? name) =>
      PixivSubmissionType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => PixivSubmissionType.illustrations,
      );
}

enum PixivAgeRestriction {
  all('All ages'),
  slightly('Slightly sexual'),
  r18('R-18'),
  r18g('R-18G');

  const PixivAgeRestriction(this.label);
  final String label;
  static PixivAgeRestriction fromName(String? name) => PixivAgeRestriction
      .values
      .firstWhere((a) => a.name == name, orElse: () => PixivAgeRestriction.all);
  static PixivAgeRestriction fromRatingWord(String ratingWord) =>
      switch (ratingWord) {
        'explicit' => PixivAgeRestriction.r18,
        'questionable' => PixivAgeRestriction.r18,
        'suggestive' => PixivAgeRestriction.slightly,
        _ => PixivAgeRestriction.all,
      };
}

enum PixivVisibility {
  public('Public'),
  loggedIn('Logged-in users'),
  myPixiv('My Pixiv'),
  private('Private');

  const PixivVisibility(this.label);
  final String label;
  static PixivVisibility fromName(String? name) => PixivVisibility.values
      .firstWhere((v) => v.name == name, orElse: () => PixivVisibility.public);
}

/// §643 Pixiv limits: Illustrations title 32, caption
/// 3000, up to 10 tags; Novels title 100, text 300000,
/// caption 3000, up to 10 tags.
const int pixivIllustrationTitleMax = 32;
const int pixivCaptionMax = 3000;
const int pixivMaxTags = 10;
const int pixivNovelTitleMax = 100;
const int pixivNovelTextMax = 300000;

/// §643 Pixiv Collections: title 100, caption 3000,
/// 1-10 tags (recommended tags offered), template slots,
/// spoiler blur; not editable after publishing except tags.
const int pixivCollectionTitleMax = 100;

class PixivSubmissionDetails {
  const PixivSubmissionDetails({
    this.type = PixivSubmissionType.illustrations,
    this.title = '',
    this.caption = '',
    this.tags = '',
    this.series = '',
    this.original = true,
    this.age = PixivAgeRestriction.all,
    this.aiGenerated = false,
    this.translation = '',
    this.visibility = PixivVisibility.public,
    this.commentsOpen = true,
    this.collections = '',
    this.editTags = true,
    this.communityTags = true,
    this.imageResponse = false,
    this.publishDate = '',
    this.premium = false,
    this.workLanguage = 'es',
    this.novelText = '',
    this.oneShot = true,
    this.createSeries = false,
    this.cover = '',
    this.vertical = false,
    this.background = '',
    this.survey = '',
    this.draft = true,
    this.templateSlots = '',
    this.recommendedTags = '',
    this.spoilerBlur = false,
  });

  final PixivSubmissionType type;
  final String title;
  final String caption;
  final String tags;
  final String series;
  final bool original;
  final PixivAgeRestriction age;

  /// AI-generated disclosure, explicit only, never default.
  final bool aiGenerated;
  final String translation;
  final PixivVisibility visibility;
  final bool commentsOpen;
  final String collections;
  final bool editTags;
  final bool communityTags;
  final bool imageResponse;

  /// Scheduled date text (Premium on Pixiv).
  final String publishDate;
  final bool premium;

  /// Work language (Manga/Novels).
  final String workLanguage;

  /// Novel body (300k) and Series/One-shot choice.
  final String novelText;
  final bool oneShot;
  final bool createSeries;

  /// Novel cover (file/URL/post text) with preview/edit.
  final String cover;
  final bool vertical;
  final String background;
  final String survey;

  /// Save as draft / preview before posting manually.
  final bool draft;

  /// Collection template slots + recommended tags text.
  final String templateSlots;
  final String recommendedTags;
  final bool spoilerBlur;

  List<String> get tagList => [
    for (final String raw in tags.split(RegExp(r'[,\s]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get problems => [
    if (type == PixivSubmissionType.illustrations &&
        title.length > pixivIllustrationTitleMax)
      'Pixiv Illustrations title is longer than '
          '$pixivIllustrationTitleMax characters.',
    if (type == PixivSubmissionType.novels && title.length > pixivNovelTitleMax)
      'Pixiv Novels title is longer than $pixivNovelTitleMax characters.',
    if (caption.length > pixivCaptionMax)
      'Pixiv caption is longer than $pixivCaptionMax characters.',
    if (novelText.length > pixivNovelTextMax)
      'Pixiv novel text is longer than $pixivNovelTextMax characters.',
    if (type == PixivSubmissionType.collections &&
        title.length > pixivCollectionTitleMax)
      'Pixiv Collections title is longer than '
          '$pixivCollectionTitleMax characters.',
    if (type == PixivSubmissionType.collections && tagList.isEmpty)
      'Pixiv Collections needs at least 1 tag (max $pixivMaxTags).',
    if (tagList.length > pixivMaxTags)
      'Pixiv takes up to $pixivMaxTags tags '
          '(this has ${tagList.length}).',
    if (type == PixivSubmissionType.manga &&
        !tagList.any((t) => t.toLowerCase() == '#manga' || t == 'Manga'))
      'Pixiv Manga carries the #Manga tag.',
    'Pixiv has no official upload API for third-party '
        'apps, so ${type.label} cannot be sent from here. '
        'The draft keeps these details and the preview '
        'shows the Pixiv equivalent (Explicit = R-18) '
        'for posting manually on Pixiv.',
  ];

  PixivSubmissionDetails copyWith({
    PixivSubmissionType? type,
    String? title,
    String? caption,
    String? tags,
    String? series,
    bool? original,
    PixivAgeRestriction? age,
    bool? aiGenerated,
    String? translation,
    PixivVisibility? visibility,
    bool? commentsOpen,
    String? collections,
    bool? editTags,
    bool? communityTags,
    bool? imageResponse,
    String? publishDate,
    bool? premium,
    String? workLanguage,
    String? novelText,
    bool? oneShot,
    bool? createSeries,
    String? cover,
    bool? vertical,
    String? background,
    String? survey,
    bool? draft,
    String? templateSlots,
    String? recommendedTags,
    bool? spoilerBlur,
  }) => PixivSubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    caption: caption ?? this.caption,
    tags: tags ?? this.tags,
    series: series ?? this.series,
    original: original ?? this.original,
    age: age ?? this.age,
    aiGenerated: aiGenerated ?? this.aiGenerated,
    translation: translation ?? this.translation,
    visibility: visibility ?? this.visibility,
    commentsOpen: commentsOpen ?? this.commentsOpen,
    collections: collections ?? this.collections,
    editTags: editTags ?? this.editTags,
    communityTags: communityTags ?? this.communityTags,
    imageResponse: imageResponse ?? this.imageResponse,
    publishDate: publishDate ?? this.publishDate,
    premium: premium ?? this.premium,
    workLanguage: workLanguage ?? this.workLanguage,
    novelText: novelText ?? this.novelText,
    oneShot: oneShot ?? this.oneShot,
    createSeries: createSeries ?? this.createSeries,
    cover: cover ?? this.cover,
    vertical: vertical ?? this.vertical,
    background: background ?? this.background,
    survey: survey ?? this.survey,
    draft: draft ?? this.draft,
    templateSlots: templateSlots ?? this.templateSlots,
    recommendedTags: recommendedTags ?? this.recommendedTags,
    spoilerBlur: spoilerBlur ?? this.spoilerBlur,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'caption': caption,
    'tags': tags,
    'series': series,
    'original': original,
    'age': age.name,
    'ai': aiGenerated,
    'translation': translation,
    'visibility': visibility.name,
    'comments_open': commentsOpen,
    'collections': collections,
    'edit_tags': editTags,
    'community_tags': communityTags,
    'image_response': imageResponse,
    'publish_date': publishDate,
    'premium': premium,
    'work_language': workLanguage,
    'novel_text': novelText,
    'one_shot': oneShot,
    'create_series': createSeries,
    'cover': cover,
    'vertical': vertical,
    'background': background,
    'survey': survey,
    'draft': draft,
    'template_slots': templateSlots,
    'recommended_tags': recommendedTags,
    'spoiler_blur': spoilerBlur,
  };

  factory PixivSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      PixivSubmissionDetails(
        type: PixivSubmissionType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        caption: json['caption'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        series: json['series'] as String? ?? '',
        original: json['original'] as bool? ?? true,
        age: PixivAgeRestriction.fromName(json['age'] as String?),
        aiGenerated: json['ai'] as bool? ?? false,
        translation: json['translation'] as String? ?? '',
        visibility: PixivVisibility.fromName(json['visibility'] as String?),
        commentsOpen: json['comments_open'] as bool? ?? true,
        collections: json['collections'] as String? ?? '',
        editTags: json['edit_tags'] as bool? ?? true,
        communityTags: json['community_tags'] as bool? ?? true,
        imageResponse: json['image_response'] as bool? ?? false,
        publishDate: json['publish_date'] as String? ?? '',
        premium: json['premium'] as bool? ?? false,
        workLanguage: json['work_language'] as String? ?? 'es',
        novelText: json['novel_text'] as String? ?? '',
        oneShot: json['one_shot'] as bool? ?? true,
        createSeries: json['create_series'] as bool? ?? false,
        cover: json['cover'] as String? ?? '',
        vertical: json['vertical'] as bool? ?? false,
        background: json['background'] as String? ?? '',
        survey: json['survey'] as String? ?? '',
        draft: json['draft'] as bool? ?? true,
        templateSlots: json['template_slots'] as String? ?? '',
        recommendedTags: json['recommended_tags'] as String? ?? '',
        spoilerBlur: json['spoiler_blur'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  static PixivSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return PixivSubmissionDetails.fromJson(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

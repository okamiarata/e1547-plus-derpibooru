import 'dart:convert';

/// §643 Itaku submit types (Okami, 2026-12-16): Post, Video,
/// Images (multi), Single Image, Commission and Tag. The
/// Itaku upload route is not wired in the app yet — a
/// sanitized HAR of each submit flow wires it — so these
/// prepare and validate what the forms ask, like
/// Weasyl/Inkbunny in §642, without inventing limits the
/// captures did not show.
enum ItakuSubmissionType {
  post('Post', 'A post on your Itaku profile.'),
  video('Video', 'A video submission.'),
  images('Images (multi)', 'Several images as one post.'),
  singleImage('Single Image', 'One image submission.'),
  commission('Commission', 'A commission offering/listing.'),
  tag('Tag', 'Create or edit a tag.');

  const ItakuSubmissionType(this.label, this.description);
  final String label;
  final String description;

  bool get isMulti => this == ItakuSubmissionType.images;
  bool get needsFile => this == video || this == images || this == singleImage;

  static ItakuSubmissionType fromName(String? name) =>
      ItakuSubmissionType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => ItakuSubmissionType.post,
      );
}

enum ItakuRating {
  sfw('SFW'),
  questionable('Questionable'),
  nsfw('NSFW');

  const ItakuRating(this.label);
  final String label;

  static ItakuRating fromName(String? name) => ItakuRating.values.firstWhere(
    (r) => r.name == name,
    orElse: () => ItakuRating.sfw,
  );

  static ItakuRating fromRatingWord(String ratingWord) => switch (ratingWord) {
    'explicit' => ItakuRating.nsfw,
    'suggestive' || 'questionable' => ItakuRating.questionable,
    _ => ItakuRating.sfw,
  };
}

enum ItakuVisibility {
  public('Public'),
  publicGallery('Public Gallery'),
  followers('Followers'),
  private('Private');

  const ItakuVisibility(this.label);
  final String label;

  static ItakuVisibility fromName(String? name) => ItakuVisibility.values
      .firstWhere((v) => v.name == name, orElse: () => ItakuVisibility.public);
}

/// §643 Itaku Post limits (Okami capture): title 100,
/// content 5000, content warning 30, up to 20 existing
/// images attached.
const int itakuPostTitleMax = 100;
const int itakuPostContentMax = 5000;
const int itakuContentWarningMax = 30;
const int itakuPostMaxExistingImages = 20;

/// §643 Itaku Video: 250 MB, supporters 10 GB; title 100
/// required, description 5000, at least 5 tags.
const int itakuVideoMaxMb = 250;
const int itakuVideoSupporterMaxMb = 10 * 1024;
const int itakuVideoMinTags = 5;

/// §643 Itaku Images (multi): 10 MB each (supporter
/// 200 MB), combined 250 MB (supporter 1 GB).
const int itakuImageMaxMb = 10;
const int itakuImageSupporterMaxMb = 200;
const int itakuImagesCombinedMaxMb = 250;
const int itakuImagesCombinedSupporterMaxMb = 1024;

/// §643 Itaku Single Image: 10 MB (supporter 200 MB),
/// same form as Video.
String? validateItakuSingleImageFile({
  required int fileSize,
  bool supporter = false,
}) {
  final int capMb = supporter ? itakuImageSupporterMaxMb : itakuImageMaxMb;
  if (fileSize > capMb * 1024 * 1024) {
    return 'Itaku Single Image caps at $capMb MB'
        '${supporter ? ' for supporters' : ''} and this '
        'file is larger. The multi uploader shares to '
        'the feed.';
  }
  return null;
}

enum ItakuCommissionKind {
  offer('Offer'),
  request('Request'),
  adopt('Adopt'),
  ych('YCH');

  const ItakuCommissionKind(this.label);
  final String label;
  static ItakuCommissionKind fromName(String? name) =>
      ItakuCommissionKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => ItakuCommissionKind.offer,
      );
}

enum ItakuPricing {
  auction('Auction'),
  fixed('Fixed price');

  const ItakuPricing(this.label);
  final String label;
  static ItakuPricing fromName(String? name) => ItakuPricing.values.firstWhere(
    (k) => k.name == name,
    orElse: () => ItakuPricing.fixed,
  );
}

/// §643 Commission: title 100, description 5000, up to 8
/// reference images + 1 thumbnail. Never automates
/// payments or bids.
const int itakuCommissionMaxRefs = 8;

/// §643 Tag: name 60 with underscores, description 5000,
/// category (General…), parent/root, synonym + warning.
const int itakuTagNameMax = 60;

String? validateItakuVideoFile({
  required String fileName,
  required int fileSize,
  bool supporter = false,
}) {
  final int capMb = supporter ? itakuVideoSupporterMaxMb : itakuVideoMaxMb;
  if (fileSize > capMb * 1024 * 1024) {
    return 'Itaku Video caps at ${supporter ? '10 GB for supporters' : '250 MB'} '
        'and this file is larger.';
  }
  return null;
}

String? validateItakuImagesFiles({
  required List<int> fileSizes,
  bool supporter = false,
}) {
  final int eachMb = supporter ? itakuImageSupporterMaxMb : itakuImageMaxMb;
  final int combinedMb = supporter
      ? itakuImagesCombinedSupporterMaxMb
      : itakuImagesCombinedMaxMb;
  for (final int size in fileSizes) {
    if (size > eachMb * 1024 * 1024) {
      return 'Itaku Images caps each image at $eachMb MB'
          '${supporter ? ' for supporters' : ''} and one '
          'file is larger.';
    }
  }
  final int total = fileSizes.fold(0, (a, b) => a + b);
  if (total > combinedMb * 1024 * 1024) {
    return 'Itaku Images caps the combined size at '
        '${supporter ? '1 GB for supporters' : '250 MB'} '
        'and this set is larger.';
  }
  return null;
}

class ItakuSubmissionDetails {
  const ItakuSubmissionDetails({
    this.type = ItakuSubmissionType.post,
    this.title = '',
    this.description = '',
    this.tags = '',
    this.commissionInfo = '',
    this.tagName = '',
    this.suggestedTags = '',
    this.tagSets = '',
    this.existingImages = '',
    this.imageSearch = '',
    this.folders = '',
    this.visibility = ItakuVisibility.public,
    this.contentWarning = '',
    this.pollQuestion = '',
    this.pollOptions = '',
    this.rating = ItakuRating.sfw,
    this.supporter = false,
    this.shareToFeed = true,
    this.history = '',
    this.commissionKind = ItakuCommissionKind.offer,
    this.pricing = ItakuPricing.fixed,
    this.currency = 'USD',
    this.priceMin = '',
    this.priceMax = '',
    this.references = '',
    this.slots = '',
    this.hours = '',
    this.example = '',
    this.tagCategory = 'General',
    this.tagParent = '',
    this.tagSynonym = '',
    this.tagWarning = '',
  });

  final ItakuSubmissionType type;
  final String title;
  final String description;

  /// Tag text as typed (spaces/commas); kept verbatim until a
  /// wired route proves Itaku's exact tag syntax.
  final String tags;

  /// Commission terms/price/slots text for Commission type.
  final String commissionInfo;

  /// The tag being created/edited for Tag type.
  final String tagName;

  /// §643 Post: suggested tags and tag sets as typed.
  final String suggestedTags;
  final String tagSets;

  /// Existing images to attach (ids/URLs, one per line or
  /// comma-separated, up to 20) and the search text used to
  /// find them by folder/text/tags.
  final String existingImages;
  final String imageSearch;

  /// Folders as typed until a wired route lists the account's.
  final String folders;
  final ItakuVisibility visibility;

  /// Content warning, max 30 characters.
  final String contentWarning;

  /// Optional poll: question + options (one per line).
  final String pollQuestion;
  final String pollOptions;
  final ItakuRating rating;

  /// Supporter account: raises Video/Images caps.
  final bool supporter;

  /// Share to feed on publish (Video/Post).
  final bool shareToFeed;

  /// Upload history note kept with the draft (Images).
  final String history;

  final ItakuCommissionKind commissionKind;
  final ItakuPricing pricing;
  final String currency;
  final String priceMin;
  final String priceMax;

  /// Reference images (up to 8, one per line); the shared
  /// thumbnail field is the 1 thumbnail.
  final String references;
  final String slots;
  final String hours;
  final String example;
  final String tagCategory;
  final String tagParent;
  final String tagSynonym;
  final String tagWarning;

  List<String> get referenceList => [
    for (final String raw in references.split(RegExp(r'[,\n]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get tagList => [
    for (final String raw in tags.split(RegExp(r'[,\s]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get existingImageList => [
    for (final String raw in existingImages.split(RegExp(r'[,\n]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get pollOptionList => [
    for (final String raw in pollOptions.split('\n'))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get problems => [
    if (title.length > itakuPostTitleMax)
      'Itaku title is longer than $itakuPostTitleMax characters.',
    if (description.length > itakuPostContentMax)
      'Itaku content is longer than $itakuPostContentMax characters.',
    if (contentWarning.length > itakuContentWarningMax)
      'Itaku content warning is longer than '
          '$itakuContentWarningMax characters.',
    if (existingImageList.length > itakuPostMaxExistingImages)
      'Itaku Post attaches up to $itakuPostMaxExistingImages '
          'existing images (this has ${existingImageList.length}).',
    if ((type == ItakuSubmissionType.video ||
            type == ItakuSubmissionType.singleImage) &&
        title.trim().isEmpty)
      'Itaku ${type.label} needs a title '
          '(max $itakuPostTitleMax characters).',
    if ((type == ItakuSubmissionType.video ||
            type == ItakuSubmissionType.singleImage) &&
        tagList.length < itakuVideoMinTags)
      'Itaku ${type.label} needs at least $itakuVideoMinTags '
          'tags (this has ${tagList.length}).',
    if (type == ItakuSubmissionType.commission &&
        referenceList.length > itakuCommissionMaxRefs)
      'Itaku Commission takes up to $itakuCommissionMaxRefs '
          'reference images (this has ${referenceList.length}).',
    if (type == ItakuSubmissionType.commission &&
        priceMin.trim().isNotEmpty &&
        priceMax.trim().isNotEmpty &&
        (double.tryParse(priceMin) ?? 0) > (double.tryParse(priceMax) ?? 0))
      'Itaku Commission min price is above the max price.',
    if (type == ItakuSubmissionType.tag &&
        tagName.trim().length > itakuTagNameMax)
      'Itaku tag name is longer than $itakuTagNameMax characters.',
    if (type == ItakuSubmissionType.tag && tagName.trim().contains(' '))
      'Itaku tag names use underscores, not spaces.',
    if (pollQuestion.trim().isNotEmpty && pollOptionList.length < 2)
      'Itaku poll needs at least 2 options (one per line).',
    if (type == ItakuSubmissionType.commission && commissionInfo.trim().isEmpty)
      'Itaku Commission needs its commission info '
          '(terms/price/slots) before it can be prepared.',
    if (type == ItakuSubmissionType.tag && tagName.trim().isEmpty)
      'Itaku Tag needs the tag name.',
    'Itaku ${type.label} upload is not wired in the app yet '
        '— a sanitized HAR of its submit flow wires it. '
        'The draft keeps these details.',
  ];

  ItakuSubmissionDetails copyWith({
    ItakuSubmissionType? type,
    String? title,
    String? description,
    String? tags,
    String? commissionInfo,
    String? tagName,
    String? suggestedTags,
    String? tagSets,
    String? existingImages,
    String? imageSearch,
    String? folders,
    ItakuVisibility? visibility,
    String? contentWarning,
    String? pollQuestion,
    String? pollOptions,
    ItakuRating? rating,
    bool? supporter,
    bool? shareToFeed,
    String? history,
    ItakuCommissionKind? commissionKind,
    ItakuPricing? pricing,
    String? currency,
    String? priceMin,
    String? priceMax,
    String? references,
    String? slots,
    String? hours,
    String? example,
    String? tagCategory,
    String? tagParent,
    String? tagSynonym,
    String? tagWarning,
  }) => ItakuSubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    commissionInfo: commissionInfo ?? this.commissionInfo,
    tagName: tagName ?? this.tagName,
    suggestedTags: suggestedTags ?? this.suggestedTags,
    tagSets: tagSets ?? this.tagSets,
    existingImages: existingImages ?? this.existingImages,
    imageSearch: imageSearch ?? this.imageSearch,
    folders: folders ?? this.folders,
    visibility: visibility ?? this.visibility,
    contentWarning: contentWarning ?? this.contentWarning,
    pollQuestion: pollQuestion ?? this.pollQuestion,
    pollOptions: pollOptions ?? this.pollOptions,
    rating: rating ?? this.rating,
    supporter: supporter ?? this.supporter,
    shareToFeed: shareToFeed ?? this.shareToFeed,
    history: history ?? this.history,
    commissionKind: commissionKind ?? this.commissionKind,
    pricing: pricing ?? this.pricing,
    currency: currency ?? this.currency,
    priceMin: priceMin ?? this.priceMin,
    priceMax: priceMax ?? this.priceMax,
    references: references ?? this.references,
    slots: slots ?? this.slots,
    hours: hours ?? this.hours,
    example: example ?? this.example,
    tagCategory: tagCategory ?? this.tagCategory,
    tagParent: tagParent ?? this.tagParent,
    tagSynonym: tagSynonym ?? this.tagSynonym,
    tagWarning: tagWarning ?? this.tagWarning,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'description': description,
    'tags': tags,
    'commission_info': commissionInfo,
    'tag_name': tagName,
    'suggested_tags': suggestedTags,
    'tag_sets': tagSets,
    'existing_images': existingImages,
    'image_search': imageSearch,
    'folders': folders,
    'visibility': visibility.name,
    'content_warning': contentWarning,
    'poll_question': pollQuestion,
    'poll_options': pollOptions,
    'rating': rating.name,
    'supporter': supporter,
    'share_to_feed': shareToFeed,
    'history': history,
    'commission_kind': commissionKind.name,
    'pricing': pricing.name,
    'currency': currency,
    'price_min': priceMin,
    'price_max': priceMax,
    'references': references,
    'slots': slots,
    'hours': hours,
    'example': example,
    'tag_category': tagCategory,
    'tag_parent': tagParent,
    'tag_synonym': tagSynonym,
    'tag_warning': tagWarning,
  };

  factory ItakuSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      ItakuSubmissionDetails(
        type: ItakuSubmissionType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        commissionInfo: json['commission_info'] as String? ?? '',
        tagName: json['tag_name'] as String? ?? '',
        suggestedTags: json['suggested_tags'] as String? ?? '',
        tagSets: json['tag_sets'] as String? ?? '',
        existingImages: json['existing_images'] as String? ?? '',
        imageSearch: json['image_search'] as String? ?? '',
        folders: json['folders'] as String? ?? '',
        visibility: ItakuVisibility.fromName(json['visibility'] as String?),
        contentWarning: json['content_warning'] as String? ?? '',
        pollQuestion: json['poll_question'] as String? ?? '',
        pollOptions: json['poll_options'] as String? ?? '',
        rating: ItakuRating.fromName(json['rating'] as String?),
        supporter: json['supporter'] as bool? ?? false,
        shareToFeed: json['share_to_feed'] as bool? ?? true,
        history: json['history'] as String? ?? '',
        commissionKind: ItakuCommissionKind.fromName(
          json['commission_kind'] as String?,
        ),
        pricing: ItakuPricing.fromName(json['pricing'] as String?),
        currency: json['currency'] as String? ?? 'USD',
        priceMin: json['price_min'] as String? ?? '',
        priceMax: json['price_max'] as String? ?? '',
        references: json['references'] as String? ?? '',
        slots: json['slots'] as String? ?? '',
        hours: json['hours'] as String? ?? '',
        example: json['example'] as String? ?? '',
        tagCategory: json['tag_category'] as String? ?? 'General',
        tagParent: json['tag_parent'] as String? ?? '',
        tagSynonym: json['tag_synonym'] as String? ?? '',
        tagWarning: json['tag_warning'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static ItakuSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ItakuSubmissionDetails.fromJson(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

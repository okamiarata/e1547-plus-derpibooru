import 'dart:convert';

/// §642 e621 upload form details, shared by blep.art and
/// e926 (§643: same Danbooru form, min-10 included)
/// (Okami capture
/// 2026-12-16): file/URL, similar posts check, sources or
/// no-source, artists/contributors, characters (sex, count,
/// names), body/species, contentious tags, rating E/Q/S,
/// other tags (min 10 general), related-tags preview,
/// parent ID and DText description preview.
enum E621Rating {
  explicit('E — Explicit'),
  questionable('Q — Questionable'),
  safe('S — Safe');

  const E621Rating(this.label);
  final String label;

  String get letter => name[0];

  static E621Rating fromRatingWord(String ratingWord) => switch (ratingWord) {
    'explicit' => E621Rating.explicit,
    'suggestive' || 'questionable' => E621Rating.questionable,
    _ => E621Rating.safe,
  };
}

const int e621OtherTagsMin = 10;

class E621UploadDetails {
  const E621UploadDetails({
    this.fileUrl = '',
    this.noSource = false,
    this.artists = '',
    this.contributors = '',
    this.characterSex = '',
    this.characterCount = '',
    this.characterNames = '',
    this.bodyTypes = '',
    this.species = '',
    this.contentious = '',
    this.otherTags = '',
    this.parentId = '',
  });

  /// Direct file URL alternative/source (the wired route
  /// still uploads the picked file; the URL travels as a
  /// source and feeds the similar-posts check note).
  final String fileUrl;
  final bool noSource;

  /// Space-separated names, underscores inside.
  final String artists;
  final String contributors;
  final String characterSex;

  /// solo / duo / group / zero_pictured…
  final String characterCount;
  final String characterNames;
  final String bodyTypes;
  final String species;
  final String contentious;

  /// General tags, at least [e621OtherTagsMin].
  final String otherTags;
  final String parentId;

  List<String> _tokens(String text) => [
    for (final String raw in text.split(RegExp(r'[\s,]+')))
      if (raw.trim().isNotEmpty) raw.trim().toLowerCase(),
  ];

  List<String> get otherTagList => _tokens(otherTags);

  /// Tags this panel contributes to the e621 upload, in
  /// e621 form (artist:/contributor: namespaces, plain
  /// character/species/body/contentious/general tags).
  List<String> get composedTags => [
    for (final String artist in _tokens(artists)) 'artist:$artist',
    for (final String contributor in _tokens(contributors))
      'contributor:$contributor',
    ..._tokens(characterNames),
    ..._tokens(characterSex),
    ..._tokens(characterCount),
    ..._tokens(species),
    ..._tokens(bodyTypes),
    ..._tokens(contentious),
    ...otherTagList,
  ];

  List<String> get problems => [
    if (otherTagList.length < e621OtherTagsMin)
      'e621/blep.art ask at least $e621OtherTagsMin general tags in '
          'Other tags (this one has ${otherTagList.length}).',
    if (parentId.trim().isNotEmpty && int.tryParse(parentId.trim()) == null)
      'Parent ID must be the numeric post id.',
  ];

  E621UploadDetails copyWith({
    String? fileUrl,
    bool? noSource,
    String? artists,
    String? contributors,
    String? characterSex,
    String? characterCount,
    String? characterNames,
    String? bodyTypes,
    String? species,
    String? contentious,
    String? otherTags,
    String? parentId,
  }) => E621UploadDetails(
    fileUrl: fileUrl ?? this.fileUrl,
    noSource: noSource ?? this.noSource,
    artists: artists ?? this.artists,
    contributors: contributors ?? this.contributors,
    characterSex: characterSex ?? this.characterSex,
    characterCount: characterCount ?? this.characterCount,
    characterNames: characterNames ?? this.characterNames,
    bodyTypes: bodyTypes ?? this.bodyTypes,
    species: species ?? this.species,
    contentious: contentious ?? this.contentious,
    otherTags: otherTags ?? this.otherTags,
    parentId: parentId ?? this.parentId,
  );

  Map<String, dynamic> toJson() => {
    'file_url': fileUrl,
    'no_source': noSource,
    'artists': artists,
    'contributors': contributors,
    'character_sex': characterSex,
    'character_count': characterCount,
    'character_names': characterNames,
    'body_types': bodyTypes,
    'species': species,
    'contentious': contentious,
    'other_tags': otherTags,
    'parent_id': parentId,
  };

  factory E621UploadDetails.fromJson(Map<String, dynamic> json) =>
      E621UploadDetails(
        fileUrl: json['file_url'] as String? ?? '',
        noSource: json['no_source'] as bool? ?? false,
        artists: json['artists'] as String? ?? '',
        contributors: json['contributors'] as String? ?? '',
        characterSex: json['character_sex'] as String? ?? '',
        characterCount: json['character_count'] as String? ?? '',
        characterNames: json['character_names'] as String? ?? '',
        bodyTypes: json['body_types'] as String? ?? '',
        species: json['species'] as String? ?? '',
        contentious: json['contentious'] as String? ?? '',
        otherTags: json['other_tags'] as String? ?? '',
        parentId: json['parent_id'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static E621UploadDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return E621UploadDetails.fromJson(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

const String e621UploadDetailsKey = 'upload_e621_details_642';

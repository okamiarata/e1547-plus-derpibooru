import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What kind of character this is: an original character, a fursona
/// (the user's own persona) or a ponysona (their pony persona).
enum CharacterType {
  oc('OC'),
  fursona('Fursona'),
  ponysona('Ponysona');

  const CharacterType(this.label);

  final String label;

  static CharacterType fromName(String? name) => CharacterType.values
      .firstWhere((type) => type.name == name, orElse: () => CharacterType.oc);
}

/// One image attached to a character.
///
/// `local` images are files copied into the app's support directory
/// (`characters/` folder) — [path] is the file name there. `url`
/// images are remote — [path] is the full URL, e.g. the image of a
/// linked publication.
@immutable
class CharacterImage {
  const CharacterImage({required this.kind, required this.path});

  factory CharacterImage.fromJson(Map<String, dynamic> json) => CharacterImage(
    kind: json['kind'] as String? ?? 'url',
    path: json['path'] as String? ?? '',
  );

  factory CharacterImage.local(String fileName) =>
      CharacterImage(kind: 'local', path: fileName);

  factory CharacterImage.url(String url) =>
      CharacterImage(kind: 'url', path: url);

  final String kind;

  final String path;

  bool get isLocal => kind == 'local';

  Map<String, dynamic> toJson() => {'kind': kind, 'path': path};

  @override
  bool operator ==(Object other) =>
      other is CharacterImage && other.kind == kind && other.path == path;

  @override
  int get hashCode => Object.hash(kind, path);
}

/// Whether a character matches a search query: every word of the
/// query (case-insensitive) must appear in the name, the species
/// or the tags. Shared by the gallery filter
/// (`CharactersPage._filtered`) and the characters-mode search page
/// (`CharactersSearchPage`), so both search the same way.
bool characterMatchesQuery(StudioCharacter character, String query) {
  final String trimmed = query.trim().toLowerCase();
  if (trimmed.isEmpty) return true;
  final String haystack = [
    character.name,
    character.species,
    ...character.tags,
  ].join(' ').toLowerCase();
  return trimmed.split(RegExp(r'\s+')).every((word) => haystack.contains(word));
}

/// One of the user's own characters (OC, fursona or ponysona).
///
/// Stored locally in the app's Drift database (`characters_table`,
/// raw SQL — no generated table code; see CharacterRepository).
/// The tags come from a source the user picks, or are synced from a
/// publication link (see `syncCharacterTagsFromLink`): [tagSource]
/// is the host they came from (or `'manual'`), [tagLink] the
/// publication URL, [tagUpdated] when they were last synced.
class StudioCharacter {
  StudioCharacter({
    this.id,
    required this.name,
    this.type = CharacterType.oc,
    this.species = '',
    this.description = '',
    this.stories = '',
    this.lore = '',
    this.wishes = '',
    this.values = '',
    this.skills = '',
    this.genderIdentity = '',
    this.sexuality = '',
    this.pronouns = '',
    this.images = const [],
    this.tags = const [],
    this.tagSource,
    this.tagLink,
    this.tagUpdated,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a character from a `characters_table` row
  /// (`QueryRow.data`).
  factory StudioCharacter.fromRow(Map<String, Object?> row) {
    List<CharacterImage> images = [];
    final Object? rawImages = row['images'];
    if (rawImages is String && rawImages.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawImages);
        if (decoded is List) {
          images = decoded
              .whereType<Map<String, dynamic>>()
              .map(CharacterImage.fromJson)
              .toList();
        }
      } on FormatException {
        images = [];
      }
    }
    List<String> tags = [];
    final Object? rawTags = row['tags'];
    if (rawTags is String && rawTags.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawTags);
        if (decoded is List) {
          tags = decoded.map((tag) => tag.toString()).toList();
        }
      } on FormatException {
        tags = [];
      }
    }
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioCharacter(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      type: CharacterType.fromName(row['type'] as String?),
      species: row['species'] as String? ?? '',
      description: row['description'] as String? ?? '',
      stories: row['stories'] as String? ?? '',
      lore: row['lore'] as String? ?? '',
      wishes: row['wishes'] as String? ?? '',
      values: row['values_text'] as String? ?? '',
      skills: row['skills'] as String? ?? '',
      genderIdentity: row['gender_identity'] as String? ?? '',
      sexuality: row['sexuality'] as String? ?? '',
      pronouns: row['pronouns'] as String? ?? '',
      images: images,
      tags: tags,
      tagSource: row['tag_source'] as String?,
      tagLink: row['tag_link'] as String?,
      tagUpdated: _parseDateOrNull(row['tag_updated']),
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioCharacter.fromJson(Map<String, dynamic> json) =>
      StudioCharacter.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  final String name;

  final CharacterType type;

  final String species;

  final String description;

  final String stories;

  final String lore;

  final String wishes;

  final String values;

  final String skills;

  final String genderIdentity;

  final String sexuality;

  final String pronouns;

  /// The first image is the character's main image.
  final List<CharacterImage> images;

  final List<String> tags;

  /// Host the tags came from (e.g. `derpibooru.org`), or `'manual'`.
  final String? tagSource;

  /// Publication URL the tags were synced from, if any.
  final String? tagLink;

  final DateTime? tagUpdated;

  final DateTime createdAt;

  final DateTime updatedAt;

  CharacterImage? get mainImage => images.isEmpty ? null : images.first;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'species': species,
    'description': description,
    'stories': stories,
    'lore': lore,
    'wishes': wishes,
    'values_text': values,
    'skills': skills,
    'gender_identity': genderIdentity,
    'sexuality': sexuality,
    'pronouns': pronouns,
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'tags': jsonEncode(tags),
    'tag_source': tagSource,
    'tag_link': tagLink,
    'tag_updated': tagUpdated?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioCharacter copyWith({
    int? id,
    String? name,
    CharacterType? type,
    String? species,
    String? description,
    String? stories,
    String? lore,
    String? wishes,
    String? values,
    String? skills,
    String? genderIdentity,
    String? sexuality,
    String? pronouns,
    List<CharacterImage>? images,
    List<String>? tags,
    String? tagSource,
    String? tagLink,
    DateTime? tagUpdated,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioCharacter(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    species: species ?? this.species,
    description: description ?? this.description,
    stories: stories ?? this.stories,
    lore: lore ?? this.lore,
    wishes: wishes ?? this.wishes,
    values: values ?? this.values,
    skills: skills ?? this.skills,
    genderIdentity: genderIdentity ?? this.genderIdentity,
    sexuality: sexuality ?? this.sexuality,
    pronouns: pronouns ?? this.pronouns,
    images: images ?? this.images,
    tags: tags ?? this.tags,
    tagSource: tagSource ?? this.tagSource,
    tagLink: tagLink ?? this.tagLink,
    tagUpdated: tagUpdated ?? this.tagUpdated,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

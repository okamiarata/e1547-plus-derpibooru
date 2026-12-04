import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What kind of character this is: an original character, a fursona
/// (the user's own persona), a ponysona (their pony persona) or a
/// roleplay character — a character played in a roleplay campaign
/// (see [StudioCharacter.roleplaySystem]).
enum CharacterType {
  oc('OC'),
  fursona('Fursona'),
  ponysona('Ponysona'),
  roleplay('Roleplay Character');

  const CharacterType(this.label);

  final String label;

  static CharacterType fromName(String? name) => CharacterType.values
      .firstWhere((type) => type.name == name, orElse: () => CharacterType.oc);
}

/// Common roleplay systems offered as suggestions for a roleplay
/// character's system (see [StudioCharacter.roleplaySystem]):
/// free text, so anything else can be typed in. Empty means no
/// system; `Freeform` is the suggestion for system-less or custom
/// play — it is a label, not a rule set.
const List<String> kRoleplaySystems = [
  'D&D 5e',
  'Pathfinder 2e',
  'Call of Cthulhu',
  'Vampire: The Masquerade',
  'Freeform',
];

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

/// Where a character's profile came from: applied from an F-List
/// or Wolfery profile sync, or created by hand in the app
/// (Local). This is the character's *profile* origin — it is
/// separate from [StudioCharacter.tagSource], which records where
/// the character's *tags* came from: a character can have tags
/// synced from a publication link and still be Local, and
/// applying a profile never touches the tags (see
/// `CharacterProfileSyncResult.applyTo`).
enum CharacterSource {
  local('Local'),
  fList('F-List'),
  wolfery('Wolfery');

  const CharacterSource(this.label);

  final String label;

  /// The profile origin of [character], from its recorded
  /// [StudioCharacter.profileSource] (`'f-list.net'` /
  /// `'wolfery.com'`, as recorded by
  /// `CharacterProfileSyncResult`); anything else — including no
  /// recorded origin — is Local.
  static CharacterSource of(StudioCharacter character) =>
      switch (character.profileSource) {
        'f-list.net' => CharacterSource.fList,
        'wolfery.com' => CharacterSource.wolfery,
        _ => CharacterSource.local,
      };
}

/// One of the user's own characters (OC, fursona, ponysona or
/// roleplay character).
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
    this.roleplaySystem = '',
    this.images = const [],
    this.tags = const [],
    this.tagSource,
    this.tagLink,
    this.tagUpdated,
    this.profileSource,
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
      roleplaySystem: row['roleplay_system'] as String? ?? '',
      images: images,
      tags: tags,
      tagSource: row['tag_source'] as String?,
      tagLink: row['tag_link'] as String?,
      tagUpdated: _parseDateOrNull(row['tag_updated']),
      profileSource: row['profile_source'] as String?,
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

  /// The roleplay system this character is played with (e.g.
  /// `'D&D 5e'` — see [kRoleplaySystems] for the suggestions),
  /// or empty when no system is used. Only set for
  /// [CharacterType.roleplay] characters: the editor shows the
  /// field for that type and clears it when the type changes.
  /// Stored in the `roleplay_system` column (schema v21).
  final String roleplaySystem;

  /// The first image is the character's main image.
  final List<CharacterImage> images;

  final List<String> tags;

  /// Host the tags came from (e.g. `derpibooru.org`), or `'manual'`.
  final String? tagSource;

  /// Publication URL the tags were synced from, if any.
  final String? tagLink;

  final DateTime? tagUpdated;

  /// Host the profile was synced from (`'f-list.net'` or
  /// `'wolfery.com'`, see `CharacterProfileSyncResult.source`),
  /// or null when the character was created by hand in the app.
  /// Separate from [tagSource]: the profile sync never touches
  /// the tags, and a tag sync never touches this — so a character
  /// can have tags from a publication link and still be Local.
  /// Read through [CharacterSource.of] for the gallery filter.
  final String? profileSource;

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
    'roleplay_system': roleplaySystem,
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'tags': jsonEncode(tags),
    'tag_source': tagSource,
    'tag_link': tagLink,
    'tag_updated': tagUpdated?.toIso8601String(),
    'profile_source': profileSource,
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
    String? roleplaySystem,
    List<CharacterImage>? images,
    List<String>? tags,
    String? tagSource,
    String? tagLink,
    DateTime? tagUpdated,
    String? profileSource,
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
    roleplaySystem: roleplaySystem ?? this.roleplaySystem,
    images: images ?? this.images,
    tags: tags ?? this.tags,
    tagSource: tagSource ?? this.tagSource,
    tagLink: tagLink ?? this.tagLink,
    tagUpdated: tagUpdated ?? this.tagUpdated,
    profileSource: profileSource ?? this.profileSource,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

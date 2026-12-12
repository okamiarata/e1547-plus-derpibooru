import 'dart:convert';

import 'package:e1547/studio/data/journal_block.dart';
import 'package:flutter/foundation.dart';

/// What kind of character this is: an original character, a fursona
/// (the user's own persona), a ponysona (their pony persona), a
/// roleplay character — a character played in a roleplay campaign
/// (see [StudioCharacter.roleplaySystem]) — or a mainstream
/// character: a character belonging to a franchise, comic, movie,
/// series, anime… (see [StudioCharacter.franchise] and
/// [StudioCharacter.sourceKind]).
enum CharacterType {
  oc('OC'),
  fursona('Fursona'),
  ponysona('Ponysona'),
  roleplay('Roleplay Character'),
  mainstream('Media Character');

  const CharacterType(this.label);

  final String label;

  static CharacterType fromName(String? name) => CharacterType.values
      .firstWhere((type) => type.name == name, orElse: () => CharacterType.oc);
}

/// One Characters-mode section per type (Okami, 2026-12-07):
/// the old single Characters section is replaced by these
/// four. Existing rows keep their [CharacterType] values, so
/// no data moves or is lost.
enum CharacterSection {
  fursonaPonysona('Fursona / Ponysona', [
    CharacterType.fursona,
    CharacterType.ponysona,
  ], CharacterType.fursona),
  original('Original Characters', [CharacterType.oc], CharacterType.oc),
  roleplay('Roleplay Characters', [
    CharacterType.roleplay,
  ], CharacterType.roleplay),
  media('Media Characters', [
    CharacterType.mainstream,
  ], CharacterType.mainstream);

  const CharacterSection(this.title, this.types, this.defaultType);

  final String title;
  final List<CharacterType> types;
  final CharacterType defaultType;

  bool contains(StudioCharacter character) =>
      types.contains(character.type) ||
      (this == CharacterSection.roleplay && character.isRoleplay);

  /// Media characters carry Fanfics; the other sections
  /// carry Stories (Okami, 2026-12-07).
  bool get isMedia => this == CharacterSection.media;

  static CharacterSection of(StudioCharacter character) =>
      CharacterSection.values.firstWhere(
        (section) => section.types.contains(character.type),
        orElse: () => CharacterSection.original,
      );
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

/// One manual roleplay skill: name, description, how it is
/// used and its dice type (Okami, 2026-12-08).
@immutable
class RoleplaySkill {
  const RoleplaySkill({
    this.name = '',
    this.description = '',
    this.use = '',
    this.dice = '',
  });

  factory RoleplaySkill.fromJson(Map<String, dynamic> json) => RoleplaySkill(
    name: json['name'] as String? ?? '',
    description: json['description'] as String? ?? '',
    use: json['use'] as String? ?? '',
    dice: json['dice'] as String? ?? '',
  );

  final String name;
  final String description;
  final String use;
  final String dice;

  RoleplaySkill copyWith({
    String? name,
    String? description,
    String? use,
    String? dice,
  }) => RoleplaySkill(
    name: name ?? this.name,
    description: description ?? this.description,
    use: use ?? this.use,
    dice: dice ?? this.dice,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'use': use,
    'dice': dice,
  };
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
/// query (case-insensitive) must appear in the name, the species,
/// the franchise, the source kind or the tags. Shared by the
/// gallery filter (`CharactersPage._filtered`) and the
/// characters-mode search page (`CharactersSearchPage`), so both
/// search the same way.
bool characterMatchesQuery(StudioCharacter character, String query) {
  final String trimmed = query.trim().toLowerCase();
  if (trimmed.isEmpty) return true;
  final String haystack = [
    character.name,
    character.species,
    character.franchise ?? '',
    character.sourceKind ?? '',
    ...character.nicknames,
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
  wolfery('Wolfery'),
  dndBeyond('D&D Beyond'),
  kiln('Kiln');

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
        'dndbeyond.com' => CharacterSource.dndBeyond,
        'kilnrpg.com' => CharacterSource.kiln,
        _ => CharacterSource.local,
      };
}

/// One relationship between two characters (round 25): a
/// mainstream character's relations — at minimum whether they
/// are friends; other relation kinds are open (free text, e.g.
/// `'friend'`, `'rival'`, `'sibling'`).
///
/// Stored locally in the app's Drift database
/// (`character_relationships`, raw SQL — no generated table
/// code; see CharacterRepository). Unique on
/// (character_id, related_character_id): a character is either
/// related to another one in a given way or not. The relation is
/// stored one-way — the UI lists a character's relations from
/// its own rows.
class CharacterRelationship {
  CharacterRelationship({
    this.id,
    required this.characterId,
    required this.relatedCharacterId,
    this.relation = 'friend',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds a relationship from a `character_relationships` row
  /// (`QueryRow.data`).
  factory CharacterRelationship.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return CharacterRelationship(
      id: row['id'] as int?,
      characterId: row['character_id'] as int? ?? 0,
      relatedCharacterId: row['related_character_id'] as int? ?? 0,
      relation: row['relation'] as String? ?? 'friend',
      createdAt: parseDate(row['created_at']),
    );
  }

  factory CharacterRelationship.fromJson(Map<String, dynamic> json) =>
      CharacterRelationship.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  /// The character the relation belongs to.
  final int characterId;

  /// The other character.
  final int relatedCharacterId;

  /// What the relation is, e.g. `'friend'`.
  final String relation;

  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'character_id': characterId,
    'related_character_id': relatedCharacterId,
    'relation': relation,
    'created_at': createdAt.toIso8601String(),
  };

  CharacterRelationship copyWith({
    int? id,
    int? characterId,
    int? relatedCharacterId,
    String? relation,
    DateTime? createdAt,
  }) => CharacterRelationship(
    id: id ?? this.id,
    characterId: characterId ?? this.characterId,
    relatedCharacterId: relatedCharacterId ?? this.relatedCharacterId,
    relation: relation ?? this.relation,
    createdAt: createdAt ?? this.createdAt,
  );
}

/// One EPUB/PDF book attached to a character (Okami,
/// 2026-12-07): [kind] is `'epub'` or `'pdf'`, [file] is the
/// stored file name in `studio_books/`. EPUB content is also
/// imported into the character fields; PDF is attachment
/// only and opens in the external viewer.
@immutable
class CharacterBookAttachment {
  const CharacterBookAttachment({
    required this.kind,
    required this.file,
    this.title = '',
  });

  factory CharacterBookAttachment.fromJson(Map<String, dynamic> json) =>
      CharacterBookAttachment(
        kind: json['kind'] as String? ?? '',
        file: json['file'] as String? ?? '',
        title: json['title'] as String? ?? '',
      );

  final String kind;
  final String file;
  final String title;

  bool get isPdf => kind == 'pdf';

  Map<String, dynamic> toJson() => {'kind': kind, 'file': file, 'title': title};
}

/// One item linked to a character (§115): a wiki, file,
/// post, pool or comic. [kind] is one of those names,
/// [ref] the lore-entry id / file path / post or pool URL /
/// comic id, [title] its display name. A post/pool linked
/// by searching (§127) keeps the character tag in [ref]
/// plus the chosen Gallery [source] host and [identityId],
/// so reopening searches that exact source; a pasted link
/// keeps its own host in [source]. Creator works link
/// through `StudioWork.characterId` instead.
@immutable
class CharacterLinkedItem {
  const CharacterLinkedItem({
    required this.kind,
    required this.ref,
    this.title = '',
    this.source = '',
    this.identityId,
  });

  factory CharacterLinkedItem.fromJson(Map<String, dynamic> json) =>
      CharacterLinkedItem(
        kind: json['kind'] as String? ?? '',
        ref: json['ref'] as String? ?? '',
        title: json['title'] as String? ?? '',
        source: json['source'] as String? ?? '',
        identityId: json['identity_id'] as int?,
      );

  final String kind;
  final String ref;
  final String title;

  /// Gallery host this post/pool belongs to (§127): the
  /// source chosen for a linked search, or the pasted
  /// link's own host. Empty for files/comics and for items
  /// linked before §127.
  final String source;

  /// Identity chosen for a linked search (§127), when the
  /// exact account matters; reopening falls back to any
  /// identity on [source].
  final int? identityId;

  bool get isSearch => source.isNotEmpty && !ref.startsWith('http');

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'ref': ref,
    'title': title,
    'source': source,
    'identity_id': identityId,
  };

  @override
  bool operator ==(Object other) =>
      other is CharacterLinkedItem &&
      other.kind == kind &&
      other.ref == ref &&
      other.source == source &&
      other.identityId == identityId;

  @override
  int get hashCode => Object.hash(kind, ref, source, identityId);
}

List<CharacterLinkedItem> _linkedItemsFromRow(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(CharacterLinkedItem.fromJson)
          .toList();
    }
  } on FormatException {
    return const [];
  }
  return const [];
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
    this.franchise,
    this.sourceKind,
    this.images = const [],
    this.tags = const [],
    this.tagSource,
    this.tagLink,
    this.tagUpdated,
    this.profileSource,
    this.bookAttachments = const [],
    this.linkedItems = const [],
    this.nicknames = const [],
    this.referenceSheet,
    this.isAdoptOrFandomSpecies = false,
    this.creatorArtist = '',
    this.creatorArtistUrl = '',
    this.speciesUrl = '',
    this.adoptTerms = '',
    this.infoBlocks = const [],
    this.isRoleplay = false,
    this.roleplaySkills = const [],
    this.roleplayCurrency = '',
    this.roleplayEnemies = '',
    this.roleplayAllies = '',
    this.roleplayMissions = '',
    this.roleplayBlocks = const [],
    this.appearance = '',
    this.historyTimeline = '',
    this.personality = '',
    this.likesDislikes = '',
    this.inventory = '',
    this.voice = '',
    this.creditsLinks = '',
    this.nsfwFetishes = '',
    this.nsfwGenitals = '',
    this.nsfwLewdSkills = '',
    this.nsfwAllowed = '',
    this.nsfwNotAllowed = '',
    this.isNsfw = false,
    this.nsfwBlocks = const [],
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

    List<CharacterBookAttachment> bookAttachments = [];
    final Object? rawBooks = row['book_attachments'];
    if (rawBooks is String && rawBooks.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawBooks);
        if (decoded is List) {
          bookAttachments = decoded
              .whereType<Map<String, dynamic>>()
              .map(CharacterBookAttachment.fromJson)
              .toList();
        }
      } on FormatException {
        bookAttachments = [];
      }
    }
    List<String> nicknames = [];
    final Object? rawNicknames = row['nicknames'];
    if (rawNicknames is String && rawNicknames.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawNicknames);
        if (decoded is List) {
          nicknames = decoded.map((name) => name.toString()).toList();
        }
      } on FormatException {
        nicknames = [];
      }
    }
    CharacterImage? referenceSheet;
    final Object? rawReference = row['reference_sheet'];
    if (rawReference is String && rawReference.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawReference);
        if (decoded is Map<String, dynamic>) {
          referenceSheet = CharacterImage.fromJson(decoded);
        }
      } on FormatException {
        referenceSheet = null;
      }
    }
    List<JournalBlock> infoBlocks = [];
    final Object? rawExtra = row['extra_fields'];
    if (rawExtra is String && rawExtra.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawExtra);
        if (decoded is List) {
          infoBlocks = decoded
              .whereType<Map<String, dynamic>>()
              .map(JournalBlock.fromJson)
              .toList();
        }
      } on FormatException {
        infoBlocks = [];
      }
    }
    List<RoleplaySkill> roleplaySkills = [];
    final Object? rawSkills = row['roleplay_skills'];
    if (rawSkills is String && rawSkills.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawSkills);
        if (decoded is List) {
          roleplaySkills = decoded
              .whereType<Map<String, dynamic>>()
              .map(RoleplaySkill.fromJson)
              .toList();
        }
      } on FormatException {
        roleplaySkills = [];
      }
    }
    List<JournalBlock> roleplayBlocks = [];
    final Object? rawRoleplayBlocks = row['roleplay_blocks'];
    if (rawRoleplayBlocks is String && rawRoleplayBlocks.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawRoleplayBlocks);
        if (decoded is List) {
          roleplayBlocks = decoded
              .whereType<Map<String, dynamic>>()
              .map(JournalBlock.fromJson)
              .toList();
        }
      } on FormatException {
        roleplayBlocks = [];
      }
    }
    List<JournalBlock> nsfwBlocks = [];
    final Object? rawNsfwBlocks = row['nsfw_blocks'];
    if (rawNsfwBlocks is String && rawNsfwBlocks.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawNsfwBlocks);
        if (decoded is List) {
          nsfwBlocks = decoded
              .whereType<Map<String, dynamic>>()
              .map(JournalBlock.fromJson)
              .toList();
        }
      } on FormatException {
        nsfwBlocks = [];
      }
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
      franchise: row['franchise'] as String?,
      sourceKind: row['source_kind'] as String?,
      images: images,
      tags: tags,
      tagSource: row['tag_source'] as String?,
      tagLink: row['tag_link'] as String?,
      tagUpdated: _parseDateOrNull(row['tag_updated']),
      profileSource: row['profile_source'] as String?,
      bookAttachments: bookAttachments,
      linkedItems: _linkedItemsFromRow(row['linked_items']),
      nicknames: nicknames,
      referenceSheet: referenceSheet,
      isAdoptOrFandomSpecies:
          (row['is_adopt_or_fandom_species'] as int? ?? 0) != 0,
      creatorArtist: row['creator_artist'] as String? ?? '',
      creatorArtistUrl: row['creator_artist_url'] as String? ?? '',
      speciesUrl: row['species_url'] as String? ?? '',
      adoptTerms: row['adopt_terms'] as String? ?? '',
      infoBlocks: infoBlocks,
      isRoleplay:
          (row['is_roleplay'] as int? ?? 0) != 0 ||
          CharacterType.fromName(row['type'] as String?) ==
              CharacterType.roleplay,
      roleplaySkills: roleplaySkills,
      roleplayCurrency: row['roleplay_currency'] as String? ?? '',
      roleplayEnemies: row['roleplay_enemies'] as String? ?? '',
      roleplayAllies: row['roleplay_allies'] as String? ?? '',
      roleplayMissions: row['roleplay_missions'] as String? ?? '',
      roleplayBlocks: roleplayBlocks,
      appearance: row['appearance'] as String? ?? '',
      historyTimeline: row['history_timeline'] as String? ?? '',
      personality: row['personality'] as String? ?? '',
      likesDislikes: row['likes_dislikes'] as String? ?? '',
      inventory: row['inventory'] as String? ?? '',
      voice: row['voice'] as String? ?? '',
      creditsLinks: row['credits_links'] as String? ?? '',
      nsfwFetishes: row['nsfw_fetishes'] as String? ?? '',
      nsfwGenitals: row['nsfw_genitals'] as String? ?? '',
      nsfwLewdSkills: row['nsfw_lewd_skills'] as String? ?? '',
      nsfwAllowed: row['nsfw_allowed'] as String? ?? '',
      nsfwNotAllowed: row['nsfw_not_allowed'] as String? ?? '',
      isNsfw: (row['is_nsfw'] as int? ?? 0) != 0,
      nsfwBlocks: nsfwBlocks,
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

  /// The franchise a mainstream character comes from (e.g.
  /// `'Beastars'`, `'My Little Pony'`) — free text, set for
  /// [CharacterType.mainstream] characters. Null when unset;
  /// rows written before schema v22 read as null.
  final String? franchise;

  /// What kind of source a mainstream character comes from:
  /// `'franchise'`, `'comic'`, `'movie'`, `'series'`,
  /// `'anime'`, … — free text, set alongside [franchise].
  /// Null when unset.
  final String? sourceKind;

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

  /// EPUB/PDF books attached to this character (schema v29).
  final List<CharacterBookAttachment> bookAttachments;
  final List<CharacterLinkedItem> linkedItems;

  /// Nicknames / apodos for this character (schema v30).
  final List<String> nicknames;

  /// The character's reference sheet image, if chosen.
  final CharacterImage? referenceSheet;

  /// Adopt / Fandom Species: bought adopt or closed/open
  /// species fursona. When true, creator/species/terms
  /// fields below apply.
  final bool isAdoptOrFandomSpecies;
  final String creatorArtist;
  final String creatorArtistUrl;
  final String speciesUrl;
  final String adoptTerms;

  /// Extra information as the same addable Journal blocks
  /// (text, heading, image, grid, table, file, link…),
  /// reorderable, in user order (Okami, 2026-12-07).
  final List<JournalBlock> infoBlocks;

  /// Roleplay checkbox for Fursona/Ponysona/OC: also appears
  /// in Roleplay Characters and enables the role fields.
  /// Roleplay-type characters always count as roleplay.
  final bool isRoleplay;
  final List<RoleplaySkill> roleplaySkills;
  final String roleplayCurrency;
  final String roleplayEnemies;
  final String roleplayAllies;
  final String roleplayMissions;

  /// System-specific sections as configurable Journal blocks.
  final List<JournalBlock> roleplayBlocks;
  final String appearance;
  final String historyTimeline;
  final String personality;
  final String likesDislikes;
  final String inventory;
  final String voice;
  final String creditsLinks;
  final String nsfwFetishes;
  final String nsfwGenitals;
  final String nsfwLewdSkills;
  final String nsfwAllowed;
  final String nsfwNotAllowed;
  final bool isNsfw;
  final List<JournalBlock> nsfwBlocks;

  bool get roleplayEnabled => isRoleplay || type == CharacterType.roleplay;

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
    'franchise': franchise,
    'source_kind': sourceKind,
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'tags': jsonEncode(tags),
    'tag_source': tagSource,
    'tag_link': tagLink,
    'tag_updated': tagUpdated?.toIso8601String(),
    'profile_source': profileSource,
    'book_attachments': jsonEncode(
      bookAttachments.map((book) => book.toJson()).toList(),
    ),
    'linked_items': jsonEncode(
      linkedItems.map((item) => item.toJson()).toList(),
    ),
    'nicknames': jsonEncode(nicknames),
    'reference_sheet': referenceSheet == null
        ? null
        : jsonEncode(referenceSheet!.toJson()),
    'is_adopt_or_fandom_species': isAdoptOrFandomSpecies ? 1 : 0,
    'creator_artist': creatorArtist,
    'creator_artist_url': creatorArtistUrl,
    'species_url': speciesUrl,
    'adopt_terms': adoptTerms,
    'extra_fields': jsonEncode(
      infoBlocks.map((block) => block.toJson()).toList(),
    ),
    'is_roleplay': isRoleplay ? 1 : 0,
    'roleplay_skills': jsonEncode(
      roleplaySkills.map((skill) => skill.toJson()).toList(),
    ),
    'roleplay_currency': roleplayCurrency,
    'roleplay_enemies': roleplayEnemies,
    'roleplay_allies': roleplayAllies,
    'roleplay_missions': roleplayMissions,
    'roleplay_blocks': jsonEncode(
      roleplayBlocks.map((block) => block.toJson()).toList(),
    ),
    'appearance': appearance,
    'history_timeline': historyTimeline,
    'personality': personality,
    'likes_dislikes': likesDislikes,
    'inventory': inventory,
    'voice': voice,
    'credits_links': creditsLinks,
    'nsfw_fetishes': nsfwFetishes,
    'nsfw_genitals': nsfwGenitals,
    'nsfw_lewd_skills': nsfwLewdSkills,
    'nsfw_allowed': nsfwAllowed,
    'nsfw_not_allowed': nsfwNotAllowed,
    'is_nsfw': isNsfw ? 1 : 0,
    'nsfw_blocks': jsonEncode(nsfwBlocks.map((b) => b.toJson()).toList()),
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
    String? franchise,
    String? sourceKind,
    List<CharacterImage>? images,
    List<String>? tags,
    String? tagSource,
    String? tagLink,
    DateTime? tagUpdated,
    String? profileSource,
    List<CharacterBookAttachment>? bookAttachments,
    List<CharacterLinkedItem>? linkedItems,
    List<String>? nicknames,
    CharacterImage? referenceSheet,
    bool? isAdoptOrFandomSpecies,
    String? creatorArtist,
    String? creatorArtistUrl,
    String? speciesUrl,
    String? adoptTerms,
    List<JournalBlock>? infoBlocks,
    bool? isRoleplay,
    List<RoleplaySkill>? roleplaySkills,
    String? roleplayCurrency,
    String? roleplayEnemies,
    String? roleplayAllies,
    String? roleplayMissions,
    List<JournalBlock>? roleplayBlocks,
    String? appearance,
    String? historyTimeline,
    String? personality,
    String? likesDislikes,
    String? inventory,
    String? voice,
    String? creditsLinks,
    String? nsfwFetishes,
    String? nsfwGenitals,
    String? nsfwLewdSkills,
    String? nsfwAllowed,
    String? nsfwNotAllowed,
    bool? isNsfw,
    List<JournalBlock>? nsfwBlocks,
    bool clearReferenceSheet = false,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [franchise] (copyWith cannot set a nullable field
    /// to null on its own).
    bool clearFranchise = false,

    /// Clears [sourceKind].
    bool clearSourceKind = false,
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
    franchise: clearFranchise ? null : (franchise ?? this.franchise),
    sourceKind: clearSourceKind ? null : (sourceKind ?? this.sourceKind),
    images: images ?? this.images,
    tags: tags ?? this.tags,
    tagSource: tagSource ?? this.tagSource,
    tagLink: tagLink ?? this.tagLink,
    tagUpdated: tagUpdated ?? this.tagUpdated,
    profileSource: profileSource ?? this.profileSource,
    bookAttachments: bookAttachments ?? this.bookAttachments,
    linkedItems: linkedItems ?? this.linkedItems,
    nicknames: nicknames ?? this.nicknames,
    referenceSheet: clearReferenceSheet
        ? null
        : (referenceSheet ?? this.referenceSheet),
    isAdoptOrFandomSpecies:
        isAdoptOrFandomSpecies ?? this.isAdoptOrFandomSpecies,
    creatorArtist: creatorArtist ?? this.creatorArtist,
    creatorArtistUrl: creatorArtistUrl ?? this.creatorArtistUrl,
    speciesUrl: speciesUrl ?? this.speciesUrl,
    adoptTerms: adoptTerms ?? this.adoptTerms,
    infoBlocks: infoBlocks ?? this.infoBlocks,
    isRoleplay: isRoleplay ?? this.isRoleplay,
    roleplaySkills: roleplaySkills ?? this.roleplaySkills,
    roleplayCurrency: roleplayCurrency ?? this.roleplayCurrency,
    roleplayEnemies: roleplayEnemies ?? this.roleplayEnemies,
    roleplayAllies: roleplayAllies ?? this.roleplayAllies,
    roleplayMissions: roleplayMissions ?? this.roleplayMissions,
    roleplayBlocks: roleplayBlocks ?? this.roleplayBlocks,
    appearance: appearance ?? this.appearance,
    historyTimeline: historyTimeline ?? this.historyTimeline,
    personality: personality ?? this.personality,
    likesDislikes: likesDislikes ?? this.likesDislikes,
    inventory: inventory ?? this.inventory,
    voice: voice ?? this.voice,
    creditsLinks: creditsLinks ?? this.creditsLinks,
    nsfwFetishes: nsfwFetishes ?? this.nsfwFetishes,
    nsfwGenitals: nsfwGenitals ?? this.nsfwGenitals,
    nsfwLewdSkills: nsfwLewdSkills ?? this.nsfwLewdSkills,
    nsfwAllowed: nsfwAllowed ?? this.nsfwAllowed,
    nsfwNotAllowed: nsfwNotAllowed ?? this.nsfwNotAllowed,
    isNsfw: isNsfw ?? this.isNsfw,
    nsfwBlocks: nsfwBlocks ?? this.nsfwBlocks,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

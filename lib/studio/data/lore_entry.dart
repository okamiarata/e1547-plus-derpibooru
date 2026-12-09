import 'dart:convert';

import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:flutter/foundation.dart';

/// Where a lore entry came from: written in the app, imported
/// from a wiki (the Feeds wiki search — WikiFur, MLP Wiki…), or
/// a link to an external wiki (Fandom, WikiFur, D&D Beyond…).
enum LoreSource {
  local('Local'),
  imported('Imported'),
  link('Link');

  const LoreSource(this.label);

  final String label;

  static LoreSource fromName(String? name) => LoreSource.values.firstWhere(
    (source) => source.name == name,
    orElse: () => LoreSource.local,
  );
}

/// One entity a lore entry is about — a character, a place, or
/// anything else the Lore/Wiki section links to. [type] is the
/// kind (`'character'`, `'place'`, …); [id] is the row id in its
/// own table when it has one (a character id), else null.
@immutable
class LoreLinkedEntity {
  const LoreLinkedEntity({required this.type, this.id});

  factory LoreLinkedEntity.fromJson(Map<String, dynamic> json) =>
      LoreLinkedEntity(
        type: json['type'] as String? ?? '',
        id: json['id'] as int?,
      );

  final String type;

  final int? id;

  Map<String, dynamic> toJson() => {'type': type, 'id': id};

  @override
  bool operator ==(Object other) =>
      other is LoreLinkedEntity && other.type == type && other.id == id;

  @override
  int get hashCode => Object.hash(type, id);
}

/// One entry of the Lore / Wiki section (round 25): lore about
/// characters, places and more, written with the same text/block
/// engine as Journals ([JournalBlock] — text, images, characters,
/// posts, references, and `context` blocks that link to other
/// lore entries).
///
/// Stored locally in the app's Drift database (`lore_entries`,
/// raw SQL — no generated table code; see StudioRepository).
/// [source] records whether the entry was written locally,
/// imported from a wiki, or is a link to an external wiki — in
/// the last two cases [sourceUrl] is the wiki page it came from
/// or points to.
class LoreEntry {
  LoreEntry({
    this.id,
    required this.title,
    this.blocks = const [],
    this.linkedEntities = const [],
    this.source = LoreSource.local,
    this.sourceUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds an entry from a `lore_entries` row (`QueryRow.data`).
  factory LoreEntry.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    List<LoreLinkedEntity> entities = [];
    final Object? rawEntities = row['linked_entities'];
    if (rawEntities is String && rawEntities.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawEntities);
        if (decoded is List) {
          entities = decoded
              .whereType<Map<String, dynamic>>()
              .map(LoreLinkedEntity.fromJson)
              .toList();
        }
      } on FormatException {
        entities = [];
      }
    }

    return LoreEntry(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      blocks: journalBlocksFromJson(row['blocks'] as String?),
      linkedEntities: entities,
      source: LoreSource.fromName(row['source'] as String?),
      sourceUrl: row['source_url'] as String?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory LoreEntry.fromJson(Map<String, dynamic> json) =>
      LoreEntry.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  /// The entry's content, as ordered [JournalBlock]s.
  final List<JournalBlock> blocks;

  /// What the entry is about (characters, places…).
  final List<LoreLinkedEntity> linkedEntities;

  final LoreSource source;

  /// The wiki page the entry was imported from, or the external
  /// wiki it links to; null for local entries.
  final String? sourceUrl;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// The entry's plain text — its text blocks joined — for
  /// previews and search.
  /// Card cover: first valid content image, never chrome.
  String? get coverImageUrl {
    for (final JournalBlock block in blocks) {
      if (block.type != JournalBlockType.image) continue;
      final String url = block.imageValue;
      if (url.isEmpty || isChromeImageUrl(url)) continue;
      final int? width = block.imageWidth;
      final int? height = block.imageHeight;
      if ((width != null && width <= 64) || (height != null && height <= 48)) {
        continue;
      }
      return url;
    }
    return null;
  }

  String get plainText => blocks
      .where((block) => block.type == JournalBlockType.text)
      .map((block) => block.text)
      .join('\n\n');

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'blocks': journalBlocksToJson(blocks),
    'linked_entities': jsonEncode(
      linkedEntities.map((entity) => entity.toJson()).toList(),
    ),
    'source': source.name,
    'source_url': sourceUrl,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  LoreEntry copyWith({
    int? id,
    String? title,
    List<JournalBlock>? blocks,
    List<LoreLinkedEntity>? linkedEntities,
    LoreSource? source,
    String? sourceUrl,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [sourceUrl] (copyWith cannot set a nullable field
    /// to null on its own).
    bool clearSourceUrl = false,
  }) => LoreEntry(
    id: id ?? this.id,
    title: title ?? this.title,
    blocks: blocks ?? this.blocks,
    linkedEntities: linkedEntities ?? this.linkedEntities,
    source: source ?? this.source,
    sourceUrl: clearSourceUrl ? null : (sourceUrl ?? this.sourceUrl),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

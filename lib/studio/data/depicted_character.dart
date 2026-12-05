import 'dart:convert';

import 'package:e1547/studio/data/character.dart';

/// Which kind of depicted character this is: a fan-art character
/// or a YCH (your character here) character — the two cases the
/// manual-works spec treats the same way, with the kind recorded
/// so the manual editor can tell them apart.
enum DepictedCharacterKind {
  fanart('Fan art'),
  ych('YCH');

  const DepictedCharacterKind(this.label);

  final String label;

  static DepictedCharacterKind fromName(String? name) =>
      DepictedCharacterKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => DepictedCharacterKind.fanart,
      );
}

/// One character depicted in a manually recorded published work
/// (round 25): the character's name, the franchise it comes from
/// and its image — saved once and reusable across manual works
/// (the manual editor searches saved depicted characters).
///
/// Stored locally in the app's Drift database
/// (`depicted_characters`, raw SQL — no generated table code; see
/// StudioRepository). [image] is required (Okami: "con una
/// imagen") and stored as a [CharacterImage] JSON, same shape as
/// the gallery characters use. [ownerContactId] is the contact
/// who owns the character (the YCH client) — the contact detail
/// shows the depicted characters it owns. The link to a manual
/// work is the `manual_work_characters` join table (one row per
/// manual+character, with a position).
class DepictedCharacter {
  DepictedCharacter({
    this.id,
    required this.name,
    this.franchise = '',
    required this.image,
    this.ownerContactId,
    this.kind = DepictedCharacterKind.fanart,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds a depicted character from a `depicted_characters`
  /// row (`QueryRow.data`).
  factory DepictedCharacter.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    CharacterImage image = const CharacterImage(kind: 'url', path: '');
    final Object? rawImage = row['image'];
    if (rawImage is String && rawImage.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawImage);
        if (decoded is Map<String, dynamic>) {
          image = CharacterImage.fromJson(decoded);
        }
      } on Exception catch (_) {
        image = const CharacterImage(kind: 'url', path: '');
      }
    }

    return DepictedCharacter(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      franchise: row['franchise'] as String? ?? '',
      image: image,
      ownerContactId: row['owner_contact_id'] as int?,
      kind: DepictedCharacterKind.fromName(row['kind'] as String?),
      createdAt: parseDate(row['created_at']),
    );
  }

  factory DepictedCharacter.fromJson(Map<String, dynamic> json) =>
      DepictedCharacter.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String name;

  /// The franchise the character comes from (free text).
  final String franchise;

  /// The character's image (required).
  final CharacterImage image;

  /// The contact who owns the character (the YCH client), if
  /// one was picked; null when the character has no owner.
  final int? ownerContactId;

  final DepictedCharacterKind kind;

  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'franchise': franchise,
    'image': jsonEncode(image.toJson()),
    'owner_contact_id': ownerContactId,
    'kind': kind.name,
    'created_at': createdAt.toIso8601String(),
  };

  DepictedCharacter copyWith({
    int? id,
    String? name,
    String? franchise,
    CharacterImage? image,
    int? ownerContactId,
    DepictedCharacterKind? kind,
    DateTime? createdAt,

    /// Clears [ownerContactId] (copyWith cannot set a nullable
    /// field to null on its own).
    bool clearOwnerContactId = false,
  }) => DepictedCharacter(
    id: id ?? this.id,
    name: name ?? this.name,
    franchise: franchise ?? this.franchise,
    image: image ?? this.image,
    ownerContactId: clearOwnerContactId
        ? null
        : (ownerContactId ?? this.ownerContactId),
    kind: kind ?? this.kind,
    createdAt: createdAt ?? this.createdAt,
  );
}

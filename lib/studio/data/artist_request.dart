import 'dart:convert';

import 'package:e1547/studio/data/overdue.dart';

/// Whether an outgoing request to an artist is still waiting or
/// already delivered.
enum ArtistRequestStatus {
  pending('Pending'),
  delivered('Delivered');

  const ArtistRequestStatus(this.label);

  final String label;

  static ArtistRequestStatus fromName(String? name) =>
      ArtistRequestStatus.values.firstWhere(
        (status) => status.name == name,
        orElse: () => ArtistRequestStatus.pending,
      );
}

/// One request the user made to an artist contact (round 25):
/// an outgoing commission — deliberately a SEPARATE table from
/// StudioWork, so incoming requests (whose `requesterContactId`
/// is the client) can never mix with these. The link to the
/// artist is [artistContactId]; the artist contact detail shows
/// these, pending and delivered.
///
/// Stored locally in the app's Drift database (`artist_requests`,
/// raw SQL — no generated table code; see StudioRepository).
/// [tags], [references] (post URLs) and [characterIds] are JSON
/// columns; [agreedDate] is the agreed delivery date (an
/// [ArtistRequest] is overdue when it is before today and the
/// status is still pending — see [StudioRepository
/// .listOverdueArtistRequests]).
class ArtistRequest {
  ArtistRequest({
    this.id,
    required this.artistContactId,
    this.description = '',
    this.tags = const [],
    this.references = const [],
    this.characterIds = const [],
    this.agreedDate,
    this.status = ArtistRequestStatus.pending,
    this.deliveredLink,
    this.deliveredFile,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a request from an `artist_requests` row
  /// (`QueryRow.data`).
  factory ArtistRequest.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    DateTime? parseDateOrNull(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
    }

    List<String> stringList(Object? raw) {
      if (raw is String && raw.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(raw);
          if (decoded is List) {
            return decoded.map((item) => item.toString()).toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    List<int> intList(Object? raw) {
      if (raw is String && raw.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(raw);
          if (decoded is List) {
            return decoded.whereType<int>().toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    return ArtistRequest(
      id: row['id'] as int?,
      artistContactId: row['artist_contact_id'] as int? ?? 0,
      description: row['description'] as String? ?? '',
      tags: stringList(row['tags']),
      references: stringList(row['references']),
      characterIds: intList(row['character_ids']),
      agreedDate: parseDateOrNull(row['agreed_date']),
      status: ArtistRequestStatus.fromName(row['status'] as String?),
      deliveredLink: row['delivered_link'] as String?,
      deliveredFile: row['delivered_file'] as String?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory ArtistRequest.fromJson(Map<String, dynamic> json) =>
      ArtistRequest.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  /// The artist contact this request was made to.
  final int artistContactId;

  final String description;

  final List<String> tags;

  /// The references sent with the request (post URLs).
  final List<String> references;

  /// The characters sent with the request (gallery ids).
  final List<int> characterIds;

  /// The agreed delivery date; null when none was agreed.
  final DateTime? agreedDate;

  final ArtistRequestStatus status;

  /// Where the delivered work lives (a post URL), when
  /// delivered.
  final String? deliveredLink;

  /// Where the delivered work lives (a local file name), when
  /// delivered.
  final String? deliveredFile;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when the agreed date has passed and the request is
  /// still pending — the shared [isWorkOverdue] rule, which the
  /// repository's overdue query uses too.
  bool get isOverdue => isWorkOverdue(dueDate: agreedDate, status: status.name);

  Map<String, dynamic> toJson() => {
    'id': id,
    'artist_contact_id': artistContactId,
    'description': description,
    'tags': jsonEncode(tags),
    'references': jsonEncode(references),
    'character_ids': jsonEncode(characterIds),
    'agreed_date': agreedDate?.toIso8601String(),
    'status': status.name,
    'delivered_link': deliveredLink,
    'delivered_file': deliveredFile,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  ArtistRequest copyWith({
    int? id,
    int? artistContactId,
    String? description,
    List<String>? tags,
    List<String>? references,
    List<int>? characterIds,
    DateTime? agreedDate,
    ArtistRequestStatus? status,
    String? deliveredLink,
    String? deliveredFile,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [agreedDate] (copyWith cannot set a nullable field
    /// to null on its own).
    bool clearAgreedDate = false,

    /// Clears [deliveredLink].
    bool clearDeliveredLink = false,

    /// Clears [deliveredFile].
    bool clearDeliveredFile = false,
  }) => ArtistRequest(
    id: id ?? this.id,
    artistContactId: artistContactId ?? this.artistContactId,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    references: references ?? this.references,
    characterIds: characterIds ?? this.characterIds,
    agreedDate: clearAgreedDate ? null : (agreedDate ?? this.agreedDate),
    status: status ?? this.status,
    deliveredLink: clearDeliveredLink
        ? null
        : (deliveredLink ?? this.deliveredLink),
    deliveredFile: clearDeliveredFile
        ? null
        : (deliveredFile ?? this.deliveredFile),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

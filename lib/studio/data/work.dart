import 'dart:convert';

import 'package:e1547/studio/data/currency.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/software.dart';
import 'package:e1547/studio/data/source_character.dart';

/// What kind of studio work this is.
///
/// Requests, trades and personal works are tracked on the Requests
/// page; projects on the Projects page. They share one table (and
/// one model) because they share every field — the design only
/// splits them into two sections.
enum StudioWorkKind {
  request('Commission request'),
  trade('Art trade'),
  personal('Personal work'),
  project('Project');

  const StudioWorkKind(this.label);

  final String label;

  static StudioWorkKind fromName(String? name) =>
      StudioWorkKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => StudioWorkKind.request,
      );
}

/// Where a work item is in its life.
///
/// `done` means finished but not yet delivered or published — that
/// is what the Finished page lists. `delivered` / `published`
/// leave the Finished page.
enum StudioWorkStatus {
  pending('Pending'),
  inProgress('In progress'),
  done('Done'),
  delivered('Delivered'),
  published('Published');

  const StudioWorkStatus(this.label);

  final String label;

  static StudioWorkStatus fromName(String? name) =>
      StudioWorkStatus.values.firstWhere(
        (status) => status.name == name,
        orElse: () => StudioWorkStatus.pending,
      );
}

enum StudioWorkUrgency {
  low('Low'),
  medium('Medium'),
  high('High');

  const StudioWorkUrgency(this.label);

  final String label;

  static StudioWorkUrgency fromName(String? name) =>
      StudioWorkUrgency.values.firstWhere(
        (urgency) => urgency.name == name,
        orElse: () => StudioWorkUrgency.medium,
      );
}

/// One commission request, art trade, personal work or project.
///
/// Stored locally in the app's Drift database
/// (`studio_works_table`, raw SQL — no generated table code; see
/// StudioRepository). Requests carry a [requester]; projects
/// usually don't. [dueDate] is a calendar day (midnight) when the
/// work is due — the Tasks page shows works on their due dates.
class StudioWork {
  StudioWork({
    this.id,
    required this.title,
    this.kind = StudioWorkKind.request,
    this.requester = '',
    this.requesterContactId,
    this.description = '',
    this.tags = const [],
    this.urgency = StudioWorkUrgency.medium,
    this.technique = '',
    this.medium,
    this.dueDate,
    this.status = StudioWorkStatus.pending,
    this.publishedUrls = const [],
    this.price,
    this.budget,
    this.currency,
    this.software,
    this.softwareCustom = '',
    this.requestType = '',
    this.materials = const [],
    this.templateId,
    this.characterId,
    this.characterTag,
    this.characterSource,
    this.platform = '',
    this.externalUrl = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a work item from a `studio_works_table` row
  /// (`QueryRow.data`).
  factory StudioWork.fromRow(Map<String, Object?> row) {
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
    List<String> publishedUrls = [];
    final Object? rawUrls = row['published_urls'];
    if (rawUrls is String && rawUrls.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawUrls);
        if (decoded is List) {
          publishedUrls = decoded.map((url) => url.toString()).toList();
        }
      } on FormatException {
        publishedUrls = [];
      }
    }
    List<WorkMaterial> materials = [];
    final Object? rawMaterials = row['materials'];
    if (rawMaterials is String && rawMaterials.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawMaterials);
        if (decoded is List) {
          materials = decoded
              .whereType<Map<String, dynamic>>()
              .map(WorkMaterial.fromJson)
              .toList();
        }
      } on FormatException {
        materials = [];
      }
    }
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioWork(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      kind: StudioWorkKind.fromName(row['kind'] as String?),
      requester: row['requester'] as String? ?? '',
      // Rows written before schema v20 have no requester /
      // character columns and read as no contact, no character.
      requesterContactId: row['requester_contact_id'] as int?,
      description: row['description'] as String? ?? '',
      tags: tags,
      urgency: StudioWorkUrgency.fromName(row['urgency'] as String?),
      technique: row['technique'] as String? ?? '',
      medium: StudioMedium.fromName(row['medium'] as String?),
      dueDate: _parseDateOrNull(row['due_date']),
      status: StudioWorkStatus.fromName(row['status'] as String?),
      publishedUrls: publishedUrls,
      price: (row['price'] as num?)?.toDouble(),
      budget: (row['budget'] as num?)?.toDouble(),
      // Rows written before schema v16 have no currency column
      // and read as null (unset — the editor shows MXN then);
      // a template's currency is copied in when the work is
      // created from it.
      currency: StudioCurrency.fromStoredCode(row['currency'] as String?),
      software: StudioSoftware.fromName(row['software'] as String?),
      softwareCustom: row['software_custom'] as String? ?? '',
      requestType: row['request_type'] as String? ?? '',
      materials: materials,
      templateId: row['template_id'] as int?,
      characterId: row['character_id'] as int?,
      characterTag: row['character_tag'] as String?,
      characterSource: row['character_source'] as String?,
      // Rows written before schema v40 have no platform /
      // external-link columns and read as manual, unlinked.
      platform: row['platform'] as String? ?? '',
      externalUrl: row['external_url'] as String? ?? '',
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioWork.fromJson(Map<String, dynamic> json) =>
      StudioWork.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  final String title;

  final StudioWorkKind kind;

  /// Who asked for this work (requests and trades); empty for
  /// personal works and projects.
  final String requester;

  /// The Contact List id of the requester ([requester] stays the
  /// display name, so the detail view and the title/requester
  /// search keep working unchanged). Null for a free-typed name
  /// — a requester who is not a saved contact. Schema v20.
  final int? requesterContactId;

  final String description;

  final List<String> tags;

  final StudioWorkUrgency urgency;

  /// e.g. digital illustration, watercolor, 3D, pixel art…
  final String technique;

  /// The medium the work is made in (see [StudioMedium]) — the
  /// high-level category, while [technique] is the specific one.
  /// Null when unset; set in the work editor. Rows written before
  /// schema v15 have no column and read as null (unset).
  final StudioMedium? medium;

  /// Calendar day this work is due, if any.
  final DateTime? dueDate;

  final StudioWorkStatus status;

  /// Canonical URLs of the posts this work was published as, in
  /// publication order (see `StudioRepository.markWorkPublished`).
  final List<String> publishedUrls;

  /// The request's price (requests, trades and personal works),
  /// or null when no price is set. Projects use [budget] instead
  /// — the words stay distinct: requests talk about "precio",
  /// projects about "presupuesto".
  final double? price;

  /// The project's budget, or null when no budget is set.
  /// Only projects use this.
  final double? budget;

  /// The ISO currency of [price] / [budget] (round 24, D3),
  /// or null when unset (rows written before schema v16).
  final StudioCurrency? currency;

  /// The software this work is made in, when the medium is
  /// digital (round 24, D4); null when unset or traditional.
  final StudioSoftware? software;

  /// The user-typed software name when [software] is `other`.
  final String softwareCustom;

  /// The commission type as the user sees it (round 24, D1/D2):
  /// the template's display type when the work was created from
  /// a template, or the type picked in the editor (built-in label
  /// or a custom type). Empty when unset.
  final String requestType;

  /// The materials this work needs (round 24, D6), picked from
  /// the materials library — snapshots, not references (see
  /// [WorkMaterial]).
  final List<WorkMaterial> materials;

  /// The template this work was created from, if any
  /// (`studio_templates_table` id).
  final int? templateId;

  /// The Characters-gallery character this work is of — the
  /// artist's own character, or one of the requester contact's
  /// linked characters (`characters_table` id). Null when the
  /// work has no gallery character. Schema v20.
  final int? characterId;

  /// A source character's canonical tag name — the alternative to
  /// [characterId] for a character that lives on Derpibooru or
  /// e621 instead of in the gallery. Only meaningful together
  /// with [characterSource]; null when the work has no source
  /// character. Schema v20.
  final String? characterTag;

  /// The source [characterTag] was picked from
  /// (`SourceCharacterHost.key`: `'derpibooru'` or `'e621'`).
  /// Null when the work has no source character. Schema v20.
  final String? characterSource;

  /// Task 7: the commission platform this request is tracked
  /// for (a `commissionPlatforms` id, see task7.dart), or ''
  /// for a plain manual request. Schema v40.
  final String platform;

  /// Task 7: the manual link to the request/listing/order on
  /// [platform], pasted by the user. Opening it is external;
  /// nothing is sent to the platform. Schema v40.
  final String externalUrl;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// Finished but not yet delivered or published: listed on the
  /// Finished page.
  bool get isFinished => status == StudioWorkStatus.done;

  /// Still being worked on (or waiting to start).
  bool get isOpen =>
      status == StudioWorkStatus.pending ||
      status == StudioWorkStatus.inProgress;

  /// Whether the work has a character at all — a gallery
  /// character ([characterId]) or a complete source character
  /// ([characterTag] + [characterSource]). A lone tag without a
  /// source does not count.
  bool get hasCharacter => characterId != null || sourceCharacter != null;

  /// The source character as a reference, when the work's
  /// character is a source tag rather than a gallery character.
  /// Null when the work has no source character (or the stored
  /// source key is unknown).
  SourceCharacterRef? get sourceCharacter {
    final String? tag = characterTag;
    final SourceCharacterHost? host = SourceCharacterHost.fromKey(
      characterSource,
    );
    if (tag == null || tag.trim().isEmpty || host == null) return null;
    return SourceCharacterRef(tag: tag, host: host);
  }

  /// Whether a work of [requestType] needs a character: Fan Art
  /// and YCH works are OF a character, so the editor must not
  /// save one without it. The rule keys on the work's *type*
  /// string (the editor's Type field — the built-in `YCH` type
  /// or a custom type naming Fan Art / YCH): there is no
  /// fanart/YCH *kind* on [StudioWorkKind], so a custom type
  /// like `Animated YCH` or `Fan Art` counts too (the match is
  /// case-insensitive, spaces ignored, substring). Every other
  /// type keeps the character optional.
  static bool requiresCharacterForType(String? requestType) {
    final String normalized = (requestType ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '');
    return normalized.contains('ych') || normalized.contains('fanart');
  }

  /// Whether this work needs a character (see
  /// [requiresCharacterForType]).
  bool get requiresCharacter => requiresCharacterForType(requestType);

  /// True when [day] is this work's due date (calendar-day
  /// comparison, time of day ignored).
  bool dueOn(DateTime day) {
    final DateTime? due = dueDate;
    if (due == null) return false;
    return due.year == day.year && due.month == day.month && due.day == day.day;
  }

  /// The software as the user sees it (empty when unset).
  String get displaySoftware => digitalSoftwareLabel(software, softwareCustom);

  /// The included materials' cost, grouped by currency code —
  /// the part of the work's price that comes from materials
  /// (see [workMaterialsTotalsByCurrency]).
  Map<String, double> get materialsTotalsByCurrency =>
      workMaterialsTotalsByCurrency(materials);

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'requester': requester,
    'requester_contact_id': requesterContactId,
    'description': description,
    'tags': jsonEncode(tags),
    'urgency': urgency.name,
    'technique': technique,
    'medium': medium?.name,
    'due_date': dueDate?.toIso8601String(),
    'status': status.name,
    'published_urls': jsonEncode(publishedUrls),
    'price': price,
    'budget': budget,
    'currency': currency?.code,
    'software': software?.name,
    'software_custom': softwareCustom,
    'request_type': requestType,
    'materials': jsonEncode(
      materials.map((material) => material.toJson()).toList(),
    ),
    'template_id': templateId,
    'character_id': characterId,
    'character_tag': characterTag,
    'character_source': characterSource,
    'platform': platform,
    'external_url': externalUrl,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioWork copyWith({
    int? id,
    String? title,
    StudioWorkKind? kind,
    String? requester,
    int? requesterContactId,
    String? description,
    List<String>? tags,
    StudioWorkUrgency? urgency,
    String? technique,
    StudioMedium? medium,
    DateTime? dueDate,
    StudioWorkStatus? status,
    List<String>? publishedUrls,
    double? price,
    double? budget,
    StudioCurrency? currency,
    StudioSoftware? software,
    String? softwareCustom,
    String? requestType,
    List<WorkMaterial>? materials,
    int? templateId,
    int? characterId,
    String? characterTag,
    String? characterSource,
    String? platform,
    String? externalUrl,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,

    /// Clears [currency] / [software] the same way.
    bool clearCurrency = false,
    bool clearSoftware = false,

    /// Clears the requester contact link ([requesterContactId]).
    bool clearRequesterContact = false,

    /// Clears the work's character (all three character fields).
    bool clearCharacter = false,
  }) => StudioWork(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    requester: requester ?? this.requester,
    requesterContactId: clearRequesterContact
        ? null
        : (requesterContactId ?? this.requesterContactId),
    description: description ?? this.description,
    tags: tags ?? this.tags,
    urgency: urgency ?? this.urgency,
    technique: technique ?? this.technique,
    medium: clearMedium ? null : (medium ?? this.medium),
    dueDate: dueDate ?? this.dueDate,
    status: status ?? this.status,
    publishedUrls: publishedUrls ?? this.publishedUrls,
    price: price ?? this.price,
    budget: budget ?? this.budget,
    currency: clearCurrency ? null : (currency ?? this.currency),
    software: clearSoftware ? null : (software ?? this.software),
    softwareCustom: softwareCustom ?? this.softwareCustom,
    requestType: requestType ?? this.requestType,
    materials: materials ?? this.materials,
    templateId: templateId ?? this.templateId,
    characterId: clearCharacter ? null : (characterId ?? this.characterId),
    characterTag: clearCharacter ? null : (characterTag ?? this.characterTag),
    characterSource: clearCharacter
        ? null
        : (characterSource ?? this.characterSource),
    platform: platform ?? this.platform,
    externalUrl: externalUrl ?? this.externalUrl,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

import 'dart:convert';

import 'package:e1547/studio/data/currency.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/software.dart';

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

  final DateTime createdAt;

  final DateTime updatedAt;

  /// Finished but not yet delivered or published: listed on the
  /// Finished page.
  bool get isFinished => status == StudioWorkStatus.done;

  /// Still being worked on (or waiting to start).
  bool get isOpen =>
      status == StudioWorkStatus.pending ||
      status == StudioWorkStatus.inProgress;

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
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioWork copyWith({
    int? id,
    String? title,
    StudioWorkKind? kind,
    String? requester,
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
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,

    /// Clears [currency] / [software] the same way.
    bool clearCurrency = false,
    bool clearSoftware = false,
  }) => StudioWork(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    requester: requester ?? this.requester,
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
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

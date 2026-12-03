import 'dart:convert';

import 'package:e1547/studio/data/medium.dart';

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
    int? templateId,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,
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
    templateId: templateId ?? this.templateId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

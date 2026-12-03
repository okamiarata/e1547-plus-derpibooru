/// One saved commission template ("Custom Request") — a
/// reusable price for one kind of commission, in one medium.
///
/// The artist sets their own cost; no price is hard-coded here.
/// A template can seed a new request (its cost becomes the
/// request's price) or a new project (its cost becomes the
/// project's budget) — the work keeps the template's id in
/// `StudioWork.templateId`.
///
/// Stored locally in the app's Drift database
/// (`studio_templates_table`, raw SQL — no generated table code;
/// see StudioRepository).
class StudioTemplate {
  StudioTemplate({
    this.id,
    required this.name,
    this.type = StudioTemplateType.iconHeadshot,
    this.cost = 0,
    this.medium = StudioTemplateMedium.digital,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a template from a `studio_templates_table` row
  /// (`QueryRow.data`).
  factory StudioTemplate.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioTemplate(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      type: StudioTemplateType.fromName(row['type'] as String?),
      cost: (row['cost'] as num?)?.toDouble() ?? 0,
      medium: StudioTemplateMedium.fromName(row['medium'] as String?),
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioTemplate.fromJson(Map<String, dynamic> json) =>
      StudioTemplate.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String name;

  final StudioTemplateType type;

  /// The artist's own price for this commission type, in the
  /// currency they use (the currency is only a label — see
  /// `StudioQuote.currency`).
  final double cost;

  final StudioTemplateMedium medium;

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'cost': cost,
    'medium': medium.name,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioTemplate copyWith({
    int? id,
    String? name,
    StudioTemplateType? type,
    double? cost,
    StudioTemplateMedium? medium,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioTemplate(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    cost: cost ?? this.cost,
    medium: medium ?? this.medium,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// The kinds of commission a template can price. Exactly the
/// types Okami named — no others. "Half-Body" is the label
/// Okami calls "Middlebody", so the label says both.
enum StudioTemplateType {
  iconHeadshot('Icon / Headshot'),
  bust('Bust'),
  halfBody('Half-Body (Middlebody)'),
  fullbody('Fullbody'),
  referenceSheet('Reference Sheet'),
  chibi('Chibi'),
  fullIllustration('Full Illustration / Scene'),
  wallpaper('Wallpaper'),
  animatedIcon('Animated Icon'),
  ych('YCH'),
  emotesStickers('Emotes / Stickers pack'),
  sketch('Sketch'),
  characterDesign('Custom Character Design'),
  badge('Badge');

  const StudioTemplateType(this.label);

  final String label;

  static StudioTemplateType fromName(String? name) =>
      StudioTemplateType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => StudioTemplateType.iconHeadshot,
      );
}

enum StudioTemplateMedium {
  digital('Digital'),
  traditional('Traditional');

  const StudioTemplateMedium(this.label);

  final String label;

  static StudioTemplateMedium fromName(String? name) =>
      StudioTemplateMedium.values.firstWhere(
        (medium) => medium.name == name,
        orElse: () => StudioTemplateMedium.digital,
      );
}

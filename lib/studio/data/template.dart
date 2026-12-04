import 'dart:convert';

import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/currency.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/software.dart';

/// One saved commission template ("Custom Template") — a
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
    this.customType = '',
    this.cost = 0,
    this.currency = StudioCurrency.mxn,
    this.medium = StudioTemplateMedium.digital,
    this.software,
    this.softwareCustom = '',
    this.images = const [],
    this.materials = const [],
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

    return StudioTemplate(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      type: StudioTemplateType.fromName(row['type'] as String?),
      customType: row['custom_type'] as String? ?? '',
      cost: (row['cost'] as num?)?.toDouble() ?? 0,
      // Rows written before schema v16 have no currency column
      // and read as USD — the currency quotes used before; new
      // templates default to MXN (see the constructor).
      currency:
          StudioCurrency.fromStoredCode(row['currency'] as String?) ??
          StudioCurrency.usd,
      medium: StudioTemplateMedium.fromName(row['medium'] as String?),
      software: StudioSoftware.fromName(row['software'] as String?),
      softwareCustom: row['software_custom'] as String? ?? '',
      images: images,
      materials: materials,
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

  /// The user-typed type name when [type] is `other` (round 24,
  /// D2) — also saved in `studio_custom_types_table` so it shows
  /// up in the type dropdown afterwards. Empty otherwise.
  final String customType;

  /// The artist's own price for this commission type, in
  /// [currency].
  final double cost;

  /// The ISO currency of [cost] (new templates default to MXN;
  /// rows written before schema v16 read as USD).
  final StudioCurrency currency;

  final StudioTemplateMedium medium;

  /// The software this commission is made in, when the medium is
  /// digital (round 24, D4); null when unset or traditional.
  final StudioSoftware? software;

  /// The user-typed software name when [software] is `other`.
  final String softwareCustom;

  /// Visual reference images for the template (round 24, D5):
  /// local files in the app support directory's
  /// `studio_templates/` folder or remote URLs — the same
  /// [CharacterImage] pattern as characters. The first image is
  /// the template's cover in the mosaic grid.
  final List<CharacterImage> images;

  /// The materials a traditional commission needs (round 24,
  /// D6), picked from the materials library — snapshots, not
  /// references (see [WorkMaterial]). Empty for digital work.
  final List<WorkMaterial> materials;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// The type as the user sees it: the custom name for `other`,
  /// otherwise the built-in label.
  String get displayType =>
      type == StudioTemplateType.other && customType.trim().isNotEmpty
      ? customType.trim()
      : type.label;

  /// The software as the user sees it (empty when unset).
  String get displaySoftware => digitalSoftwareLabel(software, softwareCustom);

  /// The first image, used as the mosaic cover.
  CharacterImage? get mainImage => images.isEmpty ? null : images.first;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'custom_type': customType,
    'cost': cost,
    'currency': currency.code,
    'medium': medium.name,
    'software': software?.name,
    'software_custom': softwareCustom,
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'materials': jsonEncode(
      materials.map((material) => material.toJson()).toList(),
    ),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioTemplate copyWith({
    int? id,
    String? name,
    StudioTemplateType? type,
    String? customType,
    double? cost,
    StudioCurrency? currency,
    StudioTemplateMedium? medium,
    StudioSoftware? software,
    String? softwareCustom,
    List<CharacterImage>? images,
    List<WorkMaterial>? materials,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [software] (copyWith cannot set a nullable field
    /// to null on its own).
    bool clearSoftware = false,
  }) => StudioTemplate(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    customType: customType ?? this.customType,
    cost: cost ?? this.cost,
    currency: currency ?? this.currency,
    medium: medium ?? this.medium,
    software: clearSoftware ? null : (software ?? this.software),
    softwareCustom: softwareCustom ?? this.softwareCustom,
    images: images ?? this.images,
    materials: materials ?? this.materials,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// The kinds of commission a template can price. Exactly the
/// types Okami named — no others — plus `other`: the artist
/// types their own type, which is saved as a custom type
/// (round 24, D2) and shows up in the dropdown afterwards.
/// "Half-Body" is the label Okami calls "Middlebody", so the
/// label says both.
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
  badge('Badge'),
  other('Other (custom)');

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

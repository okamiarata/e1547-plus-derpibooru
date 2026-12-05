import 'dart:convert';

import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/currency.dart';

/// Where a material can be bought (round 24, E): free text, with
/// these presets offered in the editor — the artist types any
/// other shop or page as they like.
const List<String> materialProviderPresets = [
  'Amazon',
  'AliExpress',
  'Mercado Libre',
  'Shein',
  'Local store',
  'Other',
];

/// Whether [material] matches a search query: every word of the
/// query (case-insensitive) must appear in the name, the
/// category, the provider or the tags. Shared by the Materials
/// page filter and the creator-mode search page, so both search
/// the same way.
bool materialMatchesQuery(StudioMaterial material, String query) {
  final String trimmed = query.trim().toLowerCase();
  if (trimmed.isEmpty) return true;
  final String haystack = [
    material.name,
    material.category,
    material.provider,
    ...material.tags,
  ].join(' ').toLowerCase();
  return trimmed.split(RegExp(r'\s+')).every((word) => haystack.contains(word));
}

/// One material in the artist's library (round 24, E): what it
/// is, where to get it, what it costs and how much is left.
///
/// The list exists first of all for stock control and for knowing
/// what a commission needs — the price is secondary (see the
/// `includePrice` note on [WorkMaterial]). Stored locally in the
/// app's Drift database (`studio_materials_table`, raw SQL — no
/// generated table code; see StudioRepository). Images follow the
/// character pattern ([CharacterImage]: `local` files live in the
/// app support directory's `studio_materials/` folder, `url`
/// images are remote). [category] is free text; the categories
/// the user created live in `studio_material_categories_table`
/// and are offered as presets, but a material keeps its category
/// string even if that category is later deleted.
class StudioMaterial {
  StudioMaterial({
    this.id,
    required this.name,
    this.category = '',
    this.images = const [],
    this.tags = const [],
    this.price = 0,
    this.currency = StudioCurrency.mxn,
    this.provider = '',
    this.providerContactId,
    this.link = '',
    this.contact = '',
    this.stock = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a material from a `studio_materials_table` row
  /// (`QueryRow.data`).
  factory StudioMaterial.fromRow(Map<String, Object?> row) {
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

    return StudioMaterial(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      category: row['category'] as String? ?? '',
      images: images,
      tags: tags,
      price: (row['price'] as num?)?.toDouble() ?? 0,
      currency:
          StudioCurrency.fromStoredCode(row['currency'] as String?) ??
          StudioCurrency.mxn,
      provider: row['provider'] as String? ?? '',
      providerContactId: row['provider_contact_id'] as int?,
      link: row['link'] as String? ?? '',
      contact: row['contact'] as String? ?? '',
      stock: (row['stock'] as num?)?.toInt() ?? 0,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioMaterial.fromJson(Map<String, dynamic> json) =>
      StudioMaterial.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String name;

  /// The user-created category (e.g. "Paper", "Paints"); empty
  /// means uncategorized.
  final String category;

  /// The first image is the material's main image.
  final List<CharacterImage> images;

  final List<String> tags;

  final double price;

  final StudioCurrency currency;

  /// Where to buy it: a shop name or page (Amazon, AliExpress,
  /// … — free text, see [materialProviderPresets]).
  final String provider;

  /// The provider contact this material is bought from (a
  /// Contact List id, when the provider is a provider contact) —
  /// the provider contact detail lists the materials linked to
  /// it. The free-text [provider] stays as the display fallback
  /// when there is no linked contact. Null when unset; rows
  /// written before schema v22 read as null.
  final int? providerContactId;

  /// Optional link to the shop page.
  final String link;

  /// Optional contact (seller, shop phone, …).
  final String contact;

  /// Units on hand — the stock count.
  final int stock;

  final DateTime createdAt;

  final DateTime updatedAt;

  CharacterImage? get mainImage => images.isEmpty ? null : images.first;

  /// True when the stock is gone.
  bool get isOutOfStock => stock <= 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'tags': jsonEncode(tags),
    'price': price,
    'currency': currency.code,
    'provider': provider,
    'provider_contact_id': providerContactId,
    'link': link,
    'contact': contact,
    'stock': stock,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioMaterial copyWith({
    int? id,
    String? name,
    String? category,
    List<CharacterImage>? images,
    List<String>? tags,
    double? price,
    StudioCurrency? currency,
    String? provider,
    int? providerContactId,
    String? link,
    String? contact,
    int? stock,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [providerContactId] (copyWith cannot set a
    /// nullable field to null on its own).
    bool clearProviderContactId = false,
  }) => StudioMaterial(
    id: id ?? this.id,
    name: name ?? this.name,
    category: category ?? this.category,
    images: images ?? this.images,
    tags: tags ?? this.tags,
    price: price ?? this.price,
    currency: currency ?? this.currency,
    provider: provider ?? this.provider,
    providerContactId: clearProviderContactId
        ? null
        : (providerContactId ?? this.providerContactId),
    link: link ?? this.link,
    contact: contact ?? this.contact,
    stock: stock ?? this.stock,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// One material picked for a template or a request (round 24,
/// D6/E): a snapshot of the library material at pick time — the
/// [label], [price] and [currency] are copied, not referenced, so
/// changing the library price later does not silently rewrite an
/// old commission's cost. [materialId] keeps the link back to the
/// library entry (null when the entry was deleted since).
///
/// `includePrice` is the per-material checkbox: on by default —
/// the material is charged to the client unless the artist turns
/// it off. The list's main purpose is stock control and knowing
/// what each commission needs; charging for the material is the
/// default, not the point, which is why the checkbox exists
/// instead of the price being unconditional.
class WorkMaterial {
  const WorkMaterial({
    this.materialId,
    this.label = '',
    this.price = 0,
    this.currency = StudioCurrency.mxn,
    this.includePrice = true,
  });

  factory WorkMaterial.fromJson(Map<String, dynamic> json) => WorkMaterial(
    materialId: json['material_id'] as int?,
    label: json['label'] as String? ?? '',
    price: (json['price'] as num?)?.toDouble() ?? 0,
    currency:
        StudioCurrency.fromStoredCode(json['currency'] as String?) ??
        StudioCurrency.mxn,
    includePrice: json['include_price'] as bool? ?? true,
  );

  /// Snapshots [material] into a picked entry (price included
  /// by default).
  factory WorkMaterial.fromMaterial(StudioMaterial material) => WorkMaterial(
    materialId: material.id,
    label: material.name,
    price: material.price,
    currency: material.currency,
  );

  final int? materialId;

  final String label;

  final double price;

  final StudioCurrency currency;

  /// Whether this material's price counts towards the
  /// commission's cost (default true — see the class doc).
  final bool includePrice;

  Map<String, dynamic> toJson() => {
    'material_id': materialId,
    'label': label,
    'price': price,
    'currency': currency.code,
    'include_price': includePrice,
  };

  WorkMaterial copyWith({
    int? materialId,
    String? label,
    double? price,
    StudioCurrency? currency,
    bool? includePrice,
  }) => WorkMaterial(
    materialId: materialId ?? this.materialId,
    label: label ?? this.label,
    price: price ?? this.price,
    currency: currency ?? this.currency,
    includePrice: includePrice ?? this.includePrice,
  );
}

/// The materials of one template/request that count towards its
/// cost, grouped by currency code: each currency totals only the
/// included materials priced in it. Amounts are never converted
/// — a material in another currency lands in its own group (see
/// `StudioQuote.totalsByCurrency` for the same rule on quotes).
Map<String, double> workMaterialsTotalsByCurrency(
  List<WorkMaterial> materials,
) {
  final Map<String, double> totals = {};
  for (final WorkMaterial material in materials) {
    if (!material.includePrice) continue;
    totals.update(
      material.currency.code,
      (total) => total + material.price,
      ifAbsent: () => material.price,
    );
  }
  return totals;
}

import 'dart:convert';

/// A user-created category definition shared by Feeds and Creator.
///
/// The encoded [name] is stored in the existing category/kind text
/// columns and in Settings' category registries. Encoding the label
/// and icon choice in the value itself means an assigned feed/work
/// keeps rendering correctly even if it is read before the registry,
/// while the registry lets an empty category persist and appear in
/// selectors and the drawer. No database migration is needed.
class CustomCategoryDefinition {
  const CustomCategoryDefinition({
    required this.label,
    this.iconName,
    this.iconFile,
  });

  factory CustomCategoryDefinition.fromEncodedName(String name) {
    final CustomCategoryDefinition? parsed = parseCustomCategoryName(name);
    if (parsed == null) {
      throw FormatException('Not a custom category name: $name');
    }
    return parsed;
  }

  final String label;

  /// Key into the shared available-icon catalog, when the user picked
  /// one of the built-in icons.
  final String? iconName;

  /// Stored local file name (studio_notes folder), when the user
  /// imported an icon image.
  final String? iconFile;

  String get encodedName => encodeCustomCategoryName(this);

  bool get hasImportedIcon => iconFile != null && iconFile!.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is CustomCategoryDefinition && other.encodedName == encodedName;

  @override
  int get hashCode => encodedName.hashCode;
}

const String customCategoryPrefix = 'custom-category:';

String encodeCustomCategoryName(CustomCategoryDefinition category) {
  final String payload = jsonEncode({
    'label': category.label.trim(),
    if (category.iconName != null && category.iconName!.isNotEmpty)
      'icon': category.iconName,
    if (category.iconFile != null && category.iconFile!.isNotEmpty)
      'file': category.iconFile,
  });
  return '$customCategoryPrefix${base64Url.encode(utf8.encode(payload))}';
}

CustomCategoryDefinition? parseCustomCategoryName(String? name) {
  if (name == null || !name.startsWith(customCategoryPrefix)) return null;
  try {
    final String payload = utf8.decode(
      base64Url.decode(name.substring(customCategoryPrefix.length)),
    );
    final Object? decoded = jsonDecode(payload);
    if (decoded is! Map) return null;
    final String label = (decoded['label'] as String? ?? '').trim();
    if (label.isEmpty) return null;
    return CustomCategoryDefinition(
      label: label,
      iconName: decoded['icon'] as String?,
      iconFile: decoded['file'] as String?,
    );
  } on Object {
    return null;
  }
}

List<CustomCategoryDefinition> decodeCustomCategories(List<String> encoded) {
  final Map<String, CustomCategoryDefinition> byLabel = {};
  for (final String value in encoded) {
    final CustomCategoryDefinition? category = parseCustomCategoryName(value);
    if (category != null) {
      byLabel.putIfAbsent(category.label.toLowerCase(), () => category);
    }
  }
  return byLabel.values.toList();
}

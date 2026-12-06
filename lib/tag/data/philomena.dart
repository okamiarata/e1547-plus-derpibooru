import 'package:deep_pick/deep_pick.dart';

/// Tag information from Philomena's tag JSON, as returned by
/// `GET /api/v1/json/search/tags` (the tag show endpoint,
/// `GET /api/v1/json/tags/<slug>`, renders the same object).
///
/// This is what the tag prompt shows instead of e621's wiki entry:
/// Philomena has no wiki, so a tag's info is its description, its
/// aliases and implications, and — for creator tags — the linked
/// Derpibooru user. The artist's profile links ("Associated links"
/// on the website) are deliberately absent from the JSON API (the
/// `ArtistLinkView` renders no `uri`), so those come from the tag
/// page HTML instead (see `PhilomenaWebExecutor.readTagPage`).
class PhilomenaTagInfo {
  const PhilomenaTagInfo({
    required this.id,
    required this.name,
    required this.slug,
    required this.description,
    required this.shortDescription,
    required this.images,
    required this.category,
    required this.namespace,
    required this.nameInNamespace,
    required this.aliasedTag,
    required this.aliases,
    required this.impliedTags,
    required this.impliedByTags,
    required this.associatedUserId,
    required this.associatedUserName,
  });

  /// Parses a tag object. Aliases and implied tags arrive as slugs;
  /// pass the resolved names in (the tag client resolves them
  /// through the tag show endpoint).
  factory PhilomenaTagInfo.fromJson(
    dynamic json, {
    String? aliasedTag,
    List<String> aliases = const [],
    List<String> impliedTags = const [],
    List<String> impliedByTags = const [],
    int? associatedUserId,
    String? associatedUserName,
  }) => pick(json).letOrThrow(
    (pick) => PhilomenaTagInfo(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      slug: pick('slug').asStringOrThrow(),
      description: pick('description').asStringOrNull() ?? '',
      shortDescription: pick('short_description').asStringOrNull() ?? '',
      images: pick('images').asIntOrNull() ?? 0,
      category: pick('category').asStringOrNull(),
      namespace: pick('namespace').asStringOrNull(),
      nameInNamespace: pick('name_in_namespace').asStringOrNull(),
      aliasedTag: aliasedTag,
      aliases: aliases,
      impliedTags: impliedTags,
      impliedByTags: impliedByTags,
      associatedUserId: associatedUserId,
      associatedUserName: associatedUserName,
    ),
  );

  final int id;
  final String name;
  final String slug;
  final String description;
  final String shortDescription;
  final int images;
  final String? category;
  final String? namespace;
  final String? nameInNamespace;

  /// Name of the tag this tag is aliased to, if any.
  final String? aliasedTag;

  /// Names of the tags aliased to this tag.
  final List<String> aliases;

  /// Names of the tags this tag implies.
  final List<String> impliedTags;

  /// Names of the tags that imply this tag.
  final List<String> impliedByTags;

  /// Derpibooru user linked to a creator tag, when they have uploads
  /// (the name is resolved through their uploads, so a user with no
  /// uploads cannot be linked).
  final int? associatedUserId;
  final String? associatedUserName;

  /// Whether the tag carries any information worth showing.
  bool get hasInfo =>
      displayDescription.isNotEmpty ||
      aliases.isNotEmpty ||
      impliedTags.isNotEmpty ||
      aliasedTag != null ||
      associatedUserId != null;

  /// Tag descriptions sometimes consist only of image references
  /// (`>>1234s` embeds the site renders as thumbnails). The app has
  /// nowhere to render those, so they are dropped from the display
  /// text; when nothing else remains, the description is empty.
  String get displayDescription => description
      .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ')
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^)]*\)'),
        (match) => match.group(1) ?? ' ',
      )
      .replaceAll(RegExp(r'>>\d+s?\b'), ' ')
      .replaceAll(RegExp(r'https?://\S+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

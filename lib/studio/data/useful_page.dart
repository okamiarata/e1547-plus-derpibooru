import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/task6.dart' show decodeTagList, task6Matches;
import 'package:flutter/foundation.dart';

/// §1265: Useful Sites and Useful Pages are one unified list
/// (Okami 2026-12-30: «unifica estas 2»). The stored kind is
/// kept for old rows and imports (`sites` still parses), but
/// both kinds show together; only Resources stays separate.
/// Names of categories / sections come from Okami's list
/// (AppFlowy) and stay editable — never invented here.
enum UsefulSectionKind {
  sites('Useful Sites'),
  pages('Useful Pages'),
  resources('Resources');

  const UsefulSectionKind(this.label);
  final String label;
  static UsefulSectionKind fromName(String? name) {
    final String n = (name ?? '').trim().toLowerCase();
    return switch (n) {
      'sites' || 'site' || 'useful sites' || 'useful site' => sites,
      'resources' || 'resource' || 'tools' || 'tool' => resources,
      _ => pages,
    };
  }
}

/// §372: every Useful Pages section divides into these.
enum UsefulAudience {
  furry('Furry'),
  brony('Brony'),
  general('General');

  const UsefulAudience(this.label);
  final String label;
  static UsefulAudience fromName(String? name) =>
      UsefulAudience.values.firstWhere(
        (a) => a.name == name?.trim().toLowerCase(),
        orElse: () => UsefulAudience.general,
      );
}

enum UsefulPageCategory {
  furry('Furry'),
  brony('Brony'),
  other('Other');

  const UsefulPageCategory(this.label);

  final String label;

  static UsefulPageCategory fromName(String? name) =>
      UsefulPageCategory.values.firstWhere(
        (category) => category.name == name,
        orElse: () => UsefulPageCategory.other,
      );
}

/// One saved link in the Useful Pages list (table
/// `useful_pages`, schema v18): a title, a URL, a category and
/// an optional description of what the page is. The list starts
/// empty — no seed entries (Okami configures it later, see
/// FEEDS.md). Tapping a page opens its URL in the browser.
@immutable
class UsefulPage {
  UsefulPage({
    this.id,
    required this.title,
    required this.url,
    this.category = UsefulPageCategory.other,
    this.description = '',
    this.tags = const [],
    this.customCategory = '',
    this.sectionKind = UsefulSectionKind.pages,
    this.sectionName = '',
    this.icon,
    UsefulAudience? audience,
    this.nsfw = false,
    DateTime? createdAt,
  }) : audience =
           audience ??
           switch (category) {
             UsefulPageCategory.furry => UsefulAudience.furry,
             UsefulPageCategory.brony => UsefulAudience.brony,
             UsefulPageCategory.other => UsefulAudience.general,
           },
       createdAt = createdAt ?? _epoch;

  factory UsefulPage.fromRow(Map<String, dynamic> row) => UsefulPage(
    id: row['id'] as int?,
    title: row['title'] as String? ?? '',
    url: row['url'] as String? ?? '',
    category: UsefulPageCategory.fromName(row['category'] as String?),
    // Null for rows saved before the v18 description column.
    description: row['description'] as String? ?? '',
    // Null for rows saved before the v39 tags/category columns.
    tags: decodeTagList(row['tags']),
    customCategory: row['custom_category'] as String? ?? '',
    sectionKind: UsefulSectionKind.fromName(row['section_kind'] as String?),
    sectionName: row['section_name'] as String? ?? '',
    audience: row['audience'] == null
        ? switch (UsefulPageCategory.fromName(row['category'] as String?)) {
            UsefulPageCategory.furry => UsefulAudience.furry,
            UsefulPageCategory.brony => UsefulAudience.brony,
            UsefulPageCategory.other => UsefulAudience.general,
          }
        : UsefulAudience.fromName(row['audience'] as String?),
    nsfw: (row['nsfw'] as num? ?? 0) != 0,
    // Null for rows saved before the v56 icon column (§601).
    icon: decodeNoteImageField(row['icon']),
    createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
  );

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final String url;

  final UsefulPageCategory category;

  /// What the page is, in the user's own words. Empty when the
  /// user left it blank (and for rows saved before v18).
  final String description;

  /// Free tags (§175), searchable and shown as chips.
  final List<String> tags;

  /// A category of the user's own (§175); when set it replaces
  /// the built-in [category] label everywhere it is shown.
  final String customCategory;

  final UsefulSectionKind sectionKind;

  /// Editable category (Useful Sites) / section (Useful Pages)
  /// name exactly as marked in Okami's list.
  final String sectionName;
  final UsefulAudience audience;
  final bool nsfw;

  /// §601: a custom icon (local file, image URL or post
  /// link) chosen in Edit page. Null keeps the site's
  /// automatic favicon, like every preloaded page.
  final NoteImage? icon;

  String get effectiveCategory => sectionName.isNotEmpty
      ? sectionName
      : customCategory.isNotEmpty
      ? customCategory
      : category.label;

  /// §495: the card's favicon for Share/Export, so the
  /// exported document carries the site's image like the
  /// grid card does. Empty when the URL has no favicon to
  /// ask (non-web scheme, no host).
  List<String> get exportImages => [
    if (icon != null && icon!.kind == 'url')
      icon!.value
    else
      ?usefulPageFaviconUrl(url),
  ];

  /// §495: where the page sits, for the exported document's
  /// subtitle — section, category and audience, deduplicated.
  /// §1265: sites and pages export under the one unified
  /// name; Resources keeps its own.
  String get unifiedSectionLabel => sectionKind == UsefulSectionKind.resources
      ? UsefulSectionKind.resources.label
      : UsefulSectionKind.pages.label;

  String get exportSubtitle => {
    unifiedSectionLabel,
    effectiveCategory,
    audience.label,
  }.where((value) => value.trim().isNotEmpty).join(' · ');

  bool matches(String query) => task6Matches(query, [
    title,
    url,
    effectiveCategory,
    // §1265: both old names still find every unified row.
    UsefulSectionKind.sites.label,
    UsefulSectionKind.pages.label,
    audience.label,
    description,
    ...tags,
  ]);

  final DateTime createdAt;

  UsefulPage copyWith({
    int? id,
    String? title,
    String? url,
    UsefulPageCategory? category,
    String? description,
    List<String>? tags,
    String? customCategory,
    UsefulSectionKind? sectionKind,
    String? sectionName,
    UsefulAudience? audience,
    bool? nsfw,
    NoteImage? icon,
    bool clearIcon = false,
    DateTime? createdAt,
  }) => UsefulPage(
    id: id ?? this.id,
    title: title ?? this.title,
    url: url ?? this.url,
    category: category ?? this.category,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    customCategory: customCategory ?? this.customCategory,
    sectionKind: sectionKind ?? this.sectionKind,
    sectionName: sectionName ?? this.sectionName,
    audience: audience ?? this.audience,
    nsfw: nsfw ?? this.nsfw,
    icon: clearIcon ? null : icon ?? this.icon,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'category': category.name,
    'description': description,
    'tags': tags,
    'custom_category': customCategory,
    'section_kind': sectionKind.name,
    'section_name': sectionName,
    'audience': audience.name,
    'nsfw': nsfw,
    'icon': encodeNoteImageField(icon),
    'created_at': createdAt.toIso8601String(),
  };
}

/// The favicon URL for a saved page: the site's own
/// `/favicon.ico`, from the URL's origin. Null when the URL has
/// no host to ask (the card falls back to the link icon) — and
/// null for non-web schemes: `Uri.origin` only works for http
/// and https, so a virtual URL like the FurAffinity feed's
/// `furaffinity://feed` must not reach it (it threw).
String? usefulPageFaviconUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return '${uri.origin}/favicon.ico';
}

/// §1265: the unified Useful list — every sites/pages row
/// together, Resources rows never mixed in.
List<UsefulPage> unifiedUsefulPages(List<UsefulPage> pages) => [
  for (final UsefulPage page in pages)
    if (page.sectionKind != UsefulSectionKind.resources) page,
];

/// §1265: one category filter for the unified list: the
/// marked sections in their order (Tools excluded — it lives
/// in Resources), then any other category present on either
/// old shelf (Directories, a Tools card seeded on the sites
/// shelf, the user's own), alphabetical, deduplicated.
List<String> unifiedUsefulCategories(
  List<UsefulPage> pages,
  List<String> knownSections,
) {
  final List<String> known = [
    for (final String name in knownSections)
      if (name != 'Tools') name,
  ];
  final List<String> extra =
      unifiedUsefulPages(pages)
          .map((page) => page.effectiveCategory)
          .where((name) => name.isNotEmpty && !known.contains(name))
          .toSet()
          .toList()
        ..sort();
  return [...known, ...extra];
}

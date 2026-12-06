import 'package:flutter/foundation.dart';

/// Which shelf a useful page sits on. `other` is the default
/// for anything that is neither furry nor brony.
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
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  factory UsefulPage.fromRow(Map<String, dynamic> row) => UsefulPage(
    id: row['id'] as int?,
    title: row['title'] as String? ?? '',
    url: row['url'] as String? ?? '',
    category: UsefulPageCategory.fromName(row['category'] as String?),
    // Null for rows saved before the v18 description column.
    description: row['description'] as String? ?? '',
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

  final DateTime createdAt;

  UsefulPage copyWith({
    int? id,
    String? title,
    String? url,
    UsefulPageCategory? category,
    String? description,
    DateTime? createdAt,
  }) => UsefulPage(
    id: id ?? this.id,
    title: title ?? this.title,
    url: url ?? this.url,
    category: category ?? this.category,
    description: description ?? this.description,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'category': category.name,
    'description': description,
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

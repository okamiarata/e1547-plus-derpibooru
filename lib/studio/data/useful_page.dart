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
/// `useful_pages`, schema v16): a title, a URL and a category.
/// The list starts empty — no seed entries (Okami configures it
/// later, see FEEDS.md). Tapping a page opens its URL in the
/// browser.
@immutable
class UsefulPage {
  UsefulPage({
    this.id,
    required this.title,
    required this.url,
    this.category = UsefulPageCategory.other,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  factory UsefulPage.fromRow(Map<String, dynamic> row) => UsefulPage(
    id: row['id'] as int?,
    title: row['title'] as String? ?? '',
    url: row['url'] as String? ?? '',
    category: UsefulPageCategory.fromName(row['category'] as String?),
    createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
  );

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final String url;

  final UsefulPageCategory category;

  final DateTime createdAt;

  UsefulPage copyWith({
    int? id,
    String? title,
    String? url,
    UsefulPageCategory? category,
    DateTime? createdAt,
  }) => UsefulPage(
    id: id ?? this.id,
    title: title ?? this.title,
    url: url ?? this.url,
    category: category ?? this.category,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'category': category.name,
    'created_at': createdAt.toIso8601String(),
  };
}

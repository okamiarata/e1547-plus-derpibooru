import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §960 Rule34 tag wiki (Okami 2026-12-24: «recuerda que
/// rule34 si tiene wiki», «Para que salga la info de sus
/// tags» — the tag sheet for `big_butt` and `crilix` said
/// "No wiki entry").
///
/// Rule34 stays Kurosearch only: no rule34.xxx preset, no
/// split source, sign-in still Kurosearch Account. The wiki
/// itself has no dapi route (the official API documents
/// posts, comments, tags and deleted posts), so the entry
/// body is read in the background from the wiki view page
/// Okami linked (`page=wiki&s=list`) and rendered inside
/// the app like Philomena tag info (§942) — never opened
/// as the website. Type and count come from the official
/// tag index with the user's own credentials (§688).
/// Entries already read are cached on device, so a tag
/// opened once keeps its info offline.
class Rule34TagWiki {
  const Rule34TagWiki({
    required this.name,
    required this.body,
    required this.count,
    required this.category,
    required this.relatedTags,
    this.fromCache = false,
  });

  final String name;

  /// Wiki entry body as plain paragraphs; empty when the
  /// tag has no wiki entry yet.
  final String body;

  /// Post count from the tag index; 0 when unknown.
  final int count;

  /// App tag category id (see TagCategory).
  final int category;

  /// Tags the entry links to (wiki or post-list links).
  final List<String> relatedTags;

  /// Served from the on-device cache (offline copy).
  final bool fromCache;

  bool get hasEntry => body.trim().isNotEmpty;

  Rule34TagWiki copyWith({bool? fromCache}) => Rule34TagWiki(
    name: name,
    body: body,
    count: count,
    category: category,
    relatedTags: relatedTags,
    fromCache: fromCache ?? this.fromCache,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'body': body,
    'count': count,
    'category': category,
    'relatedTags': relatedTags,
  };

  static Rule34TagWiki? fromJson(Object? json) {
    if (json is! Map) return null;
    final String name = '${json['name'] ?? ''}';
    if (name.isEmpty) return null;
    return Rule34TagWiki(
      name: name,
      body: '${json['body'] ?? ''}',
      count: int.tryParse('${json['count'] ?? 0}') ?? 0,
      category: int.tryParse('${json['category'] ?? 0}') ?? 0,
      relatedTags: [
        for (final Object? tag in (json['relatedTags'] as List? ?? const []))
          if ('$tag'.isNotEmpty) '$tag',
      ],
      fromCache: true,
    );
  }
}

/// Wiki view URL for [tag] (the page Okami linked is the
/// list; entries live at `s=view&title=<tag>`).
String rule34WikiUrl(String tag) =>
    '$rule34BaseUrl/index.php?page=wiki&s=view&title='
    '${Uri.encodeQueryComponent(tag.trim().replaceAll(' ', '_'))}';

/// Wiki list search URL, for the Feeds Wikis tab adapter.
String rule34WikiSearchUrl(String query) =>
    '$rule34BaseUrl/index.php?page=wiki&s=list&search='
    '${Uri.encodeQueryComponent(query.trim().replaceAll(' ', '_'))}';

String _decodeEntities(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final int? code = int.tryParse(match.group(1) ?? '');
      return code == null ? ' ' : String.fromCharCode(code);
    });

/// Tags an entry links to: wiki-view titles and post-list
/// tag searches, in page order, without the tag itself.
List<String> rule34WikiRelatedTags(String html, {required String tag}) {
  final List<String> related = [];
  final Set<String> seen = {tag.trim().toLowerCase()};
  for (final RegExpMatch match in RegExp(
    r'href="[^"]*page=(?:wiki&amp;s=view&amp;title=|wiki&s=view&title=|post&amp;s=list&amp;tags=|post&s=list&tags=)([^"&]+)',
  ).allMatches(html)) {
    String linked;
    try {
      linked = Uri.decodeQueryComponent(match.group(1) ?? '');
    } on Object {
      continue;
    }
    linked = linked.trim().toLowerCase().replaceAll(' ', '_');
    // A post-list link can carry a whole query; keep single
    // plain tags only.
    if (linked.isEmpty ||
        linked.contains(RegExp(r'[\s:+\-~()]')) ||
        !seen.add(linked)) {
      continue;
    }
    related.add(linked);
    if (related.length >= 12) break;
  }
  return related;
}

/// Entry body from a wiki view page. Gelbooru-family wiki
/// pages carry the entry after its heading inside the
/// content column, surrounded by site chrome; the parser
/// drops scripts/styles/nav, converts block breaks to
/// paragraphs and removes chrome lines. A missing entry
/// ("no wiki entry" / does-not-exist page) yields ''.
String parseRule34WikiBody(String html, {required String tag}) {
  String page = html;
  final String lower = page.toLowerCase();
  if (lower.contains('no wiki entry') ||
      lower.contains('this wiki entry does not exist') ||
      lower.contains('wiki entry not found')) {
    return '';
  }
  page = page
      .replaceAll(RegExp(r'<script[\s\S]*?</script>'), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>'), ' ')
      .replaceAll(RegExp(r'<nav[\s\S]*?</nav>'), ' ')
      .replaceAll(RegExp(r'<header[\s\S]*?</header>'), ' ')
      .replaceAll(RegExp(r'<footer[\s\S]*?</footer>'), ' ');
  // Entry starts after its heading when one is present.
  final RegExpMatch? heading = RegExp(
    r'<h[12][^>]*>[\s\S]*?</h[12]>',
  ).firstMatch(page);
  if (heading != null) page = page.substring(heading.end);
  // Cut trailing chrome blocks when they appear.
  for (final String marker in const [
    'id="footer"',
    "id='footer'",
    'class="footer"',
    'Recent Changes',
  ]) {
    final int cut = page.indexOf(marker);
    if (cut > 0) page = page.substring(0, cut);
  }
  String text = page
      .replaceAll(RegExp(r'<br\s*/?>'), '\n')
      .replaceAll(RegExp(r'</(p|div|li|tr|h[1-6])>'), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  text = _decodeEntities(text);
  const Set<String> chrome = {
    'wiki',
    'edit',
    'history',
    'recent changes',
    'search',
    'create',
    'delete',
    'lock',
    'unlock',
    'view',
    'list',
    'home',
    'my account',
    'posts',
    'comments',
    'tags',
    'artists',
    'pools',
    'forum',
    'help',
    'more »',
    'more',
  };
  final String titleLine = tag.trim().toLowerCase().replaceAll('_', ' ');
  final List<String> paragraphs = [];
  for (final String chunk in text.split(RegExp(r'\n\s*\n'))) {
    final List<String> lines =
        [
          for (final String line in chunk.split('\n'))
            if (line.replaceAll(RegExp(r'\s+'), ' ').trim().isNotEmpty)
              line.replaceAll(RegExp(r'\s+'), ' ').trim(),
        ].where((line) {
          final String key = line.toLowerCase();
          return !chrome.contains(key) && key != titleLine && key != tag.trim();
        }).toList();
    if (lines.isNotEmpty) paragraphs.add(lines.join(' '));
  }
  return paragraphs.join('\n\n').trim();
}

/// Entry titles from a wiki list/search page.
List<String> parseRule34WikiListTitles(String html) {
  final List<String> titles = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'page=wiki(?:&amp;|&)s=view(?:&amp;|&)title=([^"&]+)',
  ).allMatches(html)) {
    String title;
    try {
      title = Uri.decodeQueryComponent(match.group(1) ?? '');
    } on Object {
      continue;
    }
    title = title.trim().toLowerCase().replaceAll(' ', '_');
    if (title.isNotEmpty && seen.add(title)) titles.add(title);
    if (titles.length >= 20) break;
  }
  return titles;
}

/// On-device cache of wiki entries already read, so the
/// tag sheet keeps its info offline (§960). Keyed by tag.
class Rule34TagWikiCache {
  Rule34TagWikiCache._();

  static final Rule34TagWikiCache instance = Rule34TagWikiCache._();

  static const String _key = 'rule34TagWiki.v1';

  Map<String, Rule34TagWiki>? _cache;

  Future<Map<String, Rule34TagWiki>> _all() async {
    final Map<String, Rule34TagWiki>? cached = _cache;
    if (cached != null) return cached;
    Map<String, Rule34TagWiki> loaded = {};
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          loaded = {
            for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
              if (Rule34TagWiki.fromJson(entry.value) != null)
                '${entry.key}': Rule34TagWiki.fromJson(entry.value)!,
          };
        }
      }
    } on Object {
      loaded = {};
    }
    _cache = loaded;
    return loaded;
  }

  Future<Rule34TagWiki?> get(String tag) async =>
      (await _all())[tag.trim().toLowerCase()];

  Future<void> save(Rule34TagWiki wiki) async {
    final Map<String, Rule34TagWiki> current = await _all();
    current[wiki.name.trim().toLowerCase()] = wiki;
    _cache = current;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final MapEntry<String, Rule34TagWiki> entry in current.entries)
            entry.key: entry.value.toJson(),
        }),
      );
    } on Object {
      // In-memory state still applies this run.
    }
  }
}

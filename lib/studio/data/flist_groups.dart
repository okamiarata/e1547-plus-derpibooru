import 'package:dio/dio.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// F-List Groups are its forum: a group (`group.php?group=…`)
/// contains forums (`forum.php?forum=…`), and each forum lists
/// threads (`thread.php?thread=…`). HAR evidence 2026-12-10
/// captured thread pages and the group_browse.php index
/// (405 ListedGroup rows on one page, no pagination); their
/// GroupHeader links prove the group/forum routes and
/// Thread_Post/FormattedBlock prove the post shape. The same
/// parser therefore backs Gallery's
/// Forum button, a Feeds subscription for one group/forum, and
/// fanfic import of a group story thread — one logic, three
/// surfaces (Okami: Groups can live in both Gallery and Feeds).
const String fListGroupsFeedScheme = 'flist-groups';

class FListGroupException implements Exception {
  const FListGroupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FListThreadSummary {
  const FListThreadSummary({
    required this.id,
    required this.title,
    required this.url,
    this.forumName = '',
    this.published,
  });
  final String id;
  final String title;
  final String url;
  final String forumName;

  /// Last activity from the listing row's relative date
  /// (`.Forum_LastPostInfo`, e.g. "1d, 21h ago"), so feed
  /// cards carry a date and sort by activity instead of
  /// reading undated (phone 2026-12-11).
  final DateTime? published;
}

/// Parses an F-List relative date ("8y, 9mo, 6d ago",
/// "1d, 21h ago") into the moment it names, relative to
/// [now]. Months/years are the site's approximations, so
/// 30/365 days stand in — close enough for a card date.
DateTime? fListRelativeDate(String text, {DateTime? now}) {
  final RegExpMatch? match = RegExp(
    r'((?:\d+\s*(?:y|mo|w|d|h|m|s),?\s*)+)ago',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  Duration age = Duration.zero;
  for (final RegExpMatch part in RegExp(
    r'(\d+)\s*(y|mo|w|d|h|m|s)',
    caseSensitive: false,
  ).allMatches(match.group(1)!)) {
    final int value = int.parse(part.group(1)!);
    age += switch (part.group(2)!.toLowerCase()) {
      'y' => Duration(days: value * 365),
      'mo' => Duration(days: value * 30),
      'w' => Duration(days: value * 7),
      'd' => Duration(days: value),
      'h' => Duration(hours: value),
      'm' => Duration(minutes: value),
      _ => Duration(seconds: value),
    };
  }
  return (now ?? DateTime.now()).subtract(age);
}

/// One discussion forum inside a group (HAR 2026-12-10:
/// .GroupForum rows on group.php, e.g. "General", each with
/// description, post/thread counts and its last-post thread).
class FListForumSummary {
  const FListForumSummary({
    required this.id,
    required this.name,
    required this.url,
    this.description = '',
    this.stats = '',
  });
  final String id;
  final String name;
  final String url;
  final String description;
  final String stats;
}

class FListGroupPost {
  const FListGroupPost({
    required this.id,
    required this.author,
    required this.authorUrl,
    required this.avatarUrl,
    required this.bodyHtml,
    required this.bodyText,
    this.dateText = '',
  });
  final String id;
  final String author;
  final String authorUrl;
  final String? avatarUrl;
  final String bodyHtml;
  final String bodyText;
  final String dateText;
}

class FListGroupThread {
  const FListGroupThread({
    required this.id,
    required this.title,
    required this.url,
    required this.groupName,
    required this.groupUrl,
    required this.forumName,
    required this.forumUrl,
    required this.posts,
    this.nextOffset,
  });
  final String id;
  final String title;
  final String url;
  final String groupName;
  final String groupUrl;
  final String forumName;
  final String forumUrl;
  final List<FListGroupPost> posts;
  final int? nextOffset;
}

class FListGroupListing {
  const FListGroupListing({
    required this.title,
    required this.url,
    required this.threads,
    this.forums = const [],
    this.groupName = '',
    this.groupUrl = '',
    this.forumName = '',
  });
  final String title;
  final String url;
  final List<FListThreadSummary> threads;

  /// Discussion forums when [url] is a group page; empty on a
  /// forum page, where [threads] are that forum's topics.
  final List<FListForumSummary> forums;
  final String groupName;
  final String groupUrl;
  final String forumName;
}

/// One row of the group_browse.php index (HAR 2026-12-10):
/// ListedGroup with group avatar, description and stats
/// (owner/posts/members/last post), under an h3 section
/// ("F-List", "Other groups (500+ posts)").
class FListGroupSummary {
  const FListGroupSummary({
    required this.name,
    required this.slug,
    required this.url,
    this.avatarUrl,
    this.description = '',
    this.stats = '',
    this.section = '',
    this.joined = false,
  });
  final String name;
  final String slug;
  final String url;
  final String? avatarUrl;
  final String description;
  final String stats;
  final String section;
  final bool joined;
}

const String fListGroupsIndexUrl = 'https://www.f-list.net/group_browse.php';

bool _isFListUri(Uri uri) =>
    (uri.host == 'f-list.net' || uri.host == 'www.f-list.net') &&
    (uri.scheme == 'https' || uri.scheme == 'http');

/// Canonical F-List group/forum/thread URL from a pasted link,
/// a bare group name, or null. Only the three forum routes the
/// HAR proves are accepted; cookies never ride anywhere else.
String? fListGroupUrlFromInput(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (!_isFListUri(uri)) return null;
    return switch (uri.path) {
      '/group.php' when (uri.queryParameters['group'] ?? '').isNotEmpty =>
        'https://www.f-list.net/group.php?group='
            '${Uri.encodeQueryComponent(uri.queryParameters['group']!)}',
      '/forum.php' when (uri.queryParameters['forum'] ?? '').isNotEmpty =>
        'https://www.f-list.net/forum.php?forum='
            '${Uri.encodeQueryComponent(uri.queryParameters['forum']!)}',
      '/thread.php' when (uri.queryParameters['thread'] ?? '').isNotEmpty =>
        fListThreadUrl(uri.queryParameters['thread']!),
      _ => null,
    };
  }
  if (trimmed.contains('/') || trimmed.contains('.')) return null;
  return 'https://www.f-list.net/group.php?group='
      '${Uri.encodeQueryComponent(trimmed)}';
}

String fListThreadUrl(String id, {int offset = 0}) =>
    'https://www.f-list.net/thread.php?thread=$id'
    '${offset > 0 ? '&offset=$offset' : ''}';

String? parseFListThreadId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !_isFListUri(uri) || uri.path != '/thread.php') {
    return null;
  }
  final String? id = uri.queryParameters['thread'];
  return id != null && RegExp(r'^\d+$').hasMatch(id) ? id : null;
}

/// Virtual Feeds subscription URL for one group/forum page.
/// The real page rides inside so the subscription survives
/// restarts without a schema change (same pattern as the
/// FurAffinity/Tailspace virtual feeds).
String fListGroupsFeedUrl(String pageUrl) =>
    '$fListGroupsFeedScheme://feed?url=${Uri.encodeQueryComponent(pageUrl)}';

String? fListGroupsFeedPageUrl(String feedUrl) {
  final Uri? uri = Uri.tryParse(feedUrl);
  if (uri == null || uri.scheme != fListGroupsFeedScheme) return null;
  final String? page = uri.queryParameters['url'];
  return page == null ? null : fListGroupUrlFromInput(page);
}

String _text(dom.Element? element) =>
    (element?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

String _absolute(String href) =>
    Uri.parse('https://www.f-list.net/').resolve(href).toString();

/// Parses the group_browse.php index: every ListedGroup row
/// in served order, deduped by group slug. The Joined-groups
/// jump select marks the user's joined groups when served.
List<FListGroupSummary> parseFListGroupsIndex(String html) {
  final dom.Document document = html_parser.parse(html);
  final Set<String> joined = {
    for (final dom.Element option in document.querySelectorAll(
      '#GroupJumpLabel option',
    ))
      if ((option.attributes['value'] ?? '').trim().isNotEmpty)
        option.attributes['value']!.trim().toLowerCase(),
  };
  final Map<String, FListGroupSummary> bySlug = {};
  String section = '';
  final dom.Element? list = document.querySelector('#BrowseGroupList');
  for (final dom.Element element
      in (list ?? document.body)?.querySelectorAll('h3, .ListedGroup') ??
          const <dom.Element>[]) {
    if (element.localName == 'h3') {
      section = _text(element);
      continue;
    }
    String slug = '';
    String name = '';
    for (final dom.Element anchor in element.querySelectorAll('a[href]')) {
      final Uri uri = Uri.parse(_absolute(anchor.attributes['href'] ?? ''));
      if (uri.path != '/group.php') continue;
      slug = uri.queryParameters['group'] ?? '';
      if (_text(anchor).isNotEmpty) name = _text(anchor);
      if (slug.isNotEmpty && name.isNotEmpty) break;
    }
    if (slug.isEmpty || name.isEmpty) continue;
    final String key = slug.toLowerCase();
    if (bySlug.containsKey(key)) continue;
    final String? avatar = element
        .querySelector('img.GroupAvatar')
        ?.attributes['src'];
    bySlug[key] = FListGroupSummary(
      name: name,
      slug: slug,
      url:
          fListGroupUrlFromInput(
            'https://www.f-list.net/group.php?group='
            '${Uri.encodeQueryComponent(slug)}',
          ) ??
          '',
      avatarUrl: avatar == null || avatar.isEmpty ? null : _absolute(avatar),
      description: _text(
        element.querySelector('.FormattedBlock'),
      ).replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '').trim(),
      stats: _text(element.querySelector('.ListedGroupStats')),
      section: section,
      joined: joined.contains(key),
    );
  }
  return bySlug.values.toList();
}

/// Discussion forums on a group page (HAR 2026-12-10):
/// each .GroupForum row links forum.php?forum=… by name and
/// carries a .FormattedBlock description plus counts; its
/// last-post thread link rides in the stats column.
List<FListForumSummary> parseFListGroupForums(String html) {
  final dom.Document document = html_parser.parse(html);
  final List<FListForumSummary> forums = [];
  final Set<String> seen = {};
  for (final dom.Element row in document.querySelectorAll('.GroupForum')) {
    for (final dom.Element anchor in row.querySelectorAll('a[href]')) {
      final Uri uri = Uri.parse(_absolute(anchor.attributes['href'] ?? ''));
      if (uri.path != '/forum.php') continue;
      final String id = uri.queryParameters['forum'] ?? '';
      final String name = _text(anchor);
      if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
      final RegExpMatch? counts = RegExp(
        r'(\d[\d,]* posts in \d[\d,]* threads)',
      ).firstMatch(_text(row));
      forums.add(
        FListForumSummary(
          id: id,
          name: name,
          url: fListGroupUrlFromInput(uri.toString()) ?? uri.toString(),
          description: _text(row.querySelector('.FormattedBlock')),
          stats: counts?.group(1) ?? '',
        ),
      );
    }
  }
  return forums;
}

/// Thread links on a group/forum listing page. A forum page
/// lists topics as .Forum_Thread rows (HAR 2026-12-10, 65
/// rows in General) — short titles like "Hi" are real topics.
/// A group page only serves each forum's last-post thread,
/// titled truncated with "[...]"; those feed the Feeds
/// subscription while Foro navigates group → forum → topic.
/// Navigation labels share the thread route, so they are
/// excluded and summaries dedupe by thread id.
List<FListThreadSummary> parseFListGroupListingThreads(
  String html, {
  DateTime? now,
}) {
  final dom.Document document = html_parser.parse(html);
  final Map<String, FListThreadSummary> byId = {};
  void add(dom.Element anchor, {String forumName = '', dom.Element? row}) {
    final String? id = parseFListThreadId(
      _absolute(anchor.attributes['href'] ?? ''),
    );
    if (id == null) return;
    final String title = _text(
      anchor,
    ).replaceFirst(RegExp(r'\s*\[\.\.\.\]$'), '').trim();
    if (title.isEmpty ||
        RegExp(
          r'^(first|last|next|previous|\d+)$',
          caseSensitive: false,
        ).hasMatch(title)) {
      return;
    }
    // The row's last-post info is the thread's activity
    // date; a group row carries it as trailing relative
    // text after the last-post thread link.
    final DateTime? published = row == null
        ? null
        : fListRelativeDate(
            _text(row.querySelector('.Forum_LastPostInfo')).isNotEmpty
                ? _text(row.querySelector('.Forum_LastPostInfo'))
                : _text(row),
            now: now,
          );
    final FListThreadSummary? existing = byId[id];
    if (existing == null || title.length > existing.title.length) {
      byId[id] = FListThreadSummary(
        id: id,
        title: title,
        url: fListThreadUrl(id),
        forumName: forumName.isNotEmpty ? forumName : existing?.forumName ?? '',
        published: published ?? existing?.published,
      );
    } else if (existing.published == null && published != null) {
      byId[id] = FListThreadSummary(
        id: existing.id,
        title: existing.title,
        url: existing.url,
        forumName: existing.forumName,
        published: published,
      );
    }
  }

  final List<dom.Element> rows = document.querySelectorAll('.Forum_Thread');
  if (rows.isNotEmpty) {
    for (final dom.Element row in rows) {
      for (final dom.Element anchor in row.querySelectorAll('a[href]')) {
        add(anchor, row: row);
      }
    }
    return byId.values.toList();
  }
  final List<dom.Element> forumRows = document.querySelectorAll('.GroupForum');
  if (forumRows.isNotEmpty) {
    for (final dom.Element row in forumRows) {
      String forumName = '';
      for (final dom.Element anchor in row.querySelectorAll('a[href]')) {
        final Uri uri = Uri.parse(_absolute(anchor.attributes['href'] ?? ''));
        if (uri.path == '/forum.php' && _text(anchor).isNotEmpty) {
          forumName = _text(anchor);
        }
      }
      for (final dom.Element anchor in row.querySelectorAll('a[href]')) {
        add(anchor, forumName: forumName, row: row);
      }
    }
    return byId.values.toList();
  }
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    add(anchor);
  }
  return byId.values.toList();
}

FListGroupListing parseFListGroupListing(
  String html, {
  required String url,
  DateTime? now,
}) {
  final dom.Document document = html_parser.parse(html);
  final dom.Element? header = document.querySelector('#GroupHeader');
  String groupName = '';
  String groupUrl = '';
  for (final dom.Element anchor
      in header?.querySelectorAll('a[href]') ?? const <dom.Element>[]) {
    final String href = _absolute(anchor.attributes['href'] ?? '');
    if (Uri.parse(href).path == '/group.php' && _text(anchor).isNotEmpty) {
      groupName = _text(anchor);
      groupUrl = fListGroupUrlFromInput(href) ?? href;
    }
  }
  final bool isForumPage = Uri.parse(url).path == '/forum.php';
  // Forum page header: group link, then <h3>General</h3>.
  // Group page header: <h3>Group name</h3>, no group link.
  final String heading = _text(header?.querySelector('h3'));
  final String forumName = isForumPage ? heading : '';
  if (groupName.isEmpty && !isForumPage) groupName = heading;
  String title = isForumPage && forumName.isNotEmpty
      ? (groupName.isEmpty ? forumName : '$groupName — $forumName')
      : groupName;
  if (title.isEmpty) {
    title = _text(document.querySelector('h1, h2, h3'));
  }
  if (title.isEmpty) {
    title = (_text(
      document.querySelector('title'),
    )).replaceFirst(RegExp(r'^F-list\s*-\s*', caseSensitive: false), '');
  }
  return FListGroupListing(
    title: title.isEmpty ? 'F-List Groups' : title,
    url: url,
    threads: parseFListGroupListingThreads(html, now: now),
    forums: isForumPage ? const [] : parseFListGroupForums(html),
    groupName: groupName,
    groupUrl: groupUrl,
    forumName: forumName,
  );
}

/// One thread page (HAR shape): GroupHeader carries group +
/// forum links and #Thread_Subject; each .Thread_Post carries
/// avatar, CharacterLink author and .FormattedBlock body. The
/// reply form (and anything in it) is never read.
FListGroupThread parseFListGroupThread(
  String html, {
  required String id,
  int offset = 0,
}) {
  final dom.Document document = html_parser.parse(html);
  final dom.Element? header = document.querySelector('#GroupHeader');
  String groupName = '';
  String groupUrl = '';
  String forumName = '';
  String forumUrl = '';
  for (final dom.Element anchor
      in header?.querySelectorAll('a[href]') ?? const <dom.Element>[]) {
    final String href = _absolute(anchor.attributes['href'] ?? '');
    final Uri uri = Uri.parse(href);
    if (uri.path == '/group.php' && _text(anchor).isNotEmpty) {
      groupName = _text(anchor);
      groupUrl = fListGroupUrlFromInput(href) ?? href;
    }
    if (uri.path == '/forum.php' && _text(anchor).isNotEmpty) {
      forumName = _text(anchor);
      forumUrl = fListGroupUrlFromInput(href) ?? href;
    }
  }
  String title = _text(document.querySelector('#Thread_Subject'));
  if (title.isEmpty) {
    title = _text(
      document.querySelector('title'),
    ).replaceFirst(RegExp(r'^F-list\s*-\s*', caseSensitive: false), '').trim();
  }
  final List<FListGroupPost> posts = [];
  for (final dom.Element post in document.querySelectorAll('.Thread_Post')) {
    final String postId = (post.id).replaceFirst('Thread_Post', '');
    final dom.Element? authorLink = post.querySelector('a.CharacterLink');
    final dom.Element? body = post.querySelector('.FormattedBlock');
    if (body == null) continue;
    // Date text sits between the permalink anchor and author.
    String dateText = '';
    final String headerText = _text(post).split(_text(body)).first.trim();
    final RegExpMatch? dateMatch = RegExp(
      r'(\d{1,2}\s+\w+\s+\d{4}[^A-Za-z]*\d{0,2}:?\d{0,2})',
    ).firstMatch(headerText);
    if (dateMatch != null) {
      dateText = dateMatch.group(1)!.trim();
    } else {
      // Current thread pages date posts relatively
      // ("Posted 8y, 9mo, 6d ago by …", phone screenshot
      // 2026-12-11), not with the HAR's absolute date.
      final RegExpMatch? relative = RegExp(
        r'((?:\d+\s*(?:y|mo|w|d|h|m|s),?\s*)+ago)',
        caseSensitive: false,
      ).firstMatch(headerText);
      if (relative != null) dateText = relative.group(1)!.trim();
    }
    posts.add(
      FListGroupPost(
        id: postId,
        author: _text(authorLink),
        authorUrl: authorLink == null
            ? ''
            : _absolute(authorLink.attributes['href'] ?? ''),
        avatarUrl: () {
          final String? src = post
              .querySelector('img.Thread_Avatar')
              ?.attributes['src'];
          return src == null || src.isEmpty ? null : _absolute(src);
        }(),
        bodyHtml: body.innerHtml.trim(),
        bodyText: _text(body),
        dateText: dateText,
      ),
    );
  }
  int? nextOffset;
  for (final dom.Element anchor in document.querySelectorAll(
    '.Thread_Navigation a[href]',
  )) {
    final Uri uri = Uri.parse(_absolute(anchor.attributes['href'] ?? ''));
    final int? candidate = int.tryParse(uri.queryParameters['offset'] ?? '');
    if (candidate != null && candidate > offset) {
      if (nextOffset == null || candidate < nextOffset) {
        nextOffset = candidate;
      }
    }
  }
  return FListGroupThread(
    id: id,
    title: title.isEmpty ? 'F-List thread $id' : title,
    url: fListThreadUrl(id),
    groupName: groupName,
    groupUrl: groupUrl,
    forumName: forumName,
    forumUrl: forumUrl,
    posts: posts,
    nextOffset: nextOffset,
  );
}

/// Feed items for a group/forum listing: one Card per thread,
/// marked NSFW (F-List is an adult directory; the mark hides
/// it with NSFW off, like imported characters).
List<FeedItem> fListGroupFeedItems(
  FListGroupListing listing, {
  required String feedUrl,
}) => [
  for (final FListThreadSummary thread in listing.threads)
    FeedItem(
      title: thread.title,
      link: thread.url,
      summary: thread.forumName.isEmpty ? listing.title : thread.forumName,
      published: thread.published,
      // Placeholder only: opening the card resolves the real
      // thread posts in the reader (fetchFListThreadFeedItem),
      // exactly like a FANBOX post outside its section. It is
      // an excerpt so download/save paths resolve it too, and
      // never renders as if it were the thread itself.
      content: '<p>${_escapeHtml(thread.title)}</p>',
      isExcerpt: true,
      tags: const ['f-list', 'groups'],
      nsfw: true,
      feedTitle: listing.title,
      feedUrl: feedUrl,
    ),
];

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A thread interpreted as a feed-reader article: breadcrumb,
/// then every post with its author (selectable character
/// link), avatar, date and real FormattedBlock body. This is
/// what opening a Groups feed card renders — the listing
/// itself only knows thread titles, so the card is an excerpt
/// until this resolves (phone report 2026-12-11: forum
/// 1313 / thread 181259 opened to a placeholder instead of
/// the thread the site shows).
FeedItem fListThreadFeedItem(
  FListGroupThread thread, {
  List<FListGroupPost>? posts,
  String? feedTitle,
  String? feedUrl,
}) {
  final List<FListGroupPost> all = posts ?? thread.posts;
  final String breadcrumb = [
    if (thread.groupName.isNotEmpty)
      thread.groupUrl.isEmpty
          ? _escapeHtml(thread.groupName)
          : '<a href="${_escapeHtml(thread.groupUrl)}">'
                '${_escapeHtml(thread.groupName)}</a>',
    if (thread.forumName.isNotEmpty)
      thread.forumUrl.isEmpty
          ? _escapeHtml(thread.forumName)
          : '<a href="${_escapeHtml(thread.forumUrl)}">'
                '${_escapeHtml(thread.forumName)}</a>',
  ].join(' &rarr; ');
  final StringBuffer content = StringBuffer();
  if (breadcrumb.isNotEmpty) content.write('<p>$breadcrumb</p>');
  for (final FListGroupPost post in all) {
    content.write('<hr>');
    if (post.avatarUrl != null && post.avatarUrl!.isNotEmpty) {
      content.write(
        '<p><img src="${_escapeHtml(post.avatarUrl!)}" '
        'alt="${_escapeHtml(post.author)}"></p>',
      );
    }
    final String author = post.author.isEmpty
        ? 'F-List character'
        : _escapeHtml(post.author);
    content.write(
      '<p><strong>${post.authorUrl.isEmpty ? author : '<a href="${_escapeHtml(post.authorUrl)}">$author</a>'}</strong>'
      '${post.dateText.isEmpty ? '' : ' &middot; ${_escapeHtml(post.dateText)}'}</p>',
    );
    content.write(post.bodyHtml);
  }
  final String summary = [
    if (thread.groupName.isNotEmpty) thread.groupName,
    if (thread.forumName.isNotEmpty) thread.forumName,
  ].join(' — ');
  return FeedItem(
    title: thread.title,
    link: thread.url,
    summary: summary.isEmpty ? null : summary,
    content: content.toString(),
    published: all.isEmpty
        ? null
        : fListRelativeDate(all.last.dateText) ??
              fListRelativeDate(all.first.dateText),
    imageUrl: all.isEmpty ? null : all.first.avatarUrl,
    tags: const ['f-list', 'groups'],
    nsfw: true,
    feedTitle: feedTitle ?? (summary.isEmpty ? 'F-List Groups' : summary),
    feedUrl:
        feedUrl ??
        fListGroupsFeedUrl(
          thread.forumUrl.isEmpty ? thread.url : thread.forumUrl,
        ),
  );
}

/// Fetches one group/forum/thread page with the saved F-List
/// website session. Only the Cookie header rides, only to
/// f-list.net forum routes.
Future<String> fetchFListGroupHtml(
  Dio dio,
  String url, {
  Map<String, String>? headers,
}) async {
  final String? canonical = url == fListGroupsIndexUrl
      ? url
      : fListGroupUrlFromInput(url);
  if (canonical == null) {
    throw const FListGroupException(
      'That is not an F-List group, forum or thread link.',
    );
  }
  String? cookie;
  for (final MapEntry<String, String> entry in (headers ?? const {}).entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  final Response<String> response;
  try {
    response = await dio.get<String>(
      canonical,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
          'Referer': 'https://www.f-list.net/',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (error) {
    throw FListGroupException(
      'Could not reach F-List Groups '
      '(${error.response?.statusCode ?? error.type.name}).',
    );
  }
  final String body = response.data ?? '';
  final String lower = body.toLowerCase();
  if ((response.statusCode ?? 200) >= 400 ||
      lower.contains('f-list - warning') ||
      (lower.contains('login') &&
          !lower.contains('thread_post') &&
          !lower.contains('listedgroup'))) {
    throw const FListGroupException(
      'F-List Groups need your saved website session: connect '
      'it in Characters sources / Gallery, then try again.',
    );
  }
  if (body.trim().isEmpty) {
    throw const FListGroupException('F-List Groups came back empty.');
  }
  return body;
}

Future<FListGroupListing> fetchFListGroupListing(
  Dio dio,
  String url, {
  Map<String, String>? headers,
}) async {
  final String canonical = fListGroupUrlFromInput(url) ?? url;
  final String html = await fetchFListGroupHtml(
    dio,
    canonical,
    headers: headers,
  );
  return parseFListGroupListing(html, url: canonical);
}

Future<FListGroupThread> fetchFListGroupThread(
  Dio dio,
  String id, {
  Map<String, String>? headers,
  int offset = 0,
}) async {
  final String html = await fetchFListGroupHtml(
    dio,
    fListThreadUrl(id, offset: offset),
    headers: headers,
  );
  final FListGroupThread thread = parseFListGroupThread(
    html,
    id: id,
    offset: offset,
  );
  if (thread.posts.isEmpty) {
    throw const FListGroupException(
      'That F-List thread served no posts to your session.',
    );
  }
  return thread;
}

/// Resolves a thread link/id to its interpreted reader item,
/// following pagination offsets like fanfic import (bounded,
/// deduped by post id). Only the saved session cookie rides,
/// only to f-list.net (see [fetchFListGroupHtml]).
Future<FeedItem> fetchFListThreadFeedItem(
  Dio dio,
  String linkOrId, {
  Map<String, String>? headers,
  String? feedTitle,
  String? feedUrl,
}) async {
  final String? id =
      parseFListThreadId(linkOrId) ??
      (RegExp(r'^\d+$').hasMatch(linkOrId.trim()) ? linkOrId.trim() : null);
  if (id == null) {
    throw const FListGroupException('That is not an F-List thread link.');
  }
  final List<FListGroupPost> posts = [];
  final Set<String> seen = {};
  FListGroupThread? first;
  int offset = 0;
  for (int page = 0; page < 20; page++) {
    final FListGroupThread thread = await fetchFListGroupThread(
      dio,
      id,
      headers: headers,
      offset: offset,
    );
    first ??= thread;
    for (final FListGroupPost post in thread.posts) {
      if (post.id.isEmpty || seen.add(post.id)) posts.add(post);
    }
    final int? next = thread.nextOffset;
    if (next == null || next <= offset) break;
    offset = next;
  }
  return fListThreadFeedItem(
    first!,
    posts: posts,
    feedTitle: feedTitle,
    feedUrl: feedUrl,
  );
}

/// Loads the group_browse.php index with the saved session.
/// The whole directory rides on one page (405 groups in the
/// HAR), so filtering happens locally in the UI.
Future<List<FListGroupSummary>> fetchFListGroupsIndex(
  Dio dio, {
  Map<String, String>? headers,
}) async {
  final String html = await fetchFListGroupHtml(
    dio,
    fListGroupsIndexUrl,
    headers: headers,
  );
  final List<FListGroupSummary> groups = parseFListGroupsIndex(html);
  if (groups.isEmpty) {
    throw const FListGroupException(
      'F-List Groups index served no groups to your session.',
    );
  }
  return groups;
}

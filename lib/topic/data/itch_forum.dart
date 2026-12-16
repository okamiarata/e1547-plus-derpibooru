/// itch.io Community forum (§480, Okami 2026-12-15):
/// https://itch.io/community is the source's Forum.
/// Boards live at /board/<id>/<slug>, topics at
/// /t/<id>/<slug>; both are public HTML (guest reads,
/// the website session rides along when connected).
/// Posting/replying stays manual on itch.io until a
/// sanitized HAR proves the write routes.
library;

import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

const String itchCommunityUrl = 'https://itch.io/community';

class ItchForumBoard {
  const ItchForumBoard({
    required this.name,
    required this.url,
    this.category = '',
    this.description = '',
    this.lastTopicTitle = '',
    this.lastTopicUrl = '',
  });
  final String name;
  final String url;
  final String category;
  final String description;
  final String lastTopicTitle;
  final String lastTopicUrl;
}

class ItchForumTopicSummary {
  const ItchForumTopicSummary({
    required this.title,
    required this.url,
    this.meta = '',
  });
  final String title;
  final String url;
  final String meta;
}

class ItchForumPost {
  const ItchForumPost({
    required this.author,
    required this.body,
    this.dateText = '',
    this.avatarUrl,
  });
  final String author;
  final String body;
  final String dateText;
  final String? avatarUrl;
}

class ItchForumTopic {
  const ItchForumTopic({
    required this.title,
    required this.url,
    required this.posts,
    this.nextUrl,
  });
  final String title;
  final String url;
  final List<ItchForumPost> posts;
  final String? nextUrl;
}

String _clean(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

String? _absolute(String? href) {
  final String value = href?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('//')) return 'https:$value';
  if (value.startsWith('/')) return '$itchBaseUrl$value';
  final Uri? uri = Uri.tryParse(value);
  if (uri == null || !isItchHost(uri.host)) return null;
  return uri.replace(scheme: 'https', host: uri.host.toLowerCase()).toString();
}

bool _isBoardUrl(String url) =>
    RegExp(r'^https://itch\.io/board/\d+(/[^/?#]*)?$').hasMatch(url);

bool _isTopicUrl(String url) =>
    RegExp(r'^https://itch\.io/t/\d+(/[^/?#]*)?$').hasMatch(url);

/// Normalize a pasted community/board/topic link; null for
/// anything else (project/creator links stay Gallery).
String? itchForumUrlFromInput(String input) {
  String value = input.trim();
  if (value.isEmpty) return null;
  if (!value.contains('://')) value = 'https://$value';
  final String? url = _absolute(value);
  if (url == null) return null;
  final Uri uri = Uri.parse(url);
  final String path = uri.path.replaceAll(RegExp(r'/+$'), '');
  final String clean = '$itchBaseUrl$path';
  if (clean == itchCommunityUrl || _isBoardUrl(clean) || _isTopicUrl(clean)) {
    return clean;
  }
  return null;
}

Element _container(Element element, {required String name}) {
  Element current = element;
  for (int i = 0; i < 5; i++) {
    final Element? parent = current.parent;
    if (parent == null || parent.localName == 'body') break;
    final String text = _clean(parent.text);
    if (text.length > 2000) break;
    current = parent;
    if (text.length > name.length + 10) break;
  }
  return current;
}

List<String> _lines(Element element) => element.text
    .split('\n')
    .map(_clean)
    .where((line) => line.isNotEmpty)
    .toList();

/// Boards from the Community index, grouped by the
/// category heading above each board.
List<ItchForumBoard> itchForumBoardsFromHtml(String html) {
  final Document document = parse(html);
  final List<ItchForumBoard> boards = [];
  final Set<String> seen = {};
  String category = '';
  for (final Element element in document.querySelectorAll(
    'h1, h2, h3, a[href]',
  )) {
    if (element.localName != 'a') {
      final String heading = _clean(element.text);
      if (heading.isNotEmpty &&
          heading.toLowerCase() != 'itch.io community' &&
          heading.length < 80) {
        category = heading;
      }
      continue;
    }
    final String? url = _absolute(element.attributes['href']);
    if (url == null || !_isBoardUrl(url) || !seen.add(url)) continue;
    final String name = _clean(element.text);
    if (name.isEmpty) continue;
    final Element container = _container(element, name: name);
    String lastTitle = '';
    String lastUrl = '';
    for (final Element link in container.querySelectorAll('a[href]')) {
      final String? topicUrl = _absolute(link.attributes['href']);
      if (topicUrl != null && _isTopicUrl(topicUrl)) {
        lastUrl = topicUrl;
        lastTitle = _clean(link.text);
        break;
      }
    }
    String description = '';
    for (final Element paragraph in container.querySelectorAll('p')) {
      final String text = _clean(paragraph.text);
      if (text.isNotEmpty && text != name && text != lastTitle) {
        description = text;
        break;
      }
    }
    if (description.isEmpty) {
      String rest = _clean(container.text);
      for (final String part in [category, name, 'Last topic', lastTitle]) {
        if (part.isNotEmpty) rest = rest.replaceFirst(part, ' ');
      }
      description = _clean(rest);
      if (description.length > 240) {
        description = description.substring(0, 240);
      }
    }
    final List<String> lines = [if (description.isNotEmpty) description];
    boards.add(
      ItchForumBoard(
        name: name,
        url: url,
        category: category,
        description: lines.isEmpty ? '' : lines.first,
        lastTopicTitle: lastTitle,
        lastTopicUrl: lastUrl,
      ),
    );
  }
  return boards;
}

/// Topics from a board page (or the Community recent list).
List<ItchForumTopicSummary> itchForumTopicsFromHtml(String html) {
  final Document document = parse(html);
  final List<ItchForumTopicSummary> topics = [];
  final Set<String> seen = {};
  for (final Element link in document.querySelectorAll('a[href]')) {
    final String? url = _absolute(link.attributes['href']);
    if (url == null || !_isTopicUrl(url) || !seen.add(url)) continue;
    final String title = _clean(link.text);
    if (title.isEmpty) continue;
    final Element container = _container(link, name: title);
    final List<String> lines = _lines(
      container,
    ).where((line) => line != title).toList();
    topics.add(
      ItchForumTopicSummary(
        title: title,
        url: url,
        meta: lines.take(2).join(' · '),
      ),
    );
  }
  return topics;
}

/// Next-page link of a board/topic list: rel=next, a
/// "Next" pager link, or the ?before= cursor itch.io uses
/// on board pages.
String? itchForumNextUrl(String html, {required String currentUrl}) {
  final Document document = parse(html);
  for (final Element link in document.querySelectorAll('a[href]')) {
    final String? url = _absolute(link.attributes['href']);
    if (url == null || url == currentUrl) continue;
    final String rel = link.attributes['rel'] ?? '';
    final String text = _clean(link.text).toLowerCase();
    if (rel.contains('next') ||
        text == 'next' ||
        text == 'next page' ||
        text == 'older' ||
        url.contains('?before=') ||
        url.contains('&before=')) {
      return url;
    }
  }
  return null;
}

String _postBody(Element element) {
  for (final String selector in const [
    '.post_body',
    '.formatted',
    '.body',
    '.content',
    '.message',
  ]) {
    final Element? body = element.querySelector(selector);
    final String text = body?.text.trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return element.text.trim();
}

/// One topic page: title + posts in served order.
ItchForumTopic itchForumTopicFromHtml(String html, {required String url}) {
  final Document document = parse(html);
  final String title =
      _clean(document.querySelector('h1')?.text ?? '').isNotEmpty
      ? _clean(document.querySelector('h1')!.text)
      : _clean(
          document
                  .querySelector('meta[property="og:title"]')
                  ?.attributes['content'] ??
              'itch.io topic',
        );
  final List<ItchForumPost> posts = [];
  final Set<String> seen = {};
  final List<Element> candidates = document.querySelectorAll(
    '.community_post, .topic_post, .post, article',
  );
  for (final Element element in candidates) {
    final String body = _postBody(element);
    if (body.isEmpty || body.length < 2) continue;
    final Element? authorLink = element.querySelector(
      'a[href*="/profile/"], .author a, .username a, a.username',
    );
    String author = _clean(authorLink?.text ?? '');
    if (author.isEmpty) {
      author = _clean(element.querySelector('.author, .username')?.text ?? '');
    }
    if (author.isEmpty) author = 'itch.io user';
    final String key = '$author\n$body';
    if (!seen.add(key)) continue;
    String? avatar = element
        .querySelector('img.avatar, .avatar img, img')
        ?.attributes['src']
        ?.trim();
    if (avatar != null && avatar.startsWith('//')) avatar = 'https:$avatar';
    if (avatar != null && !avatar.startsWith('http')) avatar = null;
    final String date = _clean(
      element.querySelector('time, .date, .timestamp')?.text ?? '',
    );
    posts.add(
      ItchForumPost(
        author: author,
        body: body,
        dateText: date,
        avatarUrl: avatar,
      ),
    );
  }
  if (posts.isEmpty) {
    // Honest fallback: the readable page text as one post
    // instead of an empty topic.
    final String text =
        document.querySelector('main')?.text.trim() ??
        document.body?.text.trim() ??
        '';
    if (text.isNotEmpty) {
      posts.add(ItchForumPost(author: 'itch.io', body: text));
    }
  }
  return ItchForumTopic(
    title: title,
    url: url,
    posts: posts,
    nextUrl: itchForumNextUrl(html, currentUrl: url),
  );
}

import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Telegram channels as a Feeds source, guest only: the public
/// web preview `https://t.me/s/<channel>` is server-rendered
/// HTML with the latest posts (text, photos, videos, dates).
/// No account, no bot token, no MTProto session, and no channel
/// is preloaded — the user adds every channel (see
/// TELEGRAM.md). Private/restricted/nonexistent channels have
/// no preview: `t.me/s/<channel>` redirects away from `/s/`,
/// which the feed client surfaces as an exact error instead of
/// subscribing to a landing page.
///
/// Photos in the preview are 320px thumbnails (Telegram serves
/// no full-size photo URL there); videos are direct MP4s. The
/// reader shows both, and tapping media inside the reader opens
/// the media viewer like every other feed.

/// Normalizes a channel input — `@name`, `name`,
/// `t.me/name`, `t.me/s/name`, `telegram.me/name` — to the bare
/// username, or null when it cannot be a public channel name
/// (5-32 chars, starts with a letter, then letters, numbers or
/// underscores).
String? normalizeTelegramChannel(String? value) {
  if (value == null) return null;
  String name = value.trim();
  if (name.isEmpty) return null;
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    final String host = uri.host.toLowerCase();
    if (host != 't.me' && host != 'telegram.me' && host != 'www.t.me') {
      return null;
    }
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return null;
    name = segments.first == 's' && segments.length >= 2
        ? segments[1]
        : segments.first;
  }
  name = name.replaceAll(RegExp(r'^@+'), '').replaceAll(RegExp(r'/+$'), '');
  if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]{4,31}$').hasMatch(name)) return null;
  return name;
}

/// The guest preview feed URL for a channel input, or null when
/// the input is not a usable channel name/link.
String? telegramFeedUrlFrom(String input) {
  final String? channel = normalizeTelegramChannel(input);
  if (channel == null) return null;
  return 'https://t.me/s/$channel';
}

/// The channel name of a stored Telegram feed URL
/// (`https://t.me/s/<channel>`), or null for any other feed.
String? telegramChannelFromFeedUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 't.me' && host != 'telegram.me' && host != 'www.t.me') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length != 2 || segments.first != 's') return null;
  return normalizeTelegramChannel(segments[1]);
}

bool isTelegramFeedUrl(String url) => telegramChannelFromFeedUrl(url) != null;

/// Parses one `t.me/s/<channel>` preview page into feed items,
/// newest first. [nsfw] is the user's mark from when the
/// channel was added (Telegram carries no rating signal).
///
/// Text-only posts get no image (never a placeholder); photo
/// posts carry every photo in the content HTML and the first
/// as the card header; video posts carry the MP4 as media.
/// Throws [FeedParseException] with the exact reason when the
/// page is not a channel preview or carries no posts.
FeedParseResult parseTelegramPreview(
  String html, {
  required String channel,
  required String feedUrl,
  bool nsfw = false,
}) {
  final dom.Document document = html_parser.parse(html);
  final List<dom.Element> messages = document.querySelectorAll('[data-post]');
  final String? channelTitle = _channelTitle(document);
  if (messages.isEmpty) {
    if (channelTitle == null &&
        document.querySelector('.tgme_channel_info') == null) {
      throw FeedParseException(
        'Telegram channel @$channel has no public preview — it may '
        'be private, restricted or nonexistent. Guest reading '
        'needs a public channel with a t.me/s/$channel preview.',
      );
    }
    throw FeedParseException(
      'Telegram channel @$channel preview returned no posts.',
    );
  }
  final String feedTitle = channelTitle ?? '@$channel';
  final List<FeedItem> items = [];
  for (final dom.Element message in messages) {
    final FeedItem? item = _messageItem(
      message,
      channel: channel,
      feedTitle: feedTitle,
      feedUrl: feedUrl,
      nsfw: nsfw,
    );
    if (item != null) items.add(item);
  }
  if (items.isEmpty) {
    throw FeedParseException(
      'Telegram channel @$channel preview returned no readable posts.',
    );
  }
  items.sort((a, b) {
    final DateTime? da = a.published;
    final DateTime? db = b.published;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return FeedParseResult(title: feedTitle, items: items);
}

String? _channelTitle(dom.Document document) {
  final dom.Element? title = document.querySelector(
    '.tgme_channel_info_header_title',
  );
  final String text = title?.text.trim() ?? '';
  if (text.isNotEmpty) return text;
  final dom.Element? og = document.querySelector('meta[property="og:title"]');
  final String content = og?.attributes['content']?.trim() ?? '';
  return content.isEmpty ? null : content;
}

FeedItem? _messageItem(
  dom.Element message, {
  required String channel,
  required String feedTitle,
  required String feedUrl,
  required bool nsfw,
}) {
  final String dataPost = message.attributes['data-post'] ?? '';
  final List<String> parts = dataPost.split('/');
  final String? id = parts.length >= 2 ? parts.last : null;
  if (id == null || int.tryParse(id) == null) return null;

  final dom.Element? textElement = message.querySelector(
    '.tgme_widget_message_text',
  );
  final String text = _plainText(textElement?.text ?? '');
  final String textHtml = textElement?.innerHtml.trim() ?? '';

  final List<String> photos = [];
  for (final dom.Element wrap in message.querySelectorAll(
    '.tgme_widget_message_photo_wrap',
  )) {
    final String? url = _backgroundImageUrl(wrap.attributes['style']);
    if (url != null && _isHttpsUrl(url) && !photos.contains(url)) {
      photos.add(url);
    }
  }
  // Grouped albums repeat the photo wraps; plain <img> media
  // (stickers/documents) only counts when it is a real photo
  // URL, never an emoji or avatar.
  String? videoUrl;
  String? videoPoster;
  final dom.Element? video = message.querySelector('video');
  if (video != null) {
    final String? src = video.attributes['src'];
    if (src != null && _isHttpsUrl(src)) videoUrl = src;
    final String? poster = video.attributes['poster'];
    if (poster != null && _isHttpsUrl(poster)) videoPoster = poster;
  }

  final dom.Element? time = message.querySelector('time[datetime]');
  final DateTime? published = DateTime.tryParse(
    time?.attributes['datetime'] ?? '',
  );

  final StringBuffer content = StringBuffer();
  for (final String photo in photos) {
    content.write('<p><img src="${_escapeAttribute(photo)}" alt=""></p>');
  }
  if (videoUrl != null) {
    content.write(
      '<p><video controls preload="metadata" '
      'src="${_escapeAttribute(videoUrl)}"'
      '${videoPoster == null ? '' : ' poster="${_escapeAttribute(videoPoster)}"'}'
      '></video></p>',
    );
  }
  if (textHtml.isNotEmpty) {
    content.write('<p>$textHtml</p>');
  }
  if (content.isEmpty) {
    // A post with neither text nor readable media (a poll, a
    // document, a sticker): say so honestly instead of
    // inventing a placeholder image or an empty card.
    content.write(
      '<p>This Telegram post has no text or media the app can '
      'show — open it in Telegram.</p>',
    );
  }

  final String title = text.isNotEmpty
      ? _titleFromText(text)
      : videoUrl != null
      ? 'Video'
      : photos.isNotEmpty
      ? 'Photo'
      : 'Telegram post';

  return FeedItem(
    title: title,
    link: 'https://t.me/$channel/$id',
    summary: text.isEmpty ? null : text,
    content: content.toString(),
    mediaUrl: videoUrl,
    imageUrl: photos.isNotEmpty ? photos.first : videoPoster,
    published: published,
    kind: videoUrl != null ? FeedItemKind.video : FeedItemKind.article,
    tags: _hashtags(text),
    feedTitle: feedTitle,
    feedUrl: feedUrl,
    nsfw: nsfw,
  );
}

String? _backgroundImageUrl(String? style) {
  if (style == null) return null;
  final RegExpMatch? match = RegExp(
    r'''background-image\s*:\s*url\(['"]?([^'")]+)['"]?\)''',
  ).firstMatch(style);
  return match?.group(1)?.trim();
}

bool _isHttpsUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

String _plainText(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

String _titleFromText(String text) {
  final String firstLine = text.split('\n').first.trim();
  if (firstLine.length <= 120) return firstLine;
  return '${firstLine.substring(0, 117).trimRight()}…';
}

List<String> _hashtags(String text) {
  final List<String> tags = [];
  for (final RegExpMatch match in RegExp(
    r'#([A-Za-z0-9_]+)',
  ).allMatches(text)) {
    final String tag = match.group(1)!;
    if (!tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

String _escapeAttribute(String text) =>
    text.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

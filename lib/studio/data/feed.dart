import 'package:e1547/shared/data/html_markdown.dart';
import 'package:e1547/shared/data/share.dart';
import 'package:e1547/studio/data/custom_category.dart';
import 'package:flutter/foundation.dart';

/// What a subscribed feed is about. The category is the user's
/// own label for the feed (picked when adding it) — it is not
/// detected from the feed, and it is what the Feeds page filters
/// and groups by. Built-ins keep their historical stored names;
/// user-created categories carry their label/icon in the encoded
/// name (see [CustomCategoryDefinition]).
@immutable
class FeedCategory {
  const FeedCategory._(this.name, this.label, {this.custom});

  factory FeedCategory.custom(CustomCategoryDefinition definition) =>
      FeedCategory._(
        definition.encodedName,
        definition.label,
        custom: definition,
      );

  static const FeedCategory news = FeedCategory._('news', 'News');
  static const FeedCategory music = FeedCategory._('music', 'Music');
  static const FeedCategory videos = FeedCategory._('videos', 'Videos');
  static const FeedCategory projects = FeedCategory._('projects', 'Projects');
  static const FeedCategory games = FeedCategory._('games', 'Games');
  static const FeedCategory community = FeedCategory._(
    'community',
    'Community',
  );
  static const FeedCategory general = FeedCategory._('general', 'General');

  static const List<FeedCategory> values = [
    news,
    music,
    videos,
    projects,
    games,
    community,
    general,
  ];

  final String name;
  final String label;
  final CustomCategoryDefinition? custom;

  bool get isCustom => custom != null;

  static FeedCategory fromName(String? name) {
    for (final FeedCategory category in values) {
      if (category.name == name) return category;
    }
    final CustomCategoryDefinition? custom = parseCustomCategoryName(name);
    return custom == null ? general : FeedCategory.custom(custom);
  }

  @override
  bool operator ==(Object other) => other is FeedCategory && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// What kind of item a feed entry is. Detected from the feed XML
/// by the parser (see `parseFeedXml`): a YouTube Atom entry or an
/// enclosure with a video type is `video`, an audio enclosure or
/// `media:content` with an audio type is `audio`, everything else
/// is an `article`. The kind decides the icon on the item and the
/// media block the in-app reader shows above the article.
enum FeedItemKind {
  article('Article'),
  video('Video'),
  audio('Audio');

  const FeedItemKind(this.label);

  final String label;

  static FeedItemKind fromName(String? name) => FeedItemKind.values.firstWhere(
    (kind) => kind.name == name,
    orElse: () => FeedItemKind.article,
  );
}

/// How the Feeds page showed its items: the list rows, or a grid
/// of cards with the item image. The choice is the user's own
/// and is stored in `Settings.feedLayout`, so it survives restarts.
///
/// Round 25 replaced BOTH layouts with the feed Card format
/// (see `FeedItemCard`): the toggle UI is gone and this setting
/// is dormant — kept only so the stored value does not break
/// (do not delete it without a migration note).
enum FeedLayout {
  list('List'),
  grid('Grid');

  const FeedLayout(this.label);

  final String label;

  static FeedLayout fromName(String? name) => FeedLayout.values.firstWhere(
    (layout) => layout.name == name,
    orElse: () => FeedLayout.list,
  );
}

/// One subscribed feed: an RSS/Atom URL saved locally (table
/// `feeds`, schema v16). `title` is filled in from the feed
/// itself when the feed is added (and refreshed on every manual
/// refresh); it falls back to the URL when the feed has no title.
@immutable
class FeedSubscription {
  FeedSubscription({
    this.id,
    required this.url,
    this.title,
    this.category = FeedCategory.general,
    this.nsfw = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  factory FeedSubscription.fromRow(Map<String, dynamic> row) =>
      FeedSubscription(
        id: row['id'] as int?,
        url: row['url'] as String? ?? '',
        title: row['title'] as String?,
        category: FeedCategory.fromName(row['category'] as String?),
        nsfw: row['nsfw'] == 1 || row['nsfw'] == true,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String url;

  final String? title;

  final FeedCategory category;

  /// The user's own NSFW mark from when the feed was added
  /// (schema v27). Telegram channels carry no rating signal,
  /// so the optional checkbox at add time is the only mark;
  /// other feeds default to false.
  final bool nsfw;

  final DateTime createdAt;

  /// Display name: the feed title when known, else the URL.
  String get displayTitle =>
      (title != null && title!.trim().isNotEmpty) ? title!.trim() : url;

  FeedSubscription copyWith({
    int? id,
    String? url,
    String? title,
    FeedCategory? category,
    bool? nsfw,
    DateTime? createdAt,
  }) => FeedSubscription(
    id: id ?? this.id,
    url: url ?? this.url,
    title: title ?? this.title,
    category: category ?? this.category,
    nsfw: nsfw ?? this.nsfw,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'title': title,
    'category': category.name,
    'nsfw': nsfw,
    'created_at': createdAt.toIso8601String(),
  };
}

/// One item from a feed: a news article, a video, a podcast
/// episode, a project update — whatever the feed publishes.
/// Items are never stored: they are fetched live from the
/// subscribed feeds on every manual refresh (see `FeedClient`),
/// so there is no items table.
///
/// `content` is the item's full HTML body when the feed carries
/// one (RSS `content:encoded`, Atom `<content>`, JSON
/// `content_html` — plain-text bodies are wrapped in a paragraph
/// by the parser, so the reader always gets HTML). `mediaUrl` is
/// the audio/video file when the feed attaches one (enclosure,
/// `media:content`, JSON attachment) and `imageUrl` the featured
/// image (`media:thumbnail`, an image enclosure, or the first
/// `<img>` in the content). The reader (`FeedReaderPage`) uses
/// all three; the feed cards use `imageUrl`.
///
/// `tags` are the feed's own tags for the item (RSS `<category>`,
/// Atom `<category term>`, JSON Feed `tags`) — the original tags,
/// shown on the card next to the manually added ones (those live
/// in the item's `FeedMark`, not here).
@immutable
class FeedItem {
  const FeedItem({
    required this.title,
    required this.link,
    this.summary,
    this.content,
    this.mediaUrl,
    this.imageUrl,
    this.published,
    this.discoveredAt,
    this.kind = FeedItemKind.article,
    this.tags = const [],
    this.isExcerpt = false,
    this.nsfw = false,
    required this.feedTitle,
    required this.feedUrl,
    this.authorName,
    this.authorAvatarUrl,
    this.authorUrl,
  });

  final String title;

  final String link;

  final String? summary;

  /// Full HTML body of the item, when the feed carries one.
  final String? content;

  /// Audio/video file URL attached to the item, when any.
  final String? mediaUrl;

  /// Featured image URL for the item, when the feed provides one.
  final String? imageUrl;

  final DateTime? published;

  /// Discovery time for undated served-order items: sort key
  /// only, never displayed as a publication date.
  final DateTime? discoveredAt;

  final FeedItemKind kind;

  /// The feed's own tags for this item (see the class doc).
  /// Empty when the feed carries none.
  final List<String> tags;

  /// True when [content] is only a feed excerpt ending in a
  /// read-more link to [link] (Flayrah's RSS shape). The reader
  /// fetches the full article body on open/download instead of
  /// rendering the excerpt as if it were complete.
  final bool isExcerpt;

  /// Whether the subscription was marked NSFW when added (see
  /// [FeedSubscription.nsfw]). Shown as a mark on the card and
  /// in the reader; it never hides the item by itself.
  final bool nsfw;

  /// Title of the feed this item came from (for grouping).
  final String feedTitle;

  /// URL of the feed this item came from (stable key for grouping).
  final String feedUrl;

  /// Creator display name/avatar/profile when the source
  /// serves them (§313 FANBOX): the card and reader show a
  /// tappable creator row instead of only a small @handle
  /// buried in the subtitle.
  final String? authorName;
  final String? authorAvatarUrl;
  final String? authorUrl;

  /// Whether the reader has anything to render from the feed
  /// itself (otherwise it loads the article URL in the WebView).
  bool get hasContent => content != null && content!.trim().isNotEmpty;

  /// §495: the complete body for Share/Export — the full
  /// HTML [content] as Markdown when the item carries one
  /// (never only the summary), the summary otherwise, plus
  /// the details the card/reader show (author, date, media
  /// file). An excerpt says so instead of posing as the
  /// whole article; the original link travels separately.
  String get exportBody {
    final String main = hasContent
        ? htmlToMarkdown(content!, baseUrl: link)
        : htmlToMarkdown(summary ?? '', baseUrl: link);
    final List<String> details = [
      if (authorName != null && authorName!.trim().isNotEmpty)
        '- Author: ${authorName!.trim()}'
            '${authorUrl != null && authorUrl!.startsWith('http') ? ' — ${Share.sanitizeUrl(authorUrl!)}' : ''}',
      if (published != null)
        '- Published: ${published!.toIso8601String().split('T').first}',
      '- Feed: $feedTitle',
      if (mediaUrl != null && mediaUrl!.startsWith('http'))
        '- Media: ${Share.sanitizeUrl(mediaUrl!)}',
      if (isExcerpt)
        '- Note: excerpt from the feed; the full article is '
            'at the original link.',
    ];
    return [
      if (main.isNotEmpty) main,
      if (details.isNotEmpty) '## Details\n${details.join('\n')}',
    ].join('\n\n');
  }

  /// §495/§539: every image of the item for Share/Export —
  /// the featured image and every image in the full body,
  /// resolved and deduplicated. The author avatar is NOT
  /// an export image (FANBOX exports carried it as an
  /// extra picture while the post images were missing).
  List<String> get exportImages {
    final List<String> out = [];
    void add(String? url) {
      final String value = (url ?? '').trim();
      if (value.isEmpty || value.startsWith('data:')) return;
      final String clean = value.startsWith('http')
          ? Share.sanitizeUrl(value)
          : value;
      if (!out.contains(clean)) out.add(clean);
    }

    add(imageUrl);
    if (hasContent) {
      for (final String image in htmlImageUrls(content!, baseUrl: link)) {
        add(image);
      }
    }
    return out;
  }

  FeedItem copyWith({
    String? title,
    String? link,
    Object? summary = _unset,
    Object? content = _unset,
    Object? mediaUrl = _unset,
    Object? imageUrl = _unset,
    Object? published = _unset,
    Object? discoveredAt = _unset,
    FeedItemKind? kind,
    List<String>? tags,
    bool? isExcerpt,
    bool? nsfw,
    String? feedTitle,
    String? feedUrl,
    Object? authorName = _unset,
    Object? authorAvatarUrl = _unset,
    Object? authorUrl = _unset,
  }) => FeedItem(
    title: title ?? this.title,
    link: link ?? this.link,
    summary: identical(summary, _unset) ? this.summary : summary as String?,
    content: identical(content, _unset) ? this.content : content as String?,
    mediaUrl: identical(mediaUrl, _unset) ? this.mediaUrl : mediaUrl as String?,
    imageUrl: identical(imageUrl, _unset) ? this.imageUrl : imageUrl as String?,
    published: identical(published, _unset)
        ? this.published
        : published as DateTime?,
    discoveredAt: identical(discoveredAt, _unset)
        ? this.discoveredAt
        : discoveredAt as DateTime?,
    kind: kind ?? this.kind,
    tags: tags ?? this.tags,
    isExcerpt: isExcerpt ?? this.isExcerpt,
    nsfw: nsfw ?? this.nsfw,
    feedTitle: feedTitle ?? this.feedTitle,
    feedUrl: feedUrl ?? this.feedUrl,
    authorName: identical(authorName, _unset)
        ? this.authorName
        : authorName as String?,
    authorAvatarUrl: identical(authorAvatarUrl, _unset)
        ? this.authorAvatarUrl
        : authorAvatarUrl as String?,
    authorUrl: identical(authorUrl, _unset)
        ? this.authorUrl
        : authorUrl as String?,
  );

  static const Object _unset = Object();
}

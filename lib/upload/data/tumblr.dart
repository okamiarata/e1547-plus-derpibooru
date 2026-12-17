import 'dart:convert';

import 'package:e1547/upload/data/content_type.dart';

export 'package:e1547/shared/data/hosts.dart' show isTumblrHost;

/// §646 Tumblr as a base source (Okami, 2026-12-16):
/// one more option next to the other presets. Feeds
/// already read a blog's native RSS (`tumblrFeedUrl`);
/// Gallery/Submit are prepared here without inventing
/// OAuth or an API key — posting needs the user's own
/// registered Tumblr app credentials, which are never
/// asked for in chat and never embedded.
/// The blog name from a blog name, `<blog>.tumblr.com`
/// URL or tumblr.com path, or null when none reads.
String? tumblrBlogName(String input) {
  final String raw = input.trim().toLowerCase();
  if (raw.isEmpty) return null;
  if (!raw.contains('.') && !raw.contains('/')) {
    return RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(raw) ? raw : null;
  }
  final Uri? uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (uri == null || uri.host.isEmpty) {
    return RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(raw) ? raw : null;
  }
  if (uri.host.endsWith('.tumblr.com')) {
    final String blog = uri.host.substring(
      0,
      uri.host.length - '.tumblr.com'.length,
    );
    return blog.isEmpty || blog == 'www' ? null : blog;
  }
  if (uri.host == 'tumblr.com' && uri.pathSegments.isNotEmpty) {
    final String blog = uri.pathSegments.first;
    return blog.isEmpty ? null : blog;
  }
  return null;
}

/// A blog's native RSS feed, the Feeds route.
String? tumblrBlogFeedUrl(String input) {
  final String? blog = tumblrBlogName(input);
  return blog == null ? null : 'https://$blog.tumblr.com/rss';
}

enum TumblrPostType {
  text('Text'),
  photo('Photo'),
  quote('Quote'),
  link('Link'),
  chat('Chat'),
  audio('Audio'),
  video('Video');

  const TumblrPostType(this.label);
  final String label;

  UploadContentType? get contentType => switch (this) {
    TumblrPostType.photo => UploadContentType.artwork,
    TumblrPostType.video => UploadContentType.video,
    TumblrPostType.audio => UploadContentType.music,
    TumblrPostType.text ||
    TumblrPostType.quote ||
    TumblrPostType.chat => UploadContentType.writing,
    TumblrPostType.link => null,
  };

  static TumblrPostType fromName(String? name) => TumblrPostType.values
      .firstWhere((t) => t.name == name, orElse: () => TumblrPostType.photo);
}

/// Content blocks in the Tumblr editor.
enum TumblrBlockKind {
  text('Text'),
  image('Image'),
  gif('GIF'),
  link('Link'),
  audio('Audio'),
  video('Video'),
  poll('Poll'),
  readMore('Read more');

  const TumblrBlockKind(this.label);
  final String label;
}

/// Content warnings: everyone / adults, drugs,
/// violence, sexual content.
enum TumblrContentWarning {
  everyone('Everyone'),
  adults('Adults only'),
  drugs('Drugs'),
  violence('Violence'),
  sexual('Sexual content');

  const TumblrContentWarning(this.label);
  final String label;

  static TumblrContentWarning? fromName(String name) {
    for (final TumblrContentWarning w in TumblrContentWarning.values) {
      if (w.name == name) return w;
    }
    return null;
  }
}

const List<String> tumblrPublishOptions = [
  'Publish now',
  'Save as draft',
  'Add to queue',
  'Publish privately',
  'Schedule',
];

class TumblrSubmissionDetails {
  const TumblrSubmissionDetails({
    this.blog = '',
    this.type = TumblrPostType.photo,
    this.title = '',
    this.body = '',
    this.tags = '',
    this.sourceUrl = '',
    this.state = 'published',
    this.blocks = '',
    this.contentWarnings = const {},
    this.publishOption = 'Publish now',
    this.schedule = '',
  });

  /// Blog name or `<blog>.tumblr.com`.
  final String blog;
  final TumblrPostType type;
  final String title;
  final String body;

  /// Comma-separated tags, Tumblr style.
  final String tags;

  /// Link post URL / reblog source.
  final String sourceUrl;

  /// published, draft, queue or private, as prepared.
  final String state;

  /// Editor blocks, one per line (`Image: …`, `GIF: …`,
  /// `Link: …`, `Audio: …`, `Video: …`, `Poll: …`,
  /// `Read more`; bare lines are text).
  final String blocks;
  final Set<TumblrContentWarning> contentWarnings;
  final String publishOption;
  final String schedule;

  List<({TumblrBlockKind kind, String text})> get parsedBlocks => [
    for (final String line in blocks.split('\n'))
      if (line.trim().isNotEmpty)
        () {
          final String trimmed = line.trim();
          for (final TumblrBlockKind kind in TumblrBlockKind.values) {
            final String prefix = '${kind.label}:';
            if (trimmed.toLowerCase().startsWith(prefix.toLowerCase())) {
              return (
                kind: kind,
                text: trimmed.substring(prefix.length).trim(),
              );
            }
            if (kind == TumblrBlockKind.readMore &&
                trimmed.toLowerCase() == 'read more') {
              return (kind: kind, text: '');
            }
          }
          return (kind: TumblrBlockKind.text, text: trimmed);
        }(),
  ];

  String? get blogName => tumblrBlogName(blog);
  String? get feedUrl => tumblrBlogFeedUrl(blog);

  List<String> get tagList => [
    for (final String raw in tags.split(','))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> get problems => [
    if (blog.trim().isNotEmpty && blogName == null)
      'Tumblr blog must be a blog name or '
          '<blog>.tumblr.com.',
    if (type == TumblrPostType.link &&
        sourceUrl.trim().isNotEmpty &&
        Uri.tryParse(sourceUrl.trim())?.host.isEmpty != false)
      'Tumblr Link post needs a valid URL.',
    if (!tumblrPublishOptions.contains(publishOption))
      'Tumblr publish option must be one of: '
          '${tumblrPublishOptions.join(', ')}.',
    if (publishOption == 'Schedule' && schedule.trim().isEmpty)
      'Tumblr scheduled post needs a schedule date/time.',
    'Tumblr posting is not wired in the app yet — it '
        'needs your own registered Tumblr app (OAuth), '
        'which is never asked for in chat and never '
        'embedded. The draft keeps these details for '
        'posting manually; the blog RSS already works '
        'in Feeds. Nothing is sent.',
  ];

  TumblrSubmissionDetails copyWith({
    String? blog,
    TumblrPostType? type,
    String? title,
    String? body,
    String? tags,
    String? sourceUrl,
    String? state,
    String? blocks,
    Set<TumblrContentWarning>? contentWarnings,
    String? publishOption,
    String? schedule,
  }) => TumblrSubmissionDetails(
    blog: blog ?? this.blog,
    type: type ?? this.type,
    title: title ?? this.title,
    body: body ?? this.body,
    tags: tags ?? this.tags,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    state: state ?? this.state,
    blocks: blocks ?? this.blocks,
    contentWarnings: contentWarnings ?? this.contentWarnings,
    publishOption: publishOption ?? this.publishOption,
    schedule: schedule ?? this.schedule,
  );

  Map<String, dynamic> toJson() => {
    'blog': blog,
    'type': type.name,
    'title': title,
    'body': body,
    'tags': tags,
    'source_url': sourceUrl,
    'state': state,
    'blocks': blocks,
    'content_warnings': [
      for (final TumblrContentWarning w in contentWarnings) w.name,
    ],
    'publish_option': publishOption,
    'schedule': schedule,
  };

  factory TumblrSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      TumblrSubmissionDetails(
        blog: json['blog'] as String? ?? '',
        type: TumblrPostType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        sourceUrl: json['source_url'] as String? ?? '',
        state: json['state'] as String? ?? 'published',
        blocks: json['blocks'] as String? ?? '',
        contentWarnings: {
          for (final Object? raw
              in (json['content_warnings'] as List? ?? const []))
            if (raw is String)
              if (TumblrContentWarning.fromName(raw)
                  case final TumblrContentWarning w)
                w,
        },
        publishOption: json['publish_option'] as String? ?? 'Publish now',
        schedule: json['schedule'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static TumblrSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return TumblrSubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

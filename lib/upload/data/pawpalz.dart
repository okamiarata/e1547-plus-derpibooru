import 'dart:convert';
import 'package:e1547/upload/data/content_type.dart';
export 'package:e1547/shared/data/hosts.dart' show isPawpalzHost;

/// §647 PawPalz (Okami, 2026-12-16): 18+ furry social
/// network. Public page/feed preview only; no public API
/// or RSS found, so Gallery/Feeds/Submit are prepared
/// with manual website session and nothing is sent until
/// a sanitized HAR proves feed/post/like/comment/share.
enum PawpalzPostType {
  post('Post'),
  story('Story'),
  photo('Photo'),
  link('Link'),
  video('Video'),
  poll('Poll'),
  clip('Clip');

  const PawpalzPostType(this.label);
  final String label;
  UploadContentType? get contentType => switch (this) {
    PawpalzPostType.photo || PawpalzPostType.story => UploadContentType.artwork,
    PawpalzPostType.video || PawpalzPostType.clip => UploadContentType.video,
    PawpalzPostType.post || PawpalzPostType.poll => UploadContentType.writing,
    PawpalzPostType.link => null,
  };
  static PawpalzPostType fromName(String? n) => PawpalzPostType.values
      .firstWhere((t) => t.name == n, orElse: () => PawpalzPostType.post);
}

const List<String> pawpalzFeedScopes = ['Global', 'Following', 'Groups'];
const List<String> pawpalzFeedSorts = ['Newest Posts', 'Top Posts'];
const List<String> pawpalzVisibilities = ['Public', 'Friends', 'Only me'];

class PawpalzSubmissionDetails {
  const PawpalzSubmissionDetails({
    this.type = PawpalzPostType.post,
    this.text = '',
    this.linkUrl = '',
    this.pollOptions = '',
    this.group = '',
    this.artistCredit = '',
    this.tags = '',
    this.scope = 'Global',
    this.sort = 'Newest Posts',
    this.visibility = 'Public',
    this.allowComments = true,
    this.allowShare = true,
  });
  final PawpalzPostType type;
  final String text;
  final String linkUrl;
  final String pollOptions;
  final String group;
  final String artistCredit;
  final String tags;
  final String scope;
  final String sort;
  final String visibility;
  final bool allowComments;
  final bool allowShare;
  List<String> get pollOptionList => [
    for (final String l in pollOptions.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  List<String> get problems => [
    if (type == PawpalzPostType.poll && pollOptionList.length < 2)
      'PawPalz poll needs at least two options, one per line.',
    if (type == PawpalzPostType.link &&
        linkUrl.trim().isNotEmpty &&
        Uri.tryParse(linkUrl.trim())?.host.isEmpty != false)
      'PawPalz link post needs a valid URL.',
    if (!pawpalzFeedScopes.contains(scope))
      'PawPalz feed scope must be one of: ${pawpalzFeedScopes.join(', ')}.',
    if (!pawpalzFeedSorts.contains(sort))
      'PawPalz feed sort must be one of: ${pawpalzFeedSorts.join(', ')}.',
    if (!pawpalzVisibilities.contains(visibility))
      'PawPalz visibility must be one of: ${pawpalzVisibilities.join(', ')}.',
    'PawPalz is 18+ and posting is not wired yet — no public API/RSS was found; sign in with the manual website session and a sanitized HAR of Global/Newest feed, post/story/photo/video/poll, like, comment and share wires it. Nothing is sent.',
  ];
  PawpalzSubmissionDetails copyWith({
    PawpalzPostType? type,
    String? text,
    String? linkUrl,
    String? pollOptions,
    String? group,
    String? artistCredit,
    String? tags,
    String? scope,
    String? sort,
    String? visibility,
    bool? allowComments,
    bool? allowShare,
  }) => PawpalzSubmissionDetails(
    type: type ?? this.type,
    text: text ?? this.text,
    linkUrl: linkUrl ?? this.linkUrl,
    pollOptions: pollOptions ?? this.pollOptions,
    group: group ?? this.group,
    artistCredit: artistCredit ?? this.artistCredit,
    tags: tags ?? this.tags,
    scope: scope ?? this.scope,
    sort: sort ?? this.sort,
    visibility: visibility ?? this.visibility,
    allowComments: allowComments ?? this.allowComments,
    allowShare: allowShare ?? this.allowShare,
  );
  Map<String, dynamic> toJson() => {
    'type': type.name,
    'text': text,
    'link_url': linkUrl,
    'poll_options': pollOptions,
    'group': group,
    'artist_credit': artistCredit,
    'tags': tags,
    'scope': scope,
    'sort': sort,
    'visibility': visibility,
    'allow_comments': allowComments,
    'allow_share': allowShare,
  };
  factory PawpalzSubmissionDetails.fromJson(Map<String, dynamic> j) =>
      PawpalzSubmissionDetails(
        type: PawpalzPostType.fromName(j['type'] as String?),
        text: j['text'] as String? ?? '',
        linkUrl: j['link_url'] as String? ?? '',
        pollOptions: j['poll_options'] as String? ?? '',
        group: j['group'] as String? ?? '',
        artistCredit: j['artist_credit'] as String? ?? '',
        tags: j['tags'] as String? ?? '',
        scope: j['scope'] as String? ?? 'Global',
        sort: j['sort'] as String? ?? 'Newest Posts',
        visibility: j['visibility'] as String? ?? 'Public',
        allowComments: j['allow_comments'] as bool? ?? true,
        allowShare: j['allow_share'] as bool? ?? true,
      );
  String toJsonString() => jsonEncode(toJson());
  static PawpalzSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? d = jsonDecode(raw);
      if (d is Map)
        return PawpalzSubmissionDetails.fromJson(d.cast<String, dynamic>());
    } on FormatException {
      return null;
    }
    return null;
  }
}

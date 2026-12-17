import 'dart:convert';

import 'package:e1547/upload/data/content_type.dart';

/// §644 FANBOX submit types (Okami captures, 2026-12-16):
/// Create post offers Blog (Recommended), Image, File, Text
/// and Video/music, under the posting prohibitions. The
/// FANBOX upload route is not wired in the app and no route
/// is invented: these prepare and validate exactly what the
/// forms ask and keep it in the draft for manual posting,
/// until a sanitized HAR of the create-post flow wires it.
enum FanboxPostType {
  blog('Blog', 'Blog post with the block editor. Recommended.'),
  image('Image', 'Image post with a cover.'),
  file('File', 'File download post.'),
  text('Text', 'Plain text post.'),
  videoMusic('Video/music', 'Video or music post.');

  const FanboxPostType(this.label, this.description);
  final String label;
  final String description;

  /// The shared Submit content type this FANBOX type reads
  /// as, or null when it takes any file (File).
  UploadContentType? get contentType => switch (this) {
    FanboxPostType.blog || FanboxPostType.text => UploadContentType.writing,
    FanboxPostType.image => UploadContentType.artwork,
    FanboxPostType.videoMusic => UploadContentType.video,
    FanboxPostType.file => null,
  };

  static FanboxPostType fromName(String? name) => FanboxPostType.values
      .firstWhere((t) => t.name == name, orElse: () => FanboxPostType.blog);
}

/// FANBOX comment access on a post: everyone or no one.
enum FanboxCommentAccess {
  everyone('Everyone'),
  noOne('No one');

  const FanboxCommentAccess(this.label);
  final String label;

  static FanboxCommentAccess fromName(String? name) =>
      FanboxCommentAccess.values.firstWhere(
        (a) => a.name == name,
        orElse: () => FanboxCommentAccess.everyone,
      );
}

/// FANBOX post status: draft until published/scheduled.
enum FanboxPostStatus {
  draft('Draft'),
  scheduled('Scheduled'),
  published('Published');

  const FanboxPostStatus(this.label);
  final String label;

  static FanboxPostStatus fromName(String? name) => FanboxPostStatus.values
      .firstWhere((s) => s.name == name, orElse: () => FanboxPostStatus.draft);
}

/// §644 FANBOX Image form (Okami capture): cover
/// 1200×630, title required up to 128, image required,
/// text, publish to all, schedule, comments everyone/no
/// one, save (draft). Blog shares cover/title/text/
/// publish/schedule/comments and adds the block editor,
/// hashtags (max 6), draft status and a custom URL.
const int fanboxTitleMax = 128;
const int fanboxCoverWidth = 1200;
const int fanboxCoverHeight = 630;
const int fanboxMaxHashtags = 6;

/// §644 FANBOX File form: one file, up to 300 MB, with
/// the shared cover/title/text/publish/schedule/comments/
/// status/hashtags fields.
const int fanboxFileMaxMb = 300;
const int fanboxFileMaxCount = 1;

/// §644 FANBOX Video/music: an embed URL is required,
/// from YouTube, Vimeo or SoundCloud.
const Set<String> fanboxVideoMusicHosts = {
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'youtu.be',
  'vimeo.com',
  'www.vimeo.com',
  'player.vimeo.com',
  'soundcloud.com',
  'www.soundcloud.com',
  'w.soundcloud.com',
};

/// Why a FANBOX Video/music URL would be rejected, or
/// null for a YouTube/Vimeo/SoundCloud link.
String? validateFanboxVideoMusicUrl(String raw) {
  final String url = raw.trim();
  if (url.isEmpty) {
    return 'FANBOX Video/music requires a URL '
        '(YouTube, Vimeo or SoundCloud).';
  }
  final Uri? uri = Uri.tryParse(url);
  if (uri == null ||
      !(uri.scheme == 'https' || uri.scheme == 'http') ||
      !fanboxVideoMusicHosts.contains(uri.host.toLowerCase())) {
    return 'FANBOX Video/music URL must be a YouTube, '
        'Vimeo or SoundCloud link.';
  }
  return null;
}

/// Why a FANBOX File set would be rejected, or null when
/// it is the one file under the 300 MB cap.
String? validateFanboxFiles(List<({String fileName, int fileSize})> files) {
  if (files.length > fanboxFileMaxCount) {
    return 'FANBOX File takes $fanboxFileMaxCount file; '
        'this has ${files.length}.';
  }
  for (final file in files) {
    if (file.fileSize > fanboxFileMaxMb * 1024 * 1024) {
      return '${file.fileName}: FANBOX File caps the file '
          'at $fanboxFileMaxMb MB and this one is larger.';
    }
  }
  return null;
}

/// The prohibitions FANBOX shows on Create post, kept with
/// the form so they are read before preparing a post:
/// nothing illegal or against public order/decency, no
/// live-action or highly realistic depictions of sexual
/// exploitation/abuse of a minor, incest, bestiality,
/// rape or other non-consensual sexual behavior, and no
/// non-consensual mutilation. Terms/Guidelines govern.
const String fanboxPostingProhibitions =
    'FANBOX prohibits posts that violate laws, ordinances, '
    'public order and decency, including live-action or '
    'highly realistic elements depicting sexual '
    'exploitation or sexual abuse of a minor, incest, '
    'bestiality, rape or any other non-consensual sexual '
    'behavior, and non-consensual mutilation of a person '
    'or body part. Check the FANBOX Terms of Use and '
    'Guidelines before posting.';

/// Why a FANBOX cover of [width]×[height] is off-spec, or
/// null at the form's 1200×630. Unknown size is not judged.
String? validateFanboxCoverSize({int? width, int? height}) {
  if (width == null || height == null) return null;
  if (width == fanboxCoverWidth && height == fanboxCoverHeight) {
    return null;
  }
  return 'FANBOX cover is ${fanboxCoverWidth}x$fanboxCoverHeight; '
      'this one is ${width}x$height and will be cropped.';
}

/// Blog editor block kinds FANBOX offers: heading, bold,
/// link, image, file and code.
enum FanboxBlogBlockKind {
  heading('H'),
  bold('B'),
  link('Link'),
  image('Image'),
  file('File'),
  code('Code');

  const FanboxBlogBlockKind(this.label);
  final String label;
}

/// One parsed Blog editor block line, written in the draft
/// as `H: …`, `B: …`, `Link: …`, `Image: …`, `File: …` or
/// `Code: …`; a bare line reads as plain text (kind null).
typedef FanboxBlogBlock = ({FanboxBlogBlockKind? kind, String text});

List<FanboxBlogBlock> parseFanboxBlogBlocks(String raw) => [
  for (final String line in raw.split('\n'))
    if (line.trim().isNotEmpty)
      () {
        final String trimmed = line.trim();
        for (final FanboxBlogBlockKind kind in FanboxBlogBlockKind.values) {
          final String prefix = '${kind.label}:';
          if (trimmed.toLowerCase().startsWith(prefix.toLowerCase())) {
            return (kind: kind, text: trimmed.substring(prefix.length).trim());
          }
        }
        return (kind: null, text: trimmed);
      }(),
];

class FanboxSubmissionDetails {
  const FanboxSubmissionDetails({
    this.type = FanboxPostType.blog,
    this.title = '',
    this.cover = '',
    this.coverWidth,
    this.coverHeight,
    this.image = '',
    this.text = '',
    this.publishToAll = true,
    this.schedule = '',
    this.comments = FanboxCommentAccess.everyone,
    this.saveDraft = true,
    this.blogBlocks = '',
    this.hashtags = '',
    this.status = FanboxPostStatus.draft,
    this.customUrl = '',
    this.embedUrl = '',
    this.fileName = '',
    this.fileSizeBytes,
    this.prohibitionsAcknowledged = false,
    this.plan = const FanboxPlanDetails(),
  });

  final FanboxPostType type;

  /// Required on Image (and Blog), at most [fanboxTitleMax].
  final String title;

  /// Cover as file/URL/post text; form size 1200×630.
  final String cover;
  final int? coverWidth;
  final int? coverHeight;

  /// The post image (file name/URL text). Required on
  /// Image; the picked Submit file also satisfies it.
  final String image;

  /// Post text (Image caption / Blog intro / Text body).
  final String text;

  /// Publish to all (off = supporters only, prepared as
  /// text until a wired route can list the plans).
  final bool publishToAll;

  /// Scheduled publish date/time text; empty = publish now.
  final String schedule;
  final FanboxCommentAccess comments;

  /// Save as draft instead of publishing.
  final bool saveDraft;

  /// Blog editor blocks, one per line (`H:`, `B:`, `Link:`,
  /// `Image:`, `File:`, `Code:`; bare lines are text).
  final String blogBlocks;

  /// Hashtags, at most [fanboxMaxHashtags].
  final String hashtags;
  final FanboxPostStatus status;

  /// Custom post URL slug.
  final String customUrl;

  /// Video/music embed URL (YouTube/Vimeo/SoundCloud),
  /// required for that type.
  final String embedUrl;

  /// File post attachment: one file up to 300 MB.
  final String fileName;
  final int? fileSizeBytes;

  /// The posting prohibitions were read and accepted.
  final bool prohibitionsAcknowledged;

  /// §644 FANBOX Plan prepared alongside the post.
  final FanboxPlanDetails plan;

  List<String> get hashtagList => [
    for (final String raw in hashtags.split(RegExp(r'[\s,]+')))
      if (raw.trim().isNotEmpty)
        raw.trim().startsWith('#') ? raw.trim() : '#${raw.trim()}',
  ];

  List<FanboxBlogBlock> get parsedBlogBlocks =>
      parseFanboxBlogBlocks(blogBlocks);

  /// Problems the FANBOX form would reject, in order.
  /// [imageAttached] is the picked Submit file counting as
  /// the required Image. The not-wired line always closes
  /// the list: nothing is sent from here yet.
  List<String> problemsFor({bool imageAttached = false}) => [
    if ((type == FanboxPostType.image || type == FanboxPostType.blog) &&
        title.trim().isEmpty)
      'FANBOX ${type.label} requires a title.',
    if (title.length > fanboxTitleMax)
      'FANBOX title is at most $fanboxTitleMax characters '
          '(${title.length} written).',
    if (type == FanboxPostType.image && image.trim().isEmpty && !imageAttached)
      'FANBOX Image requires an image.',
    if (type == FanboxPostType.videoMusic)
      if (validateFanboxVideoMusicUrl(embedUrl) case final String urlProblem)
        urlProblem,
    if (type == FanboxPostType.file)
      if (validateFanboxFiles([
            if (fileName.trim().isNotEmpty || fileSizeBytes != null)
              (fileName: fileName, fileSize: fileSizeBytes ?? 0),
          ])
          case final String fileProblem)
        fileProblem,
    if (validateFanboxCoverSize(width: coverWidth, height: coverHeight)
        case final String coverProblem)
      coverProblem,
    if (hashtagList.length > fanboxMaxHashtags)
      'FANBOX takes at most $fanboxMaxHashtags hashtags '
          '(this has ${hashtagList.length}).',
    if (customUrl.trim().isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(customUrl.trim()))
      'FANBOX custom URL is letters, numbers, - and _ only.',
    if (status == FanboxPostStatus.scheduled && schedule.trim().isEmpty)
      'FANBOX scheduled post needs a schedule date/time.',
    ...plan.problems,
    if (!prohibitionsAcknowledged)
      'Read and accept the FANBOX posting prohibitions '
          'before preparing this post.',
    'FANBOX upload is not wired in the app yet — a '
        'sanitized HAR of the create-post flow wires it. '
        'The draft keeps these ${type.label} details for '
        'posting manually on FANBOX; nothing is sent.',
  ];

  List<String> get problems => problemsFor();

  FanboxSubmissionDetails copyWith({
    FanboxPostType? type,
    String? title,
    String? cover,
    int? coverWidth,
    int? coverHeight,
    String? image,
    String? text,
    bool? publishToAll,
    String? schedule,
    FanboxCommentAccess? comments,
    bool? saveDraft,
    String? blogBlocks,
    String? hashtags,
    FanboxPostStatus? status,
    String? customUrl,
    String? embedUrl,
    String? fileName,
    int? fileSizeBytes,
    bool? prohibitionsAcknowledged,
    FanboxPlanDetails? plan,
  }) => FanboxSubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    cover: cover ?? this.cover,
    coverWidth: coverWidth ?? this.coverWidth,
    coverHeight: coverHeight ?? this.coverHeight,
    image: image ?? this.image,
    text: text ?? this.text,
    publishToAll: publishToAll ?? this.publishToAll,
    schedule: schedule ?? this.schedule,
    comments: comments ?? this.comments,
    saveDraft: saveDraft ?? this.saveDraft,
    blogBlocks: blogBlocks ?? this.blogBlocks,
    hashtags: hashtags ?? this.hashtags,
    status: status ?? this.status,
    customUrl: customUrl ?? this.customUrl,
    embedUrl: embedUrl ?? this.embedUrl,
    fileName: fileName ?? this.fileName,
    fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
    prohibitionsAcknowledged:
        prohibitionsAcknowledged ?? this.prohibitionsAcknowledged,
    plan: plan ?? this.plan,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'cover': cover,
    'cover_width': coverWidth,
    'cover_height': coverHeight,
    'image': image,
    'text': text,
    'publish_to_all': publishToAll,
    'schedule': schedule,
    'comments': comments.name,
    'save_draft': saveDraft,
    'blog_blocks': blogBlocks,
    'hashtags': hashtags,
    'status': status.name,
    'custom_url': customUrl,
    'embed_url': embedUrl,
    'file_name': fileName,
    'file_size_bytes': fileSizeBytes,
    'prohibitions_acknowledged': prohibitionsAcknowledged,
    'plan': plan.toJson(),
  };

  factory FanboxSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      FanboxSubmissionDetails(
        type: FanboxPostType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        cover: json['cover'] as String? ?? '',
        coverWidth: json['cover_width'] as int?,
        coverHeight: json['cover_height'] as int?,
        image: json['image'] as String? ?? '',
        text: json['text'] as String? ?? '',
        publishToAll: json['publish_to_all'] as bool? ?? true,
        schedule: json['schedule'] as String? ?? '',
        comments: FanboxCommentAccess.fromName(json['comments'] as String?),
        saveDraft: json['save_draft'] as bool? ?? true,
        blogBlocks: json['blog_blocks'] as String? ?? '',
        hashtags: json['hashtags'] as String? ?? '',
        status: FanboxPostStatus.fromName(json['status'] as String?),
        customUrl: json['custom_url'] as String? ?? '',
        embedUrl: json['embed_url'] as String? ?? '',
        fileName: json['file_name'] as String? ?? '',
        fileSizeBytes: json['file_size_bytes'] as int?,
        prohibitionsAcknowledged:
            json['prohibitions_acknowledged'] as bool? ?? false,
        plan: json['plan'] is Map
            ? FanboxPlanDetails.fromJson(
                (json['plan'] as Map).cast<String, dynamic>(),
              )
            : const FanboxPlanDetails(),
      );

  String toJsonString() => jsonEncode(toJson());

  static FanboxSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return FanboxSubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

/// §644 FANBOX Plan form (Okami capture): name up to 50,
/// amount in JPY that cannot be changed after creation,
/// cover 500×320, description, Discord role and fan card
/// 1280×800. Prepared in the draft only, like the posts.
const int fanboxPlanNameMax = 50;
const int fanboxPlanCoverWidth = 500;
const int fanboxPlanCoverHeight = 320;
const int fanboxFanCardWidth = 1280;
const int fanboxFanCardHeight = 800;

String? validateFanboxImageSize({
  required String label,
  required int expectedWidth,
  required int expectedHeight,
  int? width,
  int? height,
}) {
  if (width == null || height == null) return null;
  if (width == expectedWidth && height == expectedHeight) return null;
  return 'FANBOX $label is ${expectedWidth}x$expectedHeight; '
      'this one is ${width}x$height and will be cropped.';
}

class FanboxPlanDetails {
  const FanboxPlanDetails({
    this.name = '',
    this.amountJpy,
    this.originalAmountJpy,
    this.cover = '',
    this.coverWidth,
    this.coverHeight,
    this.description = '',
    this.discordRole = '',
    this.fanCard = '',
    this.fanCardWidth,
    this.fanCardHeight,
  });

  /// Plan name, at most [fanboxPlanNameMax] characters.
  final String name;

  /// Monthly amount in JPY. Once the plan exists
  /// ([originalAmountJpy] set) it cannot be changed.
  final int? amountJpy;
  final int? originalAmountJpy;

  /// Plan cover 500×320 (file/URL/post text + known size).
  final String cover;
  final int? coverWidth;
  final int? coverHeight;
  final String description;

  /// Discord role granted to plan supporters.
  final String discordRole;

  /// Fan card 1280×800 (file/URL/post text + known size).
  final String fanCard;
  final int? fanCardWidth;
  final int? fanCardHeight;

  bool get amountLocked => originalAmountJpy != null;

  List<String> get problems => [
    if (name.length > fanboxPlanNameMax)
      'FANBOX plan name is at most $fanboxPlanNameMax '
          'characters (${name.length} written).',
    if (amountJpy != null && amountJpy! <= 0)
      'FANBOX plan amount is a positive amount in JPY.',
    if (amountLocked && amountJpy != originalAmountJpy)
      'FANBOX plan amount cannot be changed after the plan '
          'is created ($originalAmountJpy JPY).',
    if (validateFanboxImageSize(
          label: 'plan cover',
          expectedWidth: fanboxPlanCoverWidth,
          expectedHeight: fanboxPlanCoverHeight,
          width: coverWidth,
          height: coverHeight,
        )
        case final String coverProblem)
      coverProblem,
    if (validateFanboxImageSize(
          label: 'fan card',
          expectedWidth: fanboxFanCardWidth,
          expectedHeight: fanboxFanCardHeight,
          width: fanCardWidth,
          height: fanCardHeight,
        )
        case final String cardProblem)
      cardProblem,
  ];

  FanboxPlanDetails copyWith({
    String? name,
    int? amountJpy,
    int? originalAmountJpy,
    String? cover,
    int? coverWidth,
    int? coverHeight,
    String? description,
    String? discordRole,
    String? fanCard,
    int? fanCardWidth,
    int? fanCardHeight,
  }) => FanboxPlanDetails(
    name: name ?? this.name,
    amountJpy: amountJpy ?? this.amountJpy,
    originalAmountJpy: originalAmountJpy ?? this.originalAmountJpy,
    cover: cover ?? this.cover,
    coverWidth: coverWidth ?? this.coverWidth,
    coverHeight: coverHeight ?? this.coverHeight,
    description: description ?? this.description,
    discordRole: discordRole ?? this.discordRole,
    fanCard: fanCard ?? this.fanCard,
    fanCardWidth: fanCardWidth ?? this.fanCardWidth,
    fanCardHeight: fanCardHeight ?? this.fanCardHeight,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'amount_jpy': amountJpy,
    'original_amount_jpy': originalAmountJpy,
    'cover': cover,
    'cover_width': coverWidth,
    'cover_height': coverHeight,
    'description': description,
    'discord_role': discordRole,
    'fan_card': fanCard,
    'fan_card_width': fanCardWidth,
    'fan_card_height': fanCardHeight,
  };

  factory FanboxPlanDetails.fromJson(Map<String, dynamic> json) =>
      FanboxPlanDetails(
        name: json['name'] as String? ?? '',
        amountJpy: json['amount_jpy'] as int?,
        originalAmountJpy: json['original_amount_jpy'] as int?,
        cover: json['cover'] as String? ?? '',
        coverWidth: json['cover_width'] as int?,
        coverHeight: json['cover_height'] as int?,
        description: json['description'] as String? ?? '',
        discordRole: json['discord_role'] as String? ?? '',
        fanCard: json['fan_card'] as String? ?? '',
        fanCardWidth: json['fan_card_width'] as int?,
        fanCardHeight: json['fan_card_height'] as int?,
      );
}

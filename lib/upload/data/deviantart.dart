import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';

/// Manual upload to DeviantArt through the official Sta.sh API
/// (`stash/submit` + `stash/publish`), with the account's OAuth
/// session. Uploading needs the extra `stash` scope, granted
/// only when the user reconnects with upload permission in Edit
/// account — the Upload page guard reads the granted scopes and
/// blocks honestly otherwise.
///
/// The file is submitted to Sta.sh with title, artist comments,
/// tags and the mature flags derived from the upload form's
/// rating picker, then published immediately (the same
/// one-tap, one-file, no-queue policy as the other uploads).
/// If publishing fails after the submit succeeded, the error
/// says the work is waiting in Sta.sh instead of pretending
/// nothing happened.
///
/// Rating mapping is approximate, like Bluesky's labels:
/// `safe` is not mature; `suggestive`/`questionable` publish as
/// mature/moderate; `explicit` as mature/strict with the
/// `sexual` classification. The artist can refine the mature
/// classification on deviantart.com after publishing.

/// File types DeviantArt accepts as a deviation image here.
const Set<String> deviantArtUploadAllowedExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
};

/// Validates a picked file for a DeviantArt upload, or `null`
/// when it is acceptable.
String? validateDeviantArtUploadFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!deviantArtUploadAllowedExtensions.contains(extension)) {
    return 'DeviantArt does not accept .$extension files here. '
        'Use JPG, PNG or GIF.';
  }
  return null;
}

/// The mature flags for the upload form's rating word.
({bool isMature, String? matureLevel, List<String> matureClassification})
deviantArtMatureFlags(String ratingWord) => switch (ratingWord) {
  'suggestive' || 'questionable' => (
    isMature: true,
    matureLevel: 'moderate',
    matureClassification: const ['nudity'],
  ),
  'explicit' => (
    isMature: true,
    matureLevel: 'strict',
    matureClassification: const ['sexual'],
  ),
  _ => (isMature: false, matureLevel: null, matureClassification: const []),
};

/// The created deviation of a successful upload.
class DeviantArtUploadResult {
  const DeviantArtUploadResult({required this.url});

  final String url;
}

/// An upload failure, with a message safe to show to the user.
class DeviantArtUploadException implements Exception {
  const DeviantArtUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Submits [file] to Sta.sh and publishes it. [title] falls
/// back to the file name when empty (DeviantArt requires one).
Future<DeviantArtUploadResult> uploadDeviantArtDeviation({
  required DeviantArtApiClient api,
  required MultipartFile file,
  required String fileName,
  required String title,
  required String description,
  required List<String> tags,
  required List<String> sources,
  required String ratingWord,
  void Function(int sent, int total)? onSendProgress,
  CancelToken? cancelToken,
}) async {
  final DeviantArtSession? session = api.session;
  if (session == null) {
    throw const DeviantArtUploadException(
      'Sign in to DeviantArt in Edit account to upload.',
    );
  }
  if (!session.canUpload) {
    throw const DeviantArtUploadException(
      'This DeviantArt sign-in has no upload permission. '
      'Reconnect with upload permission in Edit account.',
    );
  }
  final flags = deviantArtMatureFlags(ratingWord);
  final String effectiveTitle = title.trim().isNotEmpty
      ? title.trim()
      : fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
  final String comments = [
    if (description.trim().isNotEmpty) description.trim(),
    if (sources.isNotEmpty) 'Sources:\n${sources.join('\n')}',
  ].join('\n\n');
  final int itemId;
  try {
    itemId = await api.stashSubmit(
      file: file,
      title: effectiveTitle,
      artistComments: comments,
      tags: tags,
      isMature: flags.isMature,
      matureLevel: flags.matureLevel,
      matureClassification: flags.matureClassification,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
    );
  } on DeviantArtException catch (e) {
    throw DeviantArtUploadException(e.message);
  }
  try {
    final String? url = await api.stashPublish(
      itemId: itemId,
      isMature: flags.isMature,
      matureLevel: flags.matureLevel,
      matureClassification: flags.matureClassification,
      cancelToken: cancelToken,
    );
    return DeviantArtUploadResult(
      url: url ?? 'https://www.deviantart.com/${session.username}',
    );
  } on DeviantArtException catch (e) {
    throw DeviantArtUploadException(
      'Uploaded to your Sta.sh, but publishing failed: '
      '${e.message} Publish it from Sta.sh on deviantart.com.',
    );
  }
}

/// §642 DeviantArt submit menu (Okami capture 2026-12-16):
/// Deviation / DreamUp / Video / Publish / Sell. DreamUp is
/// DeviantArt's AI generator — it is NEVER selected by
/// default or by adaptation; only when the user explicitly
/// picks that type here. The wired Sta.sh route publishes a
/// Deviation; Video/Publish/Sell/DreamUp routes are not
/// wired (HAR), so they prepare with that reason shown.
enum DeviantArtSubmitType {
  deviation('Deviation'),
  dreamUp('DreamUp (AI)'),
  video('Video'),
  publish('Publish'),
  sell('Sell');

  const DeviantArtSubmitType(this.label);
  final String label;

  bool get isAi => this == DeviantArtSubmitType.dreamUp;

  /// Whether the wired Sta.sh route can send this type.
  bool get wired => this == DeviantArtSubmitType.deviation;

  String? get blockReason => wired
      ? null
      : isAi
      ? 'DreamUp is DeviantArt AI generation — only used '
            'when you explicitly pick this type; its route '
            'is not wired in the app (HAR of the DreamUp '
            'submit flow wires it).'
      : '$label submit is not wired in the app yet — a '
            'sanitized HAR of that submit flow wires it. '
            'Deviation uploads today.';
}

/// §642 DeviantArt deviation details (Okami captures
/// 2026-12-16): deviations are images/video/GIF or made in
/// Studio; multi up to 10 files, title max 90, Adult / No AI
/// / Includes AI marks, recommended tags, description,
/// gallery, group, sell exclusive/premium/t-shirt,
/// subscribers/premium visibility, details/license/legal,
/// comments, scraps, original download, save to Studio.
/// Only the single Deviation Sta.sh route is wired; the
/// rest prepares/validates with HAR as the wiring step.
/// AI marks are explicit user choices, never inferred:
/// DreamUp type implies Includes AI, everything else
/// defaults to No AI unless the user says otherwise.
enum DeviantArtAiMark {
  noAi('No AI'),
  includesAi('Includes AI');

  const DeviantArtAiMark(this.label);
  final String label;
}

enum DeviantArtSellKind {
  none('Not for sale'),
  exclusive('Exclusive'),
  premium('Premium'),
  tshirt('T-shirt');

  const DeviantArtSellKind(this.label);
  final String label;
}

enum DeviantArtVisibility {
  everyone('Everyone'),
  subscribers('Subscribers'),
  premium('Premium');

  const DeviantArtVisibility(this.label);
  final String label;
}

const int deviantArtMultiMaxFiles = 10;
const int deviantArtTitleMaxChars = 90;
const Set<String> deviantArtDeviationExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'mp4',
  'mov',
  'webm',
};

class DeviantArtSubmissionDetails {
  const DeviantArtSubmissionDetails({
    this.title = '',
    this.adult = false,
    this.aiMark = DeviantArtAiMark.noAi,
    this.recommendedTags = '',
    this.description = '',
    this.gallery = '',
    this.group = '',
    this.sellKind = DeviantArtSellKind.none,
    this.visibility = DeviantArtVisibility.everyone,
    this.details = '',
    this.license = '',
    this.legal = '',
    this.comments = true,
    this.scraps = false,
    this.downloadOriginal = false,
    this.saveToStudio = false,
    this.fromStudio = false,
  });

  final String title;
  final bool adult;
  final DeviantArtAiMark aiMark;
  final String recommendedTags;
  final String description;
  final String gallery;
  final String group;
  final DeviantArtSellKind sellKind;
  final DeviantArtVisibility visibility;
  final String details;
  final String license;
  final String legal;
  final bool comments;
  final bool scraps;
  final bool downloadOriginal;
  final bool saveToStudio;

  /// Made in DeviantArt Studio instead of uploaded file.
  final bool fromStudio;

  List<String> get problems => [
    if (title.length > deviantArtTitleMaxChars)
      'DeviantArt title is at most $deviantArtTitleMaxChars '
          'characters (${title.length} written).',
  ];

  DeviantArtSubmissionDetails copyWith({
    String? title,
    bool? adult,
    DeviantArtAiMark? aiMark,
    String? recommendedTags,
    String? description,
    String? gallery,
    String? group,
    DeviantArtSellKind? sellKind,
    DeviantArtVisibility? visibility,
    String? details,
    String? license,
    String? legal,
    bool? comments,
    bool? scraps,
    bool? downloadOriginal,
    bool? saveToStudio,
    bool? fromStudio,
  }) => DeviantArtSubmissionDetails(
    title: title ?? this.title,
    adult: adult ?? this.adult,
    aiMark: aiMark ?? this.aiMark,
    recommendedTags: recommendedTags ?? this.recommendedTags,
    description: description ?? this.description,
    gallery: gallery ?? this.gallery,
    group: group ?? this.group,
    sellKind: sellKind ?? this.sellKind,
    visibility: visibility ?? this.visibility,
    details: details ?? this.details,
    license: license ?? this.license,
    legal: legal ?? this.legal,
    comments: comments ?? this.comments,
    scraps: scraps ?? this.scraps,
    downloadOriginal: downloadOriginal ?? this.downloadOriginal,
    saveToStudio: saveToStudio ?? this.saveToStudio,
    fromStudio: fromStudio ?? this.fromStudio,
  );
}

String? validateDeviantArtMultiCount(int count) =>
    count > deviantArtMultiMaxFiles
    ? 'DeviantArt multi takes at most '
          '$deviantArtMultiMaxFiles files; this series has '
          '$count.'
    : null;

/// §652: the DeviantArt panel (submit type + details) as
/// draft JSON, carried on the first draft item like the other
/// source panels. Before §652 it was not saved at all, so a
/// Sell/DreamUp extra draft reopened as a plain Deviation.
String deviantArtDraftJson(
  DeviantArtSubmitType type,
  DeviantArtSubmissionDetails details,
) => jsonEncode({
  'type': type.name,
  'title': details.title,
  'adult': details.adult,
  'ai_mark': details.aiMark.name,
  'recommended_tags': details.recommendedTags,
  'description': details.description,
  'gallery': details.gallery,
  'group': details.group,
  'sell_kind': details.sellKind.name,
  'visibility': details.visibility.name,
  'details': details.details,
  'license': details.license,
  'legal': details.legal,
  'comments': details.comments,
  'scraps': details.scraps,
  'download_original': details.downloadOriginal,
  'save_to_studio': details.saveToStudio,
  'from_studio': details.fromStudio,
});

({DeviantArtSubmitType type, DeviantArtSubmissionDetails details})?
deviantArtDraftFromJson(String raw) {
  if (raw.trim().isEmpty) return null;
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final Map<String, dynamic> json = decoded.cast<String, dynamic>();
    T pick<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    return (
      type: pick(
        DeviantArtSubmitType.values,
        json['type'] as String?,
        DeviantArtSubmitType.deviation,
      ),
      details: DeviantArtSubmissionDetails(
        title: json['title'] as String? ?? '',
        adult: json['adult'] as bool? ?? false,
        aiMark: pick(
          DeviantArtAiMark.values,
          json['ai_mark'] as String?,
          DeviantArtAiMark.noAi,
        ),
        recommendedTags: json['recommended_tags'] as String? ?? '',
        description: json['description'] as String? ?? '',
        gallery: json['gallery'] as String? ?? '',
        group: json['group'] as String? ?? '',
        sellKind: pick(
          DeviantArtSellKind.values,
          json['sell_kind'] as String?,
          DeviantArtSellKind.none,
        ),
        visibility: pick(
          DeviantArtVisibility.values,
          json['visibility'] as String?,
          DeviantArtVisibility.everyone,
        ),
        details: json['details'] as String? ?? '',
        license: json['license'] as String? ?? '',
        legal: json['legal'] as String? ?? '',
        comments: json['comments'] as bool? ?? true,
        scraps: json['scraps'] as bool? ?? false,
        downloadOriginal: json['download_original'] as bool? ?? false,
        saveToStudio: json['save_to_studio'] as bool? ?? false,
        fromStudio: json['from_studio'] as bool? ?? false,
      ),
    );
  } on FormatException {
    return null;
  }
}

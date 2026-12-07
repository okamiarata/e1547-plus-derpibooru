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

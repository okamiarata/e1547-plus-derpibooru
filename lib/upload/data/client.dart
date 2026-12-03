import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

/// Manual upload to Philomena sites (Derpibooru, Furbooru, Ponybooru,
/// Tantabus).
///
/// The upload endpoint is `POST {host}/api/v1/json/images` (multipart),
/// verified against PostyBirb's Philomena implementation and Philomena's
/// own router (`resources "/images", ImageController, only: [:show,
/// :create]` under `/api/v1/json`, with `ApiRequireAuthorizationPlug`
/// on `create`): the `key` travels as a multipart `key` field, the file
/// as `image[image]`, tags comma-joined as `image[tag_input]`,
/// description as `image[description]`, sources as
/// `image[sources][i][source]` (max 15) and `image[anonymous]`.
/// Success renders `show.json`, so the created image id comes back as
/// `{"image": {"id": ...}}`; validation failures are HTTP 400 with
/// `{"errors": {"field": ["message"]}}`, and uploads are rate-limited
/// to one every 5 seconds (HTTP 429).
///
/// Tantabus runs an older Philomena, but the upload endpoint is the
/// same shared controller, so the same code covers it; the live upload
/// itself still needs a real-device check.
///
/// Policy (Philomena API docs): automated tools must NOT use this
/// endpoint — a person must review and submit each upload. This client
/// only ever uploads when the user taps Upload on the upload page, one
/// file at a time, immediately. There is no scheduling, no queue and
/// no auto-posting anywhere in this feature.

/// File types Philomena accepts for upload.
const Set<String> philomenaUploadAllowedExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'svg',
  'webp',
  'webm',
};

/// Largest file Philomena accepts is 125 MB; PostyBirb caps Derpibooru
/// uploads at 100 MB, and so do we.
const int philomenaUploadMaxFileSizeBytes = 100 * 1024 * 1024;

/// Rating tags Philomena recognises. The upload form offers the first
/// four; the last three are also accepted when typed as tags.
const Set<String> philomenaRatingTags = {
  'safe',
  'suggestive',
  'questionable',
  'explicit',
  'semi-grimdark',
  'grimdark',
  'grotesque',
};

/// Rating choices offered by the upload form.
const List<String> philomenaUploadRatings = [
  'safe',
  'suggestive',
  'questionable',
  'explicit',
];

/// Smallest number of tags Philomena requires on an upload, including
/// at least one rating tag.
const int philomenaUploadMinTags = 3;

/// Most sources Philomena accepts on one upload.
const int philomenaUploadMaxSources = 15;

/// Parses the upload form's tag text into tag names.
///
/// The form reuses the app's tag input, so tags arrive space-separated
/// with underscores standing in for spaces in multi-word names
/// (`pinkie_pie`), exactly like searches. Philomena reads underscores
/// as spaces in tag names, so they are converted back here.
List<String> parsePhilomenaUploadTags(String text) {
  final List<String> tags = [];
  for (final String raw in text.split(RegExp(r'\s+'))) {
    final String tag = raw.trim().replaceAll('_', ' ').toLowerCase();
    if (tag.isEmpty) continue;
    if (!tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// Appends [ratingTag] when [tags] holds no rating tag yet, mirroring
/// PostyBirb's `tagsWithRatingTag`.
List<String> philomenaUploadTagsWithRating(
  List<String> tags,
  String ratingTag,
) {
  if (tags.any(philomenaRatingTags.contains)) return tags;
  return [...tags, ratingTag];
}

/// Parses the upload form's source URLs (one per line, commas also
/// accepted) and keeps at most [philomenaUploadMaxSources] of them.
List<String> parsePhilomenaUploadSources(String text) {
  final List<String> sources = [];
  for (final String raw in text.split(RegExp(r'[\s,]+'))) {
    final String source = raw.trim();
    if (source.isEmpty) continue;
    if (!sources.contains(source)) sources.add(source);
    if (sources.length >= philomenaUploadMaxSources) break;
  }
  return sources;
}

/// Validates a picked file for a Philomena upload, or `null` when it
/// is acceptable.
String? validatePhilomenaUploadFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!philomenaUploadAllowedExtensions.contains(extension)) {
    return 'Philomena does not accept .$extension files. Use '
        'JPG, PNG, GIF, SVG, WebP or WebM.';
  }
  if (fileSize > philomenaUploadMaxFileSizeBytes) {
    return 'This file is larger than the 100 MB upload limit.';
  }
  return null;
}

/// Validates the parsed tags for a Philomena upload, or `null` when
/// they are acceptable.
String? validatePhilomenaUploadTags(List<String> tags) {
  if (tags.length < philomenaUploadMinTags) {
    return 'Add at least $philomenaUploadMinTags tags, including a '
        'rating tag (safe, suggestive, questionable or explicit).';
  }
  if (!tags.any(philomenaRatingTags.contains)) {
    return 'Add a rating tag (safe, suggestive, questionable or '
        'explicit).';
  }
  return null;
}

/// The created image of a successful upload.
class PhilomenaUploadResult {
  const PhilomenaUploadResult({required this.imageId, required this.url});

  /// The new image's id on the target site.
  final int imageId;

  /// Direct link to the new image (e.g. `https://derpibooru.org/images/…`).
  final Uri url;
}

/// An upload failure, with a message safe to show to the user.
class PhilomenaUploadException implements Exception {
  const PhilomenaUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns a Philomena upload response body and status into a message
/// safe to show to the user, mirroring PostyBirb's `getApiError`.
String philomenaUploadErrorMessage(dynamic body, int? statusCode) {
  if (statusCode == 401) {
    return 'Philomena rejected the API key. Update the account '
        'credentials and try again.';
  }
  if (statusCode == 403) {
    return 'This account is not allowed to post through the '
        'Philomena API.';
  }
  if (statusCode == 429) {
    return 'Derpibooru allows one upload every 5 seconds. Wait a '
        'moment and try again.';
  }
  if (body is String && body.trim().isNotEmpty) {
    return body.trim();
  }
  if (body is Map) {
    final dynamic errors = body['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final List<String> messages = [];
      for (final MapEntry<dynamic, dynamic> entry in errors.entries) {
        final dynamic value = entry.value;
        final List<dynamic> list = value is List ? value : <dynamic>[value];
        for (final dynamic message in list) {
          messages.add(
            '${(entry.key as String).replaceAll('_', ' ')} $message',
          );
        }
      }
      if (messages.isNotEmpty) return messages.join('; ');
    }
    final dynamic error = body['error'];
    if (error is String && error.isNotEmpty) return error;
  }
  if (statusCode != null && statusCode >= 200 && statusCode < 300) {
    return 'Philomena did not return the created image ID.';
  }
  if (statusCode != null) {
    return 'Philomena image upload failed with HTTP $statusCode.';
  }
  return 'Philomena image upload failed.';
}

/// Uploads files to one Philomena host.
///
/// One [UploadClient] talks to one identity's host; the upload page
/// builds one per selected target. Only Philomena hosts are supported:
/// every other host throws [UnsupportedError].
class UploadClient {
  UploadClient({required this.dio, required this.identity});

  /// Builds a client for [identity] with its own Dio instance.
  factory UploadClient.forIdentity(Identity identity) =>
      UploadClient(dio: createDefaultDio(identity), identity: identity);

  final Dio dio;
  final Identity identity;

  /// Uploads one file to this client's Philomena host.
  ///
  /// [tags] must already include a rating tag (see
  /// [philomenaUploadTagsWithRating]); [sources] are capped at
  /// [philomenaUploadMaxSources]. The upload reports progress through
  /// [onSendProgress] and can be cancelled through [cancelToken].
  Future<PhilomenaUploadResult> uploadPhilomena({
    required MultipartFile file,
    required List<String> tags,
    String description = '',
    List<String> sources = const [],
    bool anonymous = false,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    if (!isPhilomenaHost(identity.host)) {
      throw UnsupportedError(
        'Uploads are only supported on Philomena sites '
        '(Derpibooru, Tantabus, Furbooru, Ponybooru).',
      );
    }
    final String? key = philomenaApiKey(identity.headers);
    if (key == null) {
      throw const PhilomenaUploadException(
        'This account has no API key. Add one in Edit account to upload.',
      );
    }
    final List<String> cappedSources =
        sources.length > philomenaUploadMaxSources
        ? sources.sublist(0, philomenaUploadMaxSources)
        : sources;
    // A large file on a slow connection needs longer than the default
    // 30 second send timeout to leave the device; the receive timeout
    // only covers waiting for the answer once the file is sent.
    try {
      final Response<dynamic> response = await dio.post(
        '/api/v1/json/images',
        data: FormData.fromMap({
          'key': key,
          'image[anonymous]': anonymous ? 'true' : 'false',
          'image[tag_input]': tags.join(', '),
          'image[image]': file,
          'image[description]': description,
          for (final (int index, String source) in cappedSources.indexed)
            'image[sources][$index][source]': source,
        }),
        options: Options(
          sendTimeout: const Duration(minutes: 10),
          receiveTimeout: const Duration(minutes: 2),
        ),
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
      final dynamic image = (response.data as Map?)?['image'];
      final dynamic id = image is Map ? image['id'] : null;
      if (id is! int) {
        throw PhilomenaUploadException(
          philomenaUploadErrorMessage(response.data, response.statusCode),
        );
      }
      return PhilomenaUploadResult(
        imageId: id,
        url: Uri.parse('${normalizeHostUrl(identity.host)}/images/$id'),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      throw PhilomenaUploadException(
        philomenaUploadErrorMessage(e.response?.data, e.response?.statusCode),
      );
    }
  }
}

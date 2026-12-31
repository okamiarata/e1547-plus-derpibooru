import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart' show furAffinityCanonicalBase;
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/bluesky.dart';
import 'package:e1547/upload/data/deviantart.dart';
import 'package:e1547/upload/data/furaffinity.dart';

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
/// they are acceptable. §642: the Derpibooru form asks 3+ tags
/// including a rating tag and an artist tag (`artist:name`,
/// `creator:name` on Tantabus, or `artist needed`).
String? validatePhilomenaUploadTags(List<String> tags) {
  if (tags.length < philomenaUploadMinTags) {
    return 'Add at least $philomenaUploadMinTags tags, including a '
        'rating tag (safe, suggestive, questionable or explicit) '
        'and an artist tag (artist:name).';
  }
  if (!tags.any(philomenaRatingTags.contains)) {
    return 'Add a rating tag (safe, suggestive, questionable or '
        'explicit).';
  }
  final bool hasArtist = tags.any((tag) {
    final String normalized = tag.trim().toLowerCase();
    return normalized == 'artist needed' ||
        (normalized.startsWith('artist:') &&
            normalized.length > 'artist:'.length) ||
        (normalized.startsWith('creator:') &&
            normalized.length > 'creator:'.length);
  });
  if (!hasArtist) {
    return 'Add an artist tag (artist:name, or artist_needed '
        'when the artist is unknown).';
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
  UploadClient({
    required this.dio,
    required this.identity,
    this.onHeadersChanged,
  });

  /// Builds a client for [identity] with its own Dio instance.
  /// [onHeadersChanged] persists rotated session headers (a
  /// refreshed Bluesky token pair) back to the stored identity —
  /// without it a refresh during the upload would strand the
  /// account on dead tokens.
  factory UploadClient.forIdentity(
    Identity identity, {
    void Function(Map<String, String> headers)? onHeadersChanged,
  }) => UploadClient(
    dio: createDefaultDio(identity),
    identity: identity,
    onHeadersChanged: onHeadersChanged,
  );

  final Dio dio;
  final Identity identity;
  final void Function(Map<String, String> headers)? onHeadersChanged;

  /// Uploads one file to this client's Philomena host.
  ///
  /// [tags] must already include a rating tag (see
  /// [philomenaUploadTagsWithRating]); [sources] are capped at
  /// [philomenaUploadMaxSources]. The upload reports progress through
  /// [onSendProgress] and can be cancelled through [cancelToken].
  ///
  /// §642: instead of [file], [fetchUrl] sends the form's Fetch
  /// link — the API's documented `url` parameter, which must be
  /// the direct link to the image file. Exactly one of the two.
  Future<PhilomenaUploadResult> uploadPhilomena({
    MultipartFile? file,
    String? fetchUrl,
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
        '(Derpibooru, Tantabus, Furbooru).',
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
          if (fetchUrl != null && fetchUrl.trim().isNotEmpty)
            'url': fetchUrl.trim(),
          'image[anonymous]': anonymous ? 'true' : 'false',
          'image[tag_input]': tags.join(', '),
          if (file != null) 'image[image]': file,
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

  /// Uploads one file to this client's Danbooru-family host (e621,
  /// e926, blep.art).
  ///
  /// [tags] are Danbooru tags (space-separated in the request,
  /// underscores kept — see [parseDanbooruUploadTags]); [rating] is
  /// the `s`/`q`/`e` letter (see [danbooruRatingLetter]); [sources]
  /// are capped at [danbooruUploadMaxSources]. The upload reports
  /// progress through [onSendProgress] and can be cancelled through
  /// [cancelToken].
  Future<DanbooruUploadResult> uploadDanbooru({
    required MultipartFile file,
    required List<String> tags,
    required String rating,
    String description = '',
    List<String> sources = const [],
    String parentId = '',
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    if (!isDanbooruUploadHost(identity.host)) {
      throw UnsupportedError(
        'Danbooru uploads are only supported on e621, e926 and '
        'blep.art.',
      );
    }
    final (String, String)? credentials = parseBasicAuth(
      identity.headers?[HttpHeaders.authorizationHeader],
    );
    if (credentials == null) {
      throw const DanbooruUploadException(
        'This account has no API key. Add one in Edit account to upload.',
      );
    }
    final (String username, String apiKey) = credentials;
    final List<String> cappedSources = sources.length > danbooruUploadMaxSources
        ? sources.sublist(0, danbooruUploadMaxSources)
        : sources;
    // A large file on a slow connection needs longer than the default
    // 30 second send timeout to leave the device; the receive timeout
    // only covers waiting for the answer once the file is sent.
    try {
      final Response<dynamic> response = await dio.post(
        '/uploads.json',
        data: FormData.fromMap({
          'login': username,
          'api_key': apiKey,
          'upload[tag_string]': tags.join(' '),
          'upload[file]': file,
          'upload[rating]': rating,
          'upload[description]': description,
          'upload[parent_id]': parentId.trim(),
          // The sites' own docs say to separate multiple source URLs
          // with %0A (a url-encoded newline), like PostyBirb does.
          'upload[source]': cappedSources.join('%0A'),
        }),
        options: Options(
          sendTimeout: const Duration(minutes: 10),
          receiveTimeout: const Duration(minutes: 2),
        ),
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
      final dynamic body = response.data;
      if (body is Map && body['success'] == true) {
        final dynamic postId = body['post_id'];
        final dynamic location = body['location'];
        final int? id = postId is int
            ? postId
            : int.tryParse('${location ?? ''}'.split('/').last);
        if (id != null) {
          return DanbooruUploadResult(
            postId: id,
            url: Uri.parse('${normalizeHostUrl(identity.host)}/posts/$id'),
          );
        }
      }
      throw DanbooruUploadException(
        danbooruUploadErrorMessage(body, response.statusCode),
        duplicateUrl: danbooruDuplicateUrl(body, identity.host),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      throw DanbooruUploadException(
        danbooruUploadErrorMessage(e.response?.data, e.response?.statusCode),
        duplicateUrl: danbooruDuplicateUrl(e.response?.data, identity.host),
      );
    }
  }

  /// Uploads one file to this client's FurAffinity host.
  ///
  /// The 3-step scraped web form (see the header of
  /// `lib/upload/data/furaffinity.dart`): `GET /submit/` for the
  /// form `key`, `POST /submit/upload` with the file, then
  /// `POST /submit/finalize` with the metadata. [keywords] are
  /// space-joined; [rating] is the finalize value (`0` general,
  /// `2` mature, `1` adult — see [furAffinityRatingValue]);
  /// [category]/[theme]/[species]/[gender] are the form values
  /// from the option lists; [folderIds] are the account's folder
  /// ids (empty means the root gallery). The upload reports
  /// progress through [onSendProgress] and can be cancelled
  /// through [cancelToken].
  ///
  /// Auth is the `a` + `b` website session cookies the account
  /// already stores (same as the read adapter). The requests run
  /// through the shared Dio instance, so they get the captured
  /// browser user agent, the dart:io adapter (which sends the
  /// stored `Cookie` header verbatim) and the 1-request-per-second
  /// pacing.
  ///
  /// There is deliberately NO hidden-WebView fallback for this
  /// upload, unlike the fav toggle: the file itself would have to
  /// cross into the WebView as a base64 script string (up to
  /// ~13 MB for a 10 MB file), and a file input cannot be filled
  /// from JavaScript at all. When a step is challenged, the error
  /// says to re-run the website sign-in instead.
  Future<FurAffinityUploadResult> uploadFurAffinity({
    required MultipartFile file,
    required String title,
    required List<String> keywords,
    required String rating,
    String description = '',
    String category = '1',
    String theme = '1',
    String species = '1',
    String gender = '0',
    List<String> folderIds = const [],
    bool scrap = false,
    bool lockComments = false,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    if (!isFurAffinityHost(identity.host)) {
      throw UnsupportedError(
        'FurAffinity uploads are only supported on furaffinity.net.',
      );
    }
    if (!hasFurAffinitySession(identity.headers)) {
      throw const FurAffinityUploadException(
        'Uploading to FurAffinity needs a website session. Connect '
        'the website session: open this account, tap Edit, then '
        '"Website session", and sign in on the website (tick '
        '"Remember me").',
      );
    }
    // Reads a step's answer and throws the specific failure it
    // carries (challenge, flood protection, or the site's error
    // page); returns normally when the page is usable.
    void checkPage(String html, Response<dynamic> response) {
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        throw const FurAffinityUploadException(furAffinityChallengeHelp);
      }
      final int? wait = furAffinityUploadFloodSeconds(html);
      if (wait != null) {
        throw FurAffinityUploadException(
          'FurAffinity flood protection: please wait $wait seconds '
          'before uploading another submission.',
        );
      }
      final String? error = furAffinityUploadPageError(html);
      if (error != null) throw FurAffinityUploadException(error);
    }

    // PostyBirb sends the site's own submit-page URL as the
    // referer on the form posts; the upload form lives on www.
    const String referer = 'https://www.furaffinity.net/submit/';
    // §1253: canonical www directly; relative paths resolved
    // against the apex baseUrl redirect and drop Cookie.
    final String faBase = furAffinityCanonicalBase(identity.host);
    try {
      // Step 1: the upload form's key.
      final Response<dynamic> formResponse = await dio.get(
        '$faBase/submit/',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Referer': referer},
        ),
        cancelToken: cancelToken,
      );
      if (formResponse.realUri.path.startsWith('/login')) {
        throw const FurAffinityUploadException(
          'Your FurAffinity session has expired. Connect the website '
          'session again: open this account, tap Edit, then "Website '
          'session", and sign in on the website (tick "Remember me").',
        );
      }
      final String formHtml = formResponse.data as String? ?? '';
      checkPage(formHtml, formResponse);
      final String? key = furAffinityUploadKeyFromHtml(formHtml);
      if (key == null) {
        throw const FurAffinityUploadException(
          'FurAffinity did not return an upload form key. The site '
          'may have changed its submit page — try again, and if it '
          'keeps failing, re-run the website sign-in.',
        );
      }

      // Step 2: the file itself. A large file on a slow connection
      // needs longer than the default 30 second send timeout to
      // leave the device.
      final Response<dynamic> uploadResponse = await dio.post(
        '$faBase/submit/upload',
        data: FormData.fromMap({
          'key': key,
          'submission_type': 'submission',
          'submission': file,
        }),
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Referer': referer},
          sendTimeout: const Duration(minutes: 10),
          receiveTimeout: const Duration(minutes: 2),
        ),
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
      final String uploadHtml = uploadResponse.data as String? ?? '';
      checkPage(uploadHtml, uploadResponse);
      final String? finalizeKey = furAffinityUploadKeyFromHtml(
        uploadHtml,
        finalize: true,
      );
      if (finalizeKey == null) {
        throw const FurAffinityUploadException(
          'FurAffinity did not return a finalize key after the file '
          'upload. The site may have changed its submit page.',
        );
      }

      // Step 3: the metadata, as a urlencoded body (built by hand
      // so the folder ids go out as the `folder_ids[]` array the
      // PHP form expects, which Dio's map encoder does not do).
      // §643: the same finalize builder the form previews.
      final Map<String, String> fields = {
        'key': finalizeKey,
        ...FurAffinityFinalizePreview(
          type: FurAffinitySubmissionType.artwork,
          title: title,
          description: description,
          keywords: keywords,
          ratingWord: switch (rating) {
            '1' => 'explicit',
            '2' => 'suggestive',
            _ => 'safe',
          },
          category: category,
          theme: theme,
          species: species,
          gender: gender,
          folderIds: folderIds,
          folderLabels: const [],
          newFolderName: '',
          scrap: scrap,
          lockComments: lockComments,
        ).fields,
      };
      final String body = [
        for (final MapEntry<String, String> entry in fields.entries)
          '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
        for (final String folderId in folderIds)
          'folder_ids%5B%5D=${Uri.encodeQueryComponent(folderId)}',
      ].join('&');
      final Response<dynamic> finalizeResponse = await dio.post(
        '$faBase/submit/finalize',
        data: body,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Referer': referer},
          contentType: Headers.formUrlEncodedContentType,
        ),
        cancelToken: cancelToken,
      );
      final String finalizeHtml = finalizeResponse.data as String? ?? '';
      checkPage(finalizeHtml, finalizeResponse);
      final Uri finalUri = finalizeResponse.realUri;
      if (!finalUri.toString().contains('?upload-successful')) {
        throw const FurAffinityUploadException(
          'FurAffinity did not confirm the upload. The submission '
          'may still have posted — check the account\'s gallery.',
        );
      }
      final List<String> segments = finalUri.pathSegments;
      final int? id = segments.length >= 2 && segments[0] == 'view'
          ? int.tryParse(segments[1])
          : null;
      if (id == null) {
        throw const FurAffinityUploadException(
          'FurAffinity confirmed the upload but the new '
          'submission\'s link could not be read.',
        );
      }
      return FurAffinityUploadResult(
        submissionId: id,
        url: Uri.parse('$faBase/view/$id/'),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      if (e.response != null) {
        // A challenge or flood answer arrives as a non-2xx
        // response: surface its specific message first.
        checkPage(e.response?.data as String? ?? '', e.response!);
      }
      throw FurAffinityUploadException(
        'FurAffinity upload failed'
        '${e.response?.statusCode != null ? ' with HTTP ${e.response!.statusCode}' : ''}.',
      );
    }
  }

  /// Uploads one image to this client's Bluesky host as a new
  /// post (see `lib/upload/data/bluesky.dart` for the two-call
  /// flow and its limits). [tags] have rating words stripped;
  /// [ratingWord] maps to a self-label. Needs the app-password
  /// session; a guest identity throws [BlueskyUploadException]
  /// saying so. Refreshed tokens persist through
  /// [onHeadersChanged].
  Future<BlueskyUploadResult> uploadBluesky({
    required List<int> bytes,
    required String fileName,
    required String text,
    required List<String> tags,
    required String ratingWord,
    String altText = '',
    BlueskyPostOptions options = const BlueskyPostOptions(),
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) {
    if (!isBlueskyHost(identity.host)) {
      throw UnsupportedError('Bluesky uploads are only supported on bsky.app.');
    }
    final BlueskyApiClient api = BlueskyApiClient(
      dio: dio,
      store: BlueskySessionStore(
        headers: identity.headers,
        onHeadersChanged: onHeadersChanged,
      ),
    );
    return uploadBlueskyPost(
      api: api,
      bytes: bytes,
      fileName: fileName,
      text: text,
      tags: tags,
      ratingWord: ratingWord,
      altText: altText,
      options: options,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// §642: several images as one Bluesky post (max 4, order
  /// kept, per-item alt text). The only wired multi route.
  Future<BlueskyUploadResult> uploadBlueskyMulti({
    required List<BlueskyUploadImage> images,
    required String text,
    required List<String> tags,
    required String ratingWord,
    BlueskyPostOptions options = const BlueskyPostOptions(),
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) {
    if (!isBlueskyHost(identity.host)) {
      throw UnsupportedError('Bluesky uploads are only supported on bsky.app.');
    }
    final BlueskyApiClient api = BlueskyApiClient(
      dio: dio,
      store: BlueskySessionStore(
        headers: identity.headers,
        onHeadersChanged: onHeadersChanged,
      ),
    );
    return uploadBlueskyMultiPost(
      api: api,
      images: images,
      text: text,
      tags: tags,
      ratingWord: ratingWord,
      options: options,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// Uploads one file to DeviantArt through Sta.sh
  /// (`stash/submit` + `stash/publish`) with the OAuth session.
  /// The session must carry the `stash` scope (see
  /// `uploadTargetGuard`); refreshed tokens persist through
  /// [onHeadersChanged] like Bluesky's.
  Future<DeviantArtUploadResult> uploadDeviantArt({
    required MultipartFile file,
    required String fileName,
    required String title,
    required String description,
    required List<String> tags,
    required List<String> sources,
    required String ratingWord,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) {
    if (!isDeviantArtHost(identity.host)) {
      throw UnsupportedError(
        'DeviantArt uploads are only supported on deviantart.com.',
      );
    }
    final DeviantArtApiClient api = DeviantArtApiClient(
      dio: dio,
      store: DeviantArtSessionStore(
        headers: identity.headers,
        onHeadersChanged: onHeadersChanged,
      ),
    );
    return uploadDeviantArtDeviation(
      api: api,
      file: file,
      fileName: fileName,
      title: title,
      description: description,
      tags: tags,
      sources: sources,
      ratingWord: ratingWord,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// The account's folders for the upload form, from
  /// `GET /controls/submissions` (PostyBirb's login flow parses
  /// the same `select[name=assign_folder_id]`).
  ///
  /// Best-effort: any failure (no session, challenge, network)
  /// just returns an empty list, and the upload goes to the root
  /// gallery — folders are optional, so a failed fetch must never
  /// block the form.
  Future<List<FurAffinityFolder>> fetchFurAffinityFolders({
    CancelToken? cancelToken,
  }) async {
    if (!isFurAffinityHost(identity.host)) {
      throw UnsupportedError(
        'FurAffinity folders are only available on furaffinity.net.',
      );
    }
    try {
      final Response<dynamic> response = await dio.get(
        '/controls/submissions',
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      final String html = response.data as String? ?? '';
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        return const [];
      }
      return furAffinityFoldersFromHtml(html);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      return const [];
    }
  }
}

/// Manual upload to Danbooru-family sites (e621, e926, blep.art).
///
/// The upload endpoint is `POST {host}/uploads.json` (multipart),
/// verified against PostyBirb's e621 implementation and against both
/// sites' own API docs (`/help/api`, read live: e621's and blep.art's
/// pages document the identical contract): `login` + `api_key` as
/// form fields, the file as `upload[file]`, tags space-joined as
/// `upload[tag_string]`, rating as `upload[rating]` (`s`/`q`/`e`),
/// description as `upload[description]`, sources as a single
/// `upload[source]` field with URLs separated by `%0A` (max 10), and
/// `upload[parent_id]` (§642 parent ID field).
/// Success is HTTP 200 with
/// `{"success": true, "location": "/posts/<id>", "post_id": <id>}`;
/// a post that already exists answers HTTP 412 with
/// `{"success": false, "reason": "duplicate", "location": ...}`.
///
/// Auth is the username + API key the account already stores as a
/// Basic header (parsed back with [parseBasicAuth]); the same
/// credentials are also sent as the `Authorization` header by the
/// shared Dio instance, which the sites accept too.
///
/// Policy: same as the Philomena upload — only ever when the user
/// taps Upload on the upload page, one file at a time, immediately.
/// There is no scheduling, no queue and no auto-posting anywhere in
/// this feature.

/// File types the Danbooru API accepts for upload.
const Set<String> danbooruUploadAllowedExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'apng',
  'webm',
  'mp4',
  'webp',
};

/// Largest file the Danbooru API accepts per type: GIF/APNG cap at
/// 20 MB, everything else at 100 MB.
int danbooruUploadMaxFileSizeBytes(String extension) =>
    switch (extension.toLowerCase()) {
      'gif' || 'apng' => 20 * 1024 * 1024,
      _ => 100 * 1024 * 1024,
    };

/// Most sources the Danbooru API accepts on one upload.
const int danbooruUploadMaxSources = 10;

/// Smallest number of tags a Danbooru upload needs.
const int danbooruUploadMinTags = 1;

/// Philomena rating words, which are not valid Danbooru tags: the
/// rating picker sets the rating separately (`upload[rating]`), so
/// these words are stripped from the tag list before sending.
const Set<String> philomenaRatingWords = {
  'safe',
  'suggestive',
  'questionable',
  'explicit',
};

/// Maps a Philomena rating word from the upload form's picker to the
/// Danbooru rating letter (`s`/`q`/`e`).
String danbooruRatingLetter(String ratingWord) => switch (ratingWord) {
  'suggestive' || 'questionable' => 'q',
  'explicit' => 'e',
  _ => 's',
};

/// Parses the upload form's tag text into Danbooru tag names.
///
/// Unlike Philomena, Danbooru tags keep their underscores
/// (`pinkie_pie` stays `pinkie_pie`): tags arrive space-separated
/// from the same tag input, and are lowercased and de-duplicated.
List<String> parseDanbooruUploadTags(String text) {
  final List<String> tags = [];
  for (final String raw in text.split(RegExp(r'\s+'))) {
    final String tag = raw.trim().toLowerCase();
    if (tag.isEmpty) continue;
    if (!tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// Removes the Philomena rating words from [tags]: they are not
/// valid Danbooru tags, and the rating travels separately as
/// `upload[rating]`.
List<String> danbooruUploadTagsWithoutRating(List<String> tags) =>
    tags.where((tag) => !philomenaRatingWords.contains(tag)).toList();

/// Validates a picked file for a Danbooru upload, or `null` when it
/// is acceptable.
String? validateDanbooruUploadFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!danbooruUploadAllowedExtensions.contains(extension)) {
    return 'e621 and blep.art do not accept .$extension files. Use '
        'JPG, PNG, GIF, APNG, WebM, MP4 or WebP.';
  }
  final int maxSize = danbooruUploadMaxFileSizeBytes(extension);
  if (fileSize > maxSize) {
    return 'This file is larger than the ${maxSize ~/ (1024 * 1024)} MB '
        'upload limit for .$extension files.';
  }
  return null;
}

/// Validates the parsed tags for a Danbooru upload, or `null` when
/// they are acceptable.
String? validateDanbooruUploadTags(List<String> tags) {
  if (tags.length < danbooruUploadMinTags) {
    return 'Add at least $danbooruUploadMinTags tag.';
  }
  return null;
}

/// The created post of a successful Danbooru upload.
class DanbooruUploadResult {
  const DanbooruUploadResult({required this.postId, required this.url});

  /// The new post's id on the target site.
  final int postId;

  /// Direct link to the new post (e.g. `https://e621.net/posts/…`).
  final Uri url;
}

/// An upload failure, with a message safe to show to the user.
/// [duplicateUrl] links the original post when the site reports the
/// upload as a duplicate.
class DanbooruUploadException implements Exception {
  const DanbooruUploadException(this.message, {this.duplicateUrl});

  final String message;
  final Uri? duplicateUrl;

  @override
  String toString() => message;
}

/// The original post's URL from a Danbooru duplicate response, or
/// `null` when [body] is not a duplicate.
Uri? danbooruDuplicateUrl(dynamic body, String host) {
  if (body is Map &&
      body['reason'] == 'duplicate' &&
      body['location'] is String) {
    final String location = body['location'] as String;
    if (location.isNotEmpty) {
      final String base = normalizeHostUrl(host);
      return Uri.parse(
        location.startsWith('http') ? location : '$base$location',
      );
    }
  }
  return null;
}

/// Turns a Danbooru upload response body and status into a message
/// safe to show to the user, mirroring PostyBirb's `getApiError`:
/// the `reason`/`message` fields, with friendlier text for the
/// status codes the sites use.
String danbooruUploadErrorMessage(dynamic body, int? statusCode) {
  if (statusCode == 401) {
    return 'e621 rejected the API key. Update the account '
        'credentials and try again.';
  }
  if (statusCode == 403) {
    return 'This account is not allowed to upload to this site.';
  }
  if (statusCode == 422) {
    // e621 answers 422 for upload throttling (one upload per minute
    // for new uploaders, until the first post is approved) as well
    // as for validation failures; the body usually says which.
    if (body is Map) {
      final String? reason = _danbooruReason(body);
      if (reason != null && reason.isNotEmpty) return reason;
    }
    return 'The site refused the upload. New accounts can only '
        'upload one post per minute until their first post is '
        'approved — wait a minute and try again.';
  }
  if (statusCode == 429) {
    return 'The site is rate-limiting uploads. Wait a moment and '
        'try again.';
  }
  if (body is Map) {
    if (body['reason'] == 'duplicate') {
      return 'This file was already uploaded here.';
    }
    final String? reason = _danbooruReason(body);
    if (reason != null && reason.isNotEmpty) return reason;
  }
  if (body is String && body.trim().isNotEmpty) {
    return body.trim();
  }
  if (statusCode != null && statusCode >= 200 && statusCode < 300) {
    return 'The site did not return the created post ID.';
  }
  if (statusCode != null) {
    return 'Upload failed with HTTP $statusCode.';
  }
  return 'Upload failed.';
}

/// The human-readable reason from a Danbooru upload response body:
/// the `reason` or `message` field, or the joined `errors` list.
String? _danbooruReason(Map<dynamic, dynamic> body) {
  final dynamic reason = body['reason'];
  if (reason is String && reason.isNotEmpty) return reason;
  final dynamic message = body['message'];
  if (message is String && message.isNotEmpty) return message;
  final dynamic errors = body['errors'];
  if (errors is List && errors.isNotEmpty) {
    return errors.map((e) => e.toString()).join('; ');
  }
  if (errors is Map && errors.isNotEmpty) {
    final List<String> messages = [];
    for (final MapEntry<dynamic, dynamic> entry in errors.entries) {
      final dynamic value = entry.value;
      final List<dynamic> list = value is List ? value : <dynamic>[value];
      for (final dynamic item in list) {
        messages.add('${(entry.key as String).replaceAll('_', ' ')} $item');
      }
    }
    if (messages.isNotEmpty) return messages.join('; ');
  }
  return null;
}

/// Manual upload to FurAffinity (furaffinity.net).
///
/// The upload is a 3-step scraped web form, verified against
/// PostyBirb's FurAffinity implementation
/// (`fur-affinity.website.ts`, `onPostFileSubmission`): `GET
/// /submit/` for the form `key`, `POST /submit/upload`
/// (multipart: `key`, `submission_type`, `submission` file), then
/// `POST /submit/finalize` (urlencoded: `key`, `title`, `message`,
/// `keywords`, `rating`, `atype`, `species`, `gender`, `cat`,
/// `folder_ids`, `scrap`, `lock_comments`). Success is a redirect
/// whose URL contains `?upload-successful`. Auth is the `a` + `b`
/// website session cookies the account already stores, plus the
/// scraped form keys.
///
/// Limits (PostyBirb's model + metadata): one file, 10 MB max,
/// title up to 60 characters, keywords space-joined up to 500
/// characters total. The site flood-protects uploads ("Please wait
/// N seconds..."; PostyBirb enforces a 70 second minimum interval
/// between posts), and accounts with fewer than 11 gallery
/// submissions get a CAPTCHA answer instead of an upload form.
/// The description is sent as the `message` as plain text: FA's
/// field takes BBCode, and plain text is valid BBCode (the app
/// has no Markdown-to-BBCode converter).
///
/// Policy: same as the other uploads — only ever when the user
/// taps Upload on the upload page, one file at a time,
/// immediately. There is no scheduling, no queue and no
/// auto-posting anywhere in this feature.

/// The created submission of a successful FurAffinity upload.
class FurAffinityUploadResult {
  const FurAffinityUploadResult({
    required this.submissionId,
    required this.url,
  });

  /// The new submission's id on FurAffinity.
  final int submissionId;

  /// Direct link to the new submission
  /// (e.g. `https://furaffinity.net/view/…/`).
  final Uri url;
}

/// An upload failure, with a message safe to show to the user.
class FurAffinityUploadException implements Exception {
  const FurAffinityUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

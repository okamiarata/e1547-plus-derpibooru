import 'dart:convert';

import 'package:e1547/shared/shared.dart';

/// Manual upload to Bluesky (bsky.app) through the official AT
/// Protocol API, with the account's app-password session.
///
/// Two calls, both authenticated with the stored session JWTs
/// (the app password itself is never stored): `POST
/// com.atproto.repo.uploadBlob` with the raw image bytes, then
/// `POST com.atproto.repo.createRecord` for an
/// `app.bsky.feed.post` record embedding the blob
/// (`app.bsky.embed.images`), with hashtag/link facets, up to 8
/// record tags, and a self-label derived from the upload form's
/// rating picker.
///
/// Limits (the lexicon's): images only (JPG, PNG, WebP), the
/// image blob caps at 1,000,000 bytes, and the post text caps at
/// 300 graphemes. The app does not resize or recompress the file
/// — an oversized image is refused with a message saying so
/// instead of silently degrading the artwork.
///
/// Policy: same as the other uploads — only ever when the user
/// taps Upload on the upload page, one file at a time,
/// immediately. There is no scheduling, no queue and no
/// auto-posting anywhere in this feature.

/// File types Bluesky accepts as an image embed here. GIF is
/// deliberately absent: Bluesky plays GIFs through its video
/// pipeline, not the image embed, so a GIF is refused honestly
/// instead of posting as a still.
const Set<String> blueskyUploadAllowedExtensions = {
  'jpg',
  'jpeg',
  'png',
  'webp',
};

/// Largest image blob the `app.bsky.embed.images` lexicon accepts.
const int blueskyUploadMaxFileSizeBytes = 1000000;

/// Most graphemes (approximated by runes) in a Bluesky post text.
const int blueskyUploadMaxTextLength = 300;

/// Most tags a post record carries.
const int blueskyUploadMaxTags = 8;

/// MIME type for an upload file name, or `null` when Bluesky does
/// not accept the type here.
String? blueskyUploadMimeType(String fileName) =>
    switch (fileName.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };

/// Validates a picked file for a Bluesky upload, or `null` when
/// it is acceptable.
String? validateBlueskyUploadFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!blueskyUploadAllowedExtensions.contains(extension)) {
    return 'Bluesky does not accept .$extension files here. Use '
        'JPG, PNG or WebP.';
  }
  if (fileSize > blueskyUploadMaxFileSizeBytes) {
    return 'Bluesky image uploads cap at 1 MB and this file is '
        'larger. Export a smaller copy (the app does not resize '
        'or recompress your file) and try again.';
  }
  return null;
}

/// The self-label for the upload form's rating word, or `null`
/// for safe. The inverse of [blueskyRatingFromLabels], and just
/// as approximate: questionable maps to `nudity` and explicit to
/// `sexual`, the closest of Bluesky's label values.
String? blueskyUploadSelfLabel(String ratingWord) => switch (ratingWord) {
  'suggestive' => 'suggestive',
  'questionable' => 'nudity',
  'explicit' => 'sexual',
  _ => null,
};

/// Builds the Bluesky post text from the upload form: the
/// description, then source URLs (one per line), then hashtags
/// from [tags] (rating words already stripped by the caller).
/// Hashtags keep their underscores, which Bluesky accepts.
String blueskyUploadText({
  required String description,
  required List<String> tags,
  List<String> sources = const [],
}) {
  final List<String> parts = [
    if (description.trim().isNotEmpty) description.trim(),
    if (sources.isNotEmpty) sources.join('\n'),
    if (tags.isNotEmpty)
      tags.map((tag) => '#${tag.replaceAll(' ', '_')}').join(' '),
  ];
  return parts.join('\n\n');
}

/// Grapheme-cluster count (Bluesky's 300 cap is graphemes):
/// combining marks, variation selectors, skin tones and ZWJ
/// sequences count with their base; regional-indicator pairs
/// count as one flag.
int blueskyGraphemeCount(String text) {
  int count = 0;
  bool joinNext = false;
  int regional = 0;
  for (final int rune in text.runes) {
    final bool combining =
        (rune >= 0x300 && rune <= 0x36F) ||
        (rune >= 0x1AB0 && rune <= 0x1AFF) ||
        (rune >= 0x1DC0 && rune <= 0x1DFF) ||
        (rune >= 0x20D0 && rune <= 0x20FF) ||
        (rune >= 0xFE00 && rune <= 0xFE0F) ||
        (rune >= 0xFE20 && rune <= 0xFE2F) ||
        (rune >= 0x1F3FB && rune <= 0x1F3FF) ||
        rune == 0x200D;
    if (rune == 0x200D) {
      joinNext = true;
      continue;
    }
    if (combining || joinNext) {
      joinNext = false;
      continue;
    }
    if (rune >= 0x1F1E6 && rune <= 0x1F1FF) {
      regional++;
      if (regional % 2 == 1) count++;
      continue;
    }
    regional = 0;
    count++;
  }
  return count;
}

/// Validates the built post text, or `null` when it fits.
String? validateBlueskyUploadText(String text) {
  final int graphemes = blueskyGraphemeCount(text);
  if (graphemes > blueskyUploadMaxTextLength) {
    return 'The Bluesky post text (description, sources and '
        '#hashtags) is $graphemes graphemes; Bluesky caps '
        'posts at $blueskyUploadMaxTextLength graphemes. '
        'Shorten the description or drop some tags/sources '
        'for this target.';
  }
  return null;
}

/// §643 who can reply (threadgate).
enum BlueskyReplyWho {
  anyone('Anyone'),
  nobody('Nobody'),
  followers('Followers'),
  following('People you follow'),
  mentioned('Mentioned only'),
  lists('Lists');

  const BlueskyReplyWho(this.label);
  final String label;
}

/// §643 self-labels as Bluesky names them in Spanish UI:
/// Sugestivo / Desnudez / Solo adultos / Explícito.
enum BlueskySelfLabel {
  none('None', null),
  suggestive('Sugestivo', 'suggestive'),
  nudity('Desnudez', 'nudity'),
  adultsOnly('Solo adultos', 'porn'),
  explicit('Explícito', 'sexual');

  const BlueskySelfLabel(this.label, this.value);
  final String label;
  final String? value;

  static BlueskySelfLabel fromRatingWord(String ratingWord) =>
      switch (ratingWord) {
        'suggestive' => BlueskySelfLabel.suggestive,
        'questionable' => BlueskySelfLabel.nudity,
        'explicit' => BlueskySelfLabel.explicit,
        _ => BlueskySelfLabel.none,
      };
}

/// §643 Bluesky post options: language (Spanish default),
/// who can reply, allow quotes, self-label override and
/// per-image alt text (multi items carry their own).
class BlueskyPostOptions {
  const BlueskyPostOptions({
    this.language = 'es',
    this.replyWho = BlueskyReplyWho.anyone,
    this.replyListUri = '',
    this.allowQuotes = true,
    this.selfLabel,
  });

  final String language;
  final BlueskyReplyWho replyWho;
  final String replyListUri;
  final bool allowQuotes;

  /// Null = derive from the rating picker.
  final BlueskySelfLabel? selfLabel;

  BlueskyPostOptions copyWith({
    String? language,
    BlueskyReplyWho? replyWho,
    String? replyListUri,
    bool? allowQuotes,
    BlueskySelfLabel? selfLabel,
  }) => BlueskyPostOptions(
    language: language ?? this.language,
    replyWho: replyWho ?? this.replyWho,
    replyListUri: replyListUri ?? this.replyListUri,
    allowQuotes: allowQuotes ?? this.allowQuotes,
    selfLabel: selfLabel ?? this.selfLabel,
  );

  /// Threadgate `allow` rules, or null for anyone (no
  /// threadgate record needed).
  List<Map<String, dynamic>>? get threadgateAllow => switch (replyWho) {
    BlueskyReplyWho.anyone => null,
    BlueskyReplyWho.nobody => const [],
    BlueskyReplyWho.followers => [
      {r'$type': 'app.bsky.feed.threadgate#followerRule'},
    ],
    BlueskyReplyWho.following => [
      {r'$type': 'app.bsky.feed.threadgate#followingRule'},
    ],
    BlueskyReplyWho.mentioned => [
      {r'$type': 'app.bsky.feed.threadgate#mentionRule'},
    ],
    BlueskyReplyWho.lists => [
      {r'$type': 'app.bsky.feed.threadgate#listRule', 'list': replyListUri},
    ],
  };
}

/// Rich-text facets for the hashtags and links in [text], with
/// UTF-8 byte offsets as the lexicon requires. Without facets
/// the hashtags would render as plain text.
List<Map<String, dynamic>> blueskyUploadFacets(String text) {
  final List<Map<String, dynamic>> facets = [];
  void add(int start, int end, Map<String, dynamic> feature) {
    facets.add({
      'index': {
        'byteStart': utf8.encode(text.substring(0, start)).length,
        'byteEnd': utf8.encode(text.substring(0, end)).length,
      },
      'features': [feature],
    });
  }

  for (final RegExpMatch match in RegExp(
    r'#([\p{L}\p{N}_]+)',
    unicode: true,
  ).allMatches(text)) {
    add(match.start, match.end, {
      r'$type': 'app.bsky.richtext.facet#tag',
      'tag': match.group(1),
    });
  }
  for (final RegExpMatch match in RegExp(r'https?://[^\s]+').allMatches(text)) {
    // Trailing punctuation is sentence, not URL.
    String url = match.group(0)!;
    while (url.isNotEmpty && '.,;:!?)]'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    if (url.isEmpty) continue;
    add(match.start, match.start + url.length, {
      r'$type': 'app.bsky.richtext.facet#link',
      'uri': url,
    });
  }
  facets.sort(
    (a, b) => ((a['index'] as Map)['byteStart'] as int).compareTo(
      (b['index'] as Map)['byteStart'] as int,
    ),
  );
  return facets;
}

/// The created post of a successful Bluesky upload.
class BlueskyUploadResult {
  const BlueskyUploadResult({required this.uri, required this.url});

  /// The new post's AT URI.
  final String uri;

  /// Direct link to the new post
  /// (e.g. `https://bsky.app/profile/<handle>/post/<rkey>`).
  final Uri url;
}

/// An upload failure, with a message safe to show to the user.
class BlueskyUploadException implements Exception {
  const BlueskyUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One image of a Bluesky multi post (§642): bytes, name and
/// its own alt text (the per-item title in Submit).
typedef BlueskyUploadImage = ({
  List<int> bytes,
  String fileName,
  String altText,
});

/// Uploads one image to Bluesky as a new post, through [api]
/// (which must hold a session). [tags] are the form's tags with
/// rating words stripped; [ratingWord] is the form's rating
/// picker value, mapped to a self-label. Progress reports the
/// blob upload; the record creation that follows is quick.
Future<BlueskyUploadResult> uploadBlueskyPost({
  required BlueskyApiClient api,
  required List<int> bytes,
  required String fileName,
  required String text,
  required List<String> tags,
  required String ratingWord,
  String altText = '',
  BlueskyPostOptions options = const BlueskyPostOptions(),
  void Function(int sent, int total)? onSendProgress,
  CancelToken? cancelToken,
}) => uploadBlueskyMultiPost(
  api: api,
  images: [(bytes: bytes, fileName: fileName, altText: altText)],
  text: text,
  tags: tags,
  ratingWord: ratingWord,
  options: options,
  onSendProgress: onSendProgress,
  cancelToken: cancelToken,
);

/// §642: uploads several images as ONE Bluesky post
/// (`app.bsky.embed.images`, lexicon cap 4, order kept).
/// Each blob uploads in order; progress is overall bytes.
/// More than 4, or an empty set, refuses before any upload.
Future<BlueskyUploadResult> uploadBlueskyMultiPost({
  required BlueskyApiClient api,
  required List<BlueskyUploadImage> images,
  required String text,
  required List<String> tags,
  required String ratingWord,
  BlueskyPostOptions options = const BlueskyPostOptions(),
  void Function(int sent, int total)? onSendProgress,
  CancelToken? cancelToken,
}) async {
  final BlueskySession? session = api.store.session;
  if (session == null) {
    throw const BlueskyUploadException(
      'Uploading to Bluesky needs sign-in. Open this account, '
      'tap Edit, and sign in with an app password first.',
    );
  }
  if (images.isEmpty || images.length > 4) {
    throw BlueskyUploadException(
      'Bluesky takes 1 to 4 images in one post; this set has '
      '${images.length}.',
    );
  }
  for (final BlueskyUploadImage image in images) {
    final String? error = validateBlueskyUploadFile(
      fileName: image.fileName,
      fileSize: image.bytes.length,
    );
    if (error != null) {
      throw BlueskyUploadException('${image.fileName}: $error');
    }
  }
  try {
    final int totalBytes = images.fold(
      0,
      (sum, image) => sum + image.bytes.length,
    );
    int sentBytes = 0;
    final List<Map<String, dynamic>> embedImages = [];
    for (final BlueskyUploadImage image in images) {
      final Map<String, dynamic> blobAnswer = await api.postRaw(
        'com.atproto.repo.uploadBlob',
        bytes: image.bytes,
        contentType: blueskyUploadMimeType(image.fileName)!,
        onSendProgress: (int sent, int total) =>
            onSendProgress?.call(sentBytes + sent, totalBytes),
        cancelToken: cancelToken,
      );
      sentBytes += image.bytes.length;
      final Object? blob = blobAnswer['blob'];
      if (blob is! Map) {
        throw const BlueskyUploadException(
          'Bluesky did not return the uploaded image. Try again.',
        );
      }
      embedImages.add({'alt': image.altText, 'image': blob});
    }
    final String? label =
        options.selfLabel?.value ?? blueskyUploadSelfLabel(ratingWord);
    final List<Map<String, dynamic>> facets = blueskyUploadFacets(text);
    final Map<String, dynamic> answer = await api.post(
      'com.atproto.repo.createRecord',
      data: {
        'repo': session.did,
        'collection': 'app.bsky.feed.post',
        'record': {
          r'$type': 'app.bsky.feed.post',
          'text': text,
          'langs': [options.language],
          if (facets.isNotEmpty) 'facets': facets,
          if (tags.isNotEmpty) 'tags': tags.take(blueskyUploadMaxTags).toList(),
          if (label != null)
            'labels': {
              r'$type': 'com.atproto.label.defs#selfLabels',
              'values': [
                {'val': label},
              ],
            },
          'embed': {r'$type': 'app.bsky.embed.images', 'images': embedImages},
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        },
      },
      cancelToken: cancelToken,
    );
    final Object? uri = answer['uri'];
    if (uri is! String || uri.isEmpty) {
      throw const BlueskyUploadException(
        'Bluesky did not confirm the post. It may still have '
        'posted — check the account profile.',
      );
    }
    final String rkey = uri.split('/').last;
    // §643 reply/quote gates, same rkey as the post.
    final List<Map<String, dynamic>>? allow = options.threadgateAllow;
    if (allow != null) {
      await api.post(
        'com.atproto.repo.createRecord',
        data: {
          'repo': session.did,
          'collection': 'app.bsky.feed.threadgate',
          'rkey': rkey,
          'record': {
            r'$type': 'app.bsky.feed.threadgate',
            'post': uri,
            'allow': allow,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          },
        },
        cancelToken: cancelToken,
      );
    }
    if (!options.allowQuotes) {
      await api.post(
        'com.atproto.repo.createRecord',
        data: {
          'repo': session.did,
          'collection': 'app.bsky.feed.postgate',
          'rkey': rkey,
          'record': {
            r'$type': 'app.bsky.feed.postgate',
            'post': uri,
            'embeddingRules': [
              {r'$type': 'app.bsky.feed.postgate#disableRule'},
            ],
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          },
        },
        cancelToken: cancelToken,
      );
    }
    return BlueskyUploadResult(
      uri: uri,
      url: Uri.parse(blueskyPostUrl(session.handle, rkey)),
    );
  } on BlueskyException catch (e) {
    throw BlueskyUploadException(e.message);
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// §301: a downloaded feed article must read offline complete,
/// images included. The snapshot stored in the feed mark is the
/// full article HTML with its images inlined as data URIs, so
/// the reader never needs the network for them again.

/// Result of building an offline snapshot: the HTML to store
/// plus how many images could not be inlined (they keep their
/// remote URL and will only show online — reported, never
/// silent).
class OfflineFeedSnapshot {
  const OfflineFeedSnapshot({
    required this.html,
    required this.inlinedImages,
    required this.failedImages,
  });

  final String html;
  final int inlinedImages;
  final int failedImages;
}

/// Fetches one image's bytes + content type. Injectable for
/// tests; the default is [fetchOfflineImage].
typedef OfflineImageFetcher =
    Future<({Uint8List bytes, String? contentType})?> Function(Uri uri);

const int _maxImageBytes = 12 * 1024 * 1024;
const int _maxTotalBytes = 40 * 1024 * 1024;

/// Default image fetch for offline snapshots: plain GET with a
/// browser UA and the article as referer (some CDNs hotlink-
/// block without it). No cookies travel — the snapshot must not
/// become a session leak, and public article images do not
/// need one.
Future<({Uint8List bytes, String? contentType})?> fetchOfflineImage(
  Uri uri, {
  String? referer,
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  try {
    final Response<List<int>> response = await client.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Accept': 'image/*,*/*;q=0.8',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
          if (referer != null && referer.isNotEmpty) 'Referer': referer,
        },
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    final List<int>? data = response.data;
    if (data == null || data.isEmpty || data.length > _maxImageBytes) {
      return null;
    }
    return (
      bytes: Uint8List.fromList(data),
      contentType: response.headers.value(Headers.contentTypeHeader),
    );
  } on Object catch (_) {
    return null;
  } finally {
    if (dio == null) client.close();
  }
}

String _mimeFor(Uri uri, String? contentType, Uint8List bytes) {
  final String? type = contentType?.split(';').first.trim().toLowerCase();
  if (type != null && type.startsWith('image/')) return type;
  // Sniff the common formats; extension as the last resort.
  if (bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'image/jpeg';
  }
  if (bytes.length > 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length > 4 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'image/gif';
  }
  if (bytes.length > 12 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  final String path = uri.path.toLowerCase();
  if (path.endsWith('.png')) return 'image/png';
  if (path.endsWith('.gif')) return 'image/gif';
  if (path.endsWith('.webp')) return 'image/webp';
  if (path.endsWith('.avif')) return 'image/avif';
  if (path.endsWith('.svg')) return 'image/svg+xml';
  return 'image/jpeg';
}

final RegExp _imgTagPattern = RegExp(r'<img\b[^>]*>', caseSensitive: false);
final RegExp _srcPattern = RegExp(
  r'''\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  caseSensitive: false,
);
final RegExp _srcsetPattern = RegExp(
  r'''\s+srcset\s*=\s*(?:"[^"]*"|'[^']*')''',
  caseSensitive: false,
);

/// Inlines every remote `<img>` in [html] as a data URI.
/// Relative URLs resolve against [baseUrl] (the article link).
/// [coverUrl] is prepended when the body does not already carry
/// it, so a downloaded article keeps its cover offline too.
/// Images that fail (or bust the size caps) keep their remote
/// URL and count in [OfflineFeedSnapshot.failedImages].
Future<OfflineFeedSnapshot> buildOfflineFeedSnapshot(
  String html, {
  required String baseUrl,
  String? coverUrl,
  OfflineImageFetcher? fetcher,
}) async {
  final Uri? base = Uri.tryParse(baseUrl);
  String body = html;
  if (coverUrl != null &&
      coverUrl.isNotEmpty &&
      !body.contains(coverUrl) &&
      !coverUrl.startsWith('data:')) {
    body = '<p><img src="$coverUrl"></p>$body';
  }
  final OfflineImageFetcher fetch =
      fetcher ?? ((uri) => fetchOfflineImage(uri, referer: baseUrl));
  final Map<String, String?> cache = {};
  int inlined = 0;
  int failed = 0;
  int totalBytes = 0;

  Future<String?> dataUriFor(String rawSrc) async {
    final String src = rawSrc.trim();
    if (src.isEmpty || src.startsWith('data:')) return null;
    if (cache.containsKey(src)) return cache[src];
    Uri? uri = Uri.tryParse(src);
    if (uri != null && !uri.hasScheme && base != null) {
      uri = base.resolveUri(uri);
    }
    String? result;
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      final ({Uint8List bytes, String? contentType})? image = await fetch(uri);
      if (image != null &&
          image.bytes.isNotEmpty &&
          image.bytes.length <= _maxImageBytes &&
          totalBytes + image.bytes.length <= _maxTotalBytes) {
        totalBytes += image.bytes.length;
        result =
            'data:${_mimeFor(uri, image.contentType, image.bytes)};base64,'
            '${base64Encode(image.bytes)}';
      }
    }
    cache[src] = result;
    return result;
  }

  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final RegExpMatch tag in _imgTagPattern.allMatches(body)) {
    out.write(body.substring(cursor, tag.start));
    cursor = tag.end;
    String img = tag.group(0)!;
    final RegExpMatch? srcMatch = _srcPattern.firstMatch(img);
    final String? src = srcMatch?.group(1) ?? srcMatch?.group(2);
    if (src == null || src.trim().isEmpty || src.startsWith('data:')) {
      out.write(img);
      continue;
    }
    final String? dataUri = await dataUriFor(src);
    if (dataUri == null) {
      failed++;
      out.write(img);
      continue;
    }
    inlined++;
    img = img
        .replaceAll(_srcsetPattern, '')
        .replaceFirst(_srcPattern, 'src="$dataUri"');
    out.write(img);
  }
  out.write(body.substring(cursor));
  return OfflineFeedSnapshot(
    html: out.toString(),
    inlinedImages: inlined,
    failedImages: failed,
  );
}

/// Whether a stored snapshot is the incomplete shape §301
/// fixes: nothing, the title repeated, or a stub with no
/// images — the reader re-resolves and repairs it online
/// instead of presenting it as the downloaded article.
bool offlineSnapshotIsIncomplete(String? html, {String? title}) {
  if (html == null || html.trim().isEmpty) return true;
  final String plain = html
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final bool hasImage = _imgTagPattern.hasMatch(html);
  if (title != null &&
      title.trim().isNotEmpty &&
      plain == title.trim().replaceAll(RegExp(r'\s+'), ' ')) {
    return true;
  }
  return plain.length < 200 && !hasImage;
}

import 'package:dio/dio.dart';

/// Radio stream resolver: a station *page* URL (for example
/// an OnlineRadioBox player link like
/// `p.onlineradiobox.com/mx/bronies/player/?cs=mx.bronies`)
/// is not itself playable. This resolves it generically —
/// no station is hardcoded — by fetching the page and
/// extracting the real stream URL from audio/source tags,
/// player JSON config (`streamURL`, `stream_url`, …), or
/// PLS/M3U playlists. Direct stream URLs pass through.

const Set<String> _streamExtensions = {
  '.mp3',
  '.aac',
  '.ogg',
  '.oga',
  '.opus',
  '.m4a',
  '.m3u8',
};

bool radioUrlLooksLikeDirectStream(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final String path = uri.path.toLowerCase();
  if (_streamExtensions.any(path.endsWith)) return true;
  if (path.endsWith('/stream') ||
      path.endsWith('/live') ||
      path.endsWith('/radio') ||
      path.contains('/;stream') ||
      path.endsWith('/;')) {
    return true;
  }
  // Icecast/Shoutcast mount on a non-standard port.
  if (uri.hasPort && uri.port != 80 && uri.port != 443) return true;
  return false;
}

bool radioUrlLooksLikePlaylist(String url) {
  final String path = Uri.tryParse(url.trim())?.path.toLowerCase() ?? '';
  return path.endsWith('.pls') || path.endsWith('.m3u');
}

String _clean(String url) => url
    .replaceAll(r'\/', '/')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .trim();

bool _isStreamCandidate(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return false;
  }
  return radioUrlLooksLikeDirectStream(url) || radioUrlLooksLikePlaylist(url);
}

/// Stream candidates found in [html], best first.
List<String> extractRadioStreamUrls(String html, {required String baseUrl}) {
  final String text = _clean(html);
  final List<String> found = [];
  void add(String? raw) {
    if (raw == null) return;
    String url = _clean(raw);
    if (url.startsWith('//')) url = 'https:$url';
    final Uri? resolved = Uri.tryParse(baseUrl)?.resolve(url);
    if (resolved == null) return;
    url = resolved.toString();
    if (_isStreamCandidate(url) && !found.contains(url)) found.add(url);
  }

  // <audio src>, <source src>, data-stream(-url) attributes.
  for (final RegExp pattern in [
    RegExp(r'''<(?:audio|source)[^>]+src=["']([^"']+)["']'''),
    RegExp(r'''data-stream(?:-url)?=["']([^"']+)["']'''),
    RegExp(
      r'''"(?:streamURL|stream_url|streamUrl|stream|file|src|url)"\s*:\s*"([^"]+)"''',
    ),
    RegExp(
      r"""'(?:streamURL|stream_url|streamUrl|stream|file|src)'\s*:\s*'([^']+)'""",
    ),
  ]) {
    for (final RegExpMatch match in pattern.allMatches(text)) {
      add(match.group(1));
    }
  }
  // Any absolute URL that already looks like a stream.
  for (final RegExpMatch match in RegExp(
    r'''https?://[^\s"'<>\\]+''',
  ).allMatches(text)) {
    add(match.group(0));
  }
  // Direct streams before playlists; an external stream
  // host beats a same-host fallback path.
  final String baseHost = Uri.tryParse(baseUrl)?.host ?? '';
  int score(String url) =>
      (radioUrlLooksLikePlaylist(url) ? 2 : 0) +
      (Uri.tryParse(url)?.host == baseHost ? 1 : 0);
  found.sort((a, b) => score(a).compareTo(score(b)));
  return found;
}

/// First stream URL inside a PLS/M3U playlist body.
List<String> parseRadioPlaylistUrls(String body) {
  final List<String> urls = [];
  for (final String line in body.split(RegExp(r'\r?\n'))) {
    final String trimmed = line.trim();
    final RegExpMatch? pls = RegExp(
      r'^File\d+\s*=\s*(\S+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final String? candidate =
        pls?.group(1) ??
        (trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : null);
    if (candidate != null && !urls.contains(candidate)) {
      urls.add(candidate);
    }
  }
  return urls;
}

/// Resolves [url] to a playable stream URL, or null when a
/// page yields no stream. Direct streams return unchanged.
Future<String?> resolveRadioStreamUrl(String url, {Dio? dio}) async {
  final String trimmed = url.trim();
  if (radioUrlLooksLikeDirectStream(trimmed)) return trimmed;
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 12),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
          },
        ),
      );
  try {
    final Response<String> response = await client.get<String>(
      trimmed,
      options: Options(responseType: ResponseType.plain),
    );
    final String body = response.data ?? '';
    final String contentType =
        response.headers.value(Headers.contentTypeHeader) ?? '';
    if (contentType.startsWith('audio/')) return trimmed;
    if (radioUrlLooksLikePlaylist(trimmed) ||
        contentType.contains('mpegurl') ||
        contentType.contains('scpls')) {
      final List<String> urls = parseRadioPlaylistUrls(body);
      return urls.isEmpty ? null : urls.first;
    }
    final List<String> candidates = extractRadioStreamUrls(
      body,
      baseUrl: trimmed,
    );
    for (final String candidate in candidates) {
      if (radioUrlLooksLikePlaylist(candidate)) {
        final String? inner = await resolveRadioStreamUrl(
          candidate,
          dio: client,
        );
        if (inner != null) return inner;
      } else {
        return candidate;
      }
    }
    return null;
  } on Object {
    return null;
  }
}

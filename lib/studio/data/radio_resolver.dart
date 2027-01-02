import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'listen_moe.dart';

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
  // §1442 (Okami 2027-01-02 01:55 CST Listen Moe Jpop
  // tampoco reproduce): the official LISTEN.moe mounts
  // (§693) are known direct streams — /stream (Opus) and
  // /fallback (MP3), J-Pop and K-Pop alike. /fallback
  // matched no shape below, so the resolver probed it as
  // a station page and waited on the endless audio/mpeg
  // body (verified live) before playback could start,
  // and the tap appeared dead while the previous station
  // kept playing. Known channel mounts pass through
  // untouched; the generic audio-header probe (§1441)
  // still covers extensionless mounts of other stations.
  if (listenMoeChannelForUrl(url) != null) return true;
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

bool _isStreamCandidate(String url, {bool explicit = false}) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return false;
  }
  final String path = uri.path.toLowerCase();
  // §426: an explicit player assignment (OnlineRadioBox
  // `StreamURL='…'`) is trusted even when the mount has no
  // extension/port shape we recognise — but never a page,
  // script, style or image the assignment might point at.
  if (explicit) {
    return !path.endsWith('/player') &&
        !path.endsWith('/player/') &&
        !RegExp(
          r'\.(?:html?|php|js|css|png|jpe?g|gif|webp|svg)$',
        ).hasMatch(path);
  }
  return radioUrlLooksLikeDirectStream(url) || radioUrlLooksLikePlaylist(url);
}

/// Stream candidates found in [html], best first.
List<String> extractRadioStreamUrls(String html, {required String baseUrl}) {
  final String text = _clean(html);
  final List<String> found = [];
  final Set<String> explicit = {};
  void add(String? raw, {bool trusted = false}) {
    if (raw == null) return;
    String url = _clean(raw);
    if (url.startsWith('//')) url = 'https:$url';
    final Uri? resolved = Uri.tryParse(baseUrl)?.resolve(url);
    if (resolved == null) return;
    url = resolved.toString();
    if (_isStreamCandidate(url, explicit: trusted)) {
      if (trusted) explicit.add(url);
      if (!found.contains(url)) found.add(url);
    }
  }

  // Explicit player config first: JSON keys AND plain JS
  // assignments. §426: OnlineRadioBox ships
  // `StreamURL='https://…';` — assignment, capitalised, no
  // colon — which the JSON-only patterns missed, so the
  // saved station kept the player page and never played.
  for (final RegExp pattern in [
    RegExp(
      r'''(?:streamURL|stream_url|streamUrl|streamurl)\s*[:=]\s*["']([^"']+)["']''',
      caseSensitive: false,
    ),
    RegExp(r'''"(?:stream|file|src)"\s*:\s*"([^"]+)"''', caseSensitive: false),
    RegExp(r"""'(?:stream|file|src)'\s*:\s*'([^']+)'""", caseSensitive: false),
    RegExp(r'''<(?:audio|source)[^>]+src=["']([^"']+)["']'''),
    RegExp(r'''data-stream(?:-url)?=["']([^"']+)["']'''),
  ]) {
    for (final RegExpMatch match in pattern.allMatches(text)) {
      add(match.group(1), trusted: true);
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
      (explicit.contains(url) ? 0 : 4) +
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

/// §426: player sub-page → station page fallback
/// (`/mx/bronies/player/?cs=…` → `/mx/bronies/`), tried
/// when the player page itself yields no stream.
String? radioStationPageFallbackUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final List<String> segments = [
    for (final String s in uri.pathSegments)
      if (s.isNotEmpty) s,
  ];
  if (segments.length < 2 || segments.last != 'player') return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: '/${segments.take(segments.length - 1).join('/')}/',
  ).toString();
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
    final String? resolved = await _resolveRadioPage(trimmed, client);
    if (resolved != null) return resolved;
    final String? fallback = radioStationPageFallbackUrl(trimmed);
    if (fallback != null) return await _resolveRadioPage(fallback, client);
    return null;
  } on Object {
    return null;
  }
}

Future<String?> _resolveRadioPage(String trimmed, Dio client) async {
  try {
    // §1441 (Okami 2027-01-02 01:52 CST Furry Pirate
    // Radio no reproduce): an extensionless Icecast mount
    // on 443 (…/furry_pirate_radio, laut.fm mounts) does
    // not look like a direct stream, so this probe used
    // to GET it as plain text — downloading the endless
    // audio body before playback could start, and the
    // tap appeared dead while the previous station kept
    // playing. Probe as a stream instead: an audio
    // content type verdicts from the headers alone and
    // the body is never consumed; a page/playlist body
    // is read bounded.
    final Response<ResponseBody> response = await client.get<ResponseBody>(
      trimmed,
      options: Options(responseType: ResponseType.stream),
    );
    final String contentType =
        response.headers.value(Headers.contentTypeHeader) ?? '';
    final ResponseBody? responseBody = response.data;
    if (contentType.startsWith('audio/') &&
        !radioUrlLooksLikePlaylist(trimmed) &&
        !contentType.contains('mpegurl') &&
        !contentType.contains('scpls')) {
      await responseBody?.stream.listen((_) {}).cancel();
      return trimmed;
    }
    final String body = await _boundedBodyText(responseBody);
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

/// §1441: page/playlist bodies are read with a hard cap
/// so a mislabelled endless stream can never hang the
/// resolver (or grow memory) before playback.
Future<String> _boundedBodyText(ResponseBody? body) async {
  if (body == null) return '';
  const int cap = 512 * 1024;
  final List<int> bytes = [];
  final Completer<void> done = Completer<void>();
  late final StreamSubscription<List<int>> subscription;
  subscription = body.stream.listen(
    (List<int> chunk) {
      bytes.addAll(chunk);
      if (bytes.length >= cap && !done.isCompleted) {
        subscription.cancel();
        done.complete();
      }
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    cancelOnError: true,
  );
  await done.future.timeout(
    const Duration(seconds: 12),
    onTimeout: () => subscription.cancel(),
  );
  return utf8.decode(
    bytes.length > cap ? bytes.sublist(0, cap) : bytes,
    allowMalformed: true,
  );
}

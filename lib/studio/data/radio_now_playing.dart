import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';

/// §1432 (Okami 2027-01-01 18:32 CST): «las radios
/// deben incluir info de la cancion que esta sonando, si
/// tiene portada o video usalo y si no pon el icono de
/// la fuente». ICY StreamTitle (§436) and the LISTEN.moe
/// gateway (§693) already fed some stations; the rest
/// only had the bare station name and a generic radio
/// glyph. This is the shared rich-metadata leg for every
/// other radio shape in the presets (and hand-added
/// stations of the same shapes):
///
/// - AzuraCast (`/listen/<station>/…` mounts:
///   PonyvilleFM Two, Luna Radio, Mew Wave, Furry
///   Refuge): `GET <origin>/api/nowplaying/<station>`
///   carries song title/artist/album and the song art.
/// - laut.fm (`<slug>.stream.laut.fm/<slug>`: Senderjf,
///   Furry Radio, Furries United Germany): the public
///   `api.laut.fm/station/<slug>/current_song` carries
///   title, artist and the artist image.
/// - Icecast mounts (Brony Radio Germany, Celestia,
///   Everhoof, Radio Brony, Fluff, Furry Pirate, KEXP,
///   Nightride…): `<origin>/status-json.xsl`, matched
///   to the mount actually playing.
/// - Shoutcast mounts (`/;stream.mp3`: PowerPonies):
///   `<origin>/stats?sid=1&json=1`, then `/7.html`.
///
/// ICY stays the backstop: a rich song wins once it
/// lands (same rule as §693) so bar/detail/cover never
/// flap, and a station with no public metadata keeps
/// its ICY title plus the source icon as cover
/// ([radioSourceIconUrl]) instead of a generic glyph.
/// Failures are silent here — never a playback error,
/// never a faked song. No URLs or values in the log.
class RadioNowPlayingInfo {
  const RadioNowPlayingInfo({
    required this.display,
    this.coverUrl = '',
    this.videoUrl = '',
    this.source = '',
  });

  /// `Artist - Song` (or the bare title), the same shape
  /// the ICY path feeds every surface.
  final String display;

  /// Song/album/artist art the station publishes, or ''.
  final String coverUrl;

  /// A video the station publishes for the song (some
  /// AzuraCast/Shoutcast payloads name one), or ''.
  /// The stream's own video track, when it has one, is
  /// painted by the player surfaces directly.
  final String videoUrl;

  /// Which leg answered: azuracast/laut/icecast/shoutcast.
  final String source;
}

/// §1432: the source icon used as cover when the song
/// has no art: the station host's own favicon, never
/// the generic radio glyph. Empty for non-http URLs.
String radioSourceIconUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return '';
  }
  return '${uri.origin}/favicon.ico';
}

String _text(Object? value) => '${value ?? ''}'.trim();

String _display(String artist, String title) =>
    artist.isEmpty ? title : '$artist - $title';

String _httpUrl(Object? value) {
  final String url = _text(value);
  return url.startsWith('http://') || url.startsWith('https://') ? url : '';
}

/// One metadata endpoint candidate for a stream URL.
class RadioMetadataEndpoint {
  const RadioMetadataEndpoint(this.kind, this.url);
  final String kind;
  final String url;
}

/// §1432: metadata endpoints to try for [streamUrl],
/// best first, derived from the mount shape alone — no
/// station is hardcoded, so a hand-added station of a
/// known shape gets its song info too.
List<RadioMetadataEndpoint> radioMetadataEndpoints(String streamUrl) {
  final Uri? uri = Uri.tryParse(streamUrl.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return const [];
  }
  final List<RadioMetadataEndpoint> endpoints = [];
  final List<String> segments = [
    for (final String s in uri.pathSegments)
      if (s.isNotEmpty) s,
  ];
  // AzuraCast mount: /listen/<station>/radio.mp3|opus|…
  if (segments.length >= 2 && segments.first == 'listen') {
    endpoints.add(
      RadioMetadataEndpoint(
        'azuracast',
        '${uri.origin}/api/nowplaying/${segments[1]}',
      ),
    );
  }
  // laut.fm mount: <slug>.stream.laut.fm/<slug>
  if (uri.host.endsWith('.stream.laut.fm')) {
    final String slug = uri.host.split('.').first;
    if (slug.isNotEmpty) {
      endpoints.add(
        RadioMetadataEndpoint(
          'laut',
          'https://api.laut.fm/station/$slug/current_song',
        ),
      );
    }
  }
  // Shoutcast mount (/;stream.mp3) before Icecast JSON:
  // a Shoutcast server answers stats, not status-json.
  if (uri.path.contains('/;')) {
    endpoints.add(
      RadioMetadataEndpoint('shoutcast', '${uri.origin}/stats?sid=1&json=1'),
    );
    endpoints.add(RadioMetadataEndpoint('shoutcast7', '${uri.origin}/7.html'));
  }
  // §1439: Zeno mount (stream.zeno.fm/<mount>): the
  // public metadata-subscribe SSE names the song;
  // without it Radio Equestria kept only the station
  // name. Cover stays the source icon (§1432).
  if (RegExp(r'^(stream(-\d+)?|link)\.zeno\.fm$').hasMatch(uri.host) &&
      segments.isNotEmpty) {
    endpoints.add(
      RadioMetadataEndpoint(
        'zeno',
        'https://api.zeno.fm/mounts/metadata/subscribe/${segments.first}',
      ),
    );
    return endpoints;
  }
  // Icecast status for every other mount shape. A page
  // URL (Zeno station page before its mount resolves)
  // is skipped: its origin is the directory, not the
  // station server.
  if (uri.host != 'zeno.fm' && uri.host != 'listen.moe') {
    endpoints.add(
      RadioMetadataEndpoint('icecast', '${uri.origin}/status-json.xsl'),
    );
    if (!uri.path.contains('/;')) {
      endpoints.add(
        RadioMetadataEndpoint('shoutcast', '${uri.origin}/stats?sid=1&json=1'),
      );
    }
  }
  return endpoints;
}

/// AzuraCast `/api/nowplaying/<station>` payload.
RadioNowPlayingInfo? parseAzuraCastNowPlaying(Object? raw) {
  final Object? decoded = _decode(raw);
  final Map? root = decoded is List && decoded.isNotEmpty
      ? (decoded.first is Map ? decoded.first as Map : null)
      : (decoded is Map ? decoded : null);
  if (root == null) return null;
  final Object? now = root['now_playing'];
  final Object? song = now is Map ? now['song'] : null;
  if (song is! Map) return null;
  final String title = _text(song['title']);
  if (title.isEmpty) return null;
  return RadioNowPlayingInfo(
    display: _display(_text(song['artist']), title),
    coverUrl: _httpUrl(song['art']),
    source: 'azuracast',
  );
}

/// laut.fm `current_song` payload.
RadioNowPlayingInfo? parseLautNowPlaying(Object? raw) {
  final Object? decoded = _decode(raw);
  if (decoded is! Map) return null;
  final String title = _text(decoded['title']);
  if (title.isEmpty) return null;
  final Object? artist = decoded['artist'];
  return RadioNowPlayingInfo(
    display: _display(
      artist is Map ? _text(artist['name']) : _text(artist),
      title,
    ),
    coverUrl: artist is Map ? _httpUrl(artist['image']) : '',
    source: 'laut',
  );
}

/// Icecast `status-json.xsl`: pick the source whose
/// listen URL ends with the mount actually playing;
/// a single source is taken as-is.
RadioNowPlayingInfo? parseIcecastNowPlaying(
  Object? raw, {
  required String streamUrl,
}) {
  final Object? decoded = _decode(raw);
  if (decoded is! Map) return null;
  final Object? stats = decoded['icestats'];
  if (stats is! Map) return null;
  final Object? source = stats['source'];
  final List<Map> sources = [
    if (source is Map) source,
    if (source is List)
      for (final Object? entry in source)
        if (entry is Map) entry,
  ];
  if (sources.isEmpty) return null;
  final String mount = Uri.tryParse(streamUrl)?.path ?? '';
  Map chosen = sources.first;
  for (final Map candidate in sources) {
    final String listen = _text(candidate['listenurl']);
    if (mount.isNotEmpty && listen.endsWith(mount)) {
      chosen = candidate;
      break;
    }
  }
  final String title = _text(chosen['title']);
  if (title.isEmpty) return null;
  final String artist = _text(chosen['artist']);
  // Icecast often packs `Artist - Song` into title
  // already; only prepend a separate artist once.
  final String display = artist.isEmpty || title.startsWith('$artist -')
      ? title
      : _display(artist, title);
  return RadioNowPlayingInfo(display: display, source: 'icecast');
}

/// Shoutcast `stats?sid=1&json=1` payload.
RadioNowPlayingInfo? parseShoutcastNowPlaying(Object? raw) {
  final Object? decoded = _decode(raw);
  if (decoded is! Map) return null;
  final String title = _text(decoded['songtitle']);
  if (title.isEmpty) return null;
  return RadioNowPlayingInfo(display: title, source: 'shoutcast');
}

/// Shoutcast `/7.html`: comma fields, the song title is
/// everything after the sixth comma.
RadioNowPlayingInfo? parseShoutcast7NowPlaying(String body) {
  final String text = body.replaceAll(RegExp(r'<[^>]+>'), '').trim();
  final List<String> parts = text.split(',');
  if (parts.length < 7) return null;
  final String title = parts.sublist(6).join(',').trim();
  if (title.isEmpty) return null;
  return RadioNowPlayingInfo(display: title, source: 'shoutcast');
}

/// Zeno metadata-subscribe SSE: `data: {"streamTitle":
/// "Artist - Song"}` (title/artist fields also seen).
RadioNowPlayingInfo? parseZenoNowPlaying(Object? raw) {
  final String body = '${raw ?? ''}';
  for (final String line in body.split('\n')) {
    final String text = line.trim().startsWith('data:')
        ? line.trim().substring(5).trim()
        : line.trim();
    final Object? decoded = _decode(text);
    if (decoded is! Map) continue;
    final String title = _text(
      decoded['streamTitle'] ?? decoded['title'] ?? decoded['song'],
    );
    if (title.isEmpty) continue;
    final String artist = _text(decoded['artist']);
    return RadioNowPlayingInfo(
      display: artist.isEmpty || title.startsWith('$artist -')
          ? title
          : _display(artist, title),
      source: 'zeno',
    );
  }
  return null;
}

Object? _decode(Object? raw) {
  if (raw is String) {
    try {
      return jsonDecode(raw);
    } on Object {
      return null;
    }
  }
  return raw;
}

RadioNowPlayingInfo? _parseEndpoint(
  RadioMetadataEndpoint endpoint,
  Object? body,
  String streamUrl,
) => switch (endpoint.kind) {
  'azuracast' => parseAzuraCastNowPlaying(body),
  'laut' => parseLautNowPlaying(body),
  'icecast' => parseIcecastNowPlaying(body, streamUrl: streamUrl),
  'shoutcast' => parseShoutcastNowPlaying(body),
  'shoutcast7' => parseShoutcast7NowPlaying('${body ?? ''}'),
  'zeno' => parseZenoNowPlaying(body),
  _ => null,
};

/// §1432: live rich now-playing for a radio stream:
/// polls the derived metadata endpoints (first one that
/// answers a song sticks), emitting on change until the
/// listener cancels. Empty stream when the mount shape
/// has no public metadata leg — ICY + source icon stay
/// the honest fallback there. [fetch] is the test seam.
Stream<RadioNowPlayingInfo> radioNowPlayingStream(
  String streamUrl, {
  Future<Object?> Function(String url)? fetch,
  Duration pollInterval = const Duration(seconds: 15),
}) {
  final List<RadioMetadataEndpoint> endpoints = radioMetadataEndpoints(
    streamUrl,
  );
  if (endpoints.isEmpty) return const Stream.empty();
  final Future<Object?> Function(String) load =
      fetch ??
      (String url) async {
        final Response<String> response = await Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
            responseType: ResponseType.plain,
            headers: const {'Accept': 'application/json, text/plain, */*'},
          ),
        ).get<String>(url);
        return response.data;
      };
  late StreamController<RadioNowPlayingInfo> controller;
  Timer? timer;
  bool closed = false;
  bool polling = false;
  RadioMetadataEndpoint? sticky;
  String lastDisplay = '';
  String lastCover = '';

  Future<void> poll() async {
    if (closed || polling) return;
    polling = true;
    try {
      final List<RadioMetadataEndpoint> tries = sticky == null
          ? endpoints
          : [sticky!];
      for (final RadioMetadataEndpoint endpoint in tries) {
        if (closed) return;
        try {
          final Object? body = await load(endpoint.url);
          final RadioNowPlayingInfo? info = _parseEndpoint(
            endpoint,
            body,
            streamUrl,
          );
          if (info == null) continue;
          if (sticky == null) {
            sticky = endpoint;
            Logger('RadioNowPlaying').info(
              'RadioNowPlaying leg outcome=ok source=${info.source} '
              'cover=${info.coverUrl.isNotEmpty}',
            );
          }
          if (info.display != lastDisplay || info.coverUrl != lastCover) {
            lastDisplay = info.display;
            lastCover = info.coverUrl;
            if (!controller.isClosed) controller.add(info);
          }
          return;
        } on Object {
          // This leg did not answer; try the next shape.
          continue;
        }
      }
    } finally {
      polling = false;
    }
  }

  controller = StreamController<RadioNowPlayingInfo>(
    onListen: () {
      unawaited(poll());
      timer = Timer.periodic(pollInterval, (_) => unawaited(poll()));
    },
    onCancel: () {
      closed = true;
      timer?.cancel();
    },
  );
  return controller.stream;
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// §693 (Okami 2026-12-18): LISTEN.moe radio.
/// Official docs (LISTEN-moe/documentation): the REST API
/// needs an account token for account features, but the
/// streams and the now-playing WebSocket are public —
/// guest, no API key to ask for. J-Pop and K-Pop are
/// separate stations, each with its own gateway:
///   J-Pop  stream https://listen.moe/stream (Opus),
///          fallback https://listen.moe/fallback (MP3),
///          gateway wss://listen.moe/gateway_v2
///   K-Pop  same under /kpop/
/// The presets use the MP3 fallback (the official stream
/// for players that cannot take Opus; it also carries
/// ICY titles as a backstop), while the WebSocket feeds
/// the rich now-playing (title, artists, album cover).
class ListenMoeChannel {
  const ListenMoeChannel({
    required this.id,
    required this.name,
    required this.streamUrl,
    required this.fallbackUrl,
    required this.gatewayUrl,
  });

  final String id;
  final String name;
  final String streamUrl;
  final String fallbackUrl;
  final String gatewayUrl;
}

const ListenMoeChannel listenMoeJpop = ListenMoeChannel(
  id: 'jpop',
  name: 'LISTEN.moe J-Pop',
  streamUrl: 'https://listen.moe/stream',
  fallbackUrl: 'https://listen.moe/fallback',
  gatewayUrl: 'wss://listen.moe/gateway_v2',
);

const ListenMoeChannel listenMoeKpop = ListenMoeChannel(
  id: 'kpop',
  name: 'LISTEN.moe K-Pop',
  streamUrl: 'https://listen.moe/kpop/stream',
  fallbackUrl: 'https://listen.moe/kpop/fallback',
  gatewayUrl: 'wss://listen.moe/kpop/gateway_v2',
);

const List<ListenMoeChannel> listenMoeChannels = [listenMoeJpop, listenMoeKpop];

/// The LISTEN.moe channel a playable URL belongs to, or
/// null for every other station. Both the Opus stream
/// and the MP3 fallback map to their channel, so a
/// station Okami added by hand gets metadata too.
ListenMoeChannel? listenMoeChannelForUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host != 'listen.moe') return null;
  final String path = uri.path.replaceAll(RegExp(r'/+$'), '');
  return switch (path) {
    '/stream' || '/fallback' => listenMoeJpop,
    '/kpop/stream' || '/kpop/fallback' => listenMoeKpop,
    _ => null,
  };
}

class ListenMoeNowPlaying {
  const ListenMoeNowPlaying({
    required this.title,
    this.artists = const [],
    this.album = '',
    this.coverUrl = '',
  });

  final String title;
  final List<String> artists;
  final String album;

  /// Album cover on the LISTEN.moe CDN, or empty.
  final String coverUrl;

  /// Same `Artist - Song` shape the ICY path feeds the
  /// bar/detail, so every surface reads it identically.
  String get display =>
      artists.isEmpty ? title : '${artists.join(', ')} - $title';
}

String _listenName(Object? entry) {
  if (entry is! Map) return '';
  final String romaji = '${entry['nameRomaji'] ?? ''}'.trim();
  if (romaji.isNotEmpty) return romaji;
  return '${entry['name'] ?? ''}'.trim();
}

/// Parse one gateway message. `op: 0` carries the
/// heartbeat interval the client must ping at (`op: 9`);
/// `op: 1` carries the song now playing. Anything else
/// (events, malformed frames) yields neither — never a
/// faked song.
({int? heartbeatMs, ListenMoeNowPlaying? song}) parseListenMoeMessage(
  Object? raw,
) {
  Object? decoded = raw;
  if (raw is String) {
    try {
      decoded = jsonDecode(raw);
    } on Object {
      return (heartbeatMs: null, song: null);
    }
  }
  if (decoded is! Map) return (heartbeatMs: null, song: null);
  final Object? op = decoded['op'];
  final Object? data = decoded['d'];
  if (op == 0 && data is Map) {
    final Object? heartbeat = data['heartbeat'];
    return (
      heartbeatMs: heartbeat is num ? heartbeat.toInt() : null,
      song: null,
    );
  }
  if (op != 1 || data is! Map) {
    return (heartbeatMs: null, song: null);
  }
  final Object? song = data['song'];
  if (song is! Map) return (heartbeatMs: null, song: null);
  final String title = '${song['title'] ?? ''}'.trim();
  if (title.isEmpty) return (heartbeatMs: null, song: null);
  final List<String> artists = [
    if (song['artists'] is List)
      for (final Object? artist in song['artists'] as List)
        if (_listenName(artist).isNotEmpty) _listenName(artist),
  ];
  String album = '';
  String coverUrl = '';
  if (song['albums'] is List && (song['albums'] as List).isNotEmpty) {
    final Object? first = (song['albums'] as List).first;
    album = _listenName(first);
    if (first is Map) {
      final String image = '${first['image'] ?? ''}'.trim();
      if (image.startsWith('http')) {
        coverUrl = image;
      } else if (image.isNotEmpty) {
        coverUrl = 'https://cdn.listen.moe/covers/$image';
      }
    }
  }
  return (
    heartbeatMs: null,
    song: ListenMoeNowPlaying(
      title: title,
      artists: artists,
      album: album,
      coverUrl: coverUrl,
    ),
  );
}

/// Live now-playing for a LISTEN.moe stream URL: connects
/// to the channel gateway, pings `op: 9` at the interval
/// the server asks for, emits each song, and reconnects
/// after a drop until the listener cancels. Empty stream
/// for non-LISTEN.moe URLs. Failures stay silent here —
/// the station keeps sounding and the ICY title (MP3
/// fallback) remains the backstop in the bar.
Stream<ListenMoeNowPlaying> listenMoeNowPlayingStream(
  String streamUrl, {
  Future<WebSocket> Function(Uri uri)? connect,
  Duration reconnectDelay = const Duration(seconds: 5),
}) {
  final ListenMoeChannel? channel = listenMoeChannelForUrl(streamUrl);
  if (channel == null) return const Stream.empty();
  final Future<WebSocket> Function(Uri) open =
      connect ?? ((Uri uri) => WebSocket.connect(uri.toString()));
  late StreamController<ListenMoeNowPlaying> controller;
  WebSocket? socket;
  Timer? heartbeat;
  bool closed = false;

  Future<void> run() async {
    while (!closed) {
      try {
        socket = await open(Uri.parse(channel.gatewayUrl));
        await for (final Object? message in socket!) {
          if (closed) break;
          final parsed = parseListenMoeMessage(message);
          if (parsed.heartbeatMs != null) {
            heartbeat?.cancel();
            final int ms = parsed.heartbeatMs!.clamp(1000, 120000);
            heartbeat = Timer.periodic(Duration(milliseconds: ms), (_) {
              try {
                socket?.add(jsonEncode({'op': 9}));
              } on Object {
                // The socket loop below notices the drop
                // and reconnects; a failed ping is not a
                // playback error.
              }
            });
          }
          final ListenMoeNowPlaying? song = parsed.song;
          if (song != null && !controller.isClosed) {
            controller.add(song);
          }
        }
      } on Object {
        // Gateway unreachable: retry quietly below.
      }
      heartbeat?.cancel();
      heartbeat = null;
      socket = null;
      if (!closed) {
        await Future<void>.delayed(reconnectDelay);
      }
    }
  }

  controller = StreamController<ListenMoeNowPlaying>(
    onListen: () => unawaited(run()),
    onCancel: () async {
      closed = true;
      heartbeat?.cancel();
      await socket?.close();
    },
  );
  return controller.stream;
}

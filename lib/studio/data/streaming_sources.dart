import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/playlist.dart';

/// §370 Streaming sources: own servers (Jellyfin, Nextcloud/
/// WebDAV, FTP), external official embed/API services
/// (Picarto, YouTube, Bilibili, Twitch, Vimeo, SoundCloud,
/// Bandcamp), adult alternatives (Iwara and Custom/Dev
/// sources), and Gallery audio/video accounts reused from
/// their existing sessions. No DRM/paywall/login bypass:
/// official embeds/pages and the user's own credentials
/// only. Secrets stay in the local database and are stripped
/// from every backup/export snapshot.
enum StreamingSourceKind {
  jellyfin,
  nextcloud,
  webdav,
  ftp,
  picarto,
  youtube,
  bilibili,
  twitch,
  vimeo,
  soundcloud,
  bandcamp,
  podcastRss,
  spotifyPodcast,
  iwara,
  custom,
  dev,
}

/// §429: Multimedia source categories, presented with
/// the same section headings + accent label under the
/// name as Gallery sources. The category says what kind
/// of source it is, not where it came from.
enum MultimediaSourceCategory {
  music('Music', 'Music source'),
  radio('Radio', 'Radio source'),
  podcast('Podcasts', 'Podcast source'),
  video('Video', 'Video source'),
  streaming('Streaming', 'Streaming source');

  const MultimediaSourceCategory(this.label, this.sourceLabel);

  final String label;
  final String sourceLabel;
}

class StreamingPreset {
  const StreamingPreset({
    required this.kind,
    required this.name,
    required this.group,
    required this.category,
    required this.note,
    this.nsfw = false,
    this.authOptions = const ['none'],
  });

  final StreamingSourceKind kind;
  final String name;
  final String group;
  final MultimediaSourceCategory category;
  final String note;
  final bool nsfw;
  final List<String> authOptions;
}

const List<StreamingPreset> streamingPresets = [
  StreamingPreset(
    kind: StreamingSourceKind.jellyfin,
    category: MultimediaSourceCategory.streaming,
    name: 'Jellyfin',
    group: 'My servers',
    note: 'Official Jellyfin API. Server URL, user ID and API key/token.',
    authOptions: ['api-key', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.nextcloud,
    category: MultimediaSourceCategory.streaming,
    name: 'Nextcloud',
    group: 'My servers',
    note: 'WebDAV files. Use an app password, never your main password.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.webdav,
    category: MultimediaSourceCategory.streaming,
    name: 'WebDAV',
    group: 'My servers',
    note: 'Browse and play audio/video from a WebDAV server.',
    authOptions: ['web', 'pat', 'oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.ftp,
    category: MultimediaSourceCategory.streaming,
    group: 'My servers',
    name: 'FTP',
    note: 'Browse and play media from an FTP server you control.',
    authOptions: ['web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.picarto,
    category: MultimediaSourceCategory.streaming,
    name: 'Picarto',
    group: 'External',
    note:
        'Official channel page/embed only; login and paywalls stay Picarto\'s.',
    authOptions: ['web', 'oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.video,
    name: 'YouTube',
    group: 'External',
    note: 'Official youtube-nocookie embed for watch/live/shorts links.',
    authOptions: ['oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bilibili,
    category: MultimediaSourceCategory.video,
    name: 'Bilibili',
    group: 'External',
    note: 'Official Bilibili player embed for BV links.',
    authOptions: ['web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.twitch,
    category: MultimediaSourceCategory.streaming,
    name: 'Twitch',
    group: 'External',
    note: 'Official channel page; subscriptions and login stay Twitch\'s.',
    authOptions: ['oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.vimeo,
    category: MultimediaSourceCategory.video,
    name: 'Vimeo',
    group: 'External',
    note: 'Official Vimeo player embed.',
    authOptions: ['oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.soundcloud,
    category: MultimediaSourceCategory.music,
    name: 'SoundCloud',
    group: 'External',
    note: 'Official track/set page and embed links.',
    authOptions: ['oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bandcamp,
    category: MultimediaSourceCategory.music,
    name: 'Bandcamp',
    group: 'External',
    note: 'Official album/track page; purchases stay Bandcamp\'s.',
    authOptions: ['web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.podcastRss,
    category: MultimediaSourceCategory.podcast,
    name: 'Podcast RSS',
    group: 'Podcasts',
    note:
        'A podcast RSS/Atom feed; episodes play from their '
        'official enclosure links.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.spotifyPodcast,
    category: MultimediaSourceCategory.podcast,
    name: 'Spotify Podcasts',
    group: 'Podcasts',
    note:
        'Official Spotify show/episode page. Episodes open '
        'in Spotify; no in-app playback is faked.',
    authOptions: ['oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.iwara,
    category: MultimediaSourceCategory.video,
    name: 'Iwara',
    group: 'Adult / NSFW',
    note: 'Adult anime video. Hidden while NSFW is off; account rules apply.',
    nsfw: true,
    authOptions: ['web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.custom,
    category: MultimediaSourceCategory.streaming,
    name: 'Custom Host',
    group: 'Custom / Dev Tools',
    note: 'Any Custom Host with audio/video. Auth is chosen per source.',
    authOptions: ['none', 'web', 'api-key', 'pat', 'oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.dev,
    category: MultimediaSourceCategory.streaming,
    name: 'Dev Tools source',
    group: 'Custom / Dev Tools',
    note: 'Dev Tools JSON/API source. Secrets are never exported in specs.',
    authOptions: ['none', 'web', 'api-key', 'pat', 'oauth'],
  ),
];

StreamingPreset streamingPreset(StreamingSourceKind kind) =>
    streamingPresets.firstWhere((preset) => preset.kind == kind);

class StreamingSource {
  const StreamingSource({
    this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    this.username = '',
    this.secret = '',
    this.authKind = 'none',
    this.nsfw = false,
  });

  factory StreamingSource.fromRow(Map<String, Object?> row) => StreamingSource(
    id: row['id'] as int?,
    name: row['name'] as String? ?? '',
    kind: StreamingSourceKind.values.firstWhere(
      (kind) => kind.name == row['kind'],
      orElse: () => StreamingSourceKind.custom,
    ),
    baseUrl: row['base_url'] as String? ?? '',
    username: row['username'] as String? ?? '',
    secret: row['secret'] as String? ?? '',
    authKind: row['auth_kind'] as String? ?? 'none',
    nsfw: (row['nsfw'] as int? ?? 0) != 0,
  );

  final int? id;
  final String name;
  final StreamingSourceKind kind;
  final String baseUrl;
  final String username;

  /// API key / PAT / app password / OAuth token. Local only;
  /// backup snapshots blank this column, specs never carry it.
  final String secret;
  final String authKind;
  final bool nsfw;

  MultimediaSourceCategory get category => streamingPreset(kind).category;

  bool get isOwnServer => switch (kind) {
    StreamingSourceKind.jellyfin ||
    StreamingSourceKind.nextcloud ||
    StreamingSourceKind.webdav ||
    StreamingSourceKind.ftp => true,
    _ => false,
  };
}

class StreamingEntry {
  const StreamingEntry({
    required this.title,
    required this.url,
    this.isFolder = false,
    this.mediaKind = PlaylistMediaKind.video,
    this.thumbnailUrl = '',
    this.nsfw = false,
    this.secretUrl = false,
    this.playlistSourceKind = PlaylistSourceKind.streaming,
  });

  final String title;
  final String url;
  final bool isFolder;
  final PlaylistMediaKind mediaKind;
  final String thumbnailUrl;
  final bool nsfw;

  /// URL carries a credential (Jellyfin key, basic-auth or
  /// FTP password): play it transiently, never persist it in
  /// Playlist/Watch Later or exports.
  final bool secretUrl;

  /// §429: podcast episodes file under Podcasts, not
  /// Streaming, when played/saved from a podcast source.
  final PlaylistSourceKind playlistSourceKind;
}

class StreamingSourcesRepository {
  StreamingSourcesRepository({required this.database});

  final AppDatabase database;

  Future<List<StreamingSource>> all() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM multimedia_streaming_sources_table ORDER BY name',
        )
        .get();
    return [for (final row in rows) StreamingSource.fromRow(row.data)];
  }

  Future<int> add(StreamingSource source) async {
    final String now = DateTime.now().toUtc().toIso8601String();
    await database.customStatement(
      'INSERT INTO multimedia_streaming_sources_table '
      '(name, kind, base_url, username, secret, auth_kind, nsfw, '
      'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        source.name,
        source.kind.name,
        source.baseUrl,
        source.username,
        source.secret,
        source.authKind,
        source.nsfw ? 1 : 0,
        now,
        now,
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    return row.read<int>('id');
  }

  Future<void> delete(int id) => database.customStatement(
    'DELETE FROM multimedia_streaming_sources_table WHERE id = ?',
    [id],
  );
}

const Set<String> _audioExt = {
  'mp3',
  'ogg',
  'oga',
  'opus',
  'flac',
  'wav',
  'm4a',
  'aac',
  'wma',
};
const Set<String> _videoExt = {
  'mp4',
  'webm',
  'mkv',
  'mov',
  'avi',
  'm4v',
  'ts',
  'm3u8',
};

PlaylistMediaKind? streamingMediaKindForName(String name) {
  final String ext = name.split('.').last.toLowerCase().split('?').first;
  if (_audioExt.contains(ext)) return PlaylistMediaKind.audio;
  if (_videoExt.contains(ext)) return PlaylistMediaKind.video;
  return null;
}

/// Official embed/page resolution for external links. Direct
/// media stays direct; known services become their official
/// embed (YouTube/Bilibili/Vimeo) or official page (Picarto,
/// Twitch, SoundCloud, Bandcamp, Iwara) — never a scraped
/// stream, never around login/paywall/DRM.
String streamingResolvedUrl(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasScheme) return raw.trim();
  final String host = uri.host.toLowerCase();
  if (host.contains('youtube.com') || host == 'youtu.be') {
    String? id = uri.queryParameters['v'];
    if (id == null && uri.pathSegments.isNotEmpty) {
      id = uri.pathSegments.last;
    }
    if (id != null && id.isNotEmpty) {
      return 'https://www.youtube-nocookie.com/embed/$id';
    }
  }
  if (host.contains('bilibili.com')) {
    final RegExpMatch? match = RegExp(r'(BV[0-9A-Za-z]+)').firstMatch(raw);
    if (match != null) {
      return 'https://player.bilibili.com/player.html?bvid=${match.group(1)}';
    }
  }
  if (host.contains('vimeo.com')) {
    final RegExpMatch? match = RegExp(r'/(\d+)').firstMatch(uri.path);
    if (match != null) {
      return 'https://player.vimeo.com/video/${match.group(1)}';
    }
  }
  return raw.trim();
}

bool streamingUrlIsNsfwService(String raw) {
  final String host = Uri.tryParse(raw)?.host.toLowerCase() ?? '';
  return host.contains('iwara.tv') ||
      host.contains('hanime') ||
      host.contains('rule34video') ||
      host.contains('e-hentai') ||
      host.contains('exhentai');
}

String _basicAuthUrl(String url, String username, String secret) {
  if (username.isEmpty || secret.isEmpty) return url;
  final Uri uri = Uri.parse(url);
  return uri
      .replace(
        userInfo:
            '${Uri.encodeComponent(username)}:${Uri.encodeComponent(secret)}',
      )
      .toString();
}

/// Browse one own-server source. [path] is a folder URL/path
/// for WebDAV/FTP; Jellyfin lists the library flat.
Future<List<StreamingEntry>> browseStreamingSource(
  StreamingSource source, {
  String? path,
  Dio? dio,
}) async {
  switch (source.kind) {
    case StreamingSourceKind.jellyfin:
      return _browseJellyfin(source, dio: dio);
    case StreamingSourceKind.nextcloud:
    case StreamingSourceKind.webdav:
      return _browseWebDav(source, path: path, dio: dio);
    case StreamingSourceKind.ftp:
      return _browseFtp(source, path: path);
    case StreamingSourceKind.podcastRss:
      return _browsePodcastRss(source, dio: dio);
    default:
      return [
        StreamingEntry(
          title: source.name,
          url: streamingResolvedUrl(source.baseUrl),
          mediaKind:
              source.category == MultimediaSourceCategory.music ||
                  source.category == MultimediaSourceCategory.podcast ||
                  source.category == MultimediaSourceCategory.radio
              ? PlaylistMediaKind.audio
              : PlaylistMediaKind.video,
          nsfw: source.nsfw || streamingPreset(source.kind).nsfw,
          playlistSourceKind:
              source.category == MultimediaSourceCategory.podcast
              ? PlaylistSourceKind.podcast
              : PlaylistSourceKind.streaming,
        ),
      ];
  }
}

Future<List<StreamingEntry>> _browsePodcastRss(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  final Response<String> response = await client.get<String>(
    source.baseUrl,
    options: Options(responseType: ResponseType.plain),
  );
  return parsePodcastRss(response.data ?? '', source);
}

/// §429: podcast RSS/Atom episodes from their official
/// enclosure (or media:content / link) URLs. No scraping
/// beyond the feed the user added.
List<StreamingEntry> parsePodcastRss(String xml, StreamingSource source) {
  String clean(String raw) => raw
      .replaceAll(RegExp(r'<!\[CDATA\[(.*?)\]\]>', dotAll: true), r'$1')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
  String? tag(String body, String name) {
    final RegExpMatch? match = RegExp(
      '<$name[^>]*>(.*?)</$name>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(body);
    return match == null ? null : clean(match.group(1)!);
  }

  String? attr(String body, String element, String attribute) {
    final RegExpMatch? match = RegExp(
      '<$element[^>]*\\s$attribute="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(body);
    return match?.group(1)?.replaceAll('&amp;', '&');
  }

  final List<StreamingEntry> entries = [];
  for (final RegExpMatch item in RegExp(
    r'<(?:item|entry)\b[^>]*>(.*?)</(?:item|entry)>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(xml)) {
    final String body = item.group(1)!;
    final String? url =
        attr(body, 'enclosure', 'url') ??
        attr(body, 'media:content', 'url') ??
        attr(body, 'link', 'href') ??
        tag(body, 'link');
    if (url == null || url.isEmpty) continue;
    final String title = tag(body, 'title') ?? source.name;
    final String thumbnail =
        attr(body, 'itunes:image', 'href') ??
        attr(body, 'media:thumbnail', 'url') ??
        '';
    entries.add(
      StreamingEntry(
        title: title.isEmpty ? source.name : title,
        url: url,
        mediaKind: PlaylistMediaKind.audio,
        thumbnailUrl: thumbnail,
        nsfw: source.nsfw,
        playlistSourceKind: PlaylistSourceKind.podcast,
      ),
    );
  }
  return entries;
}

Future<List<StreamingEntry>> _browseJellyfin(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? Dio();
  final Response<Object?> response = await client.get<Object?>(
    '$base/Users/${source.username}/Items',
    queryParameters: {
      'Recursive': true,
      'IncludeItemTypes': 'Audio,Video,Movie,Episode,MusicVideo',
      'Fields': 'MediaSources',
      'Limit': 200,
    },
    options: Options(
      headers: {
        'X-Emby-Token': source.secret,
        'Authorization': 'MediaBrowser Token="${source.secret}"',
      },
    ),
  );
  final Object? data = response.data;
  final List<Object?> items = data is Map && data['Items'] is List
      ? (data['Items'] as List).cast<Object?>()
      : const [];
  return [
    for (final Object? raw in items)
      if (raw is Map)
        StreamingEntry(
          title: '${raw['Name'] ?? 'Untitled'}',
          url:
              '$base/Videos/${raw['Id']}/stream?static=true'
              '&api_key=${Uri.encodeQueryComponent(source.secret)}',
          mediaKind: raw['Type'] == 'Audio'
              ? PlaylistMediaKind.audio
              : PlaylistMediaKind.video,
          thumbnailUrl:
              '$base/Items/${raw['Id']}/Images/Primary'
              '?api_key=${Uri.encodeQueryComponent(source.secret)}',
          nsfw: source.nsfw,
          secretUrl: true,
        ),
  ];
}

Future<List<StreamingEntry>> _browseWebDav(
  StreamingSource source, {
  String? path,
  Dio? dio,
}) async {
  final String url = path ?? source.baseUrl;
  final Dio client = dio ?? Dio();
  final Response<String> response = await client.request<String>(
    url,
    options: Options(
      method: 'PROPFIND',
      headers: {
        'Depth': '1',
        if (source.username.isNotEmpty)
          'Authorization':
              'Basic ${base64Encode(utf8.encode('${source.username}:${source.secret}'))}',
      },
      responseType: ResponseType.plain,
    ),
  );
  return parseWebDavListing(response.data ?? '', url, source);
}

/// Parses a PROPFIND multistatus body into folders + media.
List<StreamingEntry> parseWebDavListing(
  String xml,
  String requestUrl,
  StreamingSource source,
) {
  final List<StreamingEntry> entries = [];
  final Uri base = Uri.parse(requestUrl);
  for (final RegExpMatch response in RegExp(
    r'<[^>]*response[^>]*>(.*?)</[^>]*response>',
    dotAll: true,
  ).allMatches(xml)) {
    final String body = response.group(1)!;
    final String href =
        RegExp(r'<[^>]*href[^>]*>([^<]+)</').firstMatch(body)?.group(1) ?? '';
    if (href.isEmpty) continue;
    final Uri resolved = base.resolve(Uri.decodeFull(href.trim()));
    if (resolved.path == base.path) continue;
    final bool isFolder =
        body.contains('collection') || resolved.path.endsWith('/');
    final String name = Uri.decodeComponent(
      resolved.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? href,
    );
    final PlaylistMediaKind? kind = streamingMediaKindForName(name);
    if (!isFolder && kind == null) continue;
    entries.add(
      StreamingEntry(
        title: name,
        url: isFolder
            ? resolved.toString()
            : _basicAuthUrl(
                resolved.toString(),
                source.username,
                source.secret,
              ),
        isFolder: isFolder,
        mediaKind: kind ?? PlaylistMediaKind.video,
        nsfw: source.nsfw,
        secretUrl: !isFolder && source.secret.isNotEmpty,
      ),
    );
  }
  entries.sort((a, b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return entries;
}

Future<List<StreamingEntry>> _browseFtp(
  StreamingSource source, {
  String? path,
}) async {
  final Uri uri = Uri.parse(source.baseUrl);
  final String host = uri.host;
  final int port = uri.hasPort ? uri.port : 21;
  final String folder = path ?? (uri.path.isEmpty ? '/' : uri.path);
  final Socket socket = await Socket.connect(
    host,
    port,
    timeout: const Duration(seconds: 20),
  );
  final Stream<String> lines = socket
      .map((bytes) => utf8.decode(bytes, allowMalformed: true))
      .transform(const LineSplitter())
      .asBroadcastStream();
  Future<String> command(String cmd) async {
    socket.write('$cmd\r\n');
    await socket.flush();
    return lines.first.timeout(const Duration(seconds: 20));
  }

  try {
    await lines.first.timeout(const Duration(seconds: 20));
    await command(
      'USER ${source.username.isEmpty ? 'anonymous' : source.username}',
    );
    if (source.secret.isNotEmpty) await command('PASS ${source.secret}');
    final String pasv = await command('PASV');
    final RegExpMatch? match = RegExp(
      r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)',
    ).firstMatch(pasv);
    if (match == null) throw const FormatException('FTP PASV failed');
    final String dataHost =
        '${match.group(1)}.${match.group(2)}.${match.group(3)}.${match.group(4)}';
    final int dataPort =
        int.parse(match.group(5)!) * 256 + int.parse(match.group(6)!);
    final Socket data = await Socket.connect(dataHost, dataPort);
    final Future<String> listing = data
        .map((bytes) => utf8.decode(bytes, allowMalformed: true))
        .join();
    await command('LIST $folder');
    final String text = await listing.timeout(const Duration(seconds: 30));
    data.destroy();
    return parseFtpListing(text, source, folder);
  } finally {
    socket.destroy();
  }
}

/// Parses Unix-style FTP LIST output into folders + media.
List<StreamingEntry> parseFtpListing(
  String text,
  StreamingSource source,
  String folder,
) {
  final Uri base = Uri.parse(source.baseUrl);
  final List<StreamingEntry> entries = [];
  for (final String line in text.split('\n')) {
    final List<String> parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 9) continue;
    final bool isFolder = parts.first.startsWith('d');
    final String name = parts.sublist(8).join(' ');
    if (name == '.' || name == '..') continue;
    final PlaylistMediaKind? kind = streamingMediaKindForName(name);
    if (!isFolder && kind == null) continue;
    final String childPath =
        '${folder.endsWith('/') ? folder : '$folder/'}$name';
    entries.add(
      StreamingEntry(
        title: name,
        url: isFolder
            ? childPath
            : _basicAuthUrl(
                base.replace(path: childPath).toString(),
                source.username,
                source.secret,
              ),
        isFolder: isFolder,
        mediaKind: kind ?? PlaylistMediaKind.video,
        nsfw: source.nsfw,
        secretUrl: !isFolder && source.secret.isNotEmpty,
      ),
    );
  }
  entries.sort((a, b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return entries;
}

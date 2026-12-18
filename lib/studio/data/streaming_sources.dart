import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  podcastSearch,
  podcastIndex,
  gpodder,
  radio,
  tiktok,
  dailymotion,
  okru,
  odysee,
  pornhub,
  hentaila,
  hanime,
  hentaiHaven,
  animefenix,
  ampache,
  subsonic,
  navidrome,
  iwara,
  kick,
  anivexa,
  animeav1,
  hentaiser,
  murrtube,
  lustpress,
  jable,
  missav,
  supjav,
  huangguo,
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

  /// §674: each section manages/adds only its own
  /// sources, named exactly (Okami: Streaming shows
  /// Manage streaming sources / Add streaming sources,
  /// never Music/Video/Radio/Podcast sources).
  String get manageLabel => switch (this) {
    MultimediaSourceCategory.music => 'Manage music sources',
    MultimediaSourceCategory.radio => 'Manage radio sources',
    MultimediaSourceCategory.podcast => 'Manage podcast sources',
    MultimediaSourceCategory.video => 'Manage video sources',
    MultimediaSourceCategory.streaming => 'Manage streaming sources',
  };

  String get addLabel => switch (this) {
    MultimediaSourceCategory.music => 'Add music sources',
    MultimediaSourceCategory.radio => 'Add radio sources',
    MultimediaSourceCategory.podcast => 'Add podcast sources',
    MultimediaSourceCategory.video => 'Add video sources',
    MultimediaSourceCategory.streaming => 'Add streaming sources',
  };

  String get addOneLabel => switch (this) {
    MultimediaSourceCategory.music => 'Add music source',
    MultimediaSourceCategory.radio => 'Add radio source',
    MultimediaSourceCategory.podcast => 'Add podcast source',
    MultimediaSourceCategory.video => 'Add video source',
    MultimediaSourceCategory.streaming => 'Add streaming source',
  };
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
    this.defaultUrl = '',
  });

  final StreamingSourceKind kind;
  final String name;
  final String group;
  final MultimediaSourceCategory category;
  final String note;
  final bool nsfw;
  final List<String> authOptions;

  /// §436: ready-made station presets (PonyvilleFM)
  /// prefill their official stream URL in Add source.
  final String defaultUrl;

  /// §674: presets where adding one creator channel /
  /// playlist (URL or username) is a real path, beside
  /// Sign in and Guest. Streaming channel sources only.
  /// §674 directional matrix: from Video, Streaming
  /// sources that hold video (YouTube/Vimeo/Jellyfin/
  /// hentai/anime/servers) may be chosen/added; live-only
  /// Picarto/Twitch/Kick stay 100% Streaming. From
  /// Streaming, no other section's sources open.
  bool get videoCompatibleStreaming =>
      category == MultimediaSourceCategory.streaming &&
      kind != StreamingSourceKind.picarto &&
      kind != StreamingSourceKind.twitch &&
      kind != StreamingSourceKind.kick &&
      kind != StreamingSourceKind.ampache &&
      kind != StreamingSourceKind.subsonic &&
      kind != StreamingSourceKind.navidrome;

  /// §674: Music's only Streaming-compatible source is
  /// YouTube (as YouTube Music, music.youtube.com).
  bool get musicCompatibleStreaming =>
      category == MultimediaSourceCategory.streaming &&
      kind == StreamingSourceKind.youtube;

  /// §674: Podcasts may add YouTube channel/playlist
  /// podcasts (audio/video episodes, never lives).
  bool get podcastCompatibleStreaming => musicCompatibleStreaming;

  bool get allowsCreator =>
      category == MultimediaSourceCategory.streaming &&
      (kind == StreamingSourceKind.picarto ||
          kind == StreamingSourceKind.twitch ||
          kind == StreamingSourceKind.kick ||
          kind == StreamingSourceKind.youtube);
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
    authOptions: ['pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.picarto,
    category: MultimediaSourceCategory.streaming,
    name: 'Picarto',
    group: 'External',
    note:
        'Live channels from the official Picarto API; channel page for playback. OAuth client is prepared, token stays local.',
    authOptions: ['none', 'oauth'],
    defaultUrl: 'https://picarto.tv/explore/stream',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.video,
    name: 'YouTube',
    group: 'External',
    note:
        'RSS/embed without a key; optional own YouTube Data API key for search. OAuth scope prepared, no secret bundled.',
    authOptions: ['none', 'api-key', 'oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bilibili,
    category: MultimediaSourceCategory.video,
    name: 'Bilibili',
    group: 'External',
    note: 'Official Bilibili player embed for BV links.',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.twitch,
    category: MultimediaSourceCategory.streaming,
    name: 'Twitch',
    group: 'External',
    note:
        'Live streams via Helix with your OAuth token; official channel page otherwise.',
    authOptions: ['none', 'oauth'],
    defaultUrl: 'https://www.twitch.tv/directory',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.vimeo,
    category: MultimediaSourceCategory.video,
    name: 'Vimeo',
    group: 'External',
    note: 'Official Vimeo player embed.',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.soundcloud,
    category: MultimediaSourceCategory.music,
    name: 'SoundCloud',
    group: 'External',
    note: 'Official track/set page and embed links.',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bandcamp,
    category: MultimediaSourceCategory.music,
    name: 'Bandcamp',
    group: 'External',
    note: 'Official album/track page; purchases stay Bandcamp\'s.',
    authOptions: ['none', 'web'],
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
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Radio station',
    group: 'Radio',
    note:
        'A radio station stream URL, or its player page; '
        'the playable stream is resolved when it plays.',
  ),
  // §436: PonyvilleFM's four stations, official stream
  // URLs from ponyvillefm.com/servers (PVFM One HQ is the
  // stream Okami added). Their ICY StreamTitle feeds the
  // live song info in the bar/detail.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'PonyvilleFM One',
    group: 'Radio',
    note: 'PVFM One (MP3 HQ, Canada) — pony electronica, dance and DJs.',
    defaultUrl: 'https://dj.bronyradio.com/streamhq.mp3',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'PonyvilleFM Two',
    group: 'Radio',
    note: 'PVFM Two — the chill station.',
    defaultUrl: 'https://luna.ponyvillefm.com/listen/pvfm2/radio.mp3',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'PonyvilleFM Free',
    group: 'Radio',
    note: 'PVFM Free — just music, free from distractions.',
    defaultUrl: 'https://dj.bronyradio.com/pvfmfree.ogg',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Luna Radio',
    group: 'Radio',
    note: 'Luna Radio — the chill station, reborn.',
    defaultUrl: 'https://luna.ponyvillefm.com/listen/lunaradio/radio.mp3',
  ),
  // §442 research: verified candidate stations; playback
  // still needs Okami's phone verdict before calling them
  // proven. SomaFM is user-added only (personal-use terms),
  // Celestia Radio is HTTP-only and not preloaded.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Furry Refuge Radio',
    group: 'Radio',
    note: 'Furry radio stream; verify playback on your phone.',
    defaultUrl: 'https://radio.furryrefuge.com/listen/furry_refuge/radio.mp3',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'KEXP 90.3',
    group: 'Radio',
    note: 'Official KEXP stream URL for third-party players.',
    defaultUrl: 'https://kexp.streamguys1.com/kexp160.aac',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Nightride FM',
    group: 'Radio',
    note: 'Synthwave stream; verify playback on your phone.',
    defaultUrl: 'https://stream.nightride.fm/nightride.mp3',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.music,
    name: 'YouTube Music',
    group: 'External',
    note:
        'music.youtube.com channel/playlist/song URL; official YouTube feed/embed under the hood, search with your own API key. No YouTube Music API is faked.',
    authOptions: ['none', 'api-key', 'oauth'],
    defaultUrl: 'https://music.youtube.com',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.tiktok,
    category: MultimediaSourceCategory.video,
    name: 'TikTok',
    group: 'External',
    note: 'Creator/video page or official embed; no account scraping.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.dailymotion,
    category: MultimediaSourceCategory.video,
    name: 'Dailymotion',
    group: 'External',
    note:
        'Channel/video page; playback needs a Dailymotion Player ID, otherwise official page.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.okru,
    category: MultimediaSourceCategory.video,
    name: 'OK.ru',
    group: 'External',
    note: 'Video page/embed where the service allows it.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.odysee,
    category: MultimediaSourceCategory.video,
    name: 'Odysee',
    group: 'External',
    note: 'Channel/video page or official embed.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.pornhub,
    category: MultimediaSourceCategory.video,
    name: 'Pornhub',
    group: 'Adult / NSFW',
    note: 'Official page/embed only; age/account rules stay with the service.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaila,
    category: MultimediaSourceCategory.video,
    name: 'HentaiLa',
    group: 'Adult / NSFW',
    note: 'Page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hanime,
    category: MultimediaSourceCategory.video,
    name: 'Hanime',
    group: 'Adult / NSFW',
    note: 'Guest page/embed; optional web session. Hanime has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiHaven,
    category: MultimediaSourceCategory.video,
    name: 'Hentai Haven',
    group: 'Adult / NSFW',
    note: 'Page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaila,
    category: MultimediaSourceCategory.streaming,
    name: 'HentaiLa',
    group: 'Adult / NSFW',
    note: 'Streaming page/embed; sign-in stays with the service.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hanime,
    category: MultimediaSourceCategory.streaming,
    name: 'Hanime',
    group: 'Adult / NSFW',
    note:
        'Guest streaming page/embed; optional web session. Hanime has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.ampache,
    category: MultimediaSourceCategory.streaming,
    name: 'Ampache',
    group: 'My servers',
    note:
        'Your Ampache server API; username and password/app password stay local.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.subsonic,
    category: MultimediaSourceCategory.streaming,
    name: 'Subsonic',
    group: 'My servers',
    note: 'Subsonic API server; username and password stay local.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.navidrome,
    category: MultimediaSourceCategory.streaming,
    name: 'Navidrome',
    group: 'My servers',
    note: 'Navidrome via its Subsonic-compatible API.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.podcastSearch,
    category: MultimediaSourceCategory.podcast,
    name: 'Podcast search (Apple)',
    group: 'Podcasts',
    note:
        'Search podcasts without an account; enter search terms instead of a URL. Shows open their official RSS feed.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.gpodder,
    category: MultimediaSourceCategory.podcast,
    name: 'Podcast search (gPodder)',
    group: 'Podcasts',
    note:
        'Search gPodder without an account; enter search terms instead of a URL.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.podcastIndex,
    category: MultimediaSourceCategory.podcast,
    name: 'Podcast Index search',
    group: 'Podcasts',
    note:
        'Enter search terms. Uses Podcast Index no-key search; full signed API is not bundled.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.iwara,
    category: MultimediaSourceCategory.video,
    name: 'Iwara',
    group: 'Adult / NSFW',
    note: 'Adult anime video. Hidden while NSFW is off; account rules apply.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.kick,
    category: MultimediaSourceCategory.streaming,
    name: 'Kick',
    group: 'External',
    note:
        'Live streams via the official Kick API with your token; OAuth callback is still pending, channel page otherwise.',
    authOptions: ['none', 'oauth'],
    defaultUrl: 'https://kick.com',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.anivexa,
    category: MultimediaSourceCategory.video,
    name: 'Anivexa (self-hosted)',
    group: 'My servers',
    note:
        'Your own Anivexa instance URL plus an AniList ID in Username; episodes by provider, no bundled instance.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animeav1,
    category: MultimediaSourceCategory.video,
    name: 'AnimeAV1',
    group: 'External',
    note:
        'Spanish anime search/latest episodes via the unofficial AnimeAV1 API; enter search terms or latest.',
    defaultUrl: 'latest',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animefenix,
    category: MultimediaSourceCategory.video,
    name: 'AnimeFenix',
    group: 'External',
    note: 'Official page/embed only; no scraped stream is promised.',
    authOptions: ['none', 'web'],
    defaultUrl: 'https://animefenix2.tv',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiser,
    category: MultimediaSourceCategory.video,
    name: 'Hentaiser',
    group: 'Adult / NSFW',
    note:
        'Page/embed only until a HAR proves its API; hidden while NSFW is off.',
    nsfw: true,
    authOptions: ['none', 'web'],
    defaultUrl: 'https://app.hentaiser.app',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.murrtube,
    category: MultimediaSourceCategory.video,
    name: 'Murrtube',
    group: 'Adult / NSFW',
    note:
        'Adult furry video page/embed; age/account rules stay with the service.',
    nsfw: true,
    authOptions: ['none', 'web'],
    defaultUrl: 'https://murrtube.net',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.lustpress,
    category: MultimediaSourceCategory.video,
    name: 'Lustpress (self-hosted)',
    group: 'Adult / NSFW',
    note:
        'Your own Lustpress instance URL plus #search terms; Username is site (pornhub/xnxx/redtube/xvideos/xhamster/youporn/eporner/txxx).',
    nsfw: true,
  ),
  StreamingPreset(
    kind: StreamingSourceKind.jable,
    category: MultimediaSourceCategory.video,
    name: 'JableTV',
    group: 'Adult / NSFW',
    note: 'Page/embed reference from Velour; no download scraping.',
    nsfw: true,
    authOptions: ['none', 'web'],
    defaultUrl: 'https://jable.tv',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.missav,
    category: MultimediaSourceCategory.video,
    name: 'MissAV',
    group: 'Adult / NSFW',
    note: 'Page/embed reference from Velour; no download scraping.',
    nsfw: true,
    authOptions: ['none', 'web'],
    defaultUrl: 'https://missav.ws',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.supjav,
    category: MultimediaSourceCategory.video,
    name: 'SupJav',
    group: 'Adult / NSFW',
    note: 'Page/embed reference from Velour; no download scraping.',
    nsfw: true,
    authOptions: ['none', 'web'],
    defaultUrl: 'https://supjav.com',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.huangguo,
    category: MultimediaSourceCategory.video,
    name: 'Huangguo',
    group: 'Adult / NSFW',
    note:
        'Page/embed reference from Velour; verify the current official domain.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  // §674: Streaming Add list is the Gallery preset list
  // design with only Streaming presets — YouTube/Komga/
  // anime stream here too, NSFW anime behind the gate.
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.streaming,
    name: 'YouTube',
    group: 'External',
    note:
        'Live and videos via RSS/embed without a key; optional own YouTube Data API key for search.',
    authOptions: ['none', 'api-key', 'oauth'],
    defaultUrl: 'https://www.youtube.com',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.custom,
    category: MultimediaSourceCategory.streaming,
    name: 'Komga',
    group: 'My servers',
    note:
        'Your Komga server URL plus its API key. Reading stays in Gallery; Streaming opens the server.',
    authOptions: ['api-key'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.anivexa,
    category: MultimediaSourceCategory.streaming,
    name: 'Anivexa (self-hosted)',
    group: 'Anime',
    note:
        'Your own Anivexa instance URL plus an AniList ID in Username; episodes by provider, no bundled instance.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animeav1,
    category: MultimediaSourceCategory.streaming,
    name: 'AnimeAV1',
    group: 'Anime',
    note:
        'Spanish anime streaming search/latest episodes; enter search terms or latest.',
    defaultUrl: 'latest',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animefenix,
    category: MultimediaSourceCategory.streaming,
    name: 'AnimeFenix',
    group: 'Anime',
    note: 'Official page/embed only; no scraped stream is promised.',
    authOptions: ['none', 'web'],
    defaultUrl: 'https://animefenix2.tv',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiHaven,
    category: MultimediaSourceCategory.streaming,
    name: 'Hentai Haven',
    group: 'Adult / NSFW',
    note: 'Streaming page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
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
    this.categoryOverride,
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
    categoryOverride: MultimediaSourceCategory.values
        .where((c) => c.name == row['category'])
        .firstOrNull,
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
  final MultimediaSourceCategory? categoryOverride;

  MultimediaSourceCategory get category =>
      categoryOverride ?? streamingPreset(kind).category;

  /// §674: see [StreamingPreset.videoCompatibleStreaming].
  bool get videoCompatibleStreaming =>
      category == MultimediaSourceCategory.streaming &&
      streamingPresets.any(
        (preset) => preset.kind == kind && preset.videoCompatibleStreaming,
      );

  /// §665: a signed-in copy after the manual sign-in
  /// dialog saves a token/key locally. The secret never
  /// leaves this device.
  StreamingSource copyWith({
    String? baseUrl,
    String? username,
    String? secret,
    String? authKind,
  }) => StreamingSource(
    id: id,
    name: name,
    kind: kind,
    // §671: a search copy carries the query in baseUrl for
    // the kinds whose browse route is term-driven.
    baseUrl: baseUrl ?? this.baseUrl,
    username: username ?? this.username,
    secret: secret ?? this.secret,
    authKind: authKind ?? this.authKind,
    nsfw: nsfw,
    categoryOverride: categoryOverride,
  );

  bool get isSignedIn => secret.trim().isNotEmpty;

  bool get isOwnServer => switch (kind) {
    StreamingSourceKind.jellyfin ||
    StreamingSourceKind.nextcloud ||
    StreamingSourceKind.webdav ||
    StreamingSourceKind.ftp ||
    StreamingSourceKind.ampache ||
    StreamingSourceKind.subsonic ||
    StreamingSourceKind.navidrome ||
    StreamingSourceKind.anivexa ||
    StreamingSourceKind.lustpress => true,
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
    this.isLive = false,
    this.category = '',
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

  /// §674: a live stream (Picarto/Twitch/Kick/YouTube
  /// live) is watched in Streaming only — no Send to
  /// Videos/Personal copy while it is live. A finished
  /// VOD from the same origin is a normal video entry.
  final bool isLive;

  /// Stream category (Twitch game_name, Kick category…).
  final String category;

  /// §495: the body for Share/Export. The entry itself
  /// carries no description or tags, so the document states
  /// what the browse page knows — the source it came from
  /// and its kind — instead of a bare title. The source's
  /// base URL and username never travel (they can carry a
  /// credential); only its host does.
  String exportBody({required StreamingSource source}) {
    final String host = Uri.tryParse(source.baseUrl)?.host ?? '';
    return [
      '- Source: ${source.name}',
      '- Service: ${streamingPreset(source.kind).name}',
      '- Category: ${source.category.label}',
      '- Type: ${mediaKind == PlaylistMediaKind.video ? 'Video' : 'Audio'}',
      if (host.isNotEmpty) '- Host: $host',
    ].join('\n');
  }
}

class StreamingSourcesRepository {
  StreamingSourcesRepository({required this.database});

  final AppDatabase database;

  Future<void> _ensureCategoryColumn() async {
    final cols = await database
        .customSelect('PRAGMA table_info(multimedia_streaming_sources_table)')
        .get();
    if (cols.isNotEmpty &&
        !cols.any((r) => r.read<String>('name') == 'category')) {
      await database.customStatement(
        "ALTER TABLE multimedia_streaming_sources_table ADD COLUMN category TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  Future<List<StreamingSource>> all() async {
    await _ensureCategoryColumn();
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM multimedia_streaming_sources_table ORDER BY name',
        )
        .get();
    return [for (final row in rows) StreamingSource.fromRow(row.data)];
  }

  Future<int> add(StreamingSource source) async {
    await _ensureCategoryColumn();
    final String now = DateTime.now().toUtc().toIso8601String();
    await database.customStatement(
      'INSERT INTO multimedia_streaming_sources_table '
      '(name, kind, base_url, username, secret, auth_kind, nsfw, category, '
      'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        source.name,
        source.kind.name,
        source.baseUrl,
        source.username,
        source.secret,
        source.authKind,
        source.nsfw ? 1 : 0,
        source.category.name,
        now,
        now,
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    return row.read<int>('id');
  }

  /// §475: edit from the sources administrator (the
  /// secret is never shown or touched there).
  Future<void> update(StreamingSource source) async {
    if (source.id == null) return;
    await _ensureCategoryColumn();
    await database.customStatement(
      'UPDATE multimedia_streaming_sources_table SET name = ?, '
      'base_url = ?, username = ?, nsfw = ?, updated_at = ? '
      'WHERE id = ?',
      [
        source.name,
        source.baseUrl,
        source.username,
        source.nsfw ? 1 : 0,
        DateTime.now().toUtc().toIso8601String(),
        source.id,
      ],
    );
  }

  Future<void> delete(int id) => database.customStatement(
    'DELETE FROM multimedia_streaming_sources_table WHERE id = ?',
    [id],
  );

  /// §665: save a manually confirmed sign-in (OAuth
  /// token, API key or app password) on this device
  /// only. Never called automatically: the user taps
  /// Save in the sign-in dialog.
  Future<void> updateSecret(StreamingSource source) async {
    if (source.id == null) return;
    await _ensureCategoryColumn();
    await database.customStatement(
      'UPDATE multimedia_streaming_sources_table SET '
      'username = ?, secret = ?, auth_kind = ?, '
      'updated_at = ? WHERE id = ?',
      [
        source.username,
        source.secret,
        source.authKind,
        DateTime.now().toUtc().toIso8601String(),
        source.id,
      ],
    );
  }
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
      host.contains('exhentai') ||
      host.contains('pornhub.') ||
      host.contains('hentaila') ||
      host.contains('hanime') ||
      host.contains('hentaihaven') ||
      host.contains('hentaiser') ||
      host.contains('murrtube') ||
      host.contains('jable') ||
      host.contains('missav') ||
      host.contains('supjav');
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
    case StreamingSourceKind.podcastSearch:
    case StreamingSourceKind.gpodder:
    case StreamingSourceKind.podcastIndex:
      if (path != null && path.startsWith('http')) {
        return _browsePodcastRss(
          StreamingSource(
            name: source.name,
            kind: StreamingSourceKind.podcastRss,
            baseUrl: path,
            nsfw: source.nsfw,
          ),
          dio: dio,
        );
      }
      return _browsePodcastSearch(source, dio: dio);
    case StreamingSourceKind.subsonic:
    case StreamingSourceKind.navidrome:
      return _browseSubsonic(source, dio: dio);
    case StreamingSourceKind.ampache:
      return _browseAmpache(source, dio: dio);
    case StreamingSourceKind.youtube:
      return _browseYouTube(source, dio: dio);
    case StreamingSourceKind.picarto:
      return _browsePicarto(source, dio: dio);
    case StreamingSourceKind.twitch:
      return _browseTwitch(source, dio: dio, follows: path == 'follows');
    case StreamingSourceKind.kick:
      return _browseKick(source, dio: dio);
    case StreamingSourceKind.anivexa:
      return _browseAnivexa(source, dio: dio);
    case StreamingSourceKind.animeav1:
      return _browseAnimeAv1(source, dio: dio);
    case StreamingSourceKind.lustpress:
      return _browseLustpress(source, dio: dio);
    default:
      return [
        StreamingEntry(
          title: source.name,
          url: externalMediaResolvedUrl(source.baseUrl),
          mediaKind:
              source.category == MultimediaSourceCategory.music ||
                  source.category == MultimediaSourceCategory.podcast ||
                  source.category == MultimediaSourceCategory.radio
              ? PlaylistMediaKind.audio
              : PlaylistMediaKind.video,
          nsfw:
              source.nsfw ||
              streamingPreset(source.kind).nsfw ||
              externalMediaUrlIsNsfw(source.baseUrl),
          playlistSourceKind: switch (source.category) {
            MultimediaSourceCategory.podcast => PlaylistSourceKind.podcast,
            MultimediaSourceCategory.radio => PlaylistSourceKind.radio,
            _ => PlaylistSourceKind.streaming,
          },
        ),
      ];
  }
}

/// §671: every query token must appear in the entry
/// title (channel — stream title rows carry both). URLs
/// are never matched: they can carry credentials.
bool streamingEntryMatchesQuery(StreamingEntry entry, String query) {
  final List<String> tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return true;
  final String title = entry.title.toLowerCase();
  return tokens.every(title.contains);
}

/// §671: search inside one Multimedia source account.
/// Kinds with a real search route ask their corpus
/// (YouTube API key, podcast search, AnimeAV1, Lustpress,
/// Jellyfin SearchTerm, Subsonic/Navidrome search3);
/// the rest filter their browsed listing (live lists,
/// current folder, feed episodes) by title — never a
/// fake global search and never another source/account.
Future<List<StreamingEntry>> searchStreamingSource(
  StreamingSource source,
  String query, {
  String? path,
  Dio? dio,
}) async {
  final String q = query.trim();
  if (q.isEmpty) return browseStreamingSource(source, path: path, dio: dio);
  switch (source.kind) {
    case StreamingSourceKind.youtube:
    case StreamingSourceKind.podcastSearch:
    case StreamingSourceKind.gpodder:
    case StreamingSourceKind.podcastIndex:
    case StreamingSourceKind.animeav1:
      // Term-driven browse routes: the query replaces the
      // stored terms for this search only.
      final List<StreamingEntry> entries = await browseStreamingSource(
        source.copyWith(baseUrl: q),
        dio: dio,
      );
      // YouTube without an API key falls back to a single
      // page entry; keep it only if it matches, so a
      // keyless search never pretends results.
      return source.kind == StreamingSourceKind.youtube && source.secret.isEmpty
          ? entries
                .where((entry) => streamingEntryMatchesQuery(entry, q))
                .toList()
          : entries;
    case StreamingSourceKind.lustpress:
      final String instance = source.baseUrl.split('#').first;
      return browseStreamingSource(
        source.copyWith(baseUrl: '$instance#$q'),
        dio: dio,
      );
    case StreamingSourceKind.jellyfin:
      return _browseJellyfin(source, dio: dio, query: q);
    case StreamingSourceKind.subsonic:
    case StreamingSourceKind.navidrome:
      return _browseSubsonic(source, dio: dio, query: q);
    default:
      final List<StreamingEntry> entries = await browseStreamingSource(
        source,
        path: path,
        dio: dio,
      );
      return entries
          .where((entry) => streamingEntryMatchesQuery(entry, q))
          .toList();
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
  String query = '',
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
      // §671: server-side search of the whole library.
      if (query.trim().isNotEmpty) 'SearchTerm': query.trim(),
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

/// §442: Gallery accounts enter Multimedia only when
/// Okami activates them, separately for Music and Video.
/// Stored locally as `identityId:music|video`; no account
/// is activated by migration, so the Mini menu starts with
/// the personal source plus added Multimedia sources.
class MultimediaGalleryActivations {
  MultimediaGalleryActivations({SharedPreferences? preferences})
    : _preferences = preferences;

  static const String prefsKey = 'multimedia.gallerySources.v1';
  final SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async =>
      _preferences ?? SharedPreferences.getInstance();

  Future<Set<String>> all() async =>
      ((await _prefs()).getStringList(prefsKey) ?? const []).toSet();

  static String key(int identityId, MultimediaSourceCategory category) =>
      '$identityId:${category.name}';

  Future<bool> isActive(
    int identityId,
    MultimediaSourceCategory category,
  ) async => (await all()).contains(key(identityId, category));

  Future<void> setActive(
    int identityId,
    MultimediaSourceCategory category,
    bool active,
  ) async {
    final SharedPreferences prefs = await _prefs();
    final Set<String> values = (prefs.getStringList(prefsKey) ?? const [])
        .toSet();
    if (active) {
      values.add(key(identityId, category));
    } else {
      values.remove(key(identityId, category));
    }
    await prefs.setStringList(prefsKey, values.toList()..sort());
  }
}

/// §443: official embed/page resolution for the external
/// video/music services Okami named. Only documented or
/// service-provided embed shapes are rewritten; everything
/// else stays the official page. No stream scraping and no
/// login/paywall/age-gate bypass.
String externalMediaResolvedUrl(String raw) {
  final String trimmed = raw.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return trimmed;
  final String host = uri.host.toLowerCase();
  String? id;
  if (host.contains('dailymotion.com') || host == 'dai.ly') {
    id = RegExp(r'/(?:video/)?([A-Za-z0-9]+)').firstMatch(uri.path)?.group(1);
    if (id != null && id.isNotEmpty) {
      return 'https://www.dailymotion.com/embed/video/$id';
    }
  }
  if (host.contains('tiktok.com')) {
    id = RegExp(r'/video/(\d+)').firstMatch(uri.path)?.group(1);
    if (id != null) return 'https://www.tiktok.com/player/v1/$id';
  }
  if (host.contains('ok.ru') || host.contains('odnoklassniki')) {
    id = RegExp(r'/video/(\d+)').firstMatch(uri.path)?.group(1);
    if (id != null) return 'https://ok.ru/videoembed/$id';
  }
  if (host.contains('odysee.com')) {
    // Odysee's official embed mirrors the claim path.
    if (uri.pathSegments.isNotEmpty) {
      return 'https://odysee.com/\$/embed${uri.path}';
    }
  }
  if (host.contains('pornhub.')) {
    id = uri.queryParameters['viewkey'];
    if (id != null && id.isNotEmpty) {
      return 'https://www.pornhub.com/embed/$id';
    }
  }
  return streamingResolvedUrl(trimmed);
}

bool externalMediaUrlIsNsfw(String raw) {
  final String host = Uri.tryParse(raw)?.host.toLowerCase() ?? '';
  return streamingUrlIsNsfwService(raw) ||
      host.contains('pornhub.') ||
      host.contains('hentaila') ||
      host.contains('hanime') ||
      host.contains('hentaihaven') ||
      host.contains('hentaiser') ||
      host.contains('murrtube') ||
      host.contains('jable') ||
      host.contains('missav') ||
      host.contains('supjav');
}

/// §443: a YouTube playlist/channel feed entry. The feed
/// is YouTube's official RSS (same resolver as Feeds), so
/// playlist import needs no API key and no scraping.
class ExternalPlaylistEntry {
  const ExternalPlaylistEntry({
    required this.title,
    required this.url,
    this.artist = '',
    this.thumbnailUrl = '',
  });
  final String title;
  final String url;
  final String artist;
  final String thumbnailUrl;
}

class ExternalPlaylist {
  const ExternalPlaylist({required this.title, required this.entries});
  final String title;
  final List<ExternalPlaylistEntry> entries;
}

String? youTubePlaylistFeedUrl(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (!host.contains('youtube.com') && host != 'youtu.be') return null;
  final String? list = uri.queryParameters['list'];
  if (list == null || list.isEmpty) return null;
  return 'https://www.youtube.com/feeds/videos.xml?playlist_id=$list';
}

ExternalPlaylist parseYouTubeFeed(String xml) {
  String clean(String raw) => raw
      .replaceAll(RegExp(r'<!\[CDATA\[(.*?)\]\]>', dotAll: true), r'$1')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
  String? tag(String body, String name) => RegExp(
    '<$name[^>]*>(.*?)</$name>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(body)?.group(1);
  final String feedTitle = clean(tag(xml, 'title') ?? 'YouTube playlist');
  final List<ExternalPlaylistEntry> entries = [];
  for (final RegExpMatch entry in RegExp(
    r'<entry\b[^>]*>(.*?)</entry>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(xml)) {
    final String body = entry.group(1)!;
    final String? videoId = tag(body, 'yt:videoId')?.trim();
    final String? link = RegExp(
      r'<link[^>]*href="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(body)?.group(1)?.replaceAll('&amp;', '&');
    final String url =
        link ??
        (videoId == null ? '' : 'https://www.youtube.com/watch?v=$videoId');
    if (url.isEmpty) continue;
    entries.add(
      ExternalPlaylistEntry(
        title: clean(tag(body, 'title') ?? 'YouTube video'),
        url: url,
        artist: clean(tag(body, 'name') ?? ''),
        thumbnailUrl:
            RegExp(
              r'<media:thumbnail[^>]*url="([^"]+)"',
              caseSensitive: false,
            ).firstMatch(body)?.group(1)?.replaceAll('&amp;', '&') ??
            (videoId == null
                ? ''
                : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg'),
      ),
    );
  }
  return ExternalPlaylist(title: feedTitle, entries: entries);
}

Future<ExternalPlaylist?> fetchYouTubePlaylist(String raw, {Dio? dio}) async {
  final String? feed = youTubePlaylistFeedUrl(raw);
  if (feed == null) return null;
  final Response<String> response = await (dio ?? Dio()).get<String>(
    feed,
    options: Options(responseType: ResponseType.plain),
  );
  return parseYouTubeFeed(response.data ?? '');
}

/// §445: podcast search results (Apple/gPodder/Podcast
/// Index shapes normalized). A result is a show whose
/// official RSS feed opens as podcast episodes.
List<StreamingEntry> parsePodcastSearchResults(
  Object? data,
  StreamingSource source,
) {
  final List<Object?> rows = switch (data) {
    List() => data.cast<Object?>(),
    Map() when data['results'] is List =>
      (data['results'] as List).cast<Object?>(),
    Map() when data['feeds'] is List => (data['feeds'] as List).cast<Object?>(),
    _ => const [],
  };
  final List<StreamingEntry> entries = [];
  for (final Object? raw in rows) {
    if (raw is! Map) continue;
    final String feed =
        '${raw['feedUrl'] ?? raw['url'] ?? raw['feed_url'] ?? ''}';
    if (!feed.startsWith('http')) continue;
    entries.add(
      StreamingEntry(
        title:
            '${raw['collectionName'] ?? raw['title'] ?? raw['trackName'] ?? source.name}',
        url: feed,
        isFolder: true,
        mediaKind: PlaylistMediaKind.audio,
        thumbnailUrl:
            '${raw['artworkUrl600'] ?? raw['artworkUrl100'] ?? raw['image'] ?? raw['logo_url'] ?? ''}',
        nsfw: source.nsfw,
        playlistSourceKind: PlaylistSourceKind.podcast,
      ),
    );
  }
  return entries;
}

Future<List<StreamingEntry>> _browseYouTube(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  String input = source.baseUrl.trim();
  // §662: optional own YouTube Data API key. Search terms
  // (not a URL) use search.list; channel/playlist URLs keep
  // the keyless official RSS/embed route below.
  if (source.secret.isNotEmpty &&
      source.authKind == 'api-key' &&
      !input.startsWith('http')) {
    final Response<Object?> response = await client.get<Object?>(
      'https://www.googleapis.com/youtube/v3/search',
      queryParameters: {
        'part': 'snippet',
        'type': 'video',
        'maxResults': 50,
        'q': input,
        'key': source.secret,
      },
    );
    return parseYouTubeApiSearch(response.data, source);
  }
  // YouTube Music channel/playlist URLs map onto the same
  // official YouTube feed/embed ids.
  input = input.replaceFirst('music.youtube.com', 'www.youtube.com');
  final String? feed = await FeedClient(dio: client).youTubeFeedUrl(input);
  if (feed != null) {
    final Response<String> response = await client.get<String>(
      feed,
      options: Options(responseType: ResponseType.plain),
    );
    final ExternalPlaylist playlist = parseYouTubeFeed(response.data ?? '');
    return [
      for (final ExternalPlaylistEntry entry in playlist.entries)
        StreamingEntry(
          title: entry.title,
          url: externalMediaResolvedUrl(entry.url),
          mediaKind: source.category == MultimediaSourceCategory.music
              ? PlaylistMediaKind.audio
              : PlaylistMediaKind.video,
          thumbnailUrl: entry.thumbnailUrl,
          nsfw: source.nsfw,
        ),
    ];
  }
  return [
    StreamingEntry(
      title: source.name,
      url: externalMediaResolvedUrl(source.baseUrl),
      mediaKind: source.category == MultimediaSourceCategory.music
          ? PlaylistMediaKind.audio
          : PlaylistMediaKind.video,
      nsfw: source.nsfw,
    ),
  ];
}

Future<List<StreamingEntry>> _browsePodcastSearch(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  final String query = source.baseUrl.trim();
  if (query.isEmpty) {
    throw const FormatException('Enter podcast search terms.');
  }
  switch (source.kind) {
    case StreamingSourceKind.gpodder:
      final Response<Object?> response = await client.get<Object?>(
        'https://gpodder.net/search.json',
        queryParameters: {'q': query},
      );
      return parsePodcastSearchResults(response.data, source);
    case StreamingSourceKind.podcastIndex:
      // Official Apple-replacement endpoint: no key needed.
      // The full signed API (SHA1 key+secret+epoch) is not
      // bundled, so credentials are never asked for here.
      final Response<Object?> response = await client.get<Object?>(
        'https://api.podcastindex.org/search',
        queryParameters: {'term': query},
      );
      return parsePodcastSearchResults(response.data, source);
    default:
      final Response<Object?> response = await client.get<Object?>(
        'https://itunes.apple.com/search',
        queryParameters: {
          'term': query,
          'media': 'podcast',
          'entity': 'podcast',
          'limit': 50,
        },
      );
      Object? data = response.data;
      if (data is String) data = jsonDecode(data);
      return parsePodcastSearchResults(data, source);
  }
}

/// §444: Subsonic/Navidrome (Subsonic API). Credentials
/// stay local; stream/cover URLs carry them, so entries
/// are secretUrl and never persist in Playlist/exports.
Future<List<StreamingEntry>> _browseSubsonic(
  StreamingSource source, {
  Dio? dio,
  String query = '',
}) async {
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Map<String, String> auth = {
    'u': source.username,
    'p': source.secret,
    'v': '1.16.1',
    'c': 'FluffyHoofs',
    'f': 'json',
  };
  // §671: search3 searches the whole server library;
  // the default browse stays random songs.
  final bool searching = query.trim().isNotEmpty;
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    searching ? '$base/rest/search3.view' : '$base/rest/getRandomSongs.view',
    queryParameters: searching
        ? {...auth, 'query': query.trim(), 'songCount': 100}
        : {...auth, 'size': 100},
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  final Object? root = data is Map ? data['subsonic-response'] : null;
  final Object? songs = root is Map
      ? (searching ? root['searchResult3'] : root['randomSongs'])
      : null;
  final List<Object?> rows = songs is Map && songs['song'] is List
      ? (songs['song'] as List).cast<Object?>()
      : songs is Map && songs['song'] is Map
      ? [songs['song']]
      : const [];
  String authed(String path, Map<String, String> extra) => Uri.parse(
    '$base/rest/$path',
  ).replace(queryParameters: {...auth, ...extra}).toString();
  return [
    for (final Object? raw in rows)
      if (raw is Map)
        StreamingEntry(
          title: '${raw['title'] ?? 'Untitled'}',
          url: authed('stream.view', {'id': '${raw['id']}'}),
          mediaKind: raw['isVideo'] == true
              ? PlaylistMediaKind.video
              : PlaylistMediaKind.audio,
          thumbnailUrl: raw['coverArt'] == null
              ? ''
              : authed('getCoverArt.view', {'id': '${raw['coverArt']}'}),
          nsfw: source.nsfw,
          secretUrl: true,
        ),
  ];
}

/// §444: Ampache JSON API handshake + songs. The password
/// itself never leaves the device except as the documented
/// SHA256 handshake; stream URLs are session-bearing and
/// therefore secretUrl.
Future<List<StreamingEntry>> _browseAmpache(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? Dio();
  String hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final int timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final String passwordHash = hex(sha256Digest(utf8.encode(source.secret)));
  final String auth = hex(sha256Digest(utf8.encode('$timestamp$passwordHash')));
  final Response<Object?> handshake = await client.get<Object?>(
    '$base/server/json.server.php',
    queryParameters: {
      'action': 'handshake',
      'auth': auth,
      'timestamp': timestamp,
      'version': '6.0.0',
      'user': source.username,
    },
  );
  Object? data = handshake.data;
  if (data is String) data = jsonDecode(data);
  final String token = data is Map ? '${data['auth'] ?? ''}' : '';
  if (token.isEmpty) {
    throw const FormatException('Ampache handshake failed.');
  }
  final Response<Object?> response = await client.get<Object?>(
    '$base/server/json.server.php',
    queryParameters: {'action': 'songs', 'auth': token, 'limit': 100},
  );
  Object? body = response.data;
  if (body is String) body = jsonDecode(body);
  final List<Object?> rows = body is Map && body['song'] is List
      ? (body['song'] as List).cast<Object?>()
      : const [];
  return [
    for (final Object? raw in rows)
      if (raw is Map)
        StreamingEntry(
          title: '${raw['title'] ?? raw['name'] ?? 'Untitled'}',
          url: '${raw['url'] ?? ''}',
          mediaKind: PlaylistMediaKind.audio,
          thumbnailUrl: '${raw['art'] ?? ''}',
          nsfw: source.nsfw,
          secretUrl: true,
        ),
  ].where((entry) => entry.url.isNotEmpty).toList();
}

/// §662 public OAuth clients Okami registered for
/// FluffyHoofs. Client IDs are public; secrets/tokens are
/// never bundled and stay in the local source secret field.
const String picartoOAuthClientId = 'd24193f7-d091-45ad-b80d-ee4a35d49ed4';
const String picartoOAuthRedirect =
    'https://api.picarto.tv/api/oauth2-callback';
const String kickOAuthClientId = '01MA2WVSA3VE75Q47J3TKD8G1J';
const String twitchOAuthClientId = 'ojjcpbkwzkk0x3jjl4832v21dhlq1o';
const String twitchOAuthRedirect = 'https://localhost:3000/oauth/twitch';
const String youTubeOAuthScope =
    'https://www.googleapis.com/auth/youtube.readonly';

/// §665: Picarto authorize URL (public client, PKCE).
/// The token is pasted/confirmed manually in the app and
/// stored only on this device.
String picartoOAuthAuthorizeUrl({
  required String codeChallenge,
  String state = '',
}) => Uri.https('oauth.picarto.tv', '/authorize', {
  'client_id': picartoOAuthClientId,
  'redirect_uri': picartoOAuthRedirect,
  'response_type': 'code',
  'code_challenge': codeChallenge,
  'code_challenge_method': 'S256',
  if (state.isNotEmpty) 'state': state,
}).toString();

/// §665: how one Streaming source signs in, mirroring
/// Music/Video: guest where the public side exists, a
/// real sign-in where the service offers one, and no
/// forced guest where an account is required.
enum StreamingSignInKind {
  /// Public results load without an account; sign-in is
  /// optional (Picarto/Twitch/YouTube/Kick discovery).
  guestOptional,

  /// Own server/instance: URL plus credential/API key
  /// inside the app (Jellyfin, Nextcloud, Navidrome,
  /// Ampache/Subsonic, Anivexa, Lustpress).
  ownServer,

  /// No usable public side: an account/credential is
  /// required, so no guest is offered.
  accountRequired,
}

StreamingSignInKind streamingSignInKind(StreamingSource source) {
  if (source.isOwnServer) return StreamingSignInKind.ownServer;
  return switch (source.kind) {
    StreamingSourceKind.picarto ||
    StreamingSourceKind.twitch ||
    StreamingSourceKind.kick ||
    StreamingSourceKind.youtube ||
    StreamingSourceKind.bilibili ||
    StreamingSourceKind.vimeo ||
    StreamingSourceKind.dailymotion ||
    StreamingSourceKind.odysee ||
    StreamingSourceKind.animeav1 ||
    StreamingSourceKind.animefenix => StreamingSignInKind.guestOptional,
    _ =>
      streamingPreset(source.kind).authOptions.contains('none')
          ? StreamingSignInKind.guestOptional
          : StreamingSignInKind.accountRequired,
  };
}

bool streamingGuestAllowed(StreamingSource source) =>
    streamingSignInKind(source) == StreamingSignInKind.guestOptional;

/// §665: modes a Streaming source honestly offers, like
/// Music/Video. New/Home always; Follows only where a
/// real followed-streams route exists (Twitch Helix with
/// token + user ID); Bookmarks/Watch Later are the local
/// personal copies sent from this source. Nothing is
/// faked for sources without the route.
enum StreamingBrowseMode { newStreams, follows, bookmarks, watchLater }

List<StreamingBrowseMode> streamingModesFor(StreamingSource source) => [
  StreamingBrowseMode.newStreams,
  if (source.kind == StreamingSourceKind.twitch &&
      source.isSignedIn &&
      source.username.trim().isNotEmpty)
    StreamingBrowseMode.follows,
  StreamingBrowseMode.bookmarks,
  StreamingBrowseMode.watchLater,
];

/// §665: by default a Streaming source shows only
/// videos / live streams / episodes — never images,
/// text or music that leaked into its results. Folders
/// stay so own-server libraries can be walked.
bool streamingEntryVisible(StreamingEntry entry, {required bool hideNsfw}) =>
    (entry.isFolder ||
        (entry.mediaKind == PlaylistMediaKind.video &&
            entry.playlistSourceKind == PlaylistSourceKind.streaming)) &&
    (!hideNsfw || !entry.nsfw);

/// §665: strip credential-bearing query parameters
/// before a link is kept in the personal folder or
/// shared. The original page link stays.
String streamingSanitizedUrl(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasScheme) return raw.trim();
  const Set<String> secretParams = {
    'api_key',
    'apikey',
    'key',
    'token',
    'access_token',
    'auth',
    'password',
    'secret',
    'sig',
    'signature',
  };
  final Map<String, String> query = {
    for (final MapEntry<String, String> entry in uri.queryParameters.entries)
      if (!secretParams.contains(entry.key.toLowerCase()))
        entry.key: entry.value,
  };
  return uri.replace(userInfo: '', queryParameters: query).toString();
}

/// §665: the personal-folder copy of one Streaming
/// result, created only by the explicit “Send to
/// personal folder” action. Origin host, thumbnail and
/// the sanitized original link travel with it; a
/// credential URL never does (null instead).
PlaylistItem? streamingPersonalItem(
  StreamingEntry entry, {
  required StreamingSource source,
  bool watchLater = false,
}) {
  if (entry.isFolder || entry.secretUrl || entry.isLive) return null;
  return PlaylistItem(
    title: entry.title,
    mediaKind: entry.mediaKind,
    sourceKind: entry.playlistSourceKind,
    artist: source.name,
    sourceHost: Uri.tryParse(source.baseUrl)?.host ?? '',
    url: streamingSanitizedUrl(streamingResolvedUrl(entry.url)),
    thumbnailUrl: entry.thumbnailUrl,
    nsfw: entry.nsfw,
    watchLater: watchLater,
    tags: [
      switch (entry.playlistSourceKind) {
        PlaylistSourceKind.podcast => 'podcast',
        PlaylistSourceKind.radio => 'radio',
        _ => 'streaming',
      },
      if (source.name.trim().isNotEmpty) source.name.trim(),
    ],
  );
}

/// §674: explicit “Send to Videos” / “Send to Music”
/// from a Streaming result (YouTube video → Videos,
/// audio → Music). Nothing enters Personal/Videos/Music
/// automatically; only this action copies it, keeping
/// origin, thumbnail and the sanitized original link.
/// The copy is a link item so the Videos/Music section
/// filters show it there, tagged with its origin.
PlaylistItem? streamingSectionItem(
  StreamingEntry entry, {
  required StreamingSource source,
  required PlaylistMediaKind target,
}) {
  if (entry.isFolder || entry.secretUrl || entry.isLive) return null;
  if (entry.mediaKind != target) return null;
  return PlaylistItem(
    title: entry.title,
    mediaKind: target,
    sourceKind: PlaylistSourceKind.link,
    artist: source.name,
    sourceHost: Uri.tryParse(source.baseUrl)?.host ?? '',
    url: streamingSanitizedUrl(streamingResolvedUrl(entry.url)),
    thumbnailUrl: entry.thumbnailUrl,
    nsfw: entry.nsfw,
    tags: [
      target == PlaylistMediaKind.video ? 'videos' : 'music',
      'streaming',
      if (source.name.trim().isNotEmpty) source.name.trim(),
    ],
  );
}

/// §674: Follow route matrix. Real Follow only where
/// a verified write route exists (YouTube subscriptions
/// with OAuth); Picarto/Twitch/Kick have no verified
/// follow-write route here, so they get local Subscribe
/// only — never a fake Follow. No session: Subscribe.
/// §674: creators in these Streaming categories may be
/// sent to Podcast; their lives stay in Streaming and
/// VOD/episodes land in Podcast.
bool streamingCreatorPodcastCategory(String category) => const {
  'just chatting',
  'asmr',
  'podcast',
}.contains(category.trim().toLowerCase());

bool streamingCanFollowCreator(StreamingSource source) =>
    source.kind == StreamingSourceKind.youtube &&
    source.authKind == 'oauth' &&
    source.secret.isNotEmpty;

bool streamingCanLikeAtOrigin(StreamingSource source) =>
    streamingCanFollowCreator(source);

String twitchOAuthAuthorizeUrl({String state = ''}) =>
    Uri.https('id.twitch.tv', '/oauth2/authorize', {
      'client_id': twitchOAuthClientId,
      'redirect_uri': twitchOAuthRedirect,
      'response_type': 'token',
      'scope': 'user:read:follows',
      if (state.isNotEmpty) 'state': state,
    }).toString();

/// Kick needs a registered callback before its authorize
/// flow can finish; Okami has not chosen one and neither
/// GitHub nor okamiarata.xyz may be assumed. This builder
/// is only usable once that callback exists.
String? kickOAuthAuthorizeUrl({
  required String? redirectUri,
  required String codeChallenge,
  String state = '',
}) {
  if (redirectUri == null || redirectUri.trim().isEmpty) return null;
  return Uri.https('id.kick.com', '/oauth/authorize', {
    'client_id': kickOAuthClientId,
    'redirect_uri': redirectUri.trim(),
    'response_type': 'code',
    'scope': 'user:read channel:read',
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
    if (state.isNotEmpty) 'state': state,
  }).toString();
}

Object? _jsonBody(Object? data) => data is String ? jsonDecode(data) : data;

List<Map<dynamic, dynamic>> _mapRows(Object? data, List<String> keys) {
  final Object? body = _jsonBody(data);
  Object? rows = body;
  if (body is Map) {
    for (final String key in keys) {
      if (body[key] is List) {
        rows = body[key];
        break;
      }
      if (body[key] is Map) {
        final Map<dynamic, dynamic> nested = body[key] as Map;
        for (final String inner in keys) {
          if (nested[inner] is List) {
            rows = nested[inner];
            break;
          }
        }
        if (rows is List) break;
      }
    }
  }
  return [
    if (rows is List)
      for (final Object? row in rows)
        if (row is Map) row,
    if (rows is Map && rows.isNotEmpty) rows,
  ];
}

String _pick(Map<dynamic, dynamic> row, List<String> keys) {
  for (final String key in keys) {
    final Object? value = row[key];
    if (value != null && '$value'.trim().isNotEmpty) return '$value'.trim();
    if (value is Map) {
      final String nested = _pick(value, const [
        'url',
        'web',
        'large',
        'medium',
        'small',
        'name',
        'title',
      ]);
      if (nested.isNotEmpty) return nested;
    }
  }
  return '';
}

bool _truthy(Object? value) =>
    value == true || value == 1 || '$value'.toLowerCase() == 'true';

/// §662 Picarto live channels from the official public
/// API. Playback stays on the official channel page; the
/// API list is discovery/feed data, not a scraped stream.
List<StreamingEntry> parsePicartoOnline(Object? data, StreamingSource source) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const [
      'data',
      'channels',
      'online',
      'results',
    ]))
      if (_pick(row, const ['name', 'channel', 'username']).isNotEmpty)
        StreamingEntry(
          title: [
            _pick(row, const ['name', 'channel', 'username']),
            _pick(row, const ['title', 'stream_title']),
          ].where((part) => part.isNotEmpty).join(' — '),
          url:
              'https://picarto.tv/${Uri.encodeComponent(_pick(row, const ['name', 'channel', 'username']))}',
          thumbnailUrl: _pick(row, const [
            'thumbnail',
            'thumbnails',
            'preview',
            'avatar',
          ]),
          isLive: true,
          nsfw:
              source.nsfw ||
              _truthy(row['adult']) ||
              _truthy(row['nsfw']) ||
              _truthy(row['is_adult']),
        ),
  ];
}

Future<List<StreamingEntry>> _browsePicarto(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Uri? uri = Uri.tryParse(source.baseUrl.trim());
  final List<String> segments =
      uri?.pathSegments.where((part) => part.isNotEmpty).toList() ?? const [];
  final bool explore =
      source.baseUrl.trim().isEmpty ||
      segments.isEmpty ||
      segments.first == 'explore';
  final Dio client = dio ?? Dio();
  final Options options = Options(
    headers: {
      'Accept': 'application/json',
      if (source.secret.isNotEmpty) 'Authorization': 'Bearer ${source.secret}',
    },
  );
  if (!explore) {
    final String channel = segments.first;
    final Response<Object?> response = await client.get<Object?>(
      'https://api.picarto.tv/api/v1/channel/name/${Uri.encodeComponent(channel)}',
      options: options,
    );
    final List<StreamingEntry> entries = parsePicartoOnline(
      response.data,
      source,
    );
    if (entries.isNotEmpty) return entries;
  }
  final Response<Object?> response = await client.get<Object?>(
    'https://api.picarto.tv/api/v1/online',
    queryParameters: {'adult': source.nsfw, 'gaming': false},
    options: options,
  );
  return parsePicartoOnline(response.data, source);
}

List<StreamingEntry> parseTwitchStreams(Object? data, StreamingSource source) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const ['data']))
      if (_pick(row, const ['user_login', 'user_name']).isNotEmpty)
        StreamingEntry(
          title: [
            _pick(row, const ['user_name', 'user_login']),
            _pick(row, const ['title']),
          ].where((part) => part.isNotEmpty).join(' — '),
          url:
              'https://www.twitch.tv/${Uri.encodeComponent(_pick(row, const ['user_login', 'user_name']))}',
          thumbnailUrl: _pick(row, const [
            'thumbnail_url',
          ]).replaceAll('{width}', '640').replaceAll('{height}', '360'),
          nsfw: source.nsfw || _truthy(row['is_mature']),
          isLive: true,
          category: _pick(row, const ['game_name', 'category']),
        ),
  ];
}

Future<List<StreamingEntry>> _browseTwitch(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
}) async {
  if (source.secret.isEmpty) {
    return [
      StreamingEntry(
        title: source.name,
        url: source.baseUrl.trim().isEmpty
            ? 'https://www.twitch.tv/directory'
            : source.baseUrl.trim(),
        nsfw: source.nsfw,
      ),
    ];
  }
  // §665: Follows is the real Helix followed-streams
  // route (token + user ID in Username), never a local
  // list dressed up as follows.
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    follows
        ? 'https://api.twitch.tv/helix/streams/followed'
        : 'https://api.twitch.tv/helix/streams',
    queryParameters: {
      'first': 50,
      if (follows) 'user_id': source.username.trim(),
    },
    options: Options(
      headers: {
        'Authorization': 'Bearer ${source.secret}',
        'Client-Id': twitchOAuthClientId,
      },
    ),
  );
  return parseTwitchStreams(response.data, source);
}

List<StreamingEntry> parseKickLivestreams(
  Object? data,
  StreamingSource source,
) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const [
      'data',
      'livestreams',
      'results',
    ]))
      if (_pick(row, const ['slug', 'channel_slug', 'username']).isNotEmpty ||
          row['channel'] is Map)
        StreamingEntry(
          title: [
            _pick(row, const ['slug', 'channel_slug', 'username']),
            if (row['channel'] is Map)
              _pick(row['channel'] as Map, const ['slug', 'username', 'name']),
            _pick(row, const ['stream_title', 'title', 'session_title']),
          ].where((part) => part.isNotEmpty).join(' — '),
          url:
              'https://kick.com/${Uri.encodeComponent(_pick(row, const ['slug', 'channel_slug', 'username']).isNotEmpty ? _pick(row, const ['slug', 'channel_slug', 'username']) : _pick(row['channel'] as Map, const ['slug', 'username']))}',
          thumbnailUrl: _pick(row, const [
            'thumbnail',
            'thumbnail_url',
            'profile_picture',
          ]),
          nsfw: source.nsfw || _truthy(row['is_mature']),
          isLive: true,
        ),
  ];
}

Future<List<StreamingEntry>> _browseKick(
  StreamingSource source, {
  Dio? dio,
}) async {
  if (source.secret.isEmpty) {
    return [
      StreamingEntry(
        title: source.name,
        url: source.baseUrl.trim().isEmpty
            ? 'https://kick.com'
            : source.baseUrl.trim(),
        nsfw: source.nsfw,
      ),
    ];
  }
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    'https://api.kick.com/public/v2/livestreams',
    queryParameters: {'limit': 50},
    options: Options(headers: {'Authorization': 'Bearer ${source.secret}'}),
  );
  return parseKickLivestreams(response.data, source);
}

/// §663 Anivexa self-hosted: base URL is the user's own
/// instance, Username is the AniList ID. Episode rows are
/// flattened defensively because provider payloads vary;
/// watch URLs use Anivexa's documented route shape.
List<StreamingEntry> parseAnivexaEpisodes(
  Object? data,
  StreamingSource source,
) {
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final String anilistId = source.username.trim();
  final List<StreamingEntry> entries = [];
  void visit(Object? node, String provider) {
    if (node is List) {
      for (final Object? item in node) {
        visit(item, provider);
      }
      return;
    }
    if (node is! Map) return;
    final Map<dynamic, dynamic> row = node;
    final String rowProvider = _pick(row, const ['provider', 'source']);
    final String effectiveProvider = rowProvider.isNotEmpty
        ? rowProvider
        : provider;
    final String episode = _pick(row, const [
      'episode',
      'number',
      'ep',
      'episodeNumber',
    ]);
    final String title = _pick(row, const ['title', 'name']);
    final String direct = _pick(row, const ['url', 'stream', 'streamUrl']);
    if (episode.isNotEmpty && effectiveProvider.isNotEmpty) {
      entries.add(
        StreamingEntry(
          title: title.isNotEmpty
              ? '$effectiveProvider — $title'
              : '$effectiveProvider — Episode $episode',
          url: direct.startsWith('http')
              ? direct
              : '$base/watch/$effectiveProvider/$anilistId/sub/$effectiveProvider-$episode',
          thumbnailUrl: _pick(row, const ['thumbnail', 'image', 'poster']),
          nsfw: source.nsfw,
        ),
      );
      return;
    }
    for (final MapEntry<dynamic, dynamic> entry in row.entries) {
      final String key = '${entry.key}';
      if (entry.value is List || entry.value is Map) {
        visit(entry.value, key == 'data' || key == 'episodes' ? provider : key);
      }
    }
  }

  visit(_jsonBody(data), '');
  return entries;
}

Future<List<StreamingEntry>> _browseAnivexa(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final String id = source.username.trim();
  if (!base.startsWith('http') || int.tryParse(id) == null) {
    throw const FormatException(
      'Enter your Anivexa instance URL and an AniList ID in Username.',
    );
  }
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    '$base/episodes/$id',
  );
  return parseAnivexaEpisodes(response.data, source);
}

List<StreamingEntry> parseAnimeAv1Results(
  Object? data,
  StreamingSource source,
) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const [
      'data',
      'results',
      'animes',
    ]))
      if (_pick(row, const ['title', 'name', 'slug']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['title', 'name', 'slug']),
          url: _pick(row, const ['url']).startsWith('http')
              ? _pick(row, const ['url'])
              : 'https://animeav1.com/media/${Uri.encodeComponent(_pick(row, const ['slug']))}',
          thumbnailUrl: _pick(row, const [
            'poster',
            'cover',
            'image',
            'thumbnail',
          ]),
          nsfw: source.nsfw,
        ),
  ];
}

Future<List<StreamingEntry>> _browseAnimeAv1(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String query = source.baseUrl.trim();
  final Dio client = dio ?? Dio();
  final Response<Object?> response = query.isEmpty || query == 'latest'
      ? await client.get<Object?>(
          'https://animeav1.ahmedrangel.com/api/list/latest-episodes',
        )
      : await client.get<Object?>(
          'https://animeav1.ahmedrangel.com/api/search',
          queryParameters: {'query': query},
        );
  return parseAnimeAv1Results(response.data, source);
}

/// §664 Lustpress self-hosted R18: Username chooses the
/// site, the URL field is search terms when it is not the
/// instance URL itself. Instance URL goes in Name? No:
/// baseUrl is `instance|terms` or just instance + terms in
/// Username is avoided; see preset note. Supported input:
/// baseUrl = instance URL, username = site, and search
/// terms after `#` in baseUrl.
List<StreamingEntry> parseLustpressResults(
  Object? data,
  StreamingSource source,
) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const [
      'data',
      'results',
      'videos',
      'search',
    ]))
      if (_pick(row, const ['title', 'name', 'link', 'video']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['title', 'name']).isEmpty
              ? source.name
              : _pick(row, const ['title', 'name']),
          url: _pick(row, const ['video', 'embed', 'link', 'url']),
          thumbnailUrl: _pick(row, const [
            'thumbnail',
            'image',
            'poster',
            'bigimg',
          ]),
          nsfw: true,
        ),
  ].where((entry) => entry.url.startsWith('http')).toList();
}

Future<List<StreamingEntry>> _browseLustpress(
  StreamingSource source, {
  Dio? dio,
}) async {
  final List<String> parts = source.baseUrl.split('#');
  final String base = parts.first.replaceAll(RegExp(r'/+$'), '');
  final String terms = parts.length > 1 ? parts.sublist(1).join('#') : '';
  const Set<String> sites = {
    'pornhub',
    'xnxx',
    'redtube',
    'xvideos',
    'xhamster',
    'youporn',
    'eporner',
    'txxx',
  };
  final String site = source.username.trim().toLowerCase();
  if (!base.startsWith('http') || !sites.contains(site)) {
    throw const FormatException(
      'Enter your Lustpress instance URL (add #search terms) and a site in Username.',
    );
  }
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    terms.trim().isEmpty ? '$base/$site/random' : '$base/$site/search',
    queryParameters: terms.trim().isEmpty ? null : {'key': terms.trim()},
  );
  return parseLustpressResults(response.data, source);
}

List<StreamingEntry> parseYouTubeApiSearch(
  Object? data,
  StreamingSource source,
) {
  final List<StreamingEntry> entries = [];
  for (final Map<dynamic, dynamic> row in _mapRows(data, const ['items'])) {
    final Object? id = row['id'];
    final String videoId = id is Map ? '${id['videoId'] ?? ''}' : '';
    if (videoId.isEmpty) continue;
    final Map<dynamic, dynamic> snippet = row['snippet'] is Map
        ? row['snippet'] as Map
        : const {};
    final Object? thumbs = snippet['thumbnails'];
    final String thumbnail = thumbs is Map
        ? _pick(thumbs, const ['high', 'medium', 'default'])
        : '';
    entries.add(
      StreamingEntry(
        title: _pick(snippet, const ['title']).isEmpty
            ? 'YouTube video'
            : _pick(snippet, const ['title']),
        url: 'https://www.youtube-nocookie.com/embed/$videoId',
        mediaKind: source.category == MultimediaSourceCategory.music
            ? PlaylistMediaKind.audio
            : PlaylistMediaKind.video,
        thumbnailUrl: thumbnail,
        nsfw: source.nsfw,
        isLive:
            '${snippet['liveBroadcastContent'] ?? ''}' == 'live' ||
            '${snippet['liveBroadcastContent'] ?? ''}' == 'upcoming',
      ),
    );
  }
  return entries;
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/data/post.dart' show Rating;
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/data/file_listing.dart';
import 'package:e1547/shared/data/hosts.dart' show isIwiftpHost;
import 'package:e1547/shared/data/komga.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/picarto_feed.dart'
    show picartoLiveThumbnailUrl;
import 'package:e1547/studio/data/playlist.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// §700: every Streaming browse fetch times out — a
/// source that never answers (HentaiLa catalogue,
/// Okami 2026-12-18 19:57 CST) left the hexagon
/// spinning forever because a bare Dio has no timeouts.
Dio streamingDio() => Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
  ),
);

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
  // §690: AnimeFenix is gone (Okami: no longer active) —
  // no preset in any list. The kind stays only so a
  // saved account row still loads instead of breaking.
  animefenix,
  ampache,
  subsonic,
  navidrome,
  iwara,
  kick,
  anivexa,
  // §691: AnimeAV1 presets/defaults removed (Okami:
  // Anikoto instead); kind stays for saved accounts.
  animeav1,
  anikoto,
  animeonsen,
  // §692: AniPM (anipm.pk), Okami's last anime option.
  anipm,
  hentaiser,
  murrtube,
  lustpress,
  jable,
  missav,
  supjav,
  huangguo,
  // §677: Komga gets its own kind; sharing `custom`
  // made streamingPreset(custom) return Komga.
  komga,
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

  /// §707: Multimedia and Streaming are separate
  /// modes with separate source lists.
  bool get isStreamingModeCategory =>
      this == MultimediaSourceCategory.streaming;

  String get addOneLabel => switch (this) {
    MultimediaSourceCategory.music => 'Add music source',
    MultimediaSourceCategory.radio => 'Add radio source',
    MultimediaSourceCategory.podcast => 'Add podcast source',
    MultimediaSourceCategory.video => 'Add video source',
    MultimediaSourceCategory.streaming => 'Add streaming source',
  };
}

/// §707: categories offered by each Multimedia variant.
const List<MultimediaSourceCategory> multimediaModeCategories = [
  MultimediaSourceCategory.music,
  MultimediaSourceCategory.radio,
  MultimediaSourceCategory.podcast,
  MultimediaSourceCategory.video,
];
const List<MultimediaSourceCategory> streamingModeCategories = [
  MultimediaSourceCategory.streaming,
];

bool multimediaCategoryAllowed(
  MultimediaSourceCategory category,
  List<MultimediaSourceCategory>? allowed,
) => allowed == null || allowed.contains(category);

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

  /// §690: icon URL for preset tiles / Add account.
  /// A defaultUrl that is not a URL (a prefilled search
  /// term like 'latest') has no host; feeding it
  /// to the favicon crashed the tile with RangeError on
  /// Okami's tablet (installed build) and squeezed the
  /// Add account title vertical. Empty means the
  /// hexagon placeholder — never a fabricated host.
  String get faviconUrl =>
      (Uri.tryParse(defaultUrl)?.host.isNotEmpty ?? false) ? defaultUrl : '';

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
    note:
        'Official Jellyfin API. Server URL plus your Jellyfin username and password (an API key with the user ID also works).',
    authOptions: ['api-key', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.nextcloud,
    category: MultimediaSourceCategory.streaming,
    name: 'Nextcloud',
    group: 'My servers',
    note:
        'Your Nextcloud server URL plus username and app password '
        '(account password works where the server allows it).',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.webdav,
    category: MultimediaSourceCategory.streaming,
    name: 'WebDAV',
    group: 'My servers',
    note: 'Browse and play audio/video from a WebDAV server.',
    authOptions: ['none', 'web', 'pat', 'oauth'],
  ),
  // §679 test source (Okami): the public iwiftp.yerf.org
  // copyparty archive — guest folders with audio/video
  // (and texts/images/PDFs for Gallery/Fiction), plus its
  // ~search API. Adult archive: NSFW preset, hidden while
  // NSFW is off.
  StreamingPreset(
    kind: StreamingSourceKind.webdav,
    category: MultimediaSourceCategory.streaming,
    name: iwiftpName,
    group: 'My servers',
    note:
        'Public test archive (copyparty): guest folders, '
        'audio/video here, search over the whole archive.',
    nsfw: true,
    authOptions: ['none'],
    defaultUrl: iwiftpBaseUrl,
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
    authOptions: ['none', 'web', 'oauth'],
    defaultUrl: 'https://picarto.tv/explore/stream',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.video,
    name: 'YouTube',
    defaultUrl: 'https://www.youtube.com',
    group: 'External',
    note:
        'RSS/embed without a key; optional own YouTube Data API key for search. OAuth scope prepared, no secret bundled.',
    authOptions: ['none', 'web', 'api-key', 'oauth'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bilibili,
    category: MultimediaSourceCategory.video,
    name: 'Bilibili',
    defaultUrl: 'https://www.bilibili.com',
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
    authOptions: ['none', 'web', 'oauth'],
    defaultUrl: 'https://www.twitch.tv/directory/all',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.vimeo,
    category: MultimediaSourceCategory.video,
    name: 'Vimeo',
    defaultUrl: 'https://vimeo.com',
    group: 'External',
    note: 'Official Vimeo player embed.',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.soundcloud,
    category: MultimediaSourceCategory.music,
    name: 'SoundCloud',
    defaultUrl: 'https://soundcloud.com',
    group: 'External',
    note: 'Official track/set page and embed links.',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bandcamp,
    category: MultimediaSourceCategory.music,
    name: 'Bandcamp',
    defaultUrl: 'https://bandcamp.com',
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
    defaultUrl: 'https://open.spotify.com',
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
  // §693 (Okami 2026-12-18): LISTEN.moe anime/J-pop and
  // K-pop radio. Guest: streams + now-playing WebSocket
  // are public (docs: LISTEN-moe/documentation); the
  // account API token is only for account features, so
  // no API key field. MP3 fallback stream (official,
  // ICY titles); rich song/cover from the gateway WS.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'LISTEN.moe J-Pop',
    group: 'Radio',
    note:
        'Anime and J-pop radio; live song and album cover '
        'from the LISTEN.moe gateway. No account needed.',
    defaultUrl: 'https://listen.moe/fallback',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'LISTEN.moe K-Pop',
    group: 'Radio',
    note:
        'K-pop radio; live song and album cover '
        'from the LISTEN.moe gateway. No account needed.',
    defaultUrl: 'https://listen.moe/kpop/fallback',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.music,
    name: 'YouTube Music',
    group: 'External',
    note:
        'music.youtube.com channel/playlist/song URL; official YouTube feed/embed under the hood, search with your own API key. No YouTube Music API is faked.',
    authOptions: ['none', 'web', 'api-key', 'oauth'],
    defaultUrl: 'https://music.youtube.com',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.tiktok,
    category: MultimediaSourceCategory.video,
    name: 'TikTok',
    defaultUrl: 'https://www.tiktok.com',
    authOptions: ['none', 'web'],
    group: 'External',
    note: 'Creator/video page or official embed; no account scraping.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.dailymotion,
    category: MultimediaSourceCategory.video,
    name: 'Dailymotion',
    defaultUrl: 'https://www.dailymotion.com',
    authOptions: ['none', 'web'],
    group: 'External',
    note:
        'Channel/video page; playback needs a Dailymotion Player ID, otherwise official page.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.okru,
    category: MultimediaSourceCategory.video,
    name: 'OK.ru',
    defaultUrl: 'https://ok.ru',
    authOptions: ['none', 'web'],
    group: 'External',
    note: 'Video page/embed where the service allows it.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.odysee,
    category: MultimediaSourceCategory.video,
    name: 'Odysee',
    defaultUrl: 'https://odysee.com',
    authOptions: ['none', 'web'],
    group: 'External',
    note: 'Channel/video page or official embed.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.pornhub,
    category: MultimediaSourceCategory.video,
    name: 'Pornhub',
    defaultUrl: 'https://www.pornhub.com',
    group: 'Adult / NSFW',
    note: 'Official page/embed only; age/account rules stay with the service.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaila,
    category: MultimediaSourceCategory.video,
    name: 'HentaiLa',
    defaultUrl: 'https://hentaila.com',
    group: 'Adult / NSFW',
    note: 'Page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hanime,
    category: MultimediaSourceCategory.video,
    name: 'Hanime',
    defaultUrl: 'https://hanime.tv',
    group: 'Adult / NSFW',
    note: 'Guest page/embed; optional web session. Hanime has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiHaven,
    category: MultimediaSourceCategory.video,
    name: 'Hentai Haven',
    defaultUrl: 'https://hentaihaven.xxx',
    group: 'Adult / NSFW',
    note: 'Page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaila,
    category: MultimediaSourceCategory.streaming,
    name: 'HentaiLa',
    defaultUrl: 'https://hentaila.com',
    group: 'Adult / NSFW',
    note: 'Streaming page/embed; sign-in stays with the service.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hanime,
    category: MultimediaSourceCategory.streaming,
    name: 'Hanime',
    defaultUrl: 'https://hanime.tv',
    group: 'Adult / NSFW',
    note:
        'Guest streaming page/embed; optional web session. Hanime has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.ampache,
    // §677: music servers live in Music, not Streaming.
    category: MultimediaSourceCategory.music,
    name: 'Ampache',
    group: 'My servers',
    note:
        'Your Ampache server API; username and password/app password stay local.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.subsonic,
    // §677: music servers live in Music, not Streaming.
    category: MultimediaSourceCategory.music,
    name: 'Subsonic',
    group: 'My servers',
    note: 'Subsonic API server; username and password stay local.',
    authOptions: ['web', 'pat'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.navidrome,
    // §677: music servers live in Music, not Streaming.
    category: MultimediaSourceCategory.music,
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
    defaultUrl: 'https://www.iwara.tv',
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
    authOptions: ['none', 'web', 'oauth'],
    defaultUrl: 'https://kick.com/browse',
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
    kind: StreamingSourceKind.anikoto,
    category: MultimediaSourceCategory.video,
    name: 'Anikoto',
    group: 'External',
    note:
        'Anime with subtitles in many languages and English dub where available; guest home/search, episodes open embedded.',
    defaultUrl: 'https://anikoto.cz/latest-updated',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animeonsen,
    category: MultimediaSourceCategory.video,
    name: 'AnimeOnsen',
    group: 'External',
    note:
        'Backup anime source if Anikoto fails; guest page/embed with subtitles where the site offers them.',
    defaultUrl: 'https://www.animeonsen.xyz',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.anipm,
    category: MultimediaSourceCategory.video,
    name: 'AniPM',
    group: 'External',
    note:
        'Last-resort anime source (ani.pm); guest home/search, sub/dub where available, episodes open embedded.',
    defaultUrl: 'https://anipm.pk',
    authOptions: ['none', 'web'],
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
  // design with only Streaming presets — YouTube/
  // anime stream here too, NSFW anime behind the gate.
  StreamingPreset(
    kind: StreamingSourceKind.youtube,
    category: MultimediaSourceCategory.streaming,
    name: 'YouTube',
    group: 'External',
    note:
        'Live and videos via RSS/embed without a key; optional own YouTube Data API key for search.',
    authOptions: ['none', 'web', 'api-key', 'oauth'],
    defaultUrl: 'https://www.youtube.com',
  ),
  // §677: Komga is Gallery only (Okami) — no Streaming
  // preset; saved Komga accounts still open.
  StreamingPreset(
    kind: StreamingSourceKind.anivexa,
    category: MultimediaSourceCategory.streaming,
    name: 'Anivexa (self-hosted)',
    group: 'Anime',
    note:
        'Your own Anivexa instance URL plus an AniList ID in Username; episodes by provider, no bundled instance.',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.anikoto,
    category: MultimediaSourceCategory.streaming,
    name: 'Anikoto',
    group: 'Anime',
    note:
        'Anime streaming, subtitles in many languages and English dub where available; search sub:<terms> or dub:<terms>.',
    defaultUrl: 'https://anikoto.cz/latest-updated',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.animeonsen,
    category: MultimediaSourceCategory.streaming,
    name: 'AnimeOnsen',
    group: 'Anime',
    note:
        'Backup anime streaming if Anikoto fails; guest page/embed, episodes open embedded.',
    defaultUrl: 'https://www.animeonsen.xyz',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.anipm,
    category: MultimediaSourceCategory.streaming,
    name: 'AniPM',
    group: 'Anime',
    note:
        'Last-resort anime streaming (ani.pm); guest page/embed, episodes open embedded with sub/dub choice.',
    defaultUrl: 'https://anipm.pk',
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiHaven,
    category: MultimediaSourceCategory.streaming,
    name: 'Hentai Haven',
    defaultUrl: 'https://hentaihaven.xxx',
    group: 'Adult / NSFW',
    note: 'Streaming page/embed only; no login or paywall bypass.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  // §721: TikTok Live and Bilibili Video stream in
  // Streaming mode too (Okami 2026-12-19); TikTok's
  // Video preset stays in Multimedia Video.
  StreamingPreset(
    kind: StreamingSourceKind.tiktok,
    category: MultimediaSourceCategory.streaming,
    name: 'TikTok Live',
    group: 'External',
    note: 'Live streams; website session for Following.',
    authOptions: ['none', 'web'],
    defaultUrl: 'https://www.tiktok.com/live',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.bilibili,
    category: MultimediaSourceCategory.streaming,
    name: 'Bilibili',
    group: 'External',
    note: 'Bilibili Video; website session for Following/Favourites.',
    authOptions: ['none', 'web'],
    defaultUrl: 'https://www.bilibili.com',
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

/// §690: total lookup. A kind with no preset left
/// (AnimeFenix removed, Komga Gallery-only) falls back
/// to the Custom preset instead of throwing, so a saved
/// account of that kind still opens, edits and exports.
StreamingPreset streamingPreset(StreamingSourceKind kind) =>
    streamingPresets.firstWhere(
      (preset) => preset.kind == kind,
      orElse: () => streamingPresets.firstWhere(
        (preset) => preset.kind == StreamingSourceKind.custom,
      ),
    );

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
    // §690: a saved AnimeFenix row from before the
    // category column keeps its Video home (its first
    // preset was Video) instead of drifting sections.
    categoryOverride:
        MultimediaSourceCategory.values
            .where((c) => c.name == row['category'])
            .firstOrNull ??
        (row['kind'] == 'animefenix' || row['kind'] == 'animeav1'
            ? MultimediaSourceCategory.video
            : null),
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
    StreamingSourceKind.komga ||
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
    this.author = '',
    this.avatarUrl = '',
    this.needsSignIn = false,
    this.creatorId = '',
    this.originId = '',
    this.isGroupFolder = false,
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

  /// §677: creator/channel author row for Feed-style
  /// cards (Picarto guest cards showed no preview or
  /// avatar). Empty when the source does not name one.
  final String author;
  final String avatarUrl;

  /// §677: tapping asks to sign in (guest Twitch
  /// directory has no real channels without a token)
  /// instead of handing a web page to the player.
  final bool needsSignIn;
  final String creatorId;
  final String originId;

  /// §705: a season folder (or an internal series
  /// folder grouped from a hentai listing) — navigation
  /// only, its URL is an in-app group path, never saved,
  /// shared or exported as if it were a source page.
  final bool isGroupFolder;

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

/// §705 (Okami 2026-12-18 22:03 CST): anime/hentai
/// sources nest like manga (§703 Comics folders) —
/// the anime is a cover folder (portrait tile, not a
/// Feed card), opening it shows its seasons, and a
/// season lists its episodes as cards. Anime kinds
/// already carry a real series page; hentai listings
/// carry flat episodes, grouped here by series title.
/// Adult video kinds without a series catalogue
/// (Hentaiser/Murrtube/JableTV/MissAV/SupJav/Huangguo/
/// Iwara/Lustpress page/embed) stay flat — no invented
/// series route.
enum StreamingFolderLevel { series, seasons, episodes }

bool streamingKindIsAnime(StreamingSourceKind kind) => switch (kind) {
  StreamingSourceKind.anikoto ||
  StreamingSourceKind.animeonsen ||
  StreamingSourceKind.anipm ||
  StreamingSourceKind.animeav1 ||
  StreamingSourceKind.anivexa => true,
  _ => false,
};

bool streamingKindIsHentaiSeries(StreamingSourceKind kind) => switch (kind) {
  StreamingSourceKind.hanime ||
  StreamingSourceKind.hentaila ||
  StreamingSourceKind.hentaiHaven => true,
  _ => false,
};

bool streamingKindUsesSeriesFolders(StreamingSourceKind kind) =>
    streamingKindIsAnime(kind) || streamingKindIsHentaiSeries(kind);

/// Season named by a title/URL (`Season 2`, `2nd
/// Season`, `S02E03`, `Part 2`), else the default first
/// season — a single-season anime still opens through
/// its season folder, like a one-volume manga.
String streamingSeasonLabel(String text) {
  final String t = text.toLowerCase();
  final RegExpMatch? sxe = RegExp(r'\bs(\d{1,2})e\d{1,4}\b').firstMatch(t);
  if (sxe != null) return 'Season ${int.parse(sxe.group(1)!)}';
  final RegExpMatch? season = RegExp(r'\bseason\s*(\d{1,2})\b').firstMatch(t);
  if (season != null) return 'Season ${int.parse(season.group(1)!)}';
  final RegExpMatch? ordinal = RegExp(
    r'\b(\d{1,2})(?:st|nd|rd|th)\s+season\b',
  ).firstMatch(t);
  if (ordinal != null) return 'Season ${int.parse(ordinal.group(1)!)}';
  final RegExpMatch? part = RegExp(r'\bpart\s*(\d{1,2})\b').firstMatch(t);
  if (part != null) return 'Part ${int.parse(part.group(1)!)}';
  return 'Season 1';
}

int? streamingEpisodeNumber(StreamingEntry entry) {
  final String text = '${entry.title} ${entry.url}'.toLowerCase();
  for (final RegExp pattern in [
    RegExp(r'\bs\d{1,2}e(\d{1,4})\b'),
    RegExp(r'\bepisode\s*(\d{1,4})\b'),
    RegExp(r'\bep\.?\s*(\d{1,4})\b'),
    RegExp(r'/ep-(\d{1,4})\b'),
    RegExp(r'/episode-(\d{1,4})\b'),
    RegExp(r'/media/[^/]+/(\d{1,4})\b'),
  ]) {
    final RegExpMatch? match = pattern.firstMatch(text);
    if (match != null) return int.tryParse(match.group(1)!);
  }
  return null;
}

/// Series title of one episode entry: episode/season
/// suffixes stripped, so `X Season 2 — Episode 3` and
/// `X — Episode 1` group under the one series `X` and
/// the season split happens one level down.
String streamingSeriesTitle(StreamingEntry entry) {
  String title = entry.title.trim();
  // Anivexa rows are `provider — Episode N`; the anime
  // itself is the source, handled as seasons directly.
  title = title
      .replaceAll(
        RegExp(r'\s*[—–-]\s*episode\s*\d+.*$', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'\s*\bepisode\s*\d+.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\bep\.?\s*\d+\b.*$', caseSensitive: false), '')
      .replaceAll(
        RegExp(r'\s*\bs\d{1,2}e\d{1,4}\b.*$', caseSensitive: false),
        '',
      )
      .replaceAll(
        RegExp(
          r'\s*[—–-]?\s*(?:season\s*\d+|\d+(?:st|nd|rd|th)\s+season|part\s*\d+)\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'\s+#\d+\s*$'), '')
      .trim();
  return title.isEmpty ? entry.title.trim() : title;
}

String streamingSeriesKey(StreamingEntry entry) => streamingSeriesTitle(
  entry,
).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Real series page of an anime episode URL, when the
/// source's URL shape carries it; null for hentai
/// listings (grouped by title through an internal
/// group path instead — no series route invented).
String? streamingSeriesUrlForEpisode(StreamingSourceKind kind, String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return null;
  final List<String> seg = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  return switch (kind) {
    StreamingSourceKind.anikoto =>
      seg.length >= 2 && seg[0] == 'watch'
          ? 'https://anikototv.bz/watch/${seg[1]}'
          : null,
    StreamingSourceKind.anipm =>
      seg.length >= 2 && seg[0] == 'anime'
          ? 'https://anipm.pk/anime/${seg[1]}'
          : null,
    StreamingSourceKind.animeonsen =>
      seg.isNotEmpty && (seg[0] == 'watch' || seg[0] == 'details')
          ? 'https://www.animeonsen.xyz/details/${seg[1]}'
          : null,
    StreamingSourceKind.animeav1 =>
      seg.length >= 2 && seg[0] == 'ver'
          ? 'https://animeav1.com/media/'
                '${seg[1].replaceAll(RegExp(r'-\d+$'), '')}'
          : null,
    _ => null,
  };
}

/// Next page level when a folder tile is tapped:
/// series → seasons → episodes (Anivexa season folders
/// sit on its home, so a group folder there goes
/// straight to episodes).
StreamingFolderLevel streamingNextFolderLevel(
  StreamingSourceKind kind,
  StreamingFolderLevel current, {
  required bool isGroupFolder,
}) {
  if (!streamingKindUsesSeriesFolders(kind)) {
    return StreamingFolderLevel.series;
  }
  if (isGroupFolder &&
      (current == StreamingFolderLevel.seasons ||
          kind == StreamingSourceKind.anivexa)) {
    return StreamingFolderLevel.episodes;
  }
  return StreamingFolderLevel.seasons;
}

/// Internal group path for a series/season grouped
/// from a listing: which listing it came from (home,
/// follows, or this exact search) so reopening refetches
/// that listing and regroups — never a persisted or
/// shared URL.
String streamingGroupPath({
  required String origin,
  required String key,
  String query = '',
  String season = '',
}) => Uri(
  scheme: 'fluffy-series',
  host: 'open',
  queryParameters: {
    'origin': origin,
    'key': key,
    if (query.isNotEmpty) 'query': query,
    if (season.isNotEmpty) 'season': season,
  },
).toString();

bool streamingIsGroupPath(String path) => path.startsWith('fluffy-series://');

Map<String, String> streamingGroupPathParams(String path) =>
    Uri.tryParse(path)?.queryParameters ?? const {};

/// Level 1: series cover folders. Real anime folders
/// pass through (an episode of the same series in the
/// same listing does not duplicate it); flat episodes
/// group by series. [internalPathFor] builds the group
/// path for a title-grouped series key.
List<StreamingEntry> streamingSeriesFolders(
  List<StreamingEntry> entries, {
  required StreamingSourceKind kind,
  required String Function(String key) internalPathFor,
}) {
  final List<StreamingEntry> folders = [];
  final Set<String> folderUrls = {};
  final Map<String, List<StreamingEntry>> grouped = {};
  final Map<String, String> groupUrl = {};
  for (final StreamingEntry entry in entries) {
    if (entry.isFolder) {
      if (folderUrls.add(entry.url)) folders.add(entry);
      continue;
    }
    final String? seriesUrl = streamingSeriesUrlForEpisode(kind, entry.url);
    final String key = seriesUrl ?? streamingSeriesKey(entry);
    if (key.isEmpty) continue;
    grouped.putIfAbsent(key, () => []).add(entry);
    groupUrl[key] = seriesUrl ?? internalPathFor(key);
  }
  for (final MapEntry<String, List<StreamingEntry>> group in grouped.entries) {
    final String url = groupUrl[group.key]!;
    if (folderUrls.contains(url)) continue;
    final StreamingEntry first = group.value.first;
    final String thumb = group.value
        .map((entry) => entry.thumbnailUrl)
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final bool internal = streamingIsGroupPath(url);
    folders.add(
      StreamingEntry(
        title: streamingSeriesTitle(first),
        url: url,
        isFolder: true,
        isGroupFolder: internal,
        author: first.author,
        category:
            '${group.value.length} '
            '${group.value.length == 1 ? 'episode' : 'episodes'}',
        thumbnailUrl: thumb,
        nsfw: group.value.any((entry) => entry.nsfw),
        originId: first.originId,
      ),
    );
  }
  return folders;
}

/// Level 2: season folders of one series, numeric
/// order, each with its episode count and cover.
List<StreamingEntry> streamingSeasonFolders(
  List<StreamingEntry> episodes, {
  required String Function(String label) pathFor,
}) {
  final Map<String, List<StreamingEntry>> bySeason = {};
  for (final StreamingEntry episode in episodes) {
    bySeason
        .putIfAbsent(
          streamingSeasonLabel('${episode.title} ${episode.url}'),
          () => [],
        )
        .add(episode);
  }
  int rank(String label) {
    final int n = int.tryParse(label.split(' ').last) ?? 0;
    return (label.startsWith('Part') ? 1000 : 0) + n;
  }

  final List<String> labels = bySeason.keys.toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return [
    for (final String label in labels)
      StreamingEntry(
        title: label,
        url: pathFor(label),
        isFolder: true,
        isGroupFolder: true,
        author: bySeason[label]!.first.author,
        category:
            '${bySeason[label]!.length} '
            '${bySeason[label]!.length == 1 ? 'episode' : 'episodes'}',
        thumbnailUrl: bySeason[label]!
            .map((entry) => entry.thumbnailUrl)
            .firstWhere((t) => t.isNotEmpty, orElse: () => ''),
        nsfw: bySeason[label]!.any((entry) => entry.nsfw),
      ),
  ];
}

/// Level 3: one season's episodes in episode order
/// (provider duplicates keep listing order).
List<StreamingEntry> streamingEpisodesInSeason(
  List<StreamingEntry> episodes,
  String label,
) {
  final List<(int, StreamingEntry)> rows = [
    for (int i = 0; i < episodes.length; i++)
      if (label.isEmpty ||
          streamingSeasonLabel('${episodes[i].title} ${episodes[i].url}') ==
              label)
        (i, episodes[i]),
  ];
  rows.sort((a, b) {
    final int byNumber = (streamingEpisodeNumber(a.$2) ?? 1 << 30).compareTo(
      streamingEpisodeNumber(b.$2) ?? 1 << 30,
    );
    return byNumber != 0 ? byNumber : a.$1.compareTo(b.$1);
  });
  return [for (final row in rows) row.$2];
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

/// §677: own-server kinds whose base URL is a server
/// address the user types (Nextcloud/Jellyfin/Navidrome/
/// Ampache/WebDAV — Komga already normalizes in
/// shared/data/komga.dart). The typed address is almost
/// never the API root: a Nextcloud server URL must become
/// `<base>/remote.php/dav/files/<user>/` (Okami tablet
/// 2026-12-17: server URL + username/password gave a raw
/// 404), a Jellyfin web URL must drop `/web`, and so on.
/// Normalizing here, once, fixes Add, Edit, sign-in and
/// every already-saved account at browse time.
bool streamingKindIsOwnServerUrl(StreamingSourceKind kind) => switch (kind) {
  StreamingSourceKind.nextcloud ||
  StreamingSourceKind.webdav ||
  StreamingSourceKind.jellyfin ||
  StreamingSourceKind.navidrome ||
  StreamingSourceKind.subsonic ||
  StreamingSourceKind.komga ||
  StreamingSourceKind.ampache => true,
  _ => false,
};

/// §677: normalize a typed own-server address to the API
/// root that kind really answers on. Subpath installs are
/// preserved (`https://host/nextcloud` →
/// `…/nextcloud/remote.php/dav/files/<user>/`); a full
/// WebDAV URL the user pasted is kept. Returns null when
/// the address is unusable. The username is only used to
/// build the Nextcloud files path; the secret never rides
/// in the URL (userinfo is stripped).
String? normalizeOwnServerUrl(
  StreamingSourceKind kind,
  String raw, {
  String username = '',
}) {
  String text = raw.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  final Uri? uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  final List<String> segments = [
    for (final String segment in uri.pathSegments)
      if (segment.isNotEmpty) segment,
  ];
  String build(List<String> path, {bool trailingSlash = false}) {
    final String joined = path.map(Uri.encodeComponent).join('/');
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: joined.isEmpty
          ? (trailingSlash ? '/' : '')
          : '/$joined${trailingSlash ? '/' : ''}',
    ).toString();
  }

  switch (kind) {
    case StreamingSourceKind.nextcloud:
      final String user = username.trim();
      final int remote = segments.indexOf('remote.php');
      if (remote >= 0) {
        final List<String> prefix = segments.sublist(0, remote);
        final List<String> rest = segments.sublist(remote + 1);
        // Already a files WebDAV path (maybe a folder
        // inside it): keep exactly what the user gave.
        if (rest.length >= 3 && rest[0] == 'dav' && rest[1] == 'files') {
          return build(segments, trailingSlash: true);
        }
        if (user.isEmpty) {
          return build([
            ...prefix,
            'remote.php',
            'webdav',
          ], trailingSlash: true);
        }
        final List<String> inside = rest.isNotEmpty && rest[0] == 'webdav'
            ? rest.sublist(1)
            : const [];
        return build([
          ...prefix,
          'remote.php',
          'dav',
          'files',
          user,
          ...inside,
        ], trailingSlash: true);
      }
      // Web UI addresses: strip /index.php/… and a
      // trailing /apps/<app> back to the install base.
      List<String> prefix = segments;
      final int indexPhp = segments.indexOf('index.php');
      if (indexPhp >= 0) {
        prefix = segments.sublist(0, indexPhp);
      } else if (segments.length >= 2 &&
          segments[segments.length - 2] == 'apps') {
        prefix = segments.sublist(0, segments.length - 2);
      }
      if (user.isEmpty) {
        return build([...prefix, 'remote.php', 'webdav'], trailingSlash: true);
      }
      return build([
        ...prefix,
        'remote.php',
        'dav',
        'files',
        user,
      ], trailingSlash: true);
    case StreamingSourceKind.webdav:
      return build(segments, trailingSlash: true);
    case StreamingSourceKind.jellyfin:
      // §700: never repeat the domain — a pasted
      // https://host/host/web collapses to the root.
      List<String> path = [
        for (final String segment in segments)
          if (segment.toLowerCase() != uri.host.toLowerCase()) segment,
      ];
      final int web = path.indexOf('web');
      if (web >= 0) path = path.sublist(0, web);
      for (final String marker in ['Users', 'Items', 'Videos']) {
        final int at = path.indexOf(marker);
        if (at >= 0) path = path.sublist(0, at);
      }
      return build(path);
    case StreamingSourceKind.navidrome:
    case StreamingSourceKind.subsonic:
      List<String> path = segments;
      for (final String marker in ['app', 'rest']) {
        final int at = path.indexOf(marker);
        if (at >= 0) path = path.sublist(0, at);
      }
      return build(path);
    case StreamingSourceKind.ampache:
      List<String> path = segments;
      for (final String marker in [
        'server',
        'login.php',
        'index.php',
        'play',
      ]) {
        final int at = path.indexOf(marker);
        if (at >= 0) path = path.sublist(0, at);
      }
      return build(path);
    case StreamingSourceKind.komga:
      // §677: same normalization as Gallery Komga.
      return normalizeKomgaServerUrl(raw);
    default:
      return text;
  }
}

/// §677: the source with its server address normalized;
/// other kinds pass through untouched.
StreamingSource normalizedOwnServerSource(StreamingSource source) {
  if (!streamingKindIsOwnServerUrl(source.kind)) return source;
  final String? normalized = normalizeOwnServerUrl(
    source.kind,
    source.baseUrl,
    username: source.username,
  );
  return normalized == null ? source : source.copyWith(baseUrl: normalized);
}

/// §677: honest own-server failure, by cause — auth asks
/// to sign in again, a 404/wrong address asks to fix the
/// URL in Edit account, network asks to retry. Never a
/// raw DioException dump (Okami tablet 2026-12-17).
String ownServerErrorMessage(StreamingSource source, Object error) {
  final String name = streamingPreset(source.kind).name;
  final int? status = error is DioException ? error.response?.statusCode : null;
  if (status == 401 || status == 403) {
    return 'Sign-in was rejected by your $name server '
        '($status). Check the username and app password, '
        'then sign in again.';
  }
  if (status == 404) {
    return 'Your $name server answered 404 at this '
        'address. Check the server URL in Edit account'
        '${source.kind == StreamingSourceKind.nextcloud ? ' — the WebDAV path remote.php/dav/files/<user>/ is built from it automatically' : ''}.';
  }
  if (status != null) {
    return 'Your $name server answered $status. Check '
        'the server URL in Edit account, or try again.';
  }
  return 'Could not reach your $name server. Check the '
      'connection and the server URL in Edit account.';
}

/// §677: run one own-server browse/validate call,
/// translating transport failures to the honest message.
Future<T> _ownServerCall<T>(
  StreamingSource source,
  Future<T> Function() run,
) async {
  try {
    return await run();
  } on DioException catch (e) {
    throw StateError(ownServerErrorMessage(source, e));
  } on SocketException catch (e) {
    throw StateError(ownServerErrorMessage(source, e));
  }
}

/// §677: validate an own-server sign-in before it is
/// saved as Signed in — the same check Twitch got in
/// §676. Nextcloud/WebDAV accept the username plus an
/// app password (recommended) or the account password
/// where the server allows WebDAV password login; the
/// secret is only ever typed inside the app and stored
/// on this device. Returns the normalized source.
Future<StreamingSource> validateOwnServerSignIn(
  StreamingSource source, {
  Dio? dio,
}) async {
  final StreamingSource normalized = normalizedOwnServerSource(source);
  if (!streamingKindIsOwnServerUrl(source.kind)) return normalized;
  final String name = streamingPreset(source.kind).name;
  if (normalizeOwnServerUrl(
        source.kind,
        source.baseUrl,
        username: source.username,
      ) ==
      null) {
    throw StateError(
      'That $name server URL is not usable. Check it in '
      'Edit account.',
    );
  }
  if (source.kind == StreamingSourceKind.nextcloud &&
      source.username.trim().isEmpty) {
    throw StateError(
      'Nextcloud needs your username: the WebDAV path '
      'remote.php/dav/files/<user>/ is built from it. '
      'Sign in again with username plus app password.',
    );
  }
  if (source.secret.trim().isEmpty) {
    // §679: a public file server (iwiftp guest listing)
    // needs no credential; prove it by listing the root
    // instead of demanding a sign-in that does not exist.
    if (source.kind == StreamingSourceKind.webdav) {
      try {
        await fetchFileListing(dio ?? streamingDio(), normalized.baseUrl);
        return normalized;
      } on FileListingException catch (e) {
        throw StateError(e.message);
      }
    }
    throw StateError(
      'No credential yet. Sign in again with your '
      'username plus app password or token for your '
      '$name server.',
    );
  }
  final Dio client = dio ?? streamingDio();
  ({String userId, String token})? jellyfinAuth;
  await _ownServerCall(normalized, () async {
    switch (source.kind) {
      case StreamingSourceKind.nextcloud:
      case StreamingSourceKind.webdav:
        await client.request<String>(
          normalized.baseUrl,
          options: Options(
            method: 'PROPFIND',
            headers: {
              'Depth': '0',
              'Authorization':
                  'Basic ${base64Encode(utf8.encode('${source.username}:${source.secret}'))}',
            },
            responseType: ResponseType.plain,
          ),
        );
      case StreamingSourceKind.jellyfin:
        if (!jellyfinUsernameIsId(source.username)) {
          // Username+password: exchange for token+user id
          // and save those, so browse never re-asks.
          final auth = await jellyfinAuthenticate(source, dio: client);
          jellyfinAuth = auth;
          break;
        }
        await client.get<Object?>(
          '${normalized.baseUrl}/System/Info',
          options: Options(
            headers: {
              'X-Emby-Token': source.secret,
              'Authorization': 'MediaBrowser Token="${source.secret}"',
            },
          ),
        );
      case StreamingSourceKind.navidrome:
      case StreamingSourceKind.subsonic:
        final Response<Object?> response = await client.get<Object?>(
          '${normalized.baseUrl}/rest/ping.view',
          queryParameters: {
            'u': source.username,
            'p': source.secret,
            'v': '1.16.1',
            'c': 'FluffyHoofs',
            'f': 'json',
          },
        );
        Object? data = response.data;
        if (data is String) data = jsonDecode(data);
        final Object? root = data is Map ? data['subsonic-response'] : null;
        if (root is Map && root['status'] == 'failed') {
          throw StateError(
            'Sign-in was rejected by your $name server. '
            'Check the username and password, then sign '
            'in again.',
          );
        }
      case StreamingSourceKind.ampache:
        // The handshake is the validation; browse reuses it.
        await _browseAmpache(normalized, dio: client);
      case StreamingSourceKind.komga:
        try {
          await komgaMe(
            client,
            base: normalized.baseUrl,
            apiKey: source.secret,
          );
        } on KomgaException catch (e) {
          throw StateError(e.message);
        }
      default:
        break;
    }
  });
  final ({String userId, String token})? auth = jellyfinAuth;
  if (auth != null) {
    return normalized.copyWith(username: auth.userId, secret: auth.token);
  }
  return normalized;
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
      return _browseKick(source, dio: dio, follows: path == 'follows');
    case StreamingSourceKind.anivexa:
      return _browseAnivexa(source, dio: dio);
    case StreamingSourceKind.animeav1:
      // §691: saved AnimeAV1 accounts keep browsing.
      return _browseAnimeAv1(source, dio: dio, path: path);
    case StreamingSourceKind.anikoto:
      return _browseAnikoto(
        source,
        dio: dio,
        path: path,
        library: path == 'library',
      );
    case StreamingSourceKind.animeonsen:
      return _browseAnimeOnsen(source, dio: dio, path: path);
    case StreamingSourceKind.anipm:
      // §706: AniPM home catalog is sort=trending
      // (HAR), so Popular is that same verified route.
      return _browseAniPm(source, dio: dio, path: path);
    case StreamingSourceKind.lustpress:
      return _browseLustpress(source, dio: dio);
    case StreamingSourceKind.hentaila:
      return _browseHentaiLa(source, dio: dio);
    case StreamingSourceKind.hanime:
    case StreamingSourceKind.hentaiHaven:
      // §706: Hanime Popular = HAR /browse/trending.
      // §711: a category folder opens its real page.
      return _browseAdultEpisodes(
        path == 'popular' && source.kind == StreamingSourceKind.hanime
            ? source.copyWith(baseUrl: 'https://hanime.tv/browse/trending')
            : path != null && path.startsWith('http')
            ? source.copyWith(baseUrl: path)
            : source,
        dio: dio,
        follows: path == 'follows',
      );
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

/// §677: real episode/video cards from an adult site's
/// public listing page (HentaiLa /ver/<slug>, Hanime
/// /videos/hentai/<slug>) — guest, behind the NSFW gate,
/// sexual-minor signals hard-blocked, playback opens
/// the episode page/embed honestly. No placeholder
/// home card, no HLS scraping, no paywall bypass.
List<StreamingEntry> parseAdultEpisodeCards(
  String html,
  StreamingSource source,
) {
  final Uri base = Uri.parse(
    source.baseUrl.trim().isEmpty
        ? switch (source.kind) {
            StreamingSourceKind.hanime => 'https://hanime.tv',
            StreamingSourceKind.hentaiHaven => 'https://hentaihaven.xxx',
            _ => 'https://hentaila.com',
          }
        : source.baseUrl.trim(),
  );
  final RegExp linkPattern = switch (source.kind) {
    StreamingSourceKind.hanime => RegExp(r'href="(/videos/hentai/[^"#?]+)"'),
    StreamingSourceKind.hentaiHaven => RegExp(
      r'href="((?:https?://[^"/]+)?/(?:watch|episode|video)/[^"#?]+)"',
    ),
    // §688 HAR: HentaiLa episode is /media/<slug>/<ep>
    // (legacy /ver/<slug> kept).
    _ => RegExp(
      r'href="((?:https?://[^"/]+)?/(?:media/[^"#?]+/\d+|ver/[^"#?]+))"',
    ),
  };
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in linkPattern.allMatches(html)) {
    final String href = match.group(1) ?? '';
    if (href.isEmpty) continue;
    final String url = base.resolve(href).toString();
    if (byUrl.containsKey(url)) continue;
    // Card window around the link for title/poster.
    final int start = match.start - 600 < 0 ? 0 : match.start - 600;
    final int end = match.end + 600 > html.length
        ? html.length
        : match.end + 600;
    final String window = html.substring(start, end);
    String attr(String name) =>
        RegExp(
          '$name\\s*=\\s*"([^"]+)"',
          caseSensitive: false,
        ).firstMatch(window)?.group(1)?.trim() ??
        '';
    // Title from this card only (forward window), so a
    // neighbouring card's alt never masks this slug.
    final String forward = html.substring(
      match.start,
      match.end + 600 > html.length ? html.length : match.end + 600,
    );
    String forwardAttr(String name) =>
        RegExp(
          '$name\\s*=\\s*"([^"]+)"',
          caseSensitive: false,
        ).firstMatch(forward)?.group(1)?.trim() ??
        '';
    String title = forwardAttr('alt');
    if (title.isEmpty) title = forwardAttr('title');
    if (title.isEmpty) {
      title = Uri.parse(url).pathSegments.last.replaceAll('-', ' ').trim();
    }
    title = title.replaceAll('&amp;', '&').replaceAll('&#39;', "'").trim();
    if (title.isEmpty) continue;
    // Hard block: sexual-minor signal in an explicit
    // adult listing never shows, NSFW on or off.
    if (prohibitedSignals(
      host: base.host,
      tags: [title],
      description: title,
      rating: Rating.e,
    )) {
      continue;
    }
    String poster = attr('src');
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = attr('data-src');
    }
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = '';
    }
    final String originId =
        RegExp(
          r'data-(?:id|video-id|post-id)="(\d+)"',
        ).firstMatch(window)?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      originId: originId,
      title: title,
      url: url,
      author: switch (source.kind) {
        StreamingSourceKind.hanime => 'Hanime',
        StreamingSourceKind.hentaiHaven => 'Hentai Haven',
        _ => 'HentaiLa',
      },
      thumbnailUrl: poster,
      nsfw: true,
    );
    if (byUrl.length >= 60) break;
  }
  return byUrl.values.toList();
}

/// §688 HentaiLa catalogue (HARs alphabetical/filter/
/// catalogue/search/home): SvelteKit devalue data at
/// /catalogo/__data.json?search=|genre=|letter=|page=.
/// Results items {id,slug,title,category,synopsis};
/// cover cdn.hentaila.com/covers/<id>.jpg; episode page
/// /media/<slug>/1. Genre/title hard-block applies.
List<StreamingEntry> parseHentaiLaCatalogoData(
  String jsonText,
  StreamingSource source,
) {
  Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } on Object {
    return const [];
  }
  if (decoded is! Map) return const [];
  final List<StreamingEntry> entries = [];
  final Set<String> seen = {};
  for (final Object? node in (decoded['nodes'] as List? ?? const [])) {
    if (node is! Map) continue;
    final List<dynamic> data = node['data'] as List? ?? const [];
    Object? resolve(Object? value) =>
        value is int && value >= 0 && value < data.length ? data[value] : value;
    for (final Object? row in data) {
      if (row is! Map ||
          !row.containsKey('slug') ||
          !row.containsKey('title')) {
        continue;
      }
      final String slug = '${resolve(row['slug']) ?? ''}'.trim();
      final String title = '${resolve(row['title']) ?? ''}'.trim();
      if (slug.isEmpty || title.isEmpty || !seen.add(slug)) continue;
      final String synopsis = '${resolve(row['synopsis']) ?? ''}';
      if (prohibitedSignals(
        host: 'hentaila.com',
        tags: [title, slug],
        description: '$title $synopsis',
        rating: Rating.e,
      )) {
        continue;
      }
      final Object? id = resolve(row['id']);
      entries.add(
        StreamingEntry(
          title: title,
          url: 'https://hentaila.com/media/$slug/1',
          author: 'HentaiLa',
          // §710: id may resolve as int or numeric string.
          thumbnailUrl: (id is int || (id is String && id.isNotEmpty))
              ? 'https://cdn.hentaila.com/covers/$id.jpg'
              : '',
          nsfw: true,
        ),
      );
      if (entries.length >= 60) return entries;
    }
  }
  return entries;
}

/// §710 Hentai Haven session proof (Okami 2026-12-18
/// 23:58 CST: palomita opaca): the SPA page carries no
/// logout/account marker the generic capture proof
/// recognises, so validate the captured cookies against
/// the site's own HAR endpoint
/// cms.hentaihaven.xxx/api/v1/user-status —
/// isAuthenticated is the proof; guest cookies answer
/// false and the bubble stays opaque.
Future<bool> hentaiHavenSessionAuthenticated(
  Map<String, String> cookies, {
  Dio? dio,
}) async {
  if (cookies.isEmpty) return false;
  try {
    final Response<Object?> status = await (dio ?? streamingDio()).get<Object?>(
      'https://cms.hentaihaven.xxx/api/v1/user-status',
      options: Options(
        headers: {
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
          'Referer': 'https://hentaihaven.xxx/',
        },
      ),
    );
    final Object? data = status.data;
    final Object? inner = data is Map ? data['data'] : null;
    return inner is Map && inner['isAuthenticated'] == true;
  } on Object {
    return false;
  }
}

Future<List<StreamingEntry>> _browseHentaiLa(
  StreamingSource source, {
  Dio? dio,
  Map<String, String> query = const {},
}) async {
  final Uri? base = Uri.tryParse(source.baseUrl.trim());
  final Map<String, String> params = {
    ...?base?.queryParameters,
    ...query,
    'x-sveltekit-invalidated': '001',
  };
  final Response<String> response = await (dio ?? streamingDio()).get<String>(
    'https://hentaila.com/catalogo/__data.json',
    queryParameters: params,
    options: Options(
      responseType: ResponseType.plain,
      headers: const {'User-Agent': 'Mozilla/5.0'},
    ),
  );
  final List<StreamingEntry> entries = parseHentaiLaCatalogoData(
    response.data ?? '',
    source,
  );
  if (entries.isEmpty) {
    throw StateError(
      'HentaiLa answered without catalogue results. '
      'Sign in with a website session or check the URL '
      'in Edit account.',
    );
  }
  return entries;
}

Future<List<StreamingEntry>> _browseAdultEpisodes(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
}) async {
  if (follows && source.kind == StreamingSourceKind.hentaiHaven) {
    return fetchHentaiHavenFavourites(source, dio: dio);
  }
  final String home = source.baseUrl.trim().isEmpty
      ? switch (source.kind) {
          StreamingSourceKind.hanime => 'https://hanime.tv/videos/hentai',
          StreamingSourceKind.hentaiHaven => 'https://hentaihaven.xxx',
          _ => 'https://hentaila.com',
        }
      : source.baseUrl.trim();
  // A single episode/video URL plays as itself.
  if (home.contains('/ver/') ||
      home.contains('/videos/hentai/') ||
      home.contains('/watch/')) {
    final List<StreamingEntry> single = parseAdultEpisodeCards(
      '<a href="$home">episode</a>',
      source,
    );
    if (single.isNotEmpty) return single;
  }
  // §700: the saved website session must travel with
  // the browse (Hentai Haven 403 sign-in, Okami
  // 2026-12-18 19:58 CST) — guest gets the public page,
  // signed-in gets its own; cookie only to this host.
  final String session = source.secret.trim();
  final Response<String> response;
  try {
    response = await (dio ?? streamingDio()).get<String>(
      home,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/131.0 Mobile Safari/537.36',
          'Accept': 'text/html,application/xhtml+xml',
          if (session.contains('=')) 'Cookie': session,
        },
      ),
    );
  } on DioException catch (error) {
    if (error.response?.statusCode == 403) {
      throw StateError(
        '${source.name} answered 403. Sign in with a '
        'website session inside FluffyHoofs (Sign in '
        'button), then browse again — guest is refused '
        'by the site right now.',
      );
    }
    rethrow;
  }
  final List<StreamingEntry> entries = parseAdultEpisodeCards(
    response.data ?? '',
    source,
  );
  if (entries.isEmpty) {
    throw StateError(
      '${source.name} answered without episode cards. '
      'Sign in with a website session or check the URL '
      'in Edit account.',
    );
  }
  return entries;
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

/// §688/§706 Hanime HAR routes as search terms:
/// random/trending/browse, tag:<tag> genre search,
/// playlist:<id> (§688 /playlists/<id>), else title.
String hanimeSearchUrl(String q) => switch (q) {
  'random' => 'https://hanime.tv/browse/random',
  'trending' => 'https://hanime.tv/browse/trending',
  'browse' => 'https://hanime.tv/browse',
  _ when q.startsWith('trending:') =>
    'https://hanime.tv/browse/trending?timespan=${Uri.encodeQueryComponent(q.substring(9))}',
  _ when q.startsWith('seasons:') =>
    'https://hanime.tv/browse/seasons?year=${Uri.encodeQueryComponent(q.substring(8))}',
  _ when q.startsWith('tag:') =>
    'https://hanime.tv/browse/tags/${Uri.encodeComponent(q.substring(4))}',
  _ when q.startsWith('playlist:') =>
    'https://hanime.tv/playlists/${Uri.encodeComponent(q.substring(9).trim())}',
  _ => 'https://hanime.tv/search?q=${Uri.encodeQueryComponent(q)}',
};

/// §671: search inside one Multimedia source account.
/// Kinds with a real search route ask their corpus
/// (YouTube API key, podcast search, Anikoto, Lustpress,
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
    case StreamingSourceKind.anikoto:
      return _browseAnikoto(source, dio: dio, query: q);
    case StreamingSourceKind.anipm:
      return _browseAniPm(source, dio: dio, query: q);
    case StreamingSourceKind.animeonsen:
      return _browseAnimeOnsen(source, dio: dio, query: q);
    case StreamingSourceKind.youtube:
      // §721 sp filters: playlist:/channel:/shorts:
      if (q.contains(':') &&
          const {
            'playlist',
            'channel',
            'shorts',
          }.contains(q.split(':').first.toLowerCase())) {
        final String url = streamingDefinedSearchUrl(source, q)!;
        final Response<String> response = await (dio ?? streamingDio())
            .get<String>(
              url,
              options: Options(
                responseType: ResponseType.plain,
                headers: const {'User-Agent': 'Mozilla/5.0'},
              ),
            );
        return parseStreamingDefinedCards(response.data ?? '', source, url);
      }
      final List<StreamingEntry> ytEntries = await browseStreamingSource(
        source.copyWith(baseUrl: q),
        dio: dio,
      );
      return source.secret.isEmpty
          ? ytEntries
                .where((entry) => streamingEntryMatchesQuery(entry, q))
                .toList()
          : ytEntries;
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
    case StreamingSourceKind.hentaila:
      // §688 HAR: /catalogo?search=, genre:<slug> filter,
      // letter:<X> alphabetical.
      return _browseHentaiLa(
        source,
        dio: dio,
        query: q.startsWith('genre:')
            ? {'genre': q.substring(6)}
            : q.startsWith('letter:')
            ? {'letter': q.substring(7).toUpperCase()}
            : {'search': q},
      );
    case StreamingSourceKind.hanime:
      // §688 HAR: /search?q= and /browse/tags/<tag>;
      // blocked tags stay the app's local blacklist.
      return browseStreamingSource(
        source.copyWith(
          // §688 HARs: /browse/random, /browse/trending
          // (?timespan=&page=), /browse/seasons?year=,
          // /browse/tags/<tag>, /playlists/<id> as URL.
          baseUrl: hanimeSearchUrl(q),
        ),
        dio: dio,
      );
    case StreamingSourceKind.tiktok:
    case StreamingSourceKind.bilibili:
    case StreamingSourceKind.kick:
    case StreamingSourceKind.twitch:
    case StreamingSourceKind.picarto:
    case StreamingSourceKind.hentaiHaven:
      // §721 defined search routes/filters.
      final String? url = streamingDefinedSearchUrl(source, q);
      if (url == null) return browseStreamingSource(source, dio: dio);
      final Response<String> response = await (dio ?? streamingDio())
          .get<String>(
            url,
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                'User-Agent': 'Mozilla/5.0',
                if (source.secret.contains('=')) 'Cookie': source.secret.trim(),
              },
            ),
          );
      final List<StreamingEntry> found =
          source.kind == StreamingSourceKind.hentaiHaven
          ? parseAdultEpisodeCards(
              response.data ?? '',
              source.copyWith(baseUrl: url),
            )
          : parseStreamingDefinedCards(response.data ?? '', source, url);
      if (found.isEmpty) {
        throw StateError(
          '${source.name} answered without search cards. '
          'Sign in with a website session or try again.',
        );
      }
      return found;
    case StreamingSourceKind.lustpress:
      final String instance = source.baseUrl.split('#').first;
      return browseStreamingSource(
        source.copyWith(baseUrl: '$instance#$q'),
        dio: dio,
      );
    case StreamingSourceKind.webdav:
    case StreamingSourceKind.nextcloud:
      // §679: iwiftp searches its whole archive through
      // the ~search API; a generic WebDAV folder filters
      // its listing by title (default branch below).
      if (isIwiftpHost(source.baseUrl)) {
        // §701 search scope: a folder path searches only
        // inside that folder; no path (All folders)
        // searches the whole archive.
        final String folderPath = path == null
            ? ''
            : Uri.parse(
                path,
              ).pathSegments.where((segment) => segment.isNotEmpty).join('/');
        final List<FileListingEntry> scoped = [];
        for (int scan = 0; scan < 5 && scoped.length < 200; scan++) {
          final result = await searchIwiftpFiles(
            dio ?? streamingDio(),
            q,
            offset: scan * 200,
            limit: 200,
          );
          if (result.entries.isEmpty) break;
          scoped.addAll(
            result.entries.where(
              (entry) =>
                  folderPath.isEmpty ||
                  entry.parentPath == folderPath ||
                  entry.parentPath.startsWith('$folderPath/'),
            ),
          );
          if (folderPath.isEmpty) break;
        }
        return [
          for (final FileListingEntry entry in scoped.take(200))
            if (fileEntryFitsMultimedia(entry))
              _fileListingStreamingEntry(entry, source),
        ];
      }
      final List<StreamingEntry> entries = await browseStreamingSource(
        source,
        path: path,
        dio: dio,
      );
      return entries
          .where((entry) => streamingEntryMatchesQuery(entry, q))
          .toList();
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
  final Dio client = dio ?? streamingDio();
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

/// §700: real Jellyfin username+password login
/// (Okami 2026-12-18 20:06 CST: 401 with username/app
/// password because the form asked for a user ID and
/// treated the password as an API token).
/// POST /Users/AuthenticateByName returns the access
/// token + user id the Items API needs; the password
/// itself is never sent anywhere else.
bool jellyfinUsernameIsId(String username) =>
    RegExp(r'^[0-9a-fA-F-]{32,36}$').hasMatch(username.trim());

Future<({String userId, String token})> jellyfinAuthenticate(
  StreamingSource source, {
  Dio? dio,
}) async {
  final StreamingSource normalized = normalizedOwnServerSource(source);
  final String base = normalized.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? streamingDio();
  final Response<Object?> response = await _ownServerCall(
    normalized,
    () => client.post<Object?>(
      '$base/Users/AuthenticateByName',
      data: {'Username': source.username.trim(), 'Pw': source.secret},
      options: Options(
        headers: {
          'Content-Type': 'application/json',
          'Authorization':
              'MediaBrowser Client="FluffyHoofs", '
              'Device="FluffyHoofs", DeviceId="fluffyhoofs", '
              'Version="1.0"',
        },
      ),
    ),
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  final String token = data is Map ? '${data['AccessToken'] ?? ''}' : '';
  final Object? user = data is Map ? data['User'] : null;
  final String userId = user is Map ? '${user['Id'] ?? ''}' : '';
  if (token.isEmpty || userId.isEmpty) {
    throw StateError(
      'Jellyfin sign-in was rejected. Check the '
      'username and password, then sign in again.',
    );
  }
  return (userId: userId, token: token);
}

Future<List<StreamingEntry>> _browseJellyfin(
  StreamingSource rawSource, {
  Dio? dio,
  String query = '',
}) async {
  // §677: typed web URL (/web) normalizes to API root;
  // failures are honest by cause, never DioException.
  StreamingSource source = normalizedOwnServerSource(rawSource);
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? streamingDio();
  if (!jellyfinUsernameIsId(source.username) &&
      source.username.trim().isNotEmpty) {
    final auth = await jellyfinAuthenticate(source, dio: client);
    source = source.copyWith(username: auth.userId, secret: auth.token);
  }
  final Response<Object?> response = await _ownServerCall(
    source,
    () => client.get<Object?>(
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

/// §679: one file-listing entry as a Multimedia entry.
/// Folders navigate; audio/video play; the parent path
/// rides as author so search results say where they live.
StreamingEntry _fileListingStreamingEntry(
  FileListingEntry entry,
  StreamingSource source,
) {
  final PlaylistMediaKind? kind = streamingMediaKindForName(entry.name);
  return StreamingEntry(
    title: entry.name,
    url: entry.isFolder
        ? entry.url
        : _basicAuthUrl(entry.url, source.username, source.secret),
    isFolder: entry.isFolder,
    mediaKind: kind ?? PlaylistMediaKind.video,
    nsfw: source.nsfw || isIwiftpHost(source.baseUrl),
    secretUrl: !entry.isFolder && source.secret.isNotEmpty,
    author: entry.parentPath,
  );
}

Future<List<StreamingEntry>> _browseWebDav(
  StreamingSource rawSource, {
  String? path,
  Dio? dio,
}) async {
  // §677: a Nextcloud server URL becomes
  // remote.php/dav/files/<user>/ here, so accounts saved
  // before this round load too; folder paths from a
  // listing are already resolved and pass through.
  // §679: PROPFIND first, copyparty `?ls` guest listing
  // as fallback (iwiftp refuses PROPFIND to guests).
  final StreamingSource source = normalizedOwnServerSource(rawSource);
  final String url = path ?? source.baseUrl;
  final Dio client = dio ?? streamingDio();
  try {
    final List<FileListingEntry> entries = await fetchFileListing(
      client,
      url,
      username: source.username,
      secret: source.secret,
    );
    return [
      for (final FileListingEntry entry in entries)
        if (fileEntryFitsMultimedia(entry))
          _fileListingStreamingEntry(entry, source),
    ];
  } on FileListingException catch (e) {
    throw StateError(e.message);
  }
}

/// Parses a PROPFIND multistatus body into folders + media.
List<StreamingEntry> parseWebDavListing(
  String xml,
  String requestUrl,
  StreamingSource source,
) => [
  for (final FileListingEntry entry in parsePropfindListing(xml, requestUrl))
    if (fileEntryFitsMultimedia(entry))
      _fileListingStreamingEntry(entry, source),
];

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
  final Response<String> response = await (dio ?? streamingDio()).get<String>(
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
  final Dio client = dio ?? streamingDio();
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
          author: entry.artist,
          nsfw: source.nsfw,
        ),
    ];
  }
  // §677: a single video URL plays via the official
  // embed; bare youtube.com / search terms without an
  // API key ask for Add a creator (channel/playlist
  // RSS, guest) or the user's own API key — never a
  // youtube.com placeholder card that cannot play.
  final Uri? uri = Uri.tryParse(input);
  final String? videoId =
      uri?.queryParameters['v'] ??
      (uri != null && uri.host == 'youtu.be' && uri.pathSegments.isNotEmpty
          ? uri.pathSegments.first
          : null);
  if (videoId != null && videoId.isNotEmpty) {
    return [
      StreamingEntry(
        title: source.name,
        url: 'https://www.youtube-nocookie.com/embed/$videoId',
        mediaKind: source.category == MultimediaSourceCategory.music
            ? PlaylistMediaKind.audio
            : PlaylistMediaKind.video,
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        author: 'YouTube',
        nsfw: source.nsfw,
      ),
    ];
  }
  return [
    StreamingEntry(
      title: 'Add a YouTube creator or your API key',
      url: 'https://www.youtube.com',
      author: 'YouTube',
      category:
          'Guest plays channel/playlist videos via RSS; '
          'search needs your own YouTube Data API key.',
      mediaKind: source.category == MultimediaSourceCategory.music
          ? PlaylistMediaKind.audio
          : PlaylistMediaKind.video,
      needsSignIn: true,
      nsfw: source.nsfw,
    ),
  ];
}

Future<List<StreamingEntry>> _browsePodcastSearch(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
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
  StreamingSource rawSource, {
  Dio? dio,
  String query = '',
}) async {
  final StreamingSource source = normalizedOwnServerSource(rawSource);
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
  final Response<Object?> response = await _ownServerCall(
    source,
    () => (dio ?? streamingDio()).get<Object?>(
      searching ? '$base/rest/search3.view' : '$base/rest/getRandomSongs.view',
      queryParameters: searching
          ? {...auth, 'query': query.trim(), 'songCount': 100}
          : {...auth, 'size': 100},
    ),
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  final Object? root = data is Map ? data['subsonic-response'] : null;
  // §677: Subsonic answers 200 with status failed for a
  // wrong username/password — that is a sign-in problem,
  // not an empty library.
  if (root is Map && root['status'] == 'failed') {
    throw StateError(
      'Sign-in was rejected by your '
      '${streamingPreset(source.kind).name} server. '
      'Check the username and password, then sign in '
      'again.',
    );
  }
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
  StreamingSource rawSource, {
  Dio? dio,
}) async {
  final StreamingSource source = normalizedOwnServerSource(rawSource);
  final String base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? streamingDio();
  String hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final int timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final String passwordHash = hex(sha256Digest(utf8.encode(source.secret)));
  final String auth = hex(sha256Digest(utf8.encode('$timestamp$passwordHash')));
  final Response<Object?> handshake = await _ownServerCall(
    source,
    () => client.get<Object?>(
      '$base/server/json.server.php',
      queryParameters: {
        'action': 'handshake',
        'auth': auth,
        'timestamp': timestamp,
        'version': '6.0.0',
        'user': source.username,
      },
    ),
  );
  Object? data = handshake.data;
  if (data is String) data = jsonDecode(data);
  final String token = data is Map ? '${data['auth'] ?? ''}' : '';
  if (token.isEmpty) {
    throw StateError(
      'Sign-in was rejected by your Ampache server. '
      'Check the username and password, then sign in '
      'again.',
    );
  }
  final Response<Object?> response = await _ownServerCall(
    source,
    () => client.get<Object?>(
      '$base/server/json.server.php',
      queryParameters: {'action': 'songs', 'auth': token, 'limit': 100},
    ),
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
    StreamingSourceKind.anikoto ||
    StreamingSourceKind.animeonsen ||
    StreamingSourceKind.anipm => StreamingSignInKind.guestOptional,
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
enum StreamingBrowseMode {
  newStreams,
  popular,
  favourites,
  status,
  playlists,
  genres,
  follows,
  library,
  bookmarks,
  watchLater,
  // §708 menu sections (Okami 2026-12-18 22:49-23:20
  // CST). Each loads only through a verified route or
  // a local section; unverified ones (Weekly,
  // Watch2gether, Hot without a popular route) answer
  // with an honest pending state, never faked data.
  categories,
  subscriptions,
  myCategories,
  clips,
  profile,
  recommended,
  random,
  weekly,
  watch2gether,
  r34,
  // §721 (Okami 2026-12-19 definition): History only
  // where the source has its own; Events extra on
  // TikTok Live / Kick.
  history,
  events,
}

/// §708: which menu a Streaming source shows. Live
/// (Twitch/Kick/Picarto), anime/hentai series, and
/// plain video (YouTube/TikTok/Pornhub/...) each get
/// Okami's own section list; own servers and other
/// kinds keep the §665 modes.
enum StreamingMenuFamily { live, series, video, other }

StreamingMenuFamily streamingMenuFamily(StreamingSourceKind kind) =>
    switch (kind) {
      StreamingSourceKind.twitch ||
      StreamingSourceKind.kick ||
      StreamingSourceKind.picarto => StreamingMenuFamily.live,
      _ when streamingKindUsesSeriesFolders(kind) => StreamingMenuFamily.series,
      StreamingSourceKind.youtube ||
      StreamingSourceKind.tiktok ||
      StreamingSourceKind.pornhub ||
      StreamingSourceKind.bilibili ||
      StreamingSourceKind.vimeo ||
      StreamingSourceKind.dailymotion ||
      StreamingSourceKind.okru ||
      StreamingSourceKind.odysee ||
      StreamingSourceKind.iwara ||
      StreamingSourceKind.hentaiser ||
      StreamingSourceKind.murrtube ||
      StreamingSourceKind.jable ||
      StreamingSourceKind.missav ||
      StreamingSourceKind.supjav ||
      StreamingSourceKind.huangguo ||
      StreamingSourceKind.lustpress => StreamingMenuFamily.video,
      _ => StreamingMenuFamily.other,
    };

/// §708: one menu button. [mode] null = the Search
/// button, which opens the source search bar instead
/// of switching the listing mode.
typedef StreamingMenuItem = ({String label, StreamingBrowseMode? mode});

/// §708 menus, in Okami's exact order per family.
/// Gallery names are reused (Home, Search,
/// Favourites, Bookmarks, Following, Profile); the
/// new buttons are Categories, Subscriptions (local),
/// My Categories, Clips, Hot, Recommended, Random,
/// Genres, Playlist, Weekly, Watch2gether, Status.
/// Hentai Haven adds its extra R34 category.
/// §721 (Okami 2026-12-19 definition, frozen scope):
/// exact menu per defined source. A section the
/// source does not have is not shown and never faked;
/// no loose Genres button (genres live in Categories);
/// History only where the source has its own.
/// Sources outside the frozen definition keep the
/// §708 family menu unchanged.
List<StreamingMenuItem> streamingMenuFor(StreamingSource source) {
  StreamingMenuItem item(String label, StreamingBrowseMode? mode) =>
      (label: label, mode: mode);
  final home = item('Home', StreamingBrowseMode.newStreams);
  final hot = item('Hot', StreamingBrowseMode.popular);
  final random = item('Random', StreamingBrowseMode.random);
  final categories = item('Categories', StreamingBrowseMode.categories);
  final search = item('Search', null);
  final subs = item('Subscriptions', StreamingBrowseMode.subscriptions);
  final following = item('Following', StreamingBrowseMode.follows);
  final favourites = item('Favourites', StreamingBrowseMode.favourites);
  final profile = item('Profile', StreamingBrowseMode.profile);
  final playlists = item('Playlists', StreamingBrowseMode.playlists);
  final playlist = item('Playlist', StreamingBrowseMode.playlists);
  final status = item('Status', StreamingBrowseMode.status);
  final history = item('History', StreamingBrowseMode.history);
  final myCategories = item('My Categories', StreamingBrowseMode.myCategories);
  final clips = item('Clips', StreamingBrowseMode.clips);
  final events = item('Events', StreamingBrowseMode.events);
  switch (source.kind) {
    case StreamingSourceKind.hentaila:
      return [home, hot, random, categories, search, status];
    case StreamingSourceKind.hanime:
      return [home, hot, random, categories, search];
    case StreamingSourceKind.hentaiHaven:
      return [
        home,
        hot,
        random,
        categories,
        search,
        item('R34', StreamingBrowseMode.r34),
        playlist,
        favourites,
        profile,
      ];
    case StreamingSourceKind.anikoto:
      return [
        home,
        hot,
        random,
        categories,
        search,
        item('Weekly', StreamingBrowseMode.weekly),
        item('Watch2gether', StreamingBrowseMode.watch2gether),
        status,
        history,
        profile,
        item('Bookmarks', StreamingBrowseMode.bookmarks),
      ];
    case StreamingSourceKind.animeonsen:
      return [home, categories, search, random, status, profile];
    case StreamingSourceKind.anipm:
      return [
        home,
        hot,
        random,
        categories,
        search,
        playlist,
        favourites,
        item('Weekly', StreamingBrowseMode.weekly),
        item('Watch2gether', StreamingBrowseMode.watch2gether),
        status,
        history,
        profile,
      ];
    case StreamingSourceKind.youtube:
      return [
        home,
        search,
        subs,
        following,
        favourites,
        item('Watch Later', StreamingBrowseMode.watchLater),
        playlists,
        history,
        profile,
      ];
    case StreamingSourceKind.tiktok:
      // Video preset vs Live preset (Streaming mode).
      if (source.category == MultimediaSourceCategory.streaming) {
        return [
          home,
          categories,
          search,
          subs,
          following,
          myCategories,
          events,
          profile,
        ];
      }
      return [home, hot, search, following, favourites, playlists, profile];
    case StreamingSourceKind.bilibili:
      return [
        home,
        hot,
        categories,
        search,
        subs,
        following,
        favourites,
        playlists,
        profile,
      ];
    case StreamingSourceKind.picarto:
      return [
        home,
        item('Recommended', StreamingBrowseMode.recommended),
        categories,
        search,
        subs,
        following,
        myCategories,
        clips,
        profile,
      ];
    case StreamingSourceKind.twitch:
      return [
        home,
        categories,
        search,
        subs,
        following,
        myCategories,
        clips,
        profile,
      ];
    case StreamingSourceKind.kick:
      return [
        home,
        categories,
        search,
        subs,
        following,
        myCategories,
        clips,
        events,
        profile,
      ];
    default:
      break;
  }
  return switch (streamingMenuFamily(source.kind)) {
    StreamingMenuFamily.live => [
      home,
      categories,
      search,
      subs,
      following,
      myCategories,
      clips,
      profile,
    ],
    StreamingMenuFamily.series => [
      home,
      hot,
      item('Recommended', StreamingBrowseMode.recommended),
      random,
      categories,
      if (source.kind == StreamingSourceKind.hentaiHaven)
        item('R34', StreamingBrowseMode.r34),
      search,
      playlist,
      favourites,
      following,
      item('Weekly', StreamingBrowseMode.weekly),
      item('Watch2gether', StreamingBrowseMode.watch2gether),
      status,
      profile,
    ],
    StreamingMenuFamily.video => [
      home,
      search,
      subs,
      following,
      favourites,
      profile,
      playlists,
    ],
    StreamingMenuFamily.other => [
      for (final StreamingBrowseMode mode in streamingModesFor(source))
        (
          label: switch (mode) {
            StreamingBrowseMode.newStreams => 'New',
            StreamingBrowseMode.popular => 'Popular',
            StreamingBrowseMode.favourites => 'Favourites',
            StreamingBrowseMode.status => 'Status',
            StreamingBrowseMode.playlists => 'Playlists',
            StreamingBrowseMode.genres => 'Genres',
            StreamingBrowseMode.follows => 'Follows',
            StreamingBrowseMode.library => 'Library',
            StreamingBrowseMode.bookmarks => 'Bookmarks',
            StreamingBrowseMode.watchLater => 'Watch Later',
            _ => mode.name,
          },
          mode: mode,
        ),
    ],
  };
}

/// §710 (Okami 2026-12-18 23:50 CST): the §708 menu
/// buttons live in the side menu (drawer/rail), not
/// as chips above the listing. The drawer is static,
/// so the last opened Streaming source is remembered
/// as `id|kind|name` (no secret, no URL) and its
/// family decides which sections the menu shows.
String streamingActiveSourceRow(StreamingSource source) =>
    '${source.id ?? ''}|${source.kind.name}|'
    '${source.name.replaceAll('|', ' ')}';

({int? id, StreamingSourceKind? kind, String name}) streamingActiveSourceParse(
  String row,
) {
  final List<String> parts = row.split('|');
  if (parts.length < 2) return (id: null, kind: null, name: '');
  return (
    id: int.tryParse(parts[0]),
    kind: StreamingSourceKind.values
        .where((kind) => kind.name == parts[1])
        .firstOrNull,
    name: parts.length > 2 ? parts.sublist(2).join('|') : '',
  );
}

/// Drawer path of one §708 section. Per family, so
/// each family's exact order ranks independently
/// (Following/Favourites swap between Video and
/// anime). Search keeps its own path (mode null).
String streamingDrawerPath(
  StreamingMenuFamily family,
  StreamingMenuItem item,
) => '/streaming/${family.name}/${item.mode?.name ?? 'search'}';

/// Every drawer section of every family, in menu
/// order per family — the navigation layer turns
/// these into destinations visible only for the
/// active source's family.
List<({StreamingMenuFamily family, StreamingMenuItem item, String path})>
streamingDrawerSections() {
  // §721: union of every defined source's exact menu
  // (per-kind menus differ inside a family now);
  // visibility still checks the active source's menu.
  final List<StreamingSource> reps = [
    for (final kind in const [
      StreamingSourceKind.twitch,
      StreamingSourceKind.kick,
      StreamingSourceKind.picarto,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaiHaven,
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.youtube,
      StreamingSourceKind.bilibili,
      StreamingSourceKind.jellyfin,
    ])
      StreamingSource(name: kind.name, kind: kind, baseUrl: ''),
    const StreamingSource(
      name: 'tiktok-video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: '',
      categoryOverride: MultimediaSourceCategory.video,
    ),
    const StreamingSource(
      name: 'tiktok-live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: '',
      categoryOverride: MultimediaSourceCategory.streaming,
    ),
  ];
  final Map<
    String,
    ({StreamingMenuFamily family, StreamingMenuItem item, String path})
  >
  byPath = {};
  for (final StreamingSource rep in reps) {
    final StreamingMenuFamily family = streamingMenuFamily(rep.kind);
    for (final StreamingMenuItem item in streamingMenuFor(rep)) {
      final String path = streamingDrawerPath(family, item);
      byPath.putIfAbsent(path, () => (family: family, item: item, path: path));
    }
  }
  return byPath.values.toList();
}

/// §721: defined section URL per source (Okami
/// 2026-12-19 sheet). Null = local section or a
/// section needing a HAR first; never faked.
String? streamingDefinedSectionUrl(
  StreamingSource source,
  StreamingBrowseMode mode,
) {
  final String user = source.username.trim();
  return switch ((source.kind, mode)) {
    (StreamingSourceKind.hentaila, StreamingBrowseMode.newStreams) =>
      'https://hentaila.com/catalogo?order=latest_added',
    (StreamingSourceKind.hentaila, StreamingBrowseMode.popular) =>
      'https://hentaila.com/catalogo?order=score',
    (StreamingSourceKind.hanime, StreamingBrowseMode.newStreams) =>
      'https://hanime.tv/search?order=created_at_desc',
    (StreamingSourceKind.hanime, StreamingBrowseMode.popular) =>
      'https://hanime.tv/browse/trending',
    (StreamingSourceKind.hanime, StreamingBrowseMode.random) =>
      'https://hanime.tv/browse/random',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.newStreams) =>
      'https://hentaihaven.xxx/watch/?sort=latest',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.popular) =>
      'https://hentaihaven.xxx/browse/trending/',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.random) =>
      'https://hentaihaven.xxx/browse/random/',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.r34) =>
      'https://hentaihaven.xxx/rule34/',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.playlists) =>
      'https://hentaihaven.xxx/library/lists/',
    (StreamingSourceKind.hentaiHaven, StreamingBrowseMode.favourites) =>
      'https://hentaihaven.xxx/library/favorites/',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.newStreams) =>
      'https://anikoto.cz/latest-updated',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.popular) =>
      'https://anikoto.cz/most-viewed',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.random) =>
      'https://anikoto.cz/random',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.weekly) =>
      'https://anikoto.cz/schedule',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.watch2gether) =>
      'https://anikoto.cz/watch2gether',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.status) =>
      'https://anikoto.cz/member/watch-list',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.history) =>
      'https://anikoto.cz/member/continue-watching',
    (StreamingSourceKind.anikoto, StreamingBrowseMode.profile) =>
      'https://anikoto.cz/member/users/profile',
    (StreamingSourceKind.animeonsen, StreamingBrowseMode.newStreams) =>
      'https://www.animeonsen.xyz/',
    (StreamingSourceKind.animeonsen, StreamingBrowseMode.categories) =>
      'https://www.animeonsen.xyz/genres',
    (StreamingSourceKind.animeonsen, StreamingBrowseMode.profile) =>
      'https://www.animeonsen.xyz/account',
    (StreamingSourceKind.anipm, StreamingBrowseMode.newStreams) =>
      'https://anipm.pk/anime?sort=newest',
    (StreamingSourceKind.anipm, StreamingBrowseMode.popular) =>
      'https://anipm.pk/anime?sort=score',
    (StreamingSourceKind.anipm, StreamingBrowseMode.watch2gether) =>
      'https://anipm.pk/watch-together',
    (StreamingSourceKind.anipm, StreamingBrowseMode.status) =>
      'https://anipm.pk/library',
    (StreamingSourceKind.anipm, StreamingBrowseMode.playlists) =>
      'https://anipm.pk/library#folders',
    (StreamingSourceKind.anipm, StreamingBrowseMode.favourites) =>
      'https://anipm.pk/library#liked',
    (StreamingSourceKind.anipm, StreamingBrowseMode.history) =>
      'https://anipm.pk/library#history',
    (StreamingSourceKind.anipm, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://anipm.pk/user/$user',
    (StreamingSourceKind.youtube, StreamingBrowseMode.newStreams) =>
      'https://m.youtube.com/',
    (StreamingSourceKind.youtube, StreamingBrowseMode.follows) =>
      'https://m.youtube.com/feed/subscriptions',
    (StreamingSourceKind.youtube, StreamingBrowseMode.favourites) =>
      'https://m.youtube.com/playlist?list=LL',
    (StreamingSourceKind.youtube, StreamingBrowseMode.watchLater) =>
      'https://m.youtube.com/playlist?list=WL',
    (StreamingSourceKind.youtube, StreamingBrowseMode.playlists) =>
      'https://m.youtube.com/feed/library',
    (StreamingSourceKind.youtube, StreamingBrowseMode.history) =>
      'https://m.youtube.com/feed/history',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.newStreams) =>
      source.category == MultimediaSourceCategory.streaming
          ? 'https://www.tiktok.com/live'
          : 'https://www.tiktok.com/foryou',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.popular) =>
      'https://www.tiktok.com/discover',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.follows) =>
      source.category == MultimediaSourceCategory.streaming
          ? 'https://www.tiktok.com/live/following'
          : 'https://www.tiktok.com/following',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.categories) =>
      'https://www.tiktok.com/live/category',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.events) =>
      'https://www.tiktok.com/live/event',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://www.tiktok.com/@$user',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.newStreams) =>
      'https://www.bilibili.com/',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.popular) =>
      'https://www.bilibili.com/v/popular/all',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.follows) =>
      'https://t.bilibili.com/',
    (StreamingSourceKind.picarto, StreamingBrowseMode.newStreams) =>
      'https://picarto.tv/explore/stream',
    (StreamingSourceKind.picarto, StreamingBrowseMode.categories) =>
      'https://picarto.tv/explore/categories',
    (StreamingSourceKind.picarto, StreamingBrowseMode.clips) =>
      'https://picarto.tv/explore/videos',
    (StreamingSourceKind.picarto, StreamingBrowseMode.recommended) =>
      'https://picarto.tv/',
    (StreamingSourceKind.picarto, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://picarto.tv/$user/profile',
    (StreamingSourceKind.twitch, StreamingBrowseMode.newStreams) =>
      'https://www.twitch.tv/directory/all',
    (StreamingSourceKind.twitch, StreamingBrowseMode.categories) =>
      'https://www.twitch.tv/directory',
    (StreamingSourceKind.twitch, StreamingBrowseMode.follows) =>
      'https://www.twitch.tv/directory/following',
    (StreamingSourceKind.twitch, StreamingBrowseMode.myCategories) =>
      'https://www.twitch.tv/directory/following/games',
    (StreamingSourceKind.twitch, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://www.twitch.tv/$user',
    (StreamingSourceKind.kick, StreamingBrowseMode.newStreams) =>
      'https://kick.com/browse',
    (StreamingSourceKind.kick, StreamingBrowseMode.categories) =>
      'https://kick.com/browse/categories',
    (StreamingSourceKind.kick, StreamingBrowseMode.clips) =>
      'https://kick.com/browse/clips',
    (StreamingSourceKind.kick, StreamingBrowseMode.events) =>
      'https://kick.com/events',
    (StreamingSourceKind.kick, StreamingBrowseMode.follows) =>
      'https://kick.com/following',
    (StreamingSourceKind.kick, StreamingBrowseMode.myCategories) =>
      'https://kick.com/following#categories',
    (StreamingSourceKind.kick, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://kick.com/$user',
    _ => null,
  };
}

/// §721: defined search URL; filter prefixes keep the
/// site's own filters (YouTube sp, TikTok tabs).
String? streamingDefinedSearchUrl(StreamingSource source, String query) {
  final String q = query.trim();
  if (q.isEmpty) return null;
  String enc(String v) => Uri.encodeQueryComponent(v);
  (String, String) splitPrefix() {
    final int i = q.indexOf(':');
    if (i <= 0) return ('', q);
    return (q.substring(0, i).toLowerCase(), q.substring(i + 1).trim());
  }

  final (String prefix, String rest) = splitPrefix();
  return switch (source.kind) {
    StreamingSourceKind.hentaila =>
      prefix == 'genre'
          ? 'https://hentaila.com/catalogo?genre=${enc(rest)}'
          : prefix == 'letter'
          ? 'https://hentaila.com/catalogo?letter=${enc(rest.toUpperCase())}'
          : 'https://hentaila.com/catalogo?search=${enc(q)}',
    StreamingSourceKind.hanime => hanimeSearchUrl(q),
    StreamingSourceKind.hentaiHaven =>
      prefix == 'genre'
          ? 'https://hentaihaven.xxx/search/?genre=${enc(rest)}'
          : 'https://hentaihaven.xxx/search/?q=${enc(q)}',
    StreamingSourceKind.anikoto =>
      prefix == 'genre'
          ? 'https://anikoto.cz/genre/${Uri.encodeComponent(rest.toLowerCase().replaceAll(' ', '-'))}'
          : 'https://anikoto.cz/filter?keyword=${enc(q)}',
    StreamingSourceKind.animeonsen =>
      prefix == 'genre'
          ? 'https://www.animeonsen.xyz/genre/${Uri.encodeComponent(rest.toLowerCase().replaceAll(' ', '-'))}'
          : 'https://www.animeonsen.xyz/search/${Uri.encodeComponent(q)}',
    StreamingSourceKind.anipm =>
      prefix == 'genre'
          ? 'https://anipm.pk/anime?genre=${enc(rest)}'
          : prefix == 'tag'
          ? 'https://anipm.pk/anime?tag=${enc(rest)}'
          : prefix == 'describe'
          ? 'https://anipm.pk/search?mode=describe&w=${enc(rest)}'
          : 'https://anipm.pk/search?q=${enc(q)}',
    StreamingSourceKind.youtube => switch (prefix) {
      'playlist' =>
        'https://m.youtube.com/results?search_query=${enc(rest)}&sp=EgIQAw%3D%3D',
      'channel' =>
        'https://m.youtube.com/results?search_query=${enc(rest)}&sp=EgIQAg%3D%3D',
      'shorts' =>
        'https://m.youtube.com/results?search_query=${enc(rest)}&sp=EgIQCQ%3D%3D',
      _ => 'https://m.youtube.com/results?search_query=${enc(q)}',
    },
    StreamingSourceKind.tiktok => switch (prefix) {
      'user' => 'https://www.tiktok.com/search/user?q=${enc(rest)}',
      'video' => 'https://www.tiktok.com/search/video?q=${enc(rest)}',
      'live' => 'https://www.tiktok.com/search/live?q=${enc(rest)}',
      'photo' => 'https://www.tiktok.com/search/photo?q=${enc(rest)}',
      _ =>
        source.category == MultimediaSourceCategory.streaming
            ? 'https://www.tiktok.com/search/live?q=${enc(q)}'
            : 'https://www.tiktok.com/search?q=${enc(q)}',
    },
    StreamingSourceKind.bilibili =>
      'https://search.bilibili.com/all?keyword=${enc(q)}',
    StreamingSourceKind.picarto =>
      prefix == 'tag'
          ? 'https://picarto.tv/search?q=${enc(rest)}&tag=true'
          : 'https://picarto.tv/search?q=${enc(q)}',
    StreamingSourceKind.twitch =>
      prefix == 'tag'
          ? 'https://www.twitch.tv/directory/all/tags/${Uri.encodeComponent(rest)}'
          : 'https://www.twitch.tv/search?term=${enc(q)}',
    StreamingSourceKind.kick => 'https://kick.com/search?query=${enc(q)}',
    _ => null,
  };
}

/// §721: category folders from Okami's defined lists.
/// Adult genres stay behind the app NSFW gate; any
/// category implying minors is never offered (hard
/// block, checked again here).
List<StreamingEntry> streamingDefinedCategories(
  StreamingSource source, {
  bool nsfwAllowed = false,
}) {
  StreamingEntry folder(String title, String url, {bool adult = false}) =>
      StreamingEntry(
        title: title,
        url: url,
        isFolder: true,
        nsfw: adult || source.nsfw,
        author: source.name,
      );
  bool blocked(String label) => prohibitedSignals(
    host: Uri.tryParse(source.baseUrl)?.host ?? '',
    tags: [label],
    description: label,
    rating: Rating.e,
  );
  List<StreamingEntry> genres(
    List<String> names,
    String Function(String name) urlFor, {
    Set<String> adult = const {},
  }) => [
    for (final String name in names)
      if (!blocked(name) && (nsfwAllowed || !adult.contains(name)))
        folder(name, urlFor(name), adult: adult.contains(name)),
  ];
  return switch (source.kind) {
    StreamingSourceKind.bilibili => [
      for (final String slug in const [
        'douga',
        'kichiku',
        'music',
        'fashion',
        'car',
        'shortplay',
        'food',
        'information',
        'tech',
        'knowledge',
        'ent',
        'cinephile',
        'dance',
        'sports',
        'animal',
        'vlog',
        'painting',
        'ai',
        'home',
        'outdoors',
        'gym',
        'handmake',
        'travel',
        'rural',
        'parenting',
        'health',
        'emotion',
        'life_joy',
        'life_experience',
      ])
        folder(slug, 'https://www.bilibili.com/c/$slug/'),
    ],
    StreamingSourceKind.anikoto => genres(
      const [
        'Action',
        'Action & Adventure',
        'Adventure',
        'Animation',
        'Avant Garde',
        'Award Winning',
        'Boys Love',
        'Cars',
        'Comedy',
        'Dementia',
        'Demons',
        'Drama',
        'Ecchi',
        'Erotica',
        'Fantasy',
        'Game',
        'Girls Love',
        'Gourmet',
        'Harem',
        'Hentai',
        'Historical',
        'Horror',
        'Isekai',
        'Josei',
        'Kids',
        'Magic',
        'Mahou Shoujo',
        'Martial Arts',
        'Mecha',
        'Military',
        'Music',
        'Mystery',
        'Parody',
        'Police',
        'Psychological',
        'Romance',
        'Samurai',
        'School',
        'Sci-Fi',
        'Sci-Fi & Fantasy',
        'Seinen',
        'Shoujo',
        'Shoujo Ai',
        'Shounen',
        'Shounen Ai',
        'Slice of Life',
        'Space',
        'Sports',
        'Super Power',
        'Supernatural',
        'Suspense',
        'Thriller',
        'unknown',
        'Vampire',
      ],
      (name) =>
          'https://anikoto.cz/genre/'
          '${name.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '')}',
      adult: const {'Ecchi', 'Erotica', 'Hentai'},
    ),
    StreamingSourceKind.animeonsen => genres(
      const [
        'Action',
        'Adult Cast',
        'Adventure',
        'Anthropomorphic',
        'Avant Garde',
        'Award Winning',
        'Childcare',
        'Combat Sports',
        'Comedy',
        'Cute Girls Doing Cute Things',
        'Delinquents',
        'Detective',
        'Drama',
        'Ecchi',
        'Fantasy',
        'Gag Humor',
        'Gore',
        'Gourmet',
        'Harem',
        'High Stakes Game',
        'Historical',
        'Horror',
        'Idols (Male)',
        'Isekai',
        'Iyashikei',
        'Love Polygon',
        'Magical Sex Shift',
        'Martial Arts',
        'Mecha',
        'Medical',
        'Military',
        'Music',
        'Mystery',
        'Mythology',
        'Organized Crime',
        'Otaku Culture',
        'Parody',
        'Performing Arts',
        'Pets',
        'Psychological',
        'Racing',
        'Reincarnation',
        'Reverse Harem',
        'Romance',
        'Romantic Subtext',
        'Samurai',
        'School',
        'Sci-Fi',
        'Seinen',
        'Shoujo',
        'Shoujo Ai',
        'Shounen',
        'Slice of Life',
        'Space',
        'Sports',
        'Strategy Game',
        'Super Power',
        'Supernatural',
        'Survival',
        'Team Sports',
        'Suspense',
        'Time Travel',
        'Vampire',
        'Video Game',
        'Visual Arts',
        'Workplace',
      ],
      (name) =>
          'https://www.animeonsen.xyz/genre/'
          '${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '')}',
      adult: const {'Ecchi'},
    ),
    StreamingSourceKind.anipm => genres(
      const [
        'Action',
        'Adventure',
        'Cars',
        'Comedy',
        'Dementia',
        'Demons',
        'Drama',
        'Ecchi',
        'Fantasy',
        'Game',
        'Harem',
        'Historical',
        'Horror',
        'Isekai',
        'Josei',
        'Kids',
        'Magic',
        'Mahou Shoujo',
        'Martial Arts',
        'Mecha',
        'Military',
        'Music',
        'Mystery',
        'Parody',
        'Police',
        'Psychological',
        'Romance',
        'Samurai',
        'School',
        'Sci-Fi',
        'Seinen',
        'Shoujo',
        'Shoujo Ai',
        'Shounen',
        'Shounen Ai',
        'Slice of Life',
        'Space',
        'Sports',
        'Super Power',
        'Supernatural',
        'Suspense',
        'Thriller',
        'Vampire',
      ],
      (name) =>
          'https://anipm.pk/anime?genre=${Uri.encodeQueryComponent(name)}',
      adult: const {'Ecchi'},
    ),
    StreamingSourceKind.hentaiHaven => [
      folder('Uncensored', 'https://hentaihaven.xxx/series/uncensored/'),
    ],
    _ => const [],
  };
}

/// §721: generic cards from a defined section page
/// (YouTube/TikTok/Bilibili/Kick/Twitch/Picarto/Haven
/// listings). Only real links of that source, hard
/// block applied; no invented entries.
List<StreamingEntry> parseStreamingDefinedCards(
  String html,
  StreamingSource source,
  String pageUrl,
) {
  final Uri base = Uri.parse(pageUrl);
  final RegExp pattern = switch (source.kind) {
    StreamingSourceKind.youtube => RegExp(
      r'href="((?:https?://[^"]*)?/(?:watch\?v=[A-Za-z0-9_-]+|shorts/[A-Za-z0-9_-]+|playlist\?list=[A-Za-z0-9_-]+|channel/UC[A-Za-z0-9_-]+|@[A-Za-z0-9_.-]+)[^"#]*)"',
    ),
    StreamingSourceKind.tiktok => RegExp(
      r'href="((?:https?://[^"]*)?/(?:@[^"/]+(?:/video/\d+|/live)?|live/[^"#]+)[^"#]*)"',
    ),
    StreamingSourceKind.bilibili => RegExp(
      r'href="((?:https?:)?//(?:www\.)?bilibili\.com/video/[^"#?]+[^"#]*|/video/[^"#?]+[^"#]*)"',
    ),
    StreamingSourceKind.twitch => RegExp(
      r'href="((?:https?://[^"]*)?/(?:videos/\d+|directory/category/[^"#?]+|[^"/#?]+/clip/[^"#?]+|[^"/#?]+)[^"#]*)"',
    ),
    StreamingSourceKind.kick => RegExp(
      r'href="((?:https?://[^"]*)?/(?:[^"/#?]+(?:/videos|/clips|/about)?|browse/[^"#?]+)[^"#]*)"',
    ),
    StreamingSourceKind.picarto => RegExp(
      r'href="((?:https?://[^"]*)?/(?:[^"/#?]+(?:/profile(?:/videos)?)?|explore/[^"#?]+)[^"#]*)"',
    ),
    StreamingSourceKind.hentaiHaven => RegExp(
      r'href="((?:https?://[^"]*)?/(?:watch|series|channel|rule34)/[^"#]+)"',
    ),
    _ => RegExp(r'href="((?:https?://[^"#]+|/[^"#]+))"'),
  };
  const Set<String> skipSegments = {
    'login',
    'signup',
    'settings',
    'about',
    'privacy',
    'terms',
    'search',
    'directory',
    'browse',
    'explore',
    'following',
    'foryou',
    'live',
    'events',
    'categories',
  };
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in pattern.allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.isEmpty) continue;
    if (href.startsWith('//')) href = 'https:$href';
    final Uri uri = base.resolve(href);
    final List<String> segments = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) continue;
    if (segments.length == 1 && skipSegments.contains(segments.first)) {
      continue;
    }
    final String url = uri.toString();
    if (byUrl.containsKey(url)) continue;
    final int start = match.start - 500 < 0 ? 0 : match.start - 500;
    final int end = match.end + 500 > html.length
        ? html.length
        : match.end + 500;
    final String window = html.substring(start, end);
    String attr(String name) =>
        RegExp(
          '$name\\s*=\\s*"([^"]+)"',
          caseSensitive: false,
        ).firstMatch(window)?.group(1)?.trim() ??
        '';
    String title = attr('title');
    if (title.isEmpty) title = attr('alt');
    if (title.isEmpty) {
      title = Uri.decodeComponent(
        segments.last,
      ).replaceAll(RegExp(r'[-_]'), ' ').trim();
    }
    title = title.replaceAll('&amp;', '&').trim();
    if (title.isEmpty) continue;
    if (prohibitedSignals(
      host: uri.host,
      tags: [title],
      description: title,
      rating: source.nsfw ? Rating.e : Rating.s,
    )) {
      continue;
    }
    String poster = attr('src');
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = attr('data-src');
    }
    if (!poster.startsWith('http')) poster = '';
    byUrl[url] = StreamingEntry(
      title: title,
      url: url,
      author: source.name,
      thumbnailUrl: poster,
      nsfw: source.nsfw,
      isLive:
          uri.path.contains('/live') ||
          (source.category == MultimediaSourceCategory.streaming &&
              (source.kind == StreamingSourceKind.twitch ||
                  source.kind == StreamingSourceKind.kick ||
                  source.kind == StreamingSourceKind.picarto) &&
              segments.length == 1),
    );
    if (byUrl.length >= 60) break;
  }
  return byUrl.values.toList();
}

/// §721: browse one defined section. Existing API
/// routes keep winning (Picarto/Twitch/Kick live,
/// Anikoto library, anime catalogues); defined pages
/// parse their real cards; HAR-only parts answer
/// honestly instead of faking data.
Future<List<StreamingEntry>> browseStreamingDefinedSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  bool nsfwAllowed = false,
  String? urlOverride,
}) async {
  // Random imitated (Okami): one title at random with
  // another draw on retry, never a shuffled grid.
  if (mode == StreamingBrowseMode.random &&
      (source.kind == StreamingSourceKind.hentaila ||
          source.kind == StreamingSourceKind.animeonsen ||
          source.kind == StreamingSourceKind.anipm)) {
    final List<StreamingEntry> home = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
      nsfwAllowed: nsfwAllowed,
    );
    if (home.isEmpty) return home;
    final List<StreamingEntry> shuffled = List.of(home)..shuffle();
    return [shuffled.first];
  }
  if (mode == StreamingBrowseMode.categories) {
    final List<StreamingEntry> defined = streamingDefinedCategories(
      source,
      nsfwAllowed: nsfwAllowed,
    );
    if (defined.isNotEmpty) return defined;
  }
  if (mode == StreamingBrowseMode.r34 &&
      source.kind == StreamingSourceKind.hentaiHaven) {
    return const [
      StreamingEntry(
        title: 'Categories',
        url: 'https://hentaihaven.xxx/rule34/categories/',
        isFolder: true,
        nsfw: true,
        author: 'Hentai Haven',
      ),
      StreamingEntry(
        title: 'Tags',
        url: 'https://hentaihaven.xxx/rule34/tags/',
        isFolder: true,
        nsfw: true,
        author: 'Hentai Haven',
      ),
      StreamingEntry(
        title: 'Top artists',
        url: 'https://hentaihaven.xxx/rule34/top-artists/',
        isFolder: true,
        nsfw: true,
        author: 'Hentai Haven',
      ),
    ];
  }
  // HAR-only: room sync, TikTok profile tabs and the
  // Picarto Following filter have no verified route.
  if (mode == StreamingBrowseMode.watch2gether) {
    throw StateError(
      'Watch2gether on ${source.name} opens at '
      '${streamingDefinedSectionUrl(source, mode)}; room '
      'sync needs a sanitized HAR of a real room first. '
      'Nothing is faked meanwhile.',
    );
  }
  if (mode == StreamingBrowseMode.follows &&
      source.kind == StreamingSourceKind.picarto) {
    throw StateError(
      'Picarto Following is the Siguiendo filter inside '
      'explore/stream; its route needs a sanitized HAR '
      'first. Manage follows keeps your followed list.',
    );
  }
  // Existing verified routes first.
  if (source.kind == StreamingSourceKind.picarto ||
      source.kind == StreamingSourceKind.twitch ||
      source.kind == StreamingSourceKind.kick) {
    if (mode == StreamingBrowseMode.newStreams ||
        mode == StreamingBrowseMode.follows) {
      return browseStreamingSource(
        source,
        path: mode == StreamingBrowseMode.follows ? 'follows' : null,
        dio: dio,
      );
    }
  }
  if (source.kind == StreamingSourceKind.anikoto &&
      (mode == StreamingBrowseMode.status ||
          mode == StreamingBrowseMode.history)) {
    return browseStreamingSource(source, path: 'library', dio: dio);
  }
  if (source.kind == StreamingSourceKind.hentaila) {
    return _browseHentaiLa(
      source,
      dio: dio,
      query: mode == StreamingBrowseMode.popular
          ? const {'order': 'score'}
          : const {'order': 'latest_added'},
    );
  }
  final String? url = urlOverride ?? streamingDefinedSectionUrl(source, mode);
  if (url == null) {
    return browseStreamingSource(source, dio: dio);
  }
  // Anime catalogues keep their verified API/parsers;
  // the defined URL rides as the page to open.
  if (source.kind == StreamingSourceKind.anikoto ||
      source.kind == StreamingSourceKind.animeonsen ||
      source.kind == StreamingSourceKind.anipm) {
    if (mode == StreamingBrowseMode.newStreams ||
        mode == StreamingBrowseMode.popular ||
        mode == StreamingBrowseMode.random ||
        mode == StreamingBrowseMode.weekly) {
      return browseStreamingSource(
        source.copyWith(baseUrl: url),
        path: url,
        dio: dio,
      );
    }
  }
  final String session = source.secret.trim();
  final Response<String> response = await (dio ?? streamingDio()).get<String>(
    url,
    options: Options(
      responseType: ResponseType.plain,
      headers: {
        'User-Agent': 'Mozilla/5.0',
        'Accept': 'text/html,application/xhtml+xml',
        if (session.contains('=')) 'Cookie': session,
      },
    ),
  );
  final String html = response.data ?? '';
  List<StreamingEntry> entries =
      source.kind == StreamingSourceKind.hanime ||
          source.kind == StreamingSourceKind.hentaiHaven
      ? parseAdultEpisodeCards(html, source.copyWith(baseUrl: url))
      : parseStreamingDefinedCards(html, source, url);
  if (entries.isEmpty &&
      (mode == StreamingBrowseMode.categories ||
          mode == StreamingBrowseMode.myCategories ||
          mode == StreamingBrowseMode.clips)) {
    entries = parseStreamingCategoryLinks(html, source);
  }
  if (entries.isEmpty) {
    throw StateError(
      '${source.name} answered without cards for this '
      'section. Sign in with a website session or check '
      'the URL in Edit account.',
    );
  }
  return mode == StreamingBrowseMode.random ? [entries.first] : entries;
}

/// §706 (Okami 2026-12-18 22:14 CST): universal
/// anime/hentai sections. Recent is the home listing;
/// Popular only where a verified route exists (AniPM
/// catalog sort=trending, Hanime /browse/trending HAR);
/// genre/tag search only where verified (HentaiLa
/// genre:<slug>, Hanime tag:<tag> HAR); Favourites,
/// Status and Playlists are local in-app sections
/// (liked hearts, watch status, personal copies) —
/// never faked as source sync. Account sync stays
/// where verified: Anikoto Library, Hentai Haven
/// Follows/favourites. Watch2gether has no verified
/// route on any of these sources, so it is not
/// offered; it needs a HAR of a real room flow.
bool streamingKindHasPopularRoute(StreamingSourceKind kind) => const {
  StreamingSourceKind.hentaila,
  StreamingSourceKind.hanime,
  StreamingSourceKind.hentaiHaven,
  StreamingSourceKind.anikoto,
  StreamingSourceKind.anipm,
  StreamingSourceKind.tiktok,
  StreamingSourceKind.bilibili,
}.contains(kind);

/// §711 (Okami 2026-12-19 00:09 CST: Categories
/// "Nothing here yet"): category folders from the real
/// listing. Compound categories split (AniPM genres +
/// SUB/DUB), episode counts are not categories, and a
/// listing with no category metadata falls back to its
/// distinct authors/channels — never an empty section
/// while Home has entries.
List<StreamingEntry> streamingCategoryFolders(
  List<StreamingEntry> entries, {
  required String sourceName,
  bool nsfw = false,
}) {
  final Map<String, ({StreamingEntry first, int count})> byCategory = {};
  void add(String label, StreamingEntry entry) {
    final String key = label.toLowerCase();
    final ({StreamingEntry first, int count})? seen = byCategory[key];
    byCategory[key] = (
      first: seen?.first ?? entry,
      count: (seen?.count ?? 0) + 1,
    );
  }

  for (final StreamingEntry entry in entries) {
    for (final String part in entry.category.split('/')) {
      final String label = part.trim();
      if (label.isEmpty ||
          RegExp(r'^\d+ episodes?$', caseSensitive: false).hasMatch(label)) {
        continue;
      }
      add(label, entry);
    }
  }
  if (byCategory.isEmpty) {
    for (final StreamingEntry entry in entries) {
      final String author = entry.author.trim();
      if (author.isNotEmpty &&
          author.toLowerCase() != sourceName.trim().toLowerCase()) {
        add(author, entry);
      }
    }
  }
  final List<StreamingEntry> folders = [
    for (final MapEntry<String, ({StreamingEntry first, int count})> group
        in byCategory.entries)
      StreamingEntry(
        title: group.value.first.category
            .split('/')
            .map((part) => part.trim())
            .firstWhere(
              (part) => part.toLowerCase() == group.key,
              orElse: () => group.value.first.author.trim(),
            ),
        url:
            'fluffy-category://'
            '${Uri.encodeQueryComponent(group.key)}',
        isFolder: true,
        thumbnailUrl: group.value.first.thumbnailUrl,
        category: '${group.value.count} entries',
        nsfw: nsfw || group.value.first.nsfw,
      ),
  ]..sort((a, b) => a.title.compareTo(b.title));
  return folders;
}

/// §711: category links the source itself publishes
/// (HARs §696): Hanime home /browse/tags/<tag>,
/// Anikoto /genre/<slug>, AnimeOnsen /genres page,
/// Hentai Haven /rule34/categories/. Used when the
/// home listing carries no category metadata, so
/// Categories is the source's real list, not empty.
List<StreamingEntry> parseStreamingCategoryLinks(
  String html,
  StreamingSource source,
) {
  final (
    RegExp pattern,
    String Function(String slug) urlFor,
  ) = switch (source.kind) {
    StreamingSourceKind.hanime => (
      RegExp(r'href="/browse/tags/([^"#?]+)"'),
      (slug) =>
          'fluffy-category://'
          '${Uri.encodeQueryComponent('tag:${Uri.decodeComponent(slug)}')}',
    ),
    StreamingSourceKind.anikoto => (
      RegExp(r'href="(?:https?://[^"/]+)?/genre/([A-Za-z0-9_-]+)"'),
      (slug) => 'https://anikototv.bz/genre/$slug',
    ),
    StreamingSourceKind.animeonsen => (
      RegExp(r'(?:href="[^"]*/genre/|/genre/)([A-Za-z0-9_-]+)'),
      (slug) => 'https://www.animeonsen.xyz/genre/$slug',
    ),
    StreamingSourceKind.hentaiHaven => (
      RegExp(r'href="(?:https?://[^"/]+)?/rule34/category/([A-Za-z0-9_-]+)/?"'),
      (slug) => 'https://hentaihaven.xxx/rule34/category/$slug/',
    ),
    _ => (RegExp(r'(?!)'), (slug) => slug),
  };
  final Map<String, StreamingEntry> bySlug = {};
  for (final RegExpMatch match in pattern.allMatches(html)) {
    final String slug = (match.group(1) ?? '').trim();
    if (slug.isEmpty) continue;
    final String label = Uri.decodeComponent(slug).replaceAll('-', ' ').trim();
    if (label.isEmpty ||
        prohibitedSignals(
          host: Uri.tryParse(source.baseUrl)?.host ?? '',
          tags: [label],
          description: label,
          rating: source.nsfw ? Rating.e : Rating.s,
        )) {
      continue;
    }
    bySlug.putIfAbsent(
      slug.toLowerCase(),
      () => StreamingEntry(
        title: label[0].toUpperCase() + label.substring(1),
        url: urlFor(slug),
        isFolder: true,
        nsfw: source.nsfw,
      ),
    );
  }
  return bySlug.values.toList()..sort((a, b) => a.title.compareTo(b.title));
}

Future<List<StreamingEntry>> fetchStreamingCategoryFolders(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String? url = switch (source.kind) {
    StreamingSourceKind.hanime => 'https://hanime.tv',
    StreamingSourceKind.anikoto => 'https://anikototv.bz/home',
    StreamingSourceKind.animeonsen => 'https://www.animeonsen.xyz/genres',
    StreamingSourceKind.hentaiHaven =>
      'https://hentaihaven.xxx/rule34/categories/',
    _ => null,
  };
  if (url == null) return const [];
  final String session = source.secret.trim();
  final Response<String> response = await (dio ?? streamingDio()).get<String>(
    url,
    options: Options(
      responseType: ResponseType.plain,
      headers: {
        'User-Agent': 'Mozilla/5.0',
        'Accept': 'text/html,application/xhtml+xml',
        if (session.contains('=')) 'Cookie': session,
      },
    ),
  );
  return parseStreamingCategoryLinks(response.data ?? '', source);
}

String? streamingGenreSearchPrefix(StreamingSourceKind kind) => switch (kind) {
  StreamingSourceKind.hentaila => 'genre:',
  StreamingSourceKind.hanime => 'tag:',
  _ => null,
};

enum StreamingWatchStatus { watching, planToWatch, rewatching, dropped }

extension StreamingWatchStatusLabel on StreamingWatchStatus {
  String get label => switch (this) {
    StreamingWatchStatus.watching => 'Watching',
    StreamingWatchStatus.planToWatch => 'Plan to watch',
    StreamingWatchStatus.rewatching => 'Rewatching',
    StreamingWatchStatus.dropped => 'Dropped',
  };
  String get tag => 'status:$name';
}

/// Local status rows persist as `statusName|host|url`
/// (sanitized URL, no credential ever travels).
String streamingStatusRow(
  StreamingWatchStatus status, {
  required String host,
  required String url,
}) => '${status.name}|$host|${streamingSanitizedUrl(url)}';

StreamingWatchStatus? streamingStatusFor(
  List<String> rows, {
  required String host,
  required String url,
}) {
  final String clean = streamingSanitizedUrl(url);
  for (final String row in rows) {
    final List<String> parts = row.split('|');
    if (parts.length >= 3 &&
        parts[1] == host &&
        parts.sublist(2).join('|') == clean) {
      for (final StreamingWatchStatus status in StreamingWatchStatus.values) {
        if (status.name == parts[0]) return status;
      }
    }
  }
  return null;
}

List<String> streamingStatusRowsWith(
  List<String> rows,
  StreamingWatchStatus status, {
  required String host,
  required String url,
}) {
  final String clean = streamingSanitizedUrl(url);
  return [
    for (final String row in rows)
      if (!(row.split('|').length >= 3 &&
          row.split('|')[1] == host &&
          row.split('|').sublist(2).join('|') == clean))
        row,
    streamingStatusRow(status, host: host, url: url),
  ];
}

List<StreamingBrowseMode> streamingModesFor(StreamingSource source) => [
  StreamingBrowseMode.newStreams,
  if (streamingKindHasPopularRoute(source.kind)) StreamingBrowseMode.popular,
  if (streamingKindUsesSeriesFolders(source.kind)) ...[
    StreamingBrowseMode.favourites,
    StreamingBrowseMode.status,
    StreamingBrowseMode.playlists,
    if (streamingGenreSearchPrefix(source.kind) != null)
      StreamingBrowseMode.genres,
  ],
  if ((source.kind == StreamingSourceKind.twitch &&
          source.isSignedIn &&
          source.username.trim().isNotEmpty) ||
      ((source.kind == StreamingSourceKind.kick ||
              source.kind == StreamingSourceKind.hentaiHaven) &&
          source.isSignedIn))
    StreamingBrowseMode.follows,
  // §700: Anikoto account library (Watch List +
  // Continue Watching) only with a real website
  // session; guest never sees a faked library.
  if (anikotoHasWebSession(source)) StreamingBrowseMode.library,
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
  List<String> extraTags = const [],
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
      ...extraTags,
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

/// §699 web-session rule (Okami 2026-12-18): a source
/// that cannot sign in with a direct username+password
/// typed in the app offers the embedded website session
/// wherever the site itself has a sign-in. Own servers
/// (Jellyfin/Nextcloud/WebDAV/FTP/Ampache/Subsonic/
/// Navidrome) sign in with their own credential typed
/// here, and guest-only kinds (radio/podcast search,
/// Anivexa/Lustpress instances, IWIFTP) have no account
/// sign-in to offer — those are the honest exemptions.
bool streamingPresetOffersWebSession(StreamingPreset preset) =>
    preset.authOptions.contains('web');

/// §699: a captured website session lives in [secret] as
/// a cookie header with authKind 'web'; it must never
/// ride as a Bearer token / API key to the source API.
String streamingTokenSecret(StreamingSource source) =>
    source.authKind == 'web' || source.secret.trim().contains('=')
    ? ''
    : source.secret.trim();

/// §700 (Okami 2026-12-18 19:48 CST): YouTube has no
/// username to type — sign-in is the Google account
/// (email) through OAuth / website session, or an API
/// key for search. The Username field only shows where
/// a username/id is really part of the credential:
/// own servers, Anivexa (AniList ID), Lustpress (site),
/// Twitch (numeric user ID, auto-filled), gPodder and
/// Custom/Dev sources whose auth the user chose.
bool streamingKindUsesUsername(StreamingSourceKind kind) => switch (kind) {
  StreamingSourceKind.jellyfin ||
  StreamingSourceKind.nextcloud ||
  StreamingSourceKind.webdav ||
  StreamingSourceKind.ftp ||
  StreamingSourceKind.ampache ||
  StreamingSourceKind.subsonic ||
  StreamingSourceKind.navidrome ||
  StreamingSourceKind.anivexa ||
  StreamingSourceKind.komga ||
  StreamingSourceKind.lustpress ||
  StreamingSourceKind.twitch ||
  StreamingSourceKind.gpodder ||
  StreamingSourceKind.custom ||
  StreamingSourceKind.dev => true,
  _ => false,
};

/// §700: Anikoto account library (Okami 2026-12-18
/// 19:50 CST). HAR panel proves the member routes:
/// Watch List (/member/watch-list) and Continue
/// Watching (/member/continue-watching, widget
/// /ajax/user/playing/widget/home). A captured website
/// session (cookie header) is sent as Cookie only to
/// anikototv.bz; guest browse sends nothing.
bool anikotoHasWebSession(StreamingSource source) =>
    source.kind == StreamingSourceKind.anikoto &&
    source.secret.trim().contains('=');

Map<String, String> anikotoAuthHeaders(StreamingSource source) =>
    anikotoHasWebSession(source) ? {'Cookie': source.secret.trim()} : const {};

/// §700: validate a captured Anikoto web session
/// against the site's own user panel (HAR
/// /auth/ajax/user/panel: signed-in html carries the
/// member links) before it is saved as Signed in.
Future<void> anikotoValidateWebSession(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
    'https://anikototv.bz/auth/ajax/user/panel',
    options: Options(
      headers: anikotoAuthHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  final Object? body = _jsonBody(r.data);
  final Object? result = body is Map ? body['result'] : null;
  final String html = result is Map ? '${result['html'] ?? ''}' : '';
  final bool ok =
      (r.statusCode ?? 500) < 400 &&
      html.contains('/member/watch-list') &&
      html.contains('/auth/logout');
  if (!ok) {
    throw StateError(
      'Anikoto did not accept that website session. '
      'Sign in on anikototv.bz inside FluffyHoofs and '
      'tap the checkmark again; nothing was saved.',
    );
  }
}

bool streamingCanFollowCreator(StreamingSource source) =>
    (source.kind == StreamingSourceKind.youtube &&
        source.authKind == 'oauth' &&
        source.secret.isNotEmpty) ||
    ((source.kind == StreamingSourceKind.twitch &&
            streamingTokenSecret(source).isNotEmpty) ||
        ((source.kind == StreamingSourceKind.kick ||
                source.kind == StreamingSourceKind.hentaiHaven) &&
            source.isSignedIn));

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

/// §676: real PKCE + state for one embedded Streaming
/// OAuth sign-in (the old fixed challenge could never
/// finish a PKCE exchange). Verifier/state live only for
/// this attempt, on this device.
({String verifier, String challenge, String state}) streamingOAuthPkce([
  Random? random,
]) {
  final Random rng = random ?? Random.secure();
  const String alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final String verifier = String.fromCharCodes(
    List.generate(64, (_) => alphabet.codeUnitAt(rng.nextInt(alphabet.length))),
  );
  return (
    verifier: verifier,
    challenge: base64UrlEncode(
      sha256Digest(utf8.encode(verifier)),
    ).replaceAll('=', ''),
    state: base64UrlEncode(
      List.generate(24, (_) => rng.nextInt(256)),
    ).replaceAll('=', ''),
  );
}

/// §676: authorize page for the embedded sign-in WebView,
/// or null where no flow can honestly finish in-app yet
/// (Kick callback pending, YouTube has no registered
/// OAuth client here — API key/guest only). Never an
/// external-browser URL.
Uri? streamingOAuthAuthorizeUri(
  StreamingSourceKind kind, {
  required String codeChallenge,
  required String state,
}) => switch (kind) {
  StreamingSourceKind.twitch => Uri.parse(
    twitchOAuthAuthorizeUrl(state: state),
  ),
  StreamingSourceKind.picarto => Uri.parse(
    picartoOAuthAuthorizeUrl(codeChallenge: codeChallenge, state: state),
  ),
  _ => null,
};

/// §676: the provider redirect the embedded WebView
/// intercepts before it can bounce to an external
/// browser/app chooser (Twitch localhost, Picarto
/// oauth2-callback).
bool streamingOAuthIsCallback(StreamingSourceKind kind, Uri uri) =>
    switch (kind) {
      StreamingSourceKind.twitch =>
        uri.host == 'localhost' && uri.path == '/oauth/twitch',
      StreamingSourceKind.picarto =>
        uri.host == 'api.picarto.tv' && uri.path == '/api/oauth2-callback',
      _ => false,
    };

/// §676: credential carried by an intercepted callback —
/// Twitch implicit `access_token` in the fragment, or an
/// authorization `code` (Picarto). Nothing is saved until
/// the user confirms with the checkmark/Save.
({String? token, String? code, String? error})
streamingOAuthCredentialFromCallback(Uri uri) {
  final Map<String, String> fragment = uri.fragment.isEmpty
      ? const {}
      : Uri.splitQueryString(uri.fragment);
  String? pick(String key) {
    final String? value = fragment[key] ?? uri.queryParameters[key];
    return (value == null || value.isEmpty) ? null : value;
  }

  return (
    token: pick('access_token'),
    code: pick('code'),
    error: pick('error_description') ?? pick('error'),
  );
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
    // §677: a nested map (Picarto thumbnails {web,
    // web_large, mobile, tablet}) resolves inside it —
    // never its toString as a thumbnail URL, which left
    // guest Picarto cards without preview/avatar.
    if (value is Map) {
      final String nested = _pick(value, const [
        'web_large',
        'web',
        'url',
        'large',
        'tablet',
        'mobile',
        'medium',
        'small',
        'name',
        'title',
      ]);
      if (nested.isNotEmpty) return nested;
      continue;
    }
    if (value != null && '$value'.trim().isNotEmpty) return '$value'.trim();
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
          thumbnailUrl: picartoLiveThumbnailUrl(
            _pick(row, const ['thumbnails', 'thumbnail', 'preview', 'avatar']),
          ),
          author: _pick(row, const ['name', 'channel', 'username']),
          avatarUrl: _pick(row, const ['avatar', 'avatar_url']),
          category: _pick(row, const ['category']),
          isLive: true,
          nsfw:
              source.nsfw ||
              _truthy(row['adult']) ||
              _truthy(row['nsfw']) ||
              _truthy(row['is_adult']),
        ),
  ];
}

/// §677: Picarto live playback (Okami guest tablet:
/// KDhynamo live → "Video did not play"). The channel
/// page is not a media file, so the player must never
/// be handed it as one. Picarto's own web player
/// resolves the live HLS from its channel detail API
/// (guest, or with the account token): load balancer
/// host + the channel's stream_name →
/// https://<edge>/stream/hls/<stream_name>/index.m3u8.
/// No mp4 is faked and a private stream stays private.
String? parsePicartoHlsUrl(Object? data) {
  if (data is! Map) return null;
  final Object? channel = data['channel'];
  final Object? multi = data['getMultiStreams'];
  final Object? balancer = data['getLoadBalancerUrl'];
  if (channel is! Map || multi is! Map || balancer is! Map) {
    return null;
  }
  if (_truthy(channel['private'])) return null;
  final Object? channelId = channel['id'];
  final Object? streams = multi['streams'];
  if (streams is! List) return null;
  String streamName = '';
  for (final Object? row in streams) {
    if (row is Map && row['channelId'] == channelId) {
      streamName = '${row['stream_name'] ?? ''}'.trim();
      break;
    }
  }
  final String balancerUrl = '${balancer['url'] ?? ''}'.trim();
  final String host = Uri.tryParse(balancerUrl)?.host ?? '';
  if (streamName.isEmpty || host.isEmpty) return null;
  return 'https://$host/stream/hls/'
      '${Uri.encodeComponent(streamName)}/index.m3u8';
}

/// §677: channel name from a Picarto channel page URL.
String? picartoChannelFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.contains('picarto.tv')) return null;
  final List<String> segments = uri.pathSegments
      .where((part) => part.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  if (segments.first == 'streampopout' && segments.length > 1) {
    return segments[1];
  }
  if (const {
    'explore',
    'videopopout',
    'settings',
    'login',
  }.contains(segments.first)) {
    return null;
  }
  return segments.first;
}

/// §677: resolve one live Picarto channel to its HLS
/// URL, or throw the honest reason (offline, private,
/// or unreachable) — never a fake media URL.
Future<String> resolvePicartoLiveUrl(
  String channel, {
  Dio? dio,
  String token = '',
}) async {
  final Dio client = dio ?? streamingDio();
  Object? data;
  try {
    final Response<Object?> response = await client.get<Object?>(
      'https://ptvintern.picarto.tv/api/channel/detail/'
      '${Uri.encodeComponent(channel)}',
      options: Options(
        headers: {
          'Accept': 'application/json',
          if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ),
    );
    data = response.data;
    if (data is String) data = jsonDecode(data);
  } on DioException {
    throw StateError(
      'Picarto live could not be reached. Check the '
      'connection, or open the channel page.',
    );
  }
  final String? hls = parsePicartoHlsUrl(data);
  if (hls != null) return hls;
  final Object? channelData = data is Map ? data['channel'] : null;
  if (channelData is Map && _truthy(channelData['private'])) {
    throw StateError(
      'This Picarto stream is private. Sign in with an '
      'account the channel allows, or open the channel '
      'page.',
    );
  }
  throw StateError(
    'This Picarto channel is not live right now, or '
    'its stream could not be resolved.',
  );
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
  final Dio client = dio ?? streamingDio();
  final Options options = Options(
    headers: {
      'Accept': 'application/json',
      if (streamingTokenSecret(source).isNotEmpty)
        'Authorization': 'Bearer ${streamingTokenSecret(source)}',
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
          author: _pick(row, const ['user_name', 'user_login']),
          creatorId: _pick(row, const ['user_id']),
          category: _pick(row, const ['game_name', 'category']),
        ),
  ];
}

/// §677: Twitch channel name from a channel page URL.
String? twitchChannelFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.contains('twitch.tv')) return null;
  final List<String> segments = uri.pathSegments
      .where((part) => part.isNotEmpty)
      .toList();
  if (segments.isEmpty ||
      const {
        'directory',
        'videos',
        'settings',
        'login',
        'signup',
        'search',
      }.contains(segments.first)) {
    return null;
  }
  return segments.first;
}

/// §677: official Twitch embed player for one channel.
/// The parent matches the embedded player's base host
/// (net.e1547, see embedPlayerBaseUrl); no HLS is
/// scraped and no mp4 is faked.
String twitchEmbedUrl(String channel) =>
    'https://player.twitch.tv/?channel='
    '${Uri.encodeComponent(channel)}&parent=net.e1547&muted=false';

/// §698: official embed for a Twitch VOD/clip URL from
/// a channel profile; null for a plain channel page.
String? twitchVodClipEmbedUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final List<String> segments = uri.pathSegments
      .where((part) => part.isNotEmpty)
      .toList();
  if (uri.host.contains('twitch.tv') &&
      segments.length > 1 &&
      segments.first == 'videos') {
    return 'https://player.twitch.tv/?video='
        '${Uri.encodeComponent(segments[1])}&parent=net.e1547&muted=false';
  }
  if (uri.host == 'clips.twitch.tv' && segments.isNotEmpty) {
    return 'https://player.twitch.tv/?clip='
        '${Uri.encodeComponent(segments.first)}&parent=net.e1547&muted=false';
  }
  if (uri.host.contains('twitch.tv') &&
      segments.length > 2 &&
      segments[1] == 'clip') {
    return 'https://player.twitch.tv/?clip='
        '${Uri.encodeComponent(segments[2])}&parent=net.e1547&muted=false';
  }
  return null;
}

Future<List<StreamingEntry>> _browseTwitch(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
}) async {
  if (streamingTokenSecret(source).isEmpty) {
    // §677: guest Twitch — Helix needs a token, so the
    // directory cannot list real channels as guest
    // (Okami: one Twitch/directory card that does not
    // play). A creator channel added by name plays via
    // the official embed; the directory asks to sign
    // in instead of pretending to be a stream.
    final String? channel = twitchChannelFromUrl(source.baseUrl);
    if (channel != null) {
      return [
        StreamingEntry(
          title: channel,
          url: 'https://www.twitch.tv/${Uri.encodeComponent(channel)}',
          author: channel,
          isLive: true,
          nsfw: source.nsfw,
        ),
      ];
    }
    return [
      StreamingEntry(
        title: 'Sign in to Twitch to browse live channels',
        url: 'https://www.twitch.tv/directory',
        author: 'Twitch',
        category:
            'Guest cannot list channels; Add a creator '
            'plays a channel without signing in.',
        needsSignIn: true,
        nsfw: source.nsfw,
      ),
    ];
  }
  // §665: Follows is the real Helix followed-streams
  // route (token + user ID in Username), never a local
  // list dressed up as follows.
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    follows
        ? 'https://api.twitch.tv/helix/streams/followed'
        : 'https://api.twitch.tv/helix/streams',
    queryParameters: {
      'first': 50,
      if (follows) 'user_id': source.username.trim(),
    },
    options: Options(
      headers: {
        'Authorization': 'Bearer ${streamingTokenSecret(source)}',
        'Client-Id': twitchOAuthClientId,
      },
    ),
  );
  return parseTwitchStreams(response.data, source);
}

/// §676: Twitch sign-in is an OAuth token, never a
/// password, and Follows needs the numeric user ID —
/// not the login name (Okami typed `okamiarata`).
/// Validate the token against Helix `/users` and resolve
/// ID + login automatically before anything is saved, so
/// "Signed in" only ever means a token Twitch accepts.
({String id, String login})? parseTwitchUser(Object? data) {
  final List<Map<dynamic, dynamic>> rows = _mapRows(data, const ['data']);
  if (rows.isEmpty) return null;
  final String id = _pick(rows.first, const ['id']);
  final String login = _pick(rows.first, const ['login', 'display_name']);
  if (id.isEmpty) return null;
  return (id: id, login: login);
}

Future<({String id, String login})> twitchValidateToken(
  String token, {
  Dio? dio,
}) async {
  try {
    final Response<Object?> response = await (dio ?? streamingDio())
        .get<Object?>(
          'https://api.twitch.tv/helix/users',
          options: Options(
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Client-Id': twitchOAuthClientId,
            },
          ),
        );
    final ({String id, String login})? user = parseTwitchUser(response.data);
    if (user == null) {
      throw StateError(
        'Twitch did not return your user for that token. '
        'Sign in inside FluffyHoofs instead of pasting a '
        'password.',
      );
    }
    return user;
  } on DioException catch (e) {
    if (e.response?.statusCode == 401) {
      throw StateError(
        'Twitch rejected that token (401). It is not a '
        'password: sign in inside FluffyHoofs so the app '
        'captures the OAuth token and your user ID.',
      );
    }
    throw StateError(
      'Twitch could not be reached to check the token. '
      'Check the connection and try again.',
    );
  }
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
          // §698 HAR shape: thumbnail {src,srcset},
          // channel {slug,username,profile_pic},
          // category {name,slug}.
          thumbnailUrl:
              _pick(row, const [
                'thumbnail',
                'thumbnail_url',
                'profile_picture',
              ]).isNotEmpty
              ? _pick(row, const [
                  'thumbnail',
                  'thumbnail_url',
                  'profile_picture',
                ])
              : row['thumbnail'] is Map
              ? _pick(row['thumbnail'] as Map, const ['src', 'url'])
              : '',
          author:
              _pick(row, const ['slug', 'channel_slug', 'username']).isNotEmpty
              ? _pick(row, const ['slug', 'channel_slug', 'username'])
              : row['channel'] is Map
              ? _pick(row['channel'] as Map, const ['username', 'slug'])
              : '',
          creatorId:
              _pick(row, const ['slug', 'channel_slug', 'username']).isNotEmpty
              ? _pick(row, const ['slug', 'channel_slug', 'username'])
              : row['channel'] is Map
              ? _pick(row['channel'] as Map, const ['slug', 'username'])
              : '',
          category: row['category'] is Map
              ? _pick(row['category'] as Map, const ['name', 'slug'])
              : _pick(row, const ['category']),
          avatarUrl: _pick(row, const ['profile_picture']).isNotEmpty
              ? _pick(row, const ['profile_picture'])
              : row['channel'] is Map
              ? _pick(row['channel'] as Map, const [
                  'profile_pic',
                  'profile_picture',
                ])
              : '',
          nsfw: source.nsfw || _truthy(row['is_mature']),
          isLive: true,
        ),
  ];
}

/// §677: Kick channel name from a channel page URL.
String? kickChannelFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.contains('kick.com')) return null;
  final List<String> segments = uri.pathSegments
      .where((part) => part.isNotEmpty)
      .toList();
  if (segments.isEmpty ||
      const {
        'categories',
        'following',
        'settings',
        'login',
        'signup',
        'search',
        'browse',
      }.contains(segments.first)) {
    return null;
  }
  return segments.first;
}

/// §677: official Kick embed player for one channel;
/// no HLS scraped, no mp4 faked.
String kickEmbedUrl(String channel) =>
    'https://player.kick.com/${Uri.encodeComponent(channel)}';

/// §698: Kick has a real website session (kick.com
/// login; HAR routes web.kick.com/api/v1/user/session,
/// livestreams, clips and kick.com/api/v2/channels/
/// followed + follow). A captured web session is stored
/// as its cookie header (contains '=') and sent as
/// Cookie; an OAuth/API token stays Bearer. Never both,
/// never invented.
Map<String, String> kickAuthHeaders(StreamingSource source) {
  final String secret = source.secret.trim();
  if (secret.isEmpty) return const {};
  return secret.contains('=')
      ? {'Cookie': secret}
      : {'Authorization': 'Bearer $secret'};
}

bool kickHasWebSession(StreamingSource source) =>
    source.kind == StreamingSourceKind.kick &&
    source.secret.trim().contains('=');

/// §698: cookie names that prove a Kick website
/// session exists in the capture WebView. The full
/// cookie header is what gets stored (local only);
/// these names only gate the manual checkmark.
bool kickSessionCookieName(String name) {
  final String n = name.toLowerCase();
  return n.contains('session') || n.contains('auth') || n.contains('token');
}

/// §698: validate a captured Kick web session against
/// the site's own session route (HAR
/// web.kick.com/api/v1/user/session) before it is
/// saved as Signed in. Throws honestly on refusal.
Future<void> kickValidateWebSession(StreamingSource source, {Dio? dio}) async {
  final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
    'https://web.kick.com/api/v1/user/session',
    options: Options(
      headers: kickAuthHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  final Object? body = _jsonBody(r.data);
  final Object? data = body is Map ? body['data'] : null;
  final bool ok =
      (r.statusCode ?? 500) < 400 &&
      data is Map &&
      '${data['session_id'] ?? ''}'.trim().isNotEmpty;
  if (!ok) {
    throw StateError(
      'Kick did not accept that website session. Sign in '
      'on kick.com inside FluffyHoofs and tap the '
      'checkmark again; nothing was saved.',
    );
  }
}

Future<List<StreamingEntry>> _browseKick(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
}) async {
  if (follows && source.secret.isNotEmpty) {
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      'https://kick.com/api/v2/channels/followed',
      queryParameters: {'limit': 50},
      options: Options(headers: kickAuthHeaders(source)),
    );
    return parseKickLivestreams(r.data, source);
  }
  if (source.secret.isEmpty) {
    // §677: guest Kick — the public API needs a token,
    // so the directory cannot list real channels as
    // guest (Okami: kick.com placeholder that does not
    // play). A creator channel plays via the official
    // embed; the directory asks to sign in.
    final String? channel = kickChannelFromUrl(source.baseUrl);
    if (channel != null) {
      return [
        StreamingEntry(
          title: channel,
          url: 'https://kick.com/${Uri.encodeComponent(channel)}',
          author: channel,
          isLive: true,
          nsfw: source.nsfw,
        ),
      ];
    }
    return [
      StreamingEntry(
        title: 'Sign in to Kick to browse live channels',
        url: 'https://kick.com',
        author: 'Kick',
        category:
            'Guest cannot list channels; Add a creator '
            'plays a channel without signing in.',
        needsSignIn: true,
        nsfw: source.nsfw,
      ),
    ];
  }
  // §698: a web session reads the site's own livestreams
  // route (HAR); an OAuth token reads the public API.
  final bool web = kickHasWebSession(source);
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    web
        ? 'https://web.kick.com/api/v1/livestreams'
        : 'https://api.kick.com/public/v2/livestreams',
    queryParameters: web
        ? {'limit': 24, 'sort': 'viewer_count_desc'}
        : {'limit': 50},
    options: Options(headers: kickAuthHeaders(source)),
  );
  return parseKickLivestreams(response.data, source);
}

/// §698: one channel's profile entries — its live
/// stream first, then VODs/clips where the source
/// honestly lists them. Tapping the artist/channel in
/// Streaming (card or detail) opens this, never a
/// Gallery tag search with No posts (Okami, Twitch
/// Tumblurr). Guest Twitch/Kick/Picarto still get the
/// live embed entry; VOD/clips need the signed-in
/// routes and are simply absent as guest.
Future<List<StreamingEntry>> browseStreamingChannel(
  StreamingSource source,
  String channel, {
  Dio? dio,
}) async {
  final String name = channel.trim();
  if (name.isEmpty) return const [];
  final Dio client = dio ?? streamingDio();
  switch (source.kind) {
    case StreamingSourceKind.twitch:
      final StreamingEntry live = StreamingEntry(
        title: name,
        url: 'https://www.twitch.tv/${Uri.encodeComponent(name)}',
        author: name,
        creatorId: name,
        isLive: true,
        nsfw: source.nsfw,
      );
      if (streamingTokenSecret(source).isEmpty) return [live];
      final Options options = Options(
        headers: {
          'Authorization': 'Bearer ${streamingTokenSecret(source)}',
          'Client-Id': twitchOAuthClientId,
        },
        validateStatus: (_) => true,
      );
      final List<StreamingEntry> entries = [];
      final Response<Object?> stream = await client.get<Object?>(
        'https://api.twitch.tv/helix/streams',
        queryParameters: {'user_login': name.toLowerCase()},
        options: options,
      );
      final List<StreamingEntry> liveRows = parseTwitchStreams(
        stream.data,
        source,
      );
      entries.addAll(liveRows.isEmpty ? [live] : liveRows);
      final Response<Object?> user = await client.get<Object?>(
        'https://api.twitch.tv/helix/users',
        queryParameters: {'login': name.toLowerCase()},
        options: options,
      );
      final String userId = parseTwitchUser(user.data)?.id ?? '';
      if (userId.isNotEmpty) {
        final Response<Object?> videos = await client.get<Object?>(
          'https://api.twitch.tv/helix/videos',
          queryParameters: {'user_id': userId, 'first': 20},
          options: options,
        );
        entries.addAll(parseTwitchVideos(videos.data, source, name));
        final Response<Object?> clips = await client.get<Object?>(
          'https://api.twitch.tv/helix/clips',
          queryParameters: {'broadcaster_id': userId, 'first': 20},
          options: options,
        );
        entries.addAll(parseTwitchClips(clips.data, source, name));
      }
      return entries;
    case StreamingSourceKind.kick:
      final StreamingEntry live = StreamingEntry(
        title: name,
        url: 'https://kick.com/${Uri.encodeComponent(name)}',
        author: name,
        creatorId: name,
        isLive: true,
        nsfw: source.nsfw,
      );
      if (!kickHasWebSession(source)) return [live];
      final Options options = Options(
        headers: kickAuthHeaders(source),
        validateStatus: (_) => true,
      );
      final List<StreamingEntry> entries = [live];
      // HAR: web.kick.com/api/v1/clips lists clips with
      // their channel; keep only this channel's.
      final Response<Object?> clips = await client.get<Object?>(
        'https://web.kick.com/api/v1/clips',
        queryParameters: {'sort': 'views', 'time': 'week'},
        options: options,
      );
      entries.addAll(
        parseKickClips(clips.data, source).where(
          (entry) =>
              entry.author.toLowerCase() == name.toLowerCase() ||
              entry.creatorId.toLowerCase() == name.toLowerCase(),
        ),
      );
      return entries;
    case StreamingSourceKind.picarto:
      return [
        StreamingEntry(
          title: name,
          url: 'https://picarto.tv/${Uri.encodeComponent(name)}',
          author: name,
          creatorId: name,
          isLive: true,
          nsfw: source.nsfw,
        ),
      ];
    default:
      return const [];
  }
}

/// §698: Twitch VOD rows (Helix videos) for a channel
/// profile. Playback is the official VOD page embed
/// route the detail already opens embedded.
List<StreamingEntry> parseTwitchVideos(
  Object? data,
  StreamingSource source,
  String channel,
) => [
  for (final Map<dynamic, dynamic> row in _mapRows(data, const ['data']))
    if (_pick(row, const ['id']).isNotEmpty)
      StreamingEntry(
        title: _pick(row, const ['title']).isEmpty
            ? channel
            : _pick(row, const ['title']),
        url: _pick(row, const ['url']).isNotEmpty
            ? _pick(row, const ['url'])
            : 'https://www.twitch.tv/videos/${_pick(row, const ['id'])}',
        thumbnailUrl: _pick(row, const ['thumbnail_url'])
            .replaceAll('%{width}', '640')
            .replaceAll('%{height}', '360')
            .replaceAll('{width}', '640')
            .replaceAll('{height}', '360'),
        author: _pick(row, const ['user_name']).isEmpty
            ? channel
            : _pick(row, const ['user_name']),
        creatorId: channel,
        category: 'VOD',
        nsfw: source.nsfw,
      ),
];

/// §698: Twitch clip rows (Helix clips) for a channel
/// profile.
List<StreamingEntry> parseTwitchClips(
  Object? data,
  StreamingSource source,
  String channel,
) => [
  for (final Map<dynamic, dynamic> row in _mapRows(data, const ['data']))
    if (_pick(row, const ['id', 'url']).isNotEmpty)
      StreamingEntry(
        title: _pick(row, const ['title']).isEmpty
            ? channel
            : _pick(row, const ['title']),
        url: _pick(row, const ['url']).isNotEmpty
            ? _pick(row, const ['url'])
            : 'https://clips.twitch.tv/${_pick(row, const ['id'])}',
        thumbnailUrl: _pick(row, const ['thumbnail_url']),
        author: _pick(row, const ['broadcaster_name']).isEmpty
            ? channel
            : _pick(row, const ['broadcaster_name']),
        creatorId: channel,
        category: 'Clip',
        nsfw: source.nsfw,
      ),
];

/// §698: Kick clip rows (HAR web.kick.com/api/v1/clips:
/// data.clips[] with channel/creator/thumbnail_url).
List<StreamingEntry> parseKickClips(Object? data, StreamingSource source) => [
  for (final Map<dynamic, dynamic> row in _mapRows(data, const [
    'clips',
    'data',
  ]))
    if (_pick(row, const ['id']).isNotEmpty)
      StreamingEntry(
        title: _pick(row, const ['title']).isEmpty
            ? 'Clip'
            : _pick(row, const ['title']),
        url:
            'https://kick.com/clips/${Uri.encodeComponent(_pick(row, const ['id']))}',
        thumbnailUrl: _pick(row, const ['thumbnail_url', 'thumbnail']),
        author: row['channel'] is Map
            ? _pick(row['channel'] as Map, const ['username', 'slug'])
            : _pick(row, const ['username', 'slug']),
        creatorId: row['channel'] is Map
            ? _pick(row['channel'] as Map, const ['slug', 'username'])
            : _pick(row, const ['slug', 'username']),
        category: 'Clip',
        nsfw: source.nsfw || _truthy(row['is_mature']),
      ),
];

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
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    '$base/episodes/$id',
  );
  return parseAnivexaEpisodes(response.data, source);
}

List<StreamingEntry> parseAnimeAv1Results(
  Object? data,
  StreamingSource source,
) {
  final List<StreamingEntry> entries = [];
  for (final Map<dynamic, dynamic> row in _mapRows(data, const [
    'data',
    'results',
    'animes',
    'episodes',
  ])) {
    final String title = _pick(row, const ['title', 'name', 'slug']);
    if (title.isEmpty) continue;
    final String slug = _pick(row, const ['slug']);
    final String episode = _pick(row, const [
      'episode',
      'episodeNumber',
      'number',
      'ep',
    ]);
    final String rawUrl = _pick(row, const ['url', 'link']);
    final bool isEpisode = episode.isNotEmpty || rawUrl.contains('/ver/');
    entries.add(
      StreamingEntry(
        title: episode.isEmpty ? title : '$title — Episode $episode',
        url: rawUrl.startsWith('http')
            ? rawUrl
            : isEpisode && slug.isNotEmpty
            ? 'https://animeav1.com/ver/'
                  '${Uri.encodeComponent(slug)}-$episode'
            : 'https://animeav1.com/media/'
                  '${Uri.encodeComponent(slug)}',
        // Anime pages open their episode list; episode
        // cards play (resolved to embed/HLS on tap).
        isFolder: !isEpisode,
        author: 'AnimeAV1',
        thumbnailUrl: _pick(row, const [
          'poster',
          'cover',
          'image',
          'thumbnail',
          'screenshot',
        ]),
        nsfw: source.nsfw,
      ),
    );
  }
  return entries;
}

/// §677: episode cards from an AnimeAV1 anime page.
List<StreamingEntry> parseAnimeAv1Episodes(
  String html,
  StreamingSource source, {
  String poster = '',
}) {
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/ver/[^"#?]+)"',
  ).allMatches(html)) {
    final String url = Uri.parse(
      'https://animeav1.com',
    ).resolve(match.group(1) ?? '').toString();
    if (byUrl.containsKey(url)) continue;
    final String slug = Uri.parse(url).pathSegments.last;
    final String originId =
        RegExp(r'data-(?:id|video-id|post-id)="(\d+)"')
            .firstMatch(
              html.substring(
                match.start,
                (match.end + 600).clamp(0, html.length),
              ),
            )
            ?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      originId: originId,
      title: slug.replaceAll('-', ' '),
      url: url,
      author: 'AnimeAV1',
      thumbnailUrl: poster,
      nsfw: source.nsfw,
    );
    if (byUrl.length >= 200) break;
  }
  return byUrl.values.toList();
}

/// §677: resolve an AnimeAV1 episode page to its
/// embedded player or HLS. Never a fake mp4; failure is
/// an honest StateError and the caller opens the
/// episode page embedded instead.
Future<String> resolveAnimeAv1EpisodeUrl(String episodeUrl, {Dio? dio}) async {
  final Response<String> response;
  try {
    response = await (dio ?? streamingDio()).get<String>(
      episodeUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'User-Agent': 'Mozilla/5.0'},
      ),
    );
  } on DioException {
    throw StateError('AnimeAV1 episode could not be reached.');
  }
  final String html = response.data ?? '';
  final String? hls = RegExp(
    r"""https?://[^"\s]+\.m3u8[^"\s]*""",
  ).firstMatch(html)?.group(0);
  if (hls != null) return hls.replaceAll(r'\/', '/');
  for (final RegExpMatch iframe in RegExp(
    r'<iframe[^>]+src="([^"]+)"',
    caseSensitive: false,
  ).allMatches(html)) {
    final String src = (iframe.group(1) ?? '').replaceAll('&amp;', '&');
    if (src.startsWith('http') &&
        !src.contains('youtube') &&
        !src.contains('disqus')) {
      return src;
    }
  }
  throw StateError(
    'AnimeAV1 episode player could not be resolved; '
    'opening the episode page embedded.',
  );
}

Future<List<StreamingEntry>> _browseAnimeAv1(
  StreamingSource source, {
  Dio? dio,
  String? path,
}) async {
  // Anime folder: its episode list from the anime page.
  if (path != null && path.contains('/media/')) {
    final Response<String> page = await (dio ?? streamingDio()).get<String>(
      path,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'User-Agent': 'Mozilla/5.0'},
      ),
    );
    final List<StreamingEntry> episodes = parseAnimeAv1Episodes(
      page.data ?? '',
      source,
    );
    if (episodes.isEmpty) {
      throw StateError('AnimeAV1 answered without episodes for this anime.');
    }
    return episodes;
  }
  final String query = source.baseUrl.trim();
  final Dio client = dio ?? streamingDio();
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

/// §691 Anikoto (Okami 2026-12-18 09:14 CST, instead of
/// AnimeAV1): subtitles in many languages and English
/// dub where the title has one. Verified guest live:
/// https://anikototv.bz/home loads without an account
/// and episode pages are /watch/<slug>/ep-<n> (search
/// results 2026-12-18). Cards parse from the public
/// home/search/watch HTML; an episode opens embedded
/// in the viewer (§685) so the site's own player keeps
/// its subtitle/dub choice — no HLS scraping, no fake
/// subtitle tracks, no API key (none exists to ask).
List<StreamingEntry> parseAnikotoCards(String html, StreamingSource source) {
  final Uri base = Uri.parse('https://anikototv.bz');
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/watch/[^"#?]+)"',
  ).allMatches(html)) {
    final String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.isEmpty) continue;
    final Uri uri = base.resolve(href);
    if (!uri.host.endsWith('anikototv.bz')) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'watch') continue;
    final String url = uri.replace(query: null, fragment: null).toString();
    if (byUrl.containsKey(url)) continue;
    final bool isEpisode =
        segments.length >= 3 && segments[2].startsWith('ep-');
    // Forward window first: this card's own title/poster,
    // never a neighbour's (adult parser §677 lesson).
    final int end = match.end + 800 > html.length
        ? html.length
        : match.end + 800;
    final String window = html.substring(match.start, end);
    final int backStart = match.start - 800 < 0 ? 0 : match.start - 800;
    final String back = html.substring(backStart, match.start);
    String attr(String name) {
      final RegExp pattern = RegExp(
        '$name\\s*=\\s*"([^"]+)"',
        caseSensitive: false,
      );
      return pattern.firstMatch(window)?.group(1)?.trim() ??
          pattern.allMatches(back).lastOrNull?.group(1)?.trim() ??
          '';
    }

    String title = attr('title');
    if (title.isEmpty) title = attr('alt');
    if (title.isEmpty) {
      // Slug minus its trailing site id, title-cased by
      // the card itself when the page names it.
      final List<String> words = segments[1].split('-');
      if (words.length > 1 && words.last.length <= 6) words.removeLast();
      title = words.join(' ').trim();
    }
    title = title
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) continue;
    if (isEpisode && !title.toLowerCase().contains('episode')) {
      title = '$title — Episode ${segments[2].substring(3)}';
    }
    // SUB/DUB badges the card itself shows; never assumed.
    final String upper = window.toUpperCase();
    final bool hasSub = RegExp(r'\bSUB\b').hasMatch(upper);
    final bool hasDub = RegExp(r'\bDUB\b').hasMatch(upper);
    String poster = attr('src');
    if (!poster.startsWith('http')) poster = attr('data-src');
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = '';
    }
    final String originId =
        RegExp(
          r'data-(?:id|video-id|post-id|tip)="(\d+)"',
        ).firstMatch(back + window)?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      originId: originId,
      title: title,
      url: url,
      // Anime page opens its episode list; episode cards
      // play embedded with sub/dub choice in the player.
      isFolder: !isEpisode,
      author: 'Anikoto',
      category: [if (hasSub) 'SUB', if (hasDub) 'DUB'].join(' / '),
      thumbnailUrl: poster,
      nsfw: source.nsfw,
    );
    if (byUrl.length >= 80) break;
  }
  return byUrl.values.toList();
}

/// §700: Anikoto episodes are NOT in the watch page
/// HTML (Okami: selecting an anime gave "without
/// episodes"); the site loads them from
/// /ajax/episode/list/<anime-id>?style=&vrf= (HAR
/// anikototv-open-anime-episode). Each li carries
/// data-num/data-sub/data-dub and the episode title;
/// the episode page is /watch/<slug>/ep-<num>.
List<StreamingEntry> parseAnikotoEpisodes(
  String html,
  String watchUrl,
  StreamingSource source, {
  String poster = '',
}) {
  final String base = watchUrl.replaceAll(RegExp(r'/ep-\d+/?$'), '');
  final Map<String, StreamingEntry> byUrl = {};
  // §710: attribute order is not guaranteed (Okami
  // 2026-12-18 23:50 CST: Anikoto without episodes
  // again) — match each anchor carrying data-num or
  // an /ep-<n> href, title from the anchor or its li.
  for (final RegExpMatch match in RegExp(
    r'<a\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String tag = match.group(0) ?? '';
    String attrOf(String name) =>
        RegExp(
          '$name\\s*=\\s*"([^"]*)"',
          caseSensitive: false,
        ).firstMatch(tag)?.group(1) ??
        RegExp(
          "$name\\s*=\\s*'([^']*)'",
          caseSensitive: false,
        ).firstMatch(tag)?.group(1) ??
        '';
    String num = attrOf('data-num');
    if (num.isEmpty) {
      num = RegExp(r'/ep-(\d+)').firstMatch(attrOf('href'))?.group(1) ?? '';
    }
    if (num.isEmpty) continue;
    final bool hasSub = attrOf('data-sub') == '1';
    final bool hasDub = attrOf('data-dub') == '1';
    String title = attrOf('title');
    if (title.isEmpty) {
      final int backStart = match.start - 300 < 0 ? 0 : match.start - 300;
      title =
          RegExp(r'<li[^>]*title="([^"]*)"', caseSensitive: false)
              .allMatches(html.substring(backStart, match.start))
              .lastOrNull
              ?.group(1) ??
          '';
    }
    title = title
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"')
        .trim();
    final String url = '$base/ep-$num';
    byUrl[url] = StreamingEntry(
      title: title.isEmpty ? 'Episode $num' : 'Episode $num — $title',
      url: url,
      author: 'Anikoto',
      category: [if (hasSub) 'SUB', if (hasDub) 'DUB'].join(' / '),
      thumbnailUrl: poster,
      nsfw: source.nsfw,
    );
  }
  final List<StreamingEntry> entries = byUrl.values.toList()
    ..sort(
      (a, b) => (int.tryParse(a.url.split('ep-').last) ?? 0).compareTo(
        int.tryParse(b.url.split('ep-').last) ?? 0,
      ),
    );
  return entries;
}

/// §700: anime id from the watch page itself
/// (watch-wrap data-id / const mangaId), for the
/// episode-list ajax route.
String anikotoAnimeIdFromWatchHtml(String html) =>
    RegExp(r'watch-wrap[^>]*data-id="(\d+)"').firstMatch(html)?.group(1) ??
    RegExp(r'data-id="(\d+)"[^>]*watch-wrap').firstMatch(html)?.group(1) ??
    RegExp(r'/ajax/episode/list/(\d+)').firstMatch(html)?.group(1) ??
    RegExp(
      r'data-(?:anime-id|manga-id|video-id)="(\d+)"',
    ).firstMatch(html)?.group(1) ??
    RegExp(
      r'(?:const|let|var)\s+(?:mangaId|animeId|videoId)\s*=\s*"?(\d+)',
    ).firstMatch(html)?.group(1) ??
    '';

/// §710: the vrf token the watch page itself carries
/// for its episode-list ajax, when present — sent
/// back exactly as the site's own request does.
String anikotoVrfFromWatchHtml(String html) =>
    RegExp(
      r'''vrf["']?\s*[:=]\s*["']([^"']+)["']''',
    ).firstMatch(html)?.group(1) ??
    RegExp(
      r'[?&]vrf=([^&"'
      "'"
      r'\s]+)',
    ).firstMatch(html)?.group(1) ??
    '';

Future<List<StreamingEntry>> _browseAnikoto(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String? query,
  bool library = false,
}) async {
  final Dio client = dio ?? streamingDio();
  Future<String> fetchHtml(String url) async {
    final Response<String> response = await client.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'User-Agent': 'Mozilla/5.0',
          // §700: the captured website session rides
          // only to anikototv.bz, as Cookie — never as
          // a token/API key, never to another host.
          if (Uri.tryParse(url)?.host.endsWith('anikototv.bz') ?? false)
            ...anikotoAuthHeaders(source),
        },
      ),
    );
    return response.data ?? '';
  }

  Future<List<StreamingEntry>> fetch(String url) async =>
      parseAnikotoCards(await fetchHtml(url), source);

  // §700: account library — Watch List plus Continue
  // Watching (member routes from the HAR user panel),
  // read with the website session. No session, no
  // faked library: honest sign-in error.
  if (library) {
    if (!anikotoHasWebSession(source)) {
      throw StateError(
        'Anikoto library needs sign-in. Sign in on '
        'anikototv.bz inside FluffyHoofs first; guest '
        'browse stays available in New.',
      );
    }
    final Map<String, StreamingEntry> byUrl = {};
    for (final String url in const [
      'https://anikototv.bz/member/watch-list',
      'https://anikototv.bz/member/continue-watching',
    ]) {
      for (final StreamingEntry entry in await fetch(url)) {
        byUrl.putIfAbsent(entry.url, () => entry);
      }
    }
    if (byUrl.isEmpty) {
      throw StateError(
        'Anikoto library answered without anime. The '
        'website session may have expired — sign in '
        'again inside FluffyHoofs.',
      );
    }
    return byUrl.values.toList();
  }

  // Anime folder: episodes load by ajax, not from the
  // watch HTML (§700 HAR). Direct ep links on the page
  // still win when present.
  if (path != null && path.contains('/watch/')) {
    final String watchHtml = await fetchHtml(path);
    // §710: the ajax episode list (HAR route) is the
    // authority and goes first. Direct ep links in
    // the watch HTML are only a fallback and only
    // for THIS slug — the page also links other
    // anime's latest episodes, which used to satisfy
    // the old check and skip the ajax entirely, so
    // the series opened without its episodes (Okami
    // 2026-12-18 23:50 CST).
    List<StreamingEntry> episodes = const [];
    final String animeId = anikotoAnimeIdFromWatchHtml(watchHtml);
    if (animeId.isNotEmpty) {
      final String poster =
          RegExp(
            r'property="og:image" content="([^"]+)"',
          ).firstMatch(watchHtml)?.group(1) ??
          '';
      final String vrf = anikotoVrfFromWatchHtml(watchHtml);
      final String body = await fetchHtml(
        'https://anikototv.bz/ajax/episode/list/$animeId'
        '?style=&vrf=${Uri.encodeQueryComponent(vrf)}',
      );
      String listHtml = body;
      try {
        final Object? decoded = jsonDecode(body);
        if (decoded is Map && decoded['result'] is String) {
          listHtml = decoded['result'] as String;
        }
      } on Object {
        // Plain HTML answer: parse it as-is.
      }
      episodes = parseAnikotoEpisodes(listHtml, path, source, poster: poster);
    }
    if (episodes.isEmpty) {
      final String slug =
          Uri.tryParse(path)?.pathSegments
              .where((segment) => segment.isNotEmpty)
              .elementAtOrNull(1) ??
          '';
      episodes = parseAnikotoCards(watchHtml, source)
          .where(
            (entry) =>
                !entry.isFolder &&
                (slug.isEmpty || entry.url.contains('/watch/$slug/')),
          )
          .toList();
    }
    if (episodes.isEmpty) {
      throw StateError('Anikoto answered without episodes for this anime.');
    }
    return episodes;
  }
  String terms = (query ?? '').trim();
  String? language;
  for (final String prefix in const ['sub:', 'dub:']) {
    if (terms.toLowerCase().startsWith(prefix)) {
      language = prefix.substring(0, 3).toUpperCase();
      terms = terms.substring(prefix.length).trim();
    }
  }
  final String stored = source.baseUrl.trim();
  final String url = terms.isNotEmpty
      ? 'https://anikototv.bz/search?keyword='
            '${Uri.encodeQueryComponent(terms)}'
      // §711: a category folder opens its genre/status
      // page (HAR anikototv-categories /genre/<slug>).
      : path != null && (path.contains('/genre/') || path.contains('/status/'))
      ? path
      : stored.startsWith('http')
      ? stored
      : 'https://anikototv.bz/home';
  List<StreamingEntry> entries = await fetch(url);
  if (entries.isEmpty && terms.isNotEmpty) {
    // Honest second route some Anikoto mirrors use.
    entries = await fetch(
      'https://anikototv.bz/filter?keyword='
      '${Uri.encodeQueryComponent(terms)}',
    );
  }
  if (language != null) {
    // Keep cards the page badges with that language;
    // unbadged cards stay rather than vanishing on a
    // badge the listing simply did not render.
    entries = entries
        .where(
          (entry) =>
              entry.category.isEmpty || entry.category.contains(language!),
        )
        .toList();
  }
  if (entries.isEmpty) {
    throw StateError(
      'Anikoto answered without anime cards. Check the '
      'URL in Edit account or sign in with a website '
      'session.',
    );
  }
  return entries;
}

/// §691 AnimeOnsen backup (Okami 2026-12-18 09:15 CST:
/// if Anikoto fails). Guest home verified live
/// (animeonsen.xyz loads, All Anime, no account needed
/// to stream; optional Discord login on the site).
/// Cards parse detail/watch links from the public page;
/// episodes open embedded (§685). Search filters the
/// browsed catalogue by title — no invented API route.
List<StreamingEntry> parseAnimeOnsenCards(String html, StreamingSource source) {
  final Uri base = Uri.parse('https://www.animeonsen.xyz');
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/(?:details|watch|anime)/[^"#?]+)"',
  ).allMatches(html)) {
    final Uri uri = base.resolve(
      (match.group(1) ?? '').replaceAll('&amp;', '&'),
    );
    if (!uri.host.endsWith('animeonsen.xyz')) continue;
    final String url = uri.replace(query: null, fragment: null).toString();
    if (byUrl.containsKey(url)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final bool isEpisode = segments.first == 'watch' && segments.length >= 3;
    // Forward window first: this card's own title/poster,
    // never a neighbour's (adult parser §677 lesson).
    final int end = match.end + 800 > html.length
        ? html.length
        : match.end + 800;
    final String window = html.substring(match.start, end);
    final int backStart = match.start - 800 < 0 ? 0 : match.start - 800;
    final String back = html.substring(backStart, match.start);
    String attr(String name) {
      final RegExp pattern = RegExp(
        '$name\\s*=\\s*"([^"]+)"',
        caseSensitive: false,
      );
      return pattern.firstMatch(window)?.group(1)?.trim() ??
          pattern.allMatches(back).lastOrNull?.group(1)?.trim() ??
          '';
    }

    String title = attr('title');
    if (title.isEmpty) title = attr('alt');
    if (title.isEmpty) title = segments.last.replaceAll('-', ' ');
    title = title
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) continue;
    String poster = attr('src');
    if (!poster.startsWith('http')) poster = attr('data-src');
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = '';
    }
    final String originId =
        RegExp(
          r'data-(?:id|video-id|post-id)="(\d+)"',
        ).firstMatch(window)?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      originId: originId,
      title: title,
      url: url,
      isFolder: !isEpisode,
      author: 'AnimeOnsen',
      thumbnailUrl: poster,
      nsfw: source.nsfw,
    );
    if (byUrl.length >= 80) break;
  }
  return byUrl.values.toList();
}

/// §700 AnimeOnsen real catalogue (HARs Okami
/// 2026-12-18; the SPA home rendered no cards, leaving
/// only the "All Anime" placeholder and an embedded
/// detail page): guest API
/// `GET api.animeonsen.xyz/v4/content/index?start=&limit=`
/// and Meilisearch `POST search.animeonsen.xyz/indexes/
/// content/search {q}` — no auth header in the HARs.
/// Poster `api.animeonsen.xyz/v4/image/210x300/<id>`,
/// detail `/details/<id>`, watch `/watch/<id>?episode=n`.
List<StreamingEntry> parseAnimeOnsenIndex(
  Object? data,
  StreamingSource source,
) {
  final Object? rows = data is Map ? (data['content'] ?? data['hits']) : data;
  return [
    if (rows is List)
      for (final Object? item in rows)
        if (item is Map)
          if ('${item['content_id'] ?? ''}'.trim().isNotEmpty)
            StreamingEntry(
              originId: '${item['content_id']}',
              title: [
                '${item['content_title_en'] ?? ''}'.trim(),
                '${item['content_title'] ?? ''}'.trim(),
              ].firstWhere((t) => t.isNotEmpty, orElse: () => 'AnimeOnsen'),
              url:
                  'https://www.animeonsen.xyz/details/'
                  '${item['content_id']}',
              isFolder: true,
              author: 'AnimeOnsen',
              thumbnailUrl:
                  'https://api.animeonsen.xyz/v4/image/210x300/'
                  '${item['content_id']}',
              category: item['total_episodes'] is num
                  ? '${(item['total_episodes'] as num).round()} episodes'
                  : '',
              nsfw: source.nsfw,
            ),
  ];
}

/// §700: episodes from `/v4/content/<id>/video/1`
/// metadata (HAR open-episode): total_episodes plus
/// episode[2] map of per-episode titles.
List<StreamingEntry> parseAnimeOnsenEpisodes(
  Object? data,
  StreamingSource source,
  String contentId,
) {
  final Map<dynamic, dynamic> metadata = data is Map && data['metadata'] is Map
      ? data['metadata'] as Map
      : const {};
  final int total = metadata['total_episodes'] is num
      ? (metadata['total_episodes'] as num).round()
      : 0;
  final Object? episode = metadata['episode'];
  final Map<dynamic, dynamic> titles =
      episode is List && episode.length > 2 && episode[2] is Map
      ? episode[2] as Map
      : const {};
  final String series = '${metadata['content_title_en'] ?? ''}'.trim().isEmpty
      ? '${metadata['content_title'] ?? 'AnimeOnsen'}'
      : '${metadata['content_title_en']}';
  return [
    for (int n = 1; n <= total; n++)
      StreamingEntry(
        originId: contentId,
        title: () {
          final Object? row = titles['$n'];
          final String epTitle = row is Map
              ? '${row['contentTitle_episode_en'] ?? ''}'.trim()
              : '';
          return epTitle.isEmpty
              ? '$series — Episode $n'
              : '$series — Episode $n — $epTitle';
        }(),
        url: 'https://www.animeonsen.xyz/watch/$contentId?episode=$n',
        author: 'AnimeOnsen',
        thumbnailUrl: 'https://api.animeonsen.xyz/v4/image/210x300/$contentId',
        category: 'SUB',
        nsfw: source.nsfw,
      ),
  ];
}

Future<List<StreamingEntry>> _browseAnimeOnsen(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String? query,
}) async {
  final Dio client = dio ?? streamingDio();
  const Map<String, String> headers = {
    'User-Agent': 'Mozilla/5.0',
    'Accept': 'application/json',
  };
  final String? detailId = path == null
      ? null
      : RegExp(
          r'animeonsen\.xyz/details/([A-Za-z0-9_-]+)',
        ).firstMatch(path)?.group(1);
  if (detailId != null) {
    final Response<Object?> response = await client.get<Object?>(
      'https://api.animeonsen.xyz/v4/content/$detailId/video/1',
      options: Options(headers: headers),
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    final List<StreamingEntry> episodes = parseAnimeOnsenEpisodes(
      data,
      source,
      detailId,
    );
    if (episodes.isEmpty) {
      throw StateError(
        'AnimeOnsen answered without episodes for this '
        'anime. Check the connection and tap Retry.',
      );
    }
    return episodes;
  }
  if (query != null && query.trim().isNotEmpty) {
    final Response<Object?> response = await client.post<Object?>(
      'https://search.animeonsen.xyz/indexes/content/search',
      data: {'q': query.trim(), 'limit': 40},
      options: Options(headers: headers),
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    return parseAnimeOnsenIndex(data, source);
  }
  // §711: a category folder opens the genre index
  // (HAR animeonsen-open-genre /v4/content/index/genre/<slug>).
  final String? genre = path == null
      ? null
      : RegExp(
          r'animeonsen\.xyz/genre/([A-Za-z0-9_-]+)',
        ).firstMatch(path)?.group(1);
  final Response<Object?> response = await client.get<Object?>(
    genre == null
        ? 'https://api.animeonsen.xyz/v4/content/index'
        : 'https://api.animeonsen.xyz/v4/content/index/genre/$genre',
    queryParameters: {'start': 0, 'limit': 60},
    options: Options(headers: headers),
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  final List<StreamingEntry> entries = parseAnimeOnsenIndex(data, source);
  if (entries.isEmpty) {
    throw StateError(
      'AnimeOnsen answered without catalogue results. '
      'Check the connection and tap Retry.',
    );
  }
  return entries;
}

/// §692 AniPM (Okami 2026-12-18 09:53 CST: last anime
/// option, https://anipm.pk). Verified guest live
/// 2026-12-18: home lists popular anime, an anime page
/// is /anime/<slug> with its episode list, an episode is
/// /anime/<slug>/episode-<n>, sub/dub counts on the page;
/// the site says it is fully usable without an account
/// (optional sign-in for lists). Cards parse from the
/// public HTML; an episode opens embedded in the viewer
/// (§685) so the site's own player keeps its sub/dub
/// choice — no HLS scraping, no API key (none exists).
List<StreamingEntry> parseAniPmCards(String html, StreamingSource source) {
  final Uri base = Uri.parse('https://anipm.pk');
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/anime/[^"#?]+)"',
  ).allMatches(html)) {
    final Uri uri = base.resolve(
      (match.group(1) ?? '').replaceAll('&amp;', '&'),
    );
    if (!uri.host.endsWith('anipm.pk')) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'anime') continue;
    final bool isEpisode =
        segments.length >= 3 && segments[2].startsWith('episode-');
    if (segments.length > 2 && !isEpisode) continue;
    final String url = uri.replace(query: null, fragment: null).toString();
    if (byUrl.containsKey(url)) continue;
    // This card's own anchor content only: a forward
    // window past </a> steals the next card's title.
    final int close = html.indexOf('</a>', match.end);
    final int end = close == -1
        ? (match.end + 800 > html.length ? html.length : match.end + 800)
        : close + 4;
    final String window = html.substring(match.start, end);
    final int backStart = match.start - 800 < 0 ? 0 : match.start - 800;
    final String back = html.substring(backStart, match.start);
    String attr(String name, {bool backFallback = false}) {
      final RegExp pattern = RegExp(
        '$name\\s*=\\s*"([^"]+)"',
        caseSensitive: false,
      );
      return pattern.firstMatch(window)?.group(1)?.trim() ??
          (backFallback
              ? pattern.allMatches(back).lastOrNull?.group(1)?.trim() ?? ''
              : '');
    }

    String title = attr('title');
    if (title.isEmpty) title = attr('alt');
    if (title.isEmpty) {
      // Slug minus its trailing site ids
      // (one-piece-1642-njqldb), title-cased by the card
      // itself when the page names it.
      final List<String> words = segments[1].split('-');
      while (words.length > 1 &&
          (RegExp(r'^\d+$').hasMatch(words.last) ||
              (words.length > 2 &&
                  RegExp(r'^\d+$').hasMatch(words[words.length - 2])))) {
        words.removeLast();
      }
      title = words.join(' ').trim();
    }
    title = title
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) continue;
    if (isEpisode && !title.toLowerCase().contains('episode')) {
      title = '$title — Episode ${segments[2].substring(8)}';
    }
    // SUB/DUB badges the card itself shows; never assumed.
    final String upper = window.toUpperCase();
    final bool hasSub = RegExp(r'\bSUB\b').hasMatch(upper);
    final bool hasDub = RegExp(r'\bDUB\b').hasMatch(upper);
    String poster = attr('src', backFallback: true);
    if (!poster.startsWith('http')) {
      poster = attr('data-src', backFallback: true);
    }
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = '';
    }
    final String originId =
        RegExp(
          r'data-(?:id|video-id|post-id)="(\d+)"',
        ).firstMatch(window)?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      originId: originId,
      title: title,
      url: url,
      // Anime page opens its episode list; episode cards
      // play embedded with sub/dub choice in the player.
      isFolder: !isEpisode,
      author: 'AniPM',
      category: [if (hasSub) 'SUB', if (hasDub) 'DUB'].join(' / '),
      thumbnailUrl: poster,
      nsfw: source.nsfw,
    );
    if (byUrl.length >= 80) break;
  }
  return byUrl.values.toList();
}

/// §700 AniPM real API (HARs Okami 2026-12-18; HTML
/// cards carried no poster — folders/episodes showed
/// blank, Okami 2026-12-18 20:00 CST):
/// `GET /api/anime/catalog?sort=trending&view=rail`,
/// `GET /api/anime/search?q=`, items {id,title,poster
/// /api/anime/cover?key=,routeId,subCount,dubCount};
/// `GET /api/anime/series/<id>?routes=e4` episodes
/// {number,title,thumbnail /api/anime/art/still/…,
/// sub,dub}. Guest, no API key.
String _aniPmAbsolute(String value) =>
    value.startsWith('http') ? value : 'https://anipm.pk$value';

List<StreamingEntry> parseAniPmItems(Object? data, StreamingSource source) {
  final Object? rows = data is Map ? data['items'] : data;
  return [
    if (rows is List)
      for (final Object? item in rows)
        if (item is Map && '${item['title'] ?? ''}'.trim().isNotEmpty)
          StreamingEntry(
            originId: '${item['id'] ?? ''}',
            title: '${item['title']}',
            url:
                'https://anipm.pk/anime/'
                '${item['routeId'] ?? item['slug'] ?? item['id']}',
            isFolder: true,
            author: 'AniPM',
            thumbnailUrl: _aniPmAbsolute('${item['poster'] ?? ''}'),
            // §711: genres the API already sends were
            // dropped, so Categories grouped nothing.
            category: [
              if (item['genres'] is List)
                for (final Object? genre in item['genres'] as List)
                  if ('$genre'.trim().isNotEmpty) '$genre'.trim(),
              if ((item['subCount'] as num? ?? 0) > 0) 'SUB',
              if ((item['dubCount'] as num? ?? 0) > 0) 'DUB',
            ].join(' / '),
            nsfw: source.nsfw,
          ),
  ];
}

List<StreamingEntry> parseAniPmEpisodes(
  Object? data,
  StreamingSource source,
  String routeId,
) {
  final Map<dynamic, dynamic> series = data is Map ? data : const {};
  final String title = '${series['title'] ?? 'AniPM'}';
  final String poster = _aniPmAbsolute('${series['poster'] ?? ''}');
  final Object? rows = series['episodes'];
  return [
    if (rows is List)
      for (final Object? item in rows)
        if (item is Map && item['number'] is num)
          StreamingEntry(
            originId: '${series['id'] ?? ''}',
            title:
                '$title — Episode '
                '${(item['number'] as num).round()}'
                '${'${item['title'] ?? ''}'.trim().isEmpty ? '' : ' — ${item['title']}'}',
            url:
                'https://anipm.pk/anime/$routeId/'
                'episode-${(item['number'] as num).round()}',
            author: 'AniPM',
            thumbnailUrl: '${item['thumbnail'] ?? ''}'.trim().isEmpty
                ? poster
                : _aniPmAbsolute('${item['thumbnail']}'),
            category: [
              if (item['sub'] == true) 'SUB',
              if (item['dub'] == true) 'DUB',
            ].join(' / '),
            nsfw: source.nsfw,
          ),
  ];
}

Future<List<StreamingEntry>> _browseAniPm(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String? query,
}) async {
  final Dio client = dio ?? streamingDio();
  const Map<String, String> headers = {
    'User-Agent': 'Mozilla/5.0',
    'Accept': 'application/json',
  };
  Future<Object?> getJson(String url) async {
    final Response<Object?> response = await client.get<Object?>(
      url,
      options: Options(headers: headers),
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    return data;
  }

  // Anime folder: episodes with stills from series API.
  // Route id carries the numeric id (beastars-1544-xxxx).
  final RegExpMatch? folder = path == null
      ? null
      : RegExp(r'anipm\.pk/anime/([A-Za-z0-9-]+)').firstMatch(path);
  if (folder != null && !path!.contains('/episode-')) {
    final String routeId = folder.group(1)!;
    final String? id = RegExp(
      r'-(\d+)-[A-Za-z0-9]+$',
    ).firstMatch(routeId)?.group(1);
    if (id != null) {
      final List<StreamingEntry> episodes = parseAniPmEpisodes(
        await getJson('https://anipm.pk/api/anime/series/$id?routes=e4'),
        source,
        routeId,
      );
      if (episodes.isNotEmpty) return episodes;
    }
    throw StateError(
      'AniPM answered without episodes for this anime. '
      'Check the connection and tap Retry.',
    );
  }
  final String terms = (query ?? '').trim();
  final List<StreamingEntry> entries = parseAniPmItems(
    await getJson(
      terms.isNotEmpty
          ? 'https://anipm.pk/api/anime/search'
                '?q=${Uri.encodeQueryComponent(terms)}'
          : 'https://anipm.pk/api/anime/catalog?sort=trending&view=rail',
    ),
    source,
  );
  if (entries.isEmpty) {
    throw StateError(
      terms.isNotEmpty
          ? 'AniPM answered without anime for "$terms".'
          : 'AniPM answered without anime cards. Check '
                'the connection and tap Retry.',
    );
  }
  return entries;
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
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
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
        author: _pick(snippet, const ['channelTitle']),
        nsfw: source.nsfw,
        isLive:
            '${snippet['liveBroadcastContent'] ?? ''}' == 'live' ||
            '${snippet['liveBroadcastContent'] ?? ''}' == 'upcoming',
      ),
    );
  }
  return entries;
}

/// §697 HAR follow/like writes. Auth is the saved
/// account credential only; a refusal is honest, never
/// a local mark dressed as origin sync.
Future<void> streamingSetFollow(
  StreamingSource source,
  StreamingEntry entry, {
  required bool follow,
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
  if (source.secret.trim().isEmpty) {
    throw StateError('Sign in on ${source.name} first to follow creators.');
  }
  switch (source.kind) {
    case StreamingSourceKind.twitch:
      if (streamingTokenSecret(source).isEmpty) {
        throw StateError(
          'Twitch follow needs the OAuth sign-in; a website '
          'session alone cannot follow from the app.',
        );
      }
      String targetId = entry.creatorId.trim();
      if (targetId.isEmpty) {
        final String login =
            twitchChannelFromUrl(entry.url) ?? entry.author.trim();
        final Response<Object?> r = await client.get<Object?>(
          'https://api.twitch.tv/helix/users',
          queryParameters: {'login': login},
          options: Options(
            headers: {
              'Authorization': 'Bearer ${streamingTokenSecret(source)}',
              'Client-Id': twitchOAuthClientId,
            },
          ),
        );
        targetId = parseTwitchUser(r.data)?.id ?? '';
      }
      if (targetId.isEmpty)
        throw StateError('Twitch creator ID could not be resolved.');
      final Response<Object?> r = await client.post<Object?>(
        'https://gql.twitch.tv/gql',
        data: {
          'operationName': follow
              ? 'FollowButton_FollowUser'
              : 'FollowButton_UnfollowUser',
          'variables': {
            'input': {
              if (follow) 'disableNotifications': false,
              'targetID': targetId,
            },
          },
          'extensions': {
            'persistedQuery': {
              'version': 1,
              'sha256Hash': follow
                  ? '800e7346bdf7e5278a3c1d3f21b2b56e2639928f86815677a7126b093b2fdd08'
                  : 'f7dae976ebf41c755ae2d758546bfd176b4eeb856656098bb40e0a672ca0d880',
            },
          },
        },
        options: Options(
          headers: {
            'Authorization': 'Bearer ${streamingTokenSecret(source)}',
            'Client-Id': twitchOAuthClientId,
            'Content-Type': 'application/json',
          },
          validateStatus: (_) => true,
        ),
      );
      final Object? data = _jsonBody(r.data);
      if ((r.statusCode ?? 500) >= 400 ||
          (data is Map && data['errors'] != null)) {
        throw StateError(
          'Twitch refused the follow change; reconnect Twitch sign-in and try again.',
        );
      }
    case StreamingSourceKind.kick:
      final String slug = entry.creatorId.trim().isNotEmpty
          ? entry.creatorId.trim()
          : (kickChannelFromUrl(entry.url) ?? entry.author.trim());
      if (slug.isEmpty) throw StateError('Kick creator could not be resolved.');
      final String url =
          'https://kick.com/api/v2/channels/${Uri.encodeComponent(slug)}/follow';
      final Options options = Options(
        // §698: web session cookie or OAuth bearer,
        // whichever this account really signed in with.
        headers: kickAuthHeaders(source),
        validateStatus: (_) => true,
      );
      final Response<Object?> r = follow
          ? await client.post<Object?>(url, options: options)
          : await client.delete<Object?>(url, options: options);
      if ((r.statusCode ?? 500) >= 400)
        throw StateError(
          'Kick refused the follow change; reconnect Kick sign-in and try again.',
        );
    case StreamingSourceKind.hentaiHaven:
      await hentaiHavenSetAction(
        source,
        id: entry.originId,
        term: true,
        like: follow,
        dio: client,
      );
    default:
      throw StateError('Follow is not wired for ${source.name}.');
  }
}

Future<void> hentaiHavenSetAction(
  StreamingSource source, {
  required String id,
  required bool term,
  required bool like,
  Dio? dio,
}) async {
  if (id.trim().isEmpty)
    throw StateError(
      'Hentai Haven item ID is missing; open it from Follows/liked first.',
    );
  final String secret = source.secret.trim();
  final Response<Object?> r = await (dio ?? streamingDio()).post<Object?>(
    term
        ? 'https://cms.hentaihaven.xxx/api/v1/rulevideo/term/action'
        : 'https://cms.hentaihaven.xxx/api/v1/rulevideo/action',
    data: {'i': id.trim(), 'action': like ? 1 : 0},
    options: Options(
      contentType: Headers.formUrlEncodedContentType,
      validateStatus: (_) => true,
      headers: {
        if (secret.contains('='))
          'Cookie': secret
        else if (secret.isNotEmpty)
          'Authorization': 'Bearer $secret',
      },
    ),
  );
  final Object? data = _jsonBody(r.data);
  if ((r.statusCode ?? 500) >= 400 ||
      (data is Map && data['success'] == false)) {
    throw StateError(
      'Hentai Haven refused the change; reconnect its website session and try again.',
    );
  }
}

List<StreamingEntry> parseHentaiHavenFavourites(
  Object? data,
  StreamingSource source,
) {
  final Object? rows = data is Map ? data['data'] : data;
  return [
    for (final row in _mapRows(rows, const ['data']))
      if (_pick(row, const ['slug']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['name', 'title']).isEmpty
              ? _pick(row, const ['slug'])
              : _pick(row, const ['name', 'title']),
          url:
              'https://hentaihaven.xxx/watch/${Uri.encodeComponent(_pick(row, const ['slug']))}/',
          author: 'Hentai Haven',
          nsfw: true,
          originId: _pick(row, const ['ID', 'id']),
          thumbnailUrl: () {
            final String t = _pick(row, const ['thumbnail', 'preview_url']);
            return t.startsWith('http')
                ? t
                : (t.isEmpty
                      ? ''
                      : 'https://hentaihaven.xxx/${t.replaceFirst(RegExp(r'^/+'), '')}');
          }(),
        ),
  ];
}

Future<List<StreamingEntry>> fetchHentaiHavenFavourites(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String secret = source.secret.trim();
  final Map<String, String> headers = {
    if (secret.contains('='))
      'Cookie': secret
    else if (secret.isNotEmpty)
      'Authorization': 'Bearer $secret',
  };
  final Dio client = dio ?? streamingDio();
  final List<StreamingEntry> entries = [];
  final String user = source.username.trim();
  if (user.isNotEmpty) {
    final Response<Object?> r = await client.get<Object?>(
      'https://cms.hentaihaven.xxx/api/v1/channel/${Uri.encodeComponent(user)}/favorites',
      options: Options(headers: headers, validateStatus: (_) => true),
    );
    if ((r.statusCode ?? 500) < 400)
      entries.addAll(parseHentaiHavenFavourites(r.data, source));
  }
  final Response<Object?> liked = await client.get<Object?>(
    'https://cms.hentaihaven.xxx/api/v1/user/liked-videos',
    options: Options(headers: headers, validateStatus: (_) => true),
  );
  if ((liked.statusCode ?? 500) >= 400 && entries.isEmpty) {
    throw StateError(
      'Hentai Haven favourites need its website session; reconnect and try again.',
    );
  }
  final Set<String> seen = {for (final e in entries) e.url};
  entries.addAll(
    parseHentaiHavenFavourites(
      liked.data,
      source,
    ).where((e) => seen.add(e.url)),
  );
  return entries
      .where(
        (e) => !prohibitedSignals(
          host: 'hentaihaven.xxx',
          tags: [e.title],
          description: e.title,
          rating: Rating.e,
        ),
      )
      .toList();
}

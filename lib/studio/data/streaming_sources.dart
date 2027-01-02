import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/logs/logs.dart' show Logger;
import 'package:e1547/post/data/post.dart' show Rating;
import 'package:e1547/post/data/hentaidb.dart'
    show
        HentaiDbCard,
        HentaiDbException,
        hentaiDbBaseUrl,
        hentaiDbSeriesEpisodes,
        hentaiDbThumbUrl,
        hentaiDbVideoSearch;
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/data/file_listing.dart';
import 'package:e1547/shared/data/custom_hosts.dart'
    show
        customHostBearerToken,
        customHostWebStorageSessionHeader,
        encodeCustomHostWebStorageSession;
import 'package:e1547/shared/data/hosts.dart' show isIwiftpHost;
import 'package:e1547/shared/data/komga.dart';
import 'package:e1547/shared/data/md5.dart';
import 'package:e1547/shared/data/sha1.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:e1547/shared/data/video_embed.dart'
    show
        bilibiliOfficialEmbedUrl,
        picartoHlsStreamNamePath,
        twitchOfficialEmbedUrl;
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/hanimu_streaming.dart';

export 'package:e1547/studio/data/hanimu_streaming.dart';
import 'package:e1547/studio/data/picarto_feed.dart'
    show picartoLiveThumbnailUrl;
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/radio_now_playing.dart'
    show radioSourceIconUrl;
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
  // §1414: Pony.fm (pony.fm) — brony fan-music
  // catalogue (tracks/albums/playlists on demand),
  // so Multimedia Music like SoundCloud/Bandcamp,
  // never the Streaming mode (live/series) nor Radio
  // (a continuous station stream).
  ponyFm,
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
  // §1097: Hanimu (hanimu.tv, not Hanime) — public
  // catalogue API, official embed only, optional web
  // session for the account library.
  hanimu,
  hentaiHaven,
  // §996: HentaiDB video face (guest only, new
  // domain: no password/account/session ever).
  hentaiDb,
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

/// §724 (Okami 2026-12-19 20:04 CST): Streaming is a
/// full mode now, not a Multimedia section, so it has
/// no Personal source. The sources sheet only offers
/// Personal outside Streaming; Multimedia keeps it.
bool multimediaSheetShowsPersonal(
  MultimediaSourceCategory? category,
  List<MultimediaSourceCategory>? allowedCategories,
) {
  if (category == MultimediaSourceCategory.streaming) return false;
  if (allowedCategories != null &&
      allowedCategories.isNotEmpty &&
      allowedCategories.every(
        (allowed) => allowed == MultimediaSourceCategory.streaming,
      )) {
    return false;
  }
  return true;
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
      // §741: no Twitch creator shortcut either — it
      // created a guest source, and Twitch forces
      // sign-in.
      (kind == StreamingSourceKind.picarto ||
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
        'Official Jellyfin API. Server URL plus your Jellyfin username and password, or an API key from Dashboard → API Keys.',
    // §755: Jellyfin has no app password; the two real
    // sign-ins are username+password and an API key.
    // Saved 'pat' accounts keep working (token-or-
    // password resolution in jellyfinResolveAuth).
    authOptions: ['password', 'api-key'],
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
    // §741: Twitch forces sign-in (Okami, on device):
    // no guest mode, like FurAffinity. Sign in only —
    // website session or OAuth token.
    note:
        'Live streams via Helix with your OAuth token. '
        'Twitch requires sign-in; there is no guest mode.',
    authOptions: ['web', 'oauth'],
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
  // §1414 (Okami 2027-01-01 17:33 CST): Pony.fm is
  // a Spotify-like brony music catalogue, so it lands
  // in Multimedia Music beside SoundCloud/Bandcamp —
  // not Streaming (live/series mode) and not Radio
  // (continuous station). Guest catalogue is public;
  // web session optional for the account. Favicon
  // icon comes from the official defaultUrl host.
  StreamingPreset(
    kind: StreamingSourceKind.ponyFm,
    category: MultimediaSourceCategory.music,
    name: 'Pony.fm',
    defaultUrl: 'https://pony.fm',
    group: 'External',
    note:
        'Brony fan-music catalogue: tracks, albums and '
        'playlists on the official Pony.fm page.',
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
  // §1415 (Okami 2027-01-01 17:36 CST): Brony Radio
  // Germany (bronyradiogermany.com) as a Radio source.
  // Continuous Icecast station like PonyvilleFM, guest
  // only, no account. Mane Stream (MP3 128) HTTPS
  // verified by radio-browser stream checks; DayDJ is
  // its second station. The 64 kbps Mobile mount is
  // listed HTTP-only, so it is not preloaded. Favicon
  // icon comes from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Brony Radio Germany',
    group: 'Radio',
    note:
        'Brony Radio Germany Mane Stream (MP3 128) — '
        'German brony web radio, no account needed.',
    defaultUrl: 'https://radio.bronyradiogermany.com:8000/stream',
  ),
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Brony Radio Germany DayDJ',
    group: 'Radio',
    note:
        'Brony Radio Germany DayDJ (MP3 128) — daytime '
        'DJ stream, no account needed.',
    defaultUrl: 'https://radio.bronyradiogermany.com:8006/daydj',
  ),
  // §1416 (Okami 2027-01-01 17:38 CST): Celestia
  // Radio as a Radio source, stream URL given by
  // Okami. Continuous station like PonyvilleFM, guest
  // only, no account. HTTP-only stream (no HTTPS
  // mount known); playback on phone still needs
  // Okami's verdict. Favicon icon from the host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Celestia Radio',
    group: 'Radio',
    note:
        'Celestia Radio — brony web radio stream, '
        'no account needed.',
    defaultUrl: 'http://celestia.aiverse.org:8000/radio.mp3',
  ),
  // §1417 (Okami 2027-01-01 17:39 CST): Everhoof
  // (https://everhoof.ru/) is a continuous brony
  // web-radio station (pony music, MP3 mounts
  // 320/64/32 on :8000), so Multimedia Radio like
  // PonyvilleFM — not Music catalogue nor Streaming
  // mode. Guest only, no account. Main 320 mount
  // preloaded; HTTP-only stream (no HTTPS mount
  // known), phone playback needs Okami's verdict.
  // Favicon icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Everhoof',
    group: 'Radio',
    note:
        'Everhoof (MP3 320) — brony web radio, '
        'pony music, no account needed.',
    defaultUrl: 'http://everhoof.ru:8000/320',
  ),
  // §1418 (Okami 2027-01-01 17:44 CST): PowerPonies
  // (http://powerponies.cz:8000/) is a continuous
  // brony web-radio station (Shoutcast MP3 256, pony
  // music), so Multimedia Radio like
  // PonyvilleFM/Everhoof — not Music catalogue nor
  // Streaming mode. Guest only, no account. The
  // verified ;stream.mp3 mount is preloaded instead
  // of the Shoutcast HTML root Okami pasted;
  // HTTP-only stream (no HTTPS mount known), phone
  // playback needs Okami's verdict. Favicon icon
  // from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'PowerPonies Radio',
    group: 'Radio',
    note:
        'PowerPonies Radio (MP3 256) — Czech brony '
        'web radio, pony music, no account needed.',
    defaultUrl: 'http://powerponies.cz:8000/;stream.mp3',
  ),
  // §1419 (Okami 2027-01-01 17:46 CST): Radio Brony
  // (https://radiobrony.fr/) is a continuous French
  // brony web-radio station (pony music since 2012);
  // the station was archived 2024-08-01 but its
  // automatic playlist keeps streaming, so Multimedia
  // Radio like PonyvilleFM/Everhoof — not Music
  // catalogue nor Streaming mode. Guest only, no
  // account. Verified HTTPS MP3 128 mount
  // radiobrony.live/mp3 (radio-browser stream checks)
  // preloaded instead of the archive homepage Okami
  // pasted. Favicon icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Radio Brony',
    group: 'Radio',
    note:
        'Radio Brony (MP3 128) — French brony web '
        'radio playlist, pony music, no account needed.',
    defaultUrl: 'https://radiobrony.live/mp3',
  ),
  // §1420 (Okami 2027-01-01 17:47 CST): Radio
  // Equestria (https://zeno.fm/radio/equestria/) is
  // a continuous MLP-themed brony web-radio station
  // on Zeno.FM (MP3 128 in radio directories), so
  // Multimedia Radio like PonyvilleFM/Everhoof — not
  // Music catalogue nor Streaming mode. Guest only,
  // no account. Zeno does not expose the mount in
  // the station page text, so the official page URL
  // Okami pasted is preloaded and browse resolves
  // the public stream.zeno.fm mount from that page
  // (zenoRadioStreamUrl); playback needs Okami's
  // verdict. Favicon icon from the zeno.fm host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Radio Equestria',
    group: 'Radio',
    note:
        'Radio Equestria (Zeno.FM) — My Little Pony '
        'themed brony web radio, no account needed.',
    defaultUrl: 'https://zeno.fm/radio/equestria/',
  ),
  // §1421 (Okami 2027-01-01 17:48 CST): Senderjf
  // Radio is a continuous German brony web-radio
  // station on laut.fm (pony music, MP3 128 in radio
  // directories), so Multimedia Radio like
  // PonyvilleFM/Everhoof — not Music catalogue nor
  // Streaming mode. Guest only, no account. Okami
  // pasted a stream URL carrying a temporary uuid
  // query; the stable laut.fm mount (same host/path,
  // no query) is preloaded instead — temporary
  // values are never stored. Favicon icon from the
  // stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Senderjf Radio',
    group: 'Radio',
    note:
        'Senderjf Radio (laut.fm, MP3 128) — German '
        'brony web radio, pony music, no account needed.',
    defaultUrl: 'https://senderjf.stream.laut.fm/senderjf',
  ),
  // §1424 (Okami 2027-01-01 18:17 CST): Mew Wave
  // Radio (https://radio.furry-feline.com/public/
  // mewwaveradio) is a continuous furry web-radio
  // station (Furry Feline Creatives, original music
  // 24/7 on AzuraCast), so Multimedia Radio like
  // PonyvilleFM/Everhoof — not Music catalogue nor
  // Streaming mode. Guest only, no account. The
  // official opus mount linked from the station's
  // own site is preloaded instead of the AzuraCast
  // public page Okami pasted; opus playback needs
  // Okami's verdict. Favicon icon from the stream
  // host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Mew Wave Radio',
    group: 'Radio',
    note:
        'Mew Wave Radio — furry web radio, original '
        'music 24/7, no account needed.',
    defaultUrl: 'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
  ),
  // §1425 (Okami 2027-01-01 18:17 CST): Furry
  // Radio (https://laut.fm/furryradio) is a
  // continuous German furry web-radio station on
  // laut.fm (MP3 128 in radio directories), so
  // Multimedia Radio like Senderjf/Mew Wave — not
  // Music catalogue nor Streaming mode. Guest
  // only, no account. The stable laut.fm mount
  // (station subdomain, no temporary query) is
  // preloaded instead of the station page Okami
  // pasted. Favicon icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Furry Radio',
    group: 'Radio',
    note:
        'Furry Radio (laut.fm, MP3 128) — German '
        'furry web radio, no account needed.',
    defaultUrl: 'https://furryradio.stream.laut.fm/furryradio',
  ),
  // §1426 (Okami 2027-01-01 18:21 CST): Fluff
  // Radio is a continuous furry web-radio station;
  // Okami pasted both mounts. The direct MP3 mount
  // is preloaded over HLS (live.m3u8): same station,
  // direct audio like sibling radio presets, ICY
  // song title in the bar. Multimedia Radio like
  // Senderjf/Mew Wave — not Music catalogue nor
  // Streaming mode. Guest only, no account.
  // Favicon icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Fluff Radio',
    group: 'Radio',
    note:
        'Fluff Radio — furry web radio, '
        'no account needed.',
    defaultUrl: 'https://diffusion.fluffradio.com/live.mp3',
  ),
  // §1428 (Okami 2027-01-01 18:25 CST): Furry
  // Pirate Radio is a continuous automated furry
  // web-radio station (bungles.net/furry_pirate_radio
  // links the Icecast mount for media players), so
  // Multimedia Radio like Fluff/Furry Radio — not
  // Music catalogue nor Streaming mode. Guest only,
  // no account. The Icecast mount Okami pasted is
  // preloaded instead of the station page. Favicon
  // icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Furry Pirate Radio',
    group: 'Radio',
    note:
        'Furry Pirate Radio — automated furry web '
        'radio, no account needed.',
    defaultUrl: 'https://icecast.bungles.net/furry_pirate_radio',
  ),
  // §1431 (Okami 2027-01-01 18:29 CST): Furries
  // United Germany (https://laut.fm/
  // furries-united-germany) is a continuous German
  // furry web-radio station on laut.fm (dance/EDM,
  // "Your daily Furdance"), so Multimedia Radio like
  // Furry Radio/Senderjf — not Music catalogue nor
  // Streaming mode. Guest only, no account. The
  // stable laut.fm mount (station subdomain, no
  // autoplay query) is preloaded instead of the
  // station page Okami pasted. Favicon icon from
  // the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Furries United Germany',
    group: 'Radio',
    note:
        'Furries United Germany (laut.fm) — German '
        'furry dance web radio, no account needed.',
    defaultUrl:
        'https://furries-united-germany.stream.laut.fm/furries-united-germany',
  ),
  // §442 research: verified candidate stations; playback
  // still needs Okami's phone verdict before calling them
  // proven. SomaFM is user-added only (personal-use terms).
  // §1429 (Okami 2027-01-01 18:26 CST): Okami pasted
  // https://stream.furryrefuge.com/index.html — the
  // Furry Refuge Radio station page, which names
  // radio.furryrefuge.com as its feed. That is this
  // same station, already preset here since §442 with
  // the AzuraCast MP3 mount (MP3 128 in radio
  // directories), so no duplicate preset: Multimedia
  // Radio like Fluff/Furry Pirate Radio — not Music
  // catalogue nor Streaming mode. Guest only, no
  // account. Favicon icon from the stream host.
  StreamingPreset(
    kind: StreamingSourceKind.radio,
    category: MultimediaSourceCategory.radio,
    name: 'Furry Refuge Radio',
    group: 'Radio',
    note:
        'Furry Refuge Radio — furry web radio, '
        'no account needed.',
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
    name: 'TikTok Video',
    defaultUrl: 'https://www.tiktok.com/foryou',
    authOptions: ['none', 'web'],
    group: 'External',
    note:
        'TikTok normal: For You, Following, Hot, Search, Favourites and Playlists; website session for your account.',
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
    kind: StreamingSourceKind.hanimu,
    category: MultimediaSourceCategory.video,
    name: 'Hanimu',
    defaultUrl: 'https://hanimu.tv',
    group: 'Adult / NSFW',
    note:
        'Guest catalogue/official embed; optional web session. Hanimu has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiDb,
    category: MultimediaSourceCategory.video,
    name: 'HentaiDB',
    defaultUrl: 'https://hentaidb.xyz',
    group: 'Adult / NSFW',
    note:
        'Guest only. New domain: never create an account or give a password. Manga face lives in Manga/Series.',
    nsfw: true,
    authOptions: ['none'],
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
    kind: StreamingSourceKind.hanimu,
    category: MultimediaSourceCategory.streaming,
    name: 'Hanimu',
    defaultUrl: 'https://hanimu.tv',
    group: 'Adult / NSFW',
    note:
        'Guest streaming catalogue/official embed; optional web session. Hanimu has no API key.',
    nsfw: true,
    authOptions: ['none', 'web'],
  ),
  StreamingPreset(
    kind: StreamingSourceKind.hentaiDb,
    category: MultimediaSourceCategory.streaming,
    name: 'HentaiDB',
    defaultUrl: 'https://hentaidb.xyz',
    group: 'Adult / NSFW',
    note:
        'Guest streaming only. New domain: never create an account or give a password. Manga face lives in Manga/Series.',
    nsfw: true,
    authOptions: ['none'],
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
        'Backup anime source if Anikoto fails; sign-in required (its API answers 401 to guests), episodes open embedded.',
    defaultUrl: 'https://www.animeonsen.xyz',
    authOptions: ['web'],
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
        'Backup anime streaming if Anikoto fails; sign-in required (its API answers 401 to guests), episodes open embedded.',
    defaultUrl: 'https://www.animeonsen.xyz',
    authOptions: ['web'],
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
  // Streaming mode too (Okami 2026-12-19).
  // §756 (Okami 2026-12-19 23:29 CST: «Solo esta
  // tiktok live, falta tiktok normal»): TikTok Video
  // is a Streaming preset too, like YouTube/Bilibili
  // Video — the Video-category preset alone never
  // showed in Add streaming sources.
  StreamingPreset(
    kind: StreamingSourceKind.tiktok,
    category: MultimediaSourceCategory.streaming,
    name: 'TikTok Video',
    group: 'Video',
    note:
        'TikTok normal: For You home, Following, Hot (Discover), Search, Favourites and Playlists; website session for your account.',
    authOptions: ['none', 'web'],
    defaultUrl: 'https://www.tiktok.com/foryou',
  ),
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

/// §732: session buttons on Edit account, like
/// Gallery: Sign in with no session, Reconnect +
/// Disconnect with a saved one, none where the source
/// honestly has no account (guest-only preset).
enum StreamingSessionAction { signIn, reconnect, disconnect }

/// §1045 (Okami 2026-12-25 21:28 CST): HentaiDB in
/// Streaming asked for an API key it does not have.
/// §1038/§1009: guest only — no account, password,
/// website session or API key, in either face. A saved
/// source from before carries username/authKind/secret;
/// none of that may resurrect a Sign in entry point.
bool streamingSourceGuestOnly(StreamingSource source) =>
    source.kind == StreamingSourceKind.hentaiDb;

/// §1075 (Okami 2026-12-26 11:18 CST): unify the
/// Streaming and Gallery headers — the source button
/// carries source name and user like Gallery's
/// `identitySwitcherLabel` (`nhentai · okamiarata`),
/// never the bare source name. A signed-in source
/// without a stored username says so instead of
/// posing as Anonymous; guest-only says Anonymous.
String streamingSourceSwitcherLabel(StreamingSource source) {
  final String username = source.username.trim();
  final String user = username.isNotEmpty && source.isSignedIn
      ? username
      : source.isSignedIn
      ? 'Signed in'
      : 'Anonymous';
  return '${source.name} · $user';
}

bool streamingSourceCanSignIn(StreamingSource source) =>
    !streamingSourceGuestOnly(source) &&
    (source.isOwnServer ||
        streamingPreset(
          source.kind,
        ).authOptions.any((option) => option != 'none'));

List<StreamingSessionAction> streamingSessionActions(StreamingSource source) {
  if (streamingSourceGuestOnly(source)) return const [];
  if (source.isSignedIn) {
    return const [
      StreamingSessionAction.reconnect,
      StreamingSessionAction.disconnect,
    ];
  }
  if (streamingSourceCanSignIn(source)) {
    return const [StreamingSessionAction.signIn];
  }
  return const [];
}

/// §732: Disconnect clears the saved credential/
/// website session only — the source, its username
/// and local bookmarks stay, exactly like Gallery
/// disconnecting a website session keeps the account.
StreamingSource disconnectedStreamingSource(StreamingSource source) =>
    source.copyWith(
      username: streamingSourceGuestOnly(source) ? '' : null,
      secret: '',
      // §741: disconnect never lands back on guest
      // where the preset offers none (Twitch): it
      // returns to Sign in required, source kept.
      authKind: streamingPreset(source.kind).authOptions.contains('none')
          ? 'none'
          : streamingPreset(source.kind).authOptions.firstWhere(
              (option) => option != 'none',
              orElse: () => source.authKind,
            ),
    );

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
    this.description = '',
    this.tags = const [],
    this.liked = false,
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

  /// §1071: source synopsis/info and site tags where
  /// the source page names them (HentaiDB series);
  /// they travel to the detail, never invented.
  final String description;
  final List<String> tags;

  /// §1456: account favourite state the source itself
  /// reported for this entry (Pony.fm user_data.
  /// is_favourited in the HAR props), never a local
  /// like invented by the app.
  final bool liked;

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
  StreamingSourceKind.hanimu ||
  StreamingSourceKind.hentaila ||
  StreamingSourceKind.hentaiDb ||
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
          ? 'https://anikoto.cz/watch/${seg[1]}'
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
    // §835 (Okami 2026-12-20 22:27 CST: opening a
    // Hentai Haven series answered «without episodes
    // for this series in that listing»): a /watch/<slug>/
    // card IS the series page (episodes live under
    // /watch/<slug>/episode-<n>/, HAR open-hentai), so
    // the folder carries that page and resolves its
    // episodes there — never by regrouping a listing
    // refetched from the site home, whose cards/titles
    // need not contain the series anymore.
    StreamingSourceKind.hentaiHaven =>
      seg.length >= 2 && seg[0] == 'watch'
          ? 'https://hentaihaven.xxx/watch/${seg[1]}/'
          : null,
    // §1071 (Okami 2026-12-26 10:29 CST PC: «Hentaidb
    // sigue dando error en la reproducción», detail
    // «Stream could not play» with a LIVE badge on
    // /s/<id>): a HentaiDB /s/ card IS the series page,
    // its episodes live under /watch/<id> (§1009). It
    // was grouped as a playable episode, so the player
    // tried to play the series page itself. The folder
    // carries the series page and resolves episodes
    // there, like Haven §835; /watch, /r34 and /3d stay
    // playable episodes (§1015/§1068).
    StreamingSourceKind.hentaiDb =>
      seg.length >= 2 && seg[0] == 's'
          ? 'https://hentaidb.xyz/s/${seg[1]}'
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
/// §748: local playlist folder rows (`host|name`)
/// for one source host, as folder entries.
List<StreamingEntry> streamingLocalPlaylistFolders(
  List<String> rows,
  StreamingSource source,
) {
  final String host = Uri.tryParse(source.baseUrl)?.host ?? '';
  return [
    for (final String row in rows)
      if (row.contains('|') && row.split('|').first == host)
        StreamingEntry(
          title: row.split('|').sublist(1).join('|'),
          url:
              'fluffy-playlist://'
              '${Uri.encodeQueryComponent(row.split('|').sublist(1).join('|'))}',
          isFolder: true,
          author: source.name,
          category: 'Local playlist',
          nsfw: source.nsfw,
        ),
  ];
}

/// §781: account playlists sync in beside the local
/// ones — neither hides the other. Same name on both
/// sides shows once, as the account list (it opens the
/// synced contents); local-only lists stay local and
/// are never dressed as account sync.
List<StreamingEntry> streamingMergePlaylistFolders(
  List<StreamingEntry> local,
  List<StreamingEntry> account,
) {
  String key(StreamingEntry e) => e.title.trim().toLowerCase();
  final Set<String> accountNames = {for (final e in account) key(e)};
  StreamingEntry labelled(StreamingEntry e, String label) => StreamingEntry(
    title: e.title,
    url: e.url,
    isFolder: e.isFolder,
    mediaKind: e.mediaKind,
    thumbnailUrl: e.thumbnailUrl,
    nsfw: e.nsfw,
    secretUrl: e.secretUrl,
    playlistSourceKind: e.playlistSourceKind,
    isLive: e.isLive,
    category: e.category.isEmpty ? label : e.category,
    author: e.author,
    avatarUrl: e.avatarUrl,
    needsSignIn: e.needsSignIn,
    creatorId: e.creatorId,
    originId: e.originId,
    isGroupFolder: e.isGroupFolder,
  );
  return [
    for (final e in account) labelled(e, 'Account playlist'),
    for (final e in local)
      if (!accountNames.contains(key(e))) labelled(e, 'Local playlist'),
  ];
}

/// §781: sources whose account really has playlists
/// to sync with (Hentai Haven lists, AniPM folders,
/// YouTube/TikTok/Bilibili account playlists). Every
/// other anime/hentai source is local-only, honestly.
bool streamingPlaylistsSyncWithAccount(StreamingSourceKind kind) =>
    switch (kind) {
      StreamingSourceKind.hentaiHaven ||
      StreamingSourceKind.anipm ||
      StreamingSourceKind.youtube ||
      StreamingSourceKind.tiktok ||
      // §1097: Hanimu account playlists (Watch Later
      // included) sync in beside the local ones.
      StreamingSourceKind.hanimu ||
      StreamingSourceKind.bilibili => true,
      _ => false,
    };

/// §748 (Okami 2026-12-19 22:59 CST: every AniPM
/// category opened the same seasons grid): a category
/// folder (genre/tag filter URL) opens a series
/// listing, never a series' seasons. Series folders
/// keep series → seasons → episodes.
bool streamingIsCategoryFolderUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  // §1097: Hanimu internal folders — tag/studio/
  // playlist/categories open a listing, never a
  // series' seasons; the series folder itself keeps
  // series -> seasons -> episodes.
  if (uri.scheme == 'fluffy-hanimu') {
    return uri.host != 'series' && uri.host != 'video';
  }
  // §1108: HentaiDB Categories folders (Anime H / R34
  // / 3D) open that kind's listing, never a series'
  // seasons and never the mixed Home again.
  if (uri.scheme == 'fluffy-hentaidb') return true;
  if (uri.queryParameters.containsKey('genre') ||
      uri.queryParameters.containsKey('tag')) {
    return true;
  }
  final List<String> seg = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (seg.length >= 2 &&
      const {'genre', 'genres', 'category', 'tag', 'tags'}.contains(seg[0])) {
    return true;
  }
  // §782 (Okami 2026-12-20 01:04 CST): Hanime category
  // folders are /browse/tags/<tag> — not recognised, so
  // opening one fell into the seasons level and showed
  // a single «Season 1, 60 episodes» folder instead of
  // the category's videos. Hentai Haven R34 terms nest
  // the same way under /rule34/.
  if (seg.length >= 3 &&
      ((seg[0] == 'browse' && seg[1] == 'tags') ||
          (seg[0] == 'rule34' &&
              const {'category', 'tag', 'artist'}.contains(seg[1])))) {
    return true;
  }
  // §835 (Okami 2026-12-20 22:28 CST: «Las categorias
  // de hentai haven solo dan un resultado» — BBW opened
  // as one «Season 1, 21 episodes» folder): Hentai
  // Haven genre folders are /series/<genre>/, and its
  // R34 term lists /rule34/categories|tags|top-artists/
  // — category listings, never a series' seasons.
  final String host = uri.host.toLowerCase();
  if (host == 'hentaihaven.xxx' || host.endsWith('.hentaihaven.xxx')) {
    if (seg.length >= 2 && seg[0] == 'series') return true;
    if (seg.length >= 2 &&
        seg[0] == 'rule34' &&
        const {'categories', 'tags', 'top-artists'}.contains(seg[1])) {
      return true;
    }
  }
  return false;
}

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

/// §878 (Okami 2026-12-21 17:57 CST probando §877:
/// «Los animes si se reproducen pero los videos de
/// r34 dan error en hentai haven»): a Hentai Haven
/// R34 card (/rule34/video/<slug>/) is one standalone
/// video, never a series. Grouping it by title made
/// a «1 episode» folder whose group path regrouped
/// from the anime Home listing (the R34 origin was
/// never recorded), so opening it errored «answered
/// without episodes for this series in that listing».
bool hentaiHavenRule34VideoUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  if (host != 'hentaihaven.xxx' && !host.endsWith('.hentaihaven.xxx')) {
    return false;
  }
  final List<String> seg = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  return seg.length >= 3 && seg[0] == 'rule34' && seg[1] == 'video';
}

/// Level 1: series cover folders. Real anime folders
/// pass through (an episode of the same series in the
/// same listing does not duplicate it); flat episodes
/// group by series. §878: standalone R34 videos pass
/// through playable, in listing order, on every
/// surface that groups (R34 root/tag/category/artist,
/// Search, Favourites, Playlists). [internalPathFor]
/// builds the group path for a title-grouped series
/// key.
List<StreamingEntry> streamingSeriesFolders(
  List<StreamingEntry> entries, {
  required StreamingSourceKind kind,
  required String Function(String key) internalPathFor,
}) {
  final List<StreamingEntry?> folders = [];
  final Set<String> folderUrls = {};
  final Map<String, List<StreamingEntry>> grouped = {};
  final Map<String, String> groupUrl = {};
  final Map<String, int> groupSlot = {};
  for (final StreamingEntry entry in entries) {
    if (entry.isFolder ||
        (kind == StreamingSourceKind.hentaiHaven &&
            hentaiHavenRule34VideoUrl(entry.url))) {
      if (folderUrls.add(entry.url)) folders.add(entry);
      continue;
    }
    final String? seriesUrl = streamingSeriesUrlForEpisode(kind, entry.url);
    final String key = seriesUrl ?? streamingSeriesKey(entry);
    if (key.isEmpty) continue;
    if (!grouped.containsKey(key)) {
      groupSlot[key] = folders.length;
      folders.add(null);
    }
    grouped.putIfAbsent(key, () => []).add(entry);
    groupUrl[key] = seriesUrl ?? internalPathFor(key);
  }
  for (final MapEntry<String, List<StreamingEntry>> group in grouped.entries) {
    final String url = groupUrl[group.key]!;
    final int slot = groupSlot[group.key]!;
    if (folderUrls.contains(url)) {
      folders[slot] = null;
      continue;
    }
    folderUrls.add(url);
    final StreamingEntry first = group.value.first;
    final String thumb = group.value
        .map((entry) => entry.thumbnailUrl)
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final bool internal = streamingIsGroupPath(url);
    folders[slot] = StreamingEntry(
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
    );
  }
  return folders.whereType<StreamingEntry>().toList();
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
        description: bySeason[label]!.first.description,
        tags: bySeason[label]!.first.tags,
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
    return [
      for (final row in rows)
        if (!tiktokVideoSourceRemoved(StreamingSource.fromRow(row.data)) &&
            !tiktokLiveSourceRemoved(StreamingSource.fromRow(row.data)) &&
            !animeOnsenSourceRemoved(StreamingSource.fromRow(row.data)))
          StreamingSource.fromRow(row.data),
    ];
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
    // §843: same official outside share form as the
    // embedded viewer (isOutside + aid/bvid/cid + p)
    // through the one shared builder — the §791
    // bvid&page form answered the generic playback
    // error on many videos (BV1DqH764EoA).
    final String? embed = bilibiliOfficialEmbedUrl(raw.trim());
    if (embed != null) return embed;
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
      // §1097: hanimu.tv is its own NSFW service
      // (contains('hanime') never matches it).
      host == 'hanimu.tv' ||
      host.endsWith('.hanimu.tv') ||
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
      host.contains('supjav') ||
      host.contains('hentaidb');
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
  if (!text.contains('://')) {
    // §755: a bare Jellyfin host:port is the LAN server
    // (http://host:8096); forcing https there made the
    // sign-in fail as «could not reach». A bare host
    // without a port keeps https (reverse proxy).
    final bool jellyfinPort =
        kind == StreamingSourceKind.jellyfin &&
        RegExp(r':\d+(/|$)').hasMatch(text);
    text = '${jellyfinPort ? 'http' : 'https'}://$text';
  }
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
        '($status). Check the username and password '
        'or API key, then sign in again.';
  }
  if (status == 404) {
    return 'Your $name server answered 404 at this '
        'address. Check the server URL and its base '
        'path in Edit account'
        '${source.kind == StreamingSourceKind.nextcloud ? ' — the WebDAV path remote.php/dav/files/<user>/ is built from it automatically' : ''}.';
  }
  if (status == 502 || status == 503 || status == 504) {
    return 'Your $name server answered $status: the '
        'reverse proxy reached the address but the '
        'server behind it did not answer. Check that '
        'the server is running, then try again.';
  }
  if (status != null) {
    return 'Your $name server answered $status. Check '
        'the server URL in Edit account, or try again.';
  }
  // §755: no HTTP answer at all — say which transport
  // failure it was instead of one generic «could not
  // reach» for timeout, TLS, DNS and a closed port.
  final DioExceptionType? type = error is DioException ? error.type : null;
  final String detail = '${error is DioException ? error.error ?? '' : error}'
      .toLowerCase();
  if (type == DioExceptionType.connectionTimeout ||
      type == DioExceptionType.sendTimeout ||
      type == DioExceptionType.receiveTimeout) {
    return 'Your $name server did not answer in time. '
        'Check that it is running and reachable from '
        'this network, then try again.';
  }
  if (type == DioExceptionType.badCertificate ||
      detail.contains('certificate')) {
    return 'The TLS certificate of your $name server '
        'was not accepted. Check the https address and '
        'its certificate in Edit account.';
  }
  if (detail.contains('failed host lookup') ||
      detail.contains('name or service not known') ||
      detail.contains('nodename nor servname')) {
    return 'The address of your $name server could not '
        'be resolved (DNS). Check the server URL in '
        'Edit account.';
  }
  if (detail.contains('connection refused')) {
    return 'Your $name server refused the connection. '
        'Check that it is running and that the port in '
        'the server URL is the right one.';
  }
  if (detail.contains('connection closed') ||
      detail.contains('connection reset') ||
      detail.contains('empty reply')) {
    return 'Your $name server closed the connection '
        'without answering. Check the reverse proxy / '
        'https setup for this address, or use the '
        'direct server address (http://host:8096 for '
        'Jellyfin on your network).';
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
        // §755: password, API key and legacy 'pat'
        // (token-or-password) all resolve to user id +
        // token here, so browse never re-asks and a
        // token is never sent as a password.
        jellyfinAuth = await jellyfinResolveAuth(source, dio: client);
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

/// §1420: Zeno.FM station pages carry their public
/// stream mount (stream.zeno.fm/<mount>) in the page
/// payload; the mount itself is not in the page text
/// directories expose, so it is resolved from the
/// official page Okami pasted, never invented.
String? zenoRadioStreamUrl(String html) {
  // §1439: Okami's Android log (2027-01-02 01:47 CST)
  // was ZenoRadio no-mount while icecast/azuracast/
  // shoutcast now-playing legs answered. The §1420
  // parser only knew one literal shape
  // (https://stream.zeno.fm/<alnum>); the station page
  // payload also escapes slashes as unicode, serves
  // http/link hosts, mounts with -/_ and names the
  // mount only inside the metadata-subscribe URL.
  // Read every public shape, never invent a mount.
  final String unescaped = html
      .replaceAll(r'\/', '/')
      .replaceAll(r'\u002f', '/')
      .replaceAll(r'\u002F', '/')
      .replaceAll('%2F', '/')
      .replaceAll('%2f', '/')
      .replaceAll('&amp;', '&');
  final RegExpMatch? direct = RegExp(
    r'https?://((?:stream(?:-\d+)?|link)\.zeno\.fm)/([A-Za-z0-9][A-Za-z0-9_-]*)',
  ).firstMatch(unescaped);
  if (direct != null) {
    final String host = direct.group(1)!.startsWith('link.')
        ? 'stream.zeno.fm'
        : direct.group(1)!;
    return 'https://$host/${direct.group(2)}';
  }
  final RegExpMatch? meta = RegExp(
    r'api\.zeno\.fm/mounts/metadata/subscribe/([A-Za-z0-9][A-Za-z0-9_-]*)',
  ).firstMatch(unescaped);
  if (meta != null) return 'https://stream.zeno.fm/${meta.group(1)}';
  return null;
}

Future<String> _zenoRadioResolvedUrl(StreamingSource source, {Dio? dio}) async {
  final Uri? uri = Uri.tryParse(source.baseUrl);
  if (uri == null ||
      uri.host.toLowerCase() != 'zeno.fm' ||
      !uri.path.startsWith('/radio/')) {
    return externalMediaResolvedUrl(source.baseUrl);
  }
  try {
    final Response<String> response = await (dio ?? streamingDio()).get<String>(
      source.baseUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/html,application/xhtml+xml,*/*'},
      ),
    );
    final String? stream = zenoRadioStreamUrl(response.data ?? '');
    Logger(
      'ZenoRadio',
    ).info('ZenoRadio leg outcome=${stream == null ? 'no-mount' : 'ok'}');
    return stream ?? externalMediaResolvedUrl(source.baseUrl);
  } catch (_) {
    Logger('ZenoRadio').info('ZenoRadio leg outcome=error');
    return externalMediaResolvedUrl(source.baseUrl);
  }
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
      return _browseYouTube(source, dio: dio, path: path);
    case StreamingSourceKind.picarto:
      return _browsePicarto(source, dio: dio);
    case StreamingSourceKind.twitch:
      return _browseTwitch(
        source,
        dio: dio,
        follows: path == 'follows',
        path: path,
      );
    case StreamingSourceKind.kick:
      return _browseKick(
        source,
        dio: dio,
        follows: path == 'follows',
        path: path,
      );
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
      // §744: a genre folder opens its own filter,
      // never the Home catalogue again.
      final Uri? folderUri = path == null ? null : Uri.tryParse(path);
      return _browseHentaiLa(
        source,
        dio: dio,
        query: folderUri?.queryParameters ?? const {},
      );
    case StreamingSourceKind.hentaiDb:
      return _browseHentaiDb(source, dio: dio, path: path);
    case StreamingSourceKind.hanimu:
      return _browseHanimu(source, dio: dio, path: path);
    case StreamingSourceKind.ponyFm:
      return _browsePonyFm(source, dio: dio, path: path);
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
          // §1420: a Zeno.FM radio page resolves its
          // public stream mount; every other default
          // source keeps its official page/stream URL.
          url: source.category == MultimediaSourceCategory.radio
              ? await _zenoRadioResolvedUrl(source, dio: dio)
              : externalMediaResolvedUrl(source.baseUrl),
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
          // §1432: a radio tile/bar/detail shows the
          // source icon until the playing song brings
          // its own art — never the generic radio glyph.
          thumbnailUrl: source.category == MultimediaSourceCategory.radio
              ? radioSourceIconUrl(source.baseUrl)
              : '',
        ),
      ];
  }
}

/// §996/§1009 HentaiDB streaming face: anime h
/// episodes, R34 videos and 3D animations (HAR
/// routes), manga cards never enter Streaming.
/// Guest only; no account, password or session.
Future<List<StreamingEntry>> _browseHentaiDb(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String query = '',
  int page = 1,
}) async {
  try {
    final Dio client = dio ?? streamingDio();
    final List<HentaiDbCard> cards;
    if (path != null && path.contains('/s/')) {
      cards = await hentaiDbSeriesEpisodes(client, Uri.parse(path).path);
    } else {
      // §1108: a Categories folder carries its kind
      // (fluffy-hentaidb://categories/anime|r34|3d) and
      // lists only that kind; Home/Hot stay mixed.
      final Uri? folderUri = path == null ? null : Uri.tryParse(path);
      final String? kind =
          folderUri != null && folderUri.scheme == 'fluffy-hentaidb'
          ? folderUri.pathSegments
                .where((segment) => segment.isNotEmpty)
                .lastOrNull
          : null;
      cards = await hentaiDbVideoSearch(
        client,
        section: const {'anime', 'r34', '3d'}.contains(kind)
            ? kind!
            : path == 'popular'
            ? 'popular'
            : 'home',
        query: query,
        page: page,
      );
    }
    return [
      for (final HentaiDbCard card in cards) hentaiDbStreamingEntry(card),
    ];
  } on HentaiDbException catch (e) {
    throw StateError(e.message);
  }
}

/// §1120: scroll page of a HentaiDB listing — a
/// Categories folder (Anime H/R34/3D) or Home/Hot.
/// Guest only; an empty page ends the listing.
Future<List<StreamingEntry>> browseHentaiDbListingPage(
  StreamingSource source, {
  Dio? dio,
  String? path,
  bool popular = false,
  required int page,
}) => _browseHentaiDb(
  source,
  dio: dio,
  path: popular ? 'popular' : path,
  page: page,
);

/// §1071: one HentaiDB video-face card as a Streaming
/// entry. A series card (/s/<id>) is a folder opening
/// its /watch episodes, never a playable/live entry;
/// episode, R34 and 3D cards stay playable. Guest only,
/// Bookmarks, no local like.
StreamingEntry hentaiDbStreamingEntry(HentaiDbCard card) => StreamingEntry(
  title: card.title,
  url: '$hentaiDbBaseUrl${card.path}',
  isFolder: card.path.startsWith('/s/'),
  // §1071: artist is the studio the series page names
  // (Queen Bee), never the site name when known.
  author: card.studio.isNotEmpty ? card.studio : 'HentaiDB',
  category: card.section,
  // §1209: card grid paints the site thumbnail,
  // never the full /cm/ page.
  thumbnailUrl: hentaiDbThumbUrl(card.cover) ?? '',
  nsfw: true,
  description: card.description,
  tags: card.tags,
);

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
    // §878: R34 video pages are episode cards too.
    StreamingSourceKind.hentaiHaven => RegExp(
      r'href="((?:https?://[^"/]+)?/(?:watch|episode|video|rule34/video)/[^"#?]+)"',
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
      // §878: trailing slash made .last empty, so a
      // synthetic single-episode anchor never parsed.
      title = Uri.parse(url).pathSegments
          .lastWhere((s) => s.isNotEmpty, orElse: () => '')
          .replaceAll('-', ' ')
          .trim();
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

/// §1126 (Okami 2026-12-28 02:28 CST: «No funciona
/// la busqueda en hentaila», Search «incest» answered
/// without catalogue results + Sign in): the catalogue
/// search= leg matches titles, so a genre word in
/// English finds nothing while the site genre is
/// «Incesto» (slug incesto, §777). A search that
/// answers empty retries as the site's own genre when
/// the query names one (real genre list, never an
/// invented slug); still empty is an honest empty,
/// never a sign-in error blaming the session.
String? hentaiLaGenreSlugForQuery(String query, List<StreamingEntry> genres) {
  String norm(String v) => v
      .toLowerCase()
      .replaceAll(RegExp(r'[áàä]'), 'a')
      .replaceAll(RegExp(r'[éèë]'), 'e')
      .replaceAll(RegExp(r'[íìï]'), 'i')
      .replaceAll(RegExp(r'[óòö]'), 'o')
      .replaceAll(RegExp(r'[úùü]'), 'u')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  String q = norm(query);
  // English genre word Okami searched; the site genre
  // is Spanish. Only aliases proven by a report.
  const Map<String, String> aliases = {'incest': 'incesto'};
  q = aliases[q] ?? q;
  if (q.isEmpty) return null;
  for (final StreamingEntry genre in genres) {
    final String slug = Uri.tryParse(genre.url)?.queryParameters['genre'] ?? '';
    if (norm(slug) == q || norm(genre.title) == q) return slug;
  }
  return null;
}

/// §896 (Okami 2026-12-21 20:52-20:53 CST: AniPM
/// «marca que estoy en guest» and reconnecting opened
/// a black sign-in page): AniPM's own session route
/// is GET /api/auth/me — guest answers {"user":null}
/// (verified live guest 2026-12-21), a signed-in
/// session names its user. That answer, never a
/// guest cookie or a DOM marker, is the capture
/// proof, like Hentai Haven §710 / Anikoto §728.
bool aniPmAuthMeSignedIn(Object? data) {
  if (data is! Map) return false;
  final Object? user = data['user'];
  if (user is Map) return user.isNotEmpty;
  return user is String && user.trim().isNotEmpty;
}

/// §896: AniPM session proof from captured cookies,
/// Dio first and the hidden WebView fetch as the
/// Cloudflare-walled fallback (§808 shape).
Future<bool> aniPmSessionAuthenticated(
  Map<String, String> cookies, {
  Dio? dio,
}) async {
  if (cookies.isEmpty) return false;
  try {
    final Response<Object?> status = await (dio ?? streamingDio()).get<Object?>(
      'https://anipm.pk/api/auth/me',
      options: Options(
        headers: {
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
          'Referer': 'https://anipm.pk/',
          'Accept': 'application/json',
        },
      ),
    );
    if (aniPmAuthMeSignedIn(status.data)) return true;
  } on Object {
    // WebView proof below.
  }
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  if (fetcher == null) return false;
  try {
    final String text = await fetcher(
      pageUrl: 'https://anipm.pk/',
      url: 'https://anipm.pk/api/auth/me',
    ).timeout(const Duration(seconds: 25));
    return aniPmAuthMeSignedIn(_jsonBody(text));
  } on Object {
    return false;
  }
}

/// §1084 (Okami 2026-12-26 14:23 CST, Android:
/// «Hentai haven ya no detecta sesion» — signed-in
/// home, avatar visible, checkmark opaque): the
/// cms user-status answer, tolerant of nesting.
/// Only an explicit authenticated flag (or a named
/// user beside it) proves the session; guest
/// answers false/null and stays opaque (§728).
bool hentaiHavenUserStatusSignedIn(Object? data) {
  Object? node = data is String ? _jsonBody(data) : data;
  for (int depth = 0; depth < 3 && node is Map; depth++) {
    if (node['isAuthenticated'] == true ||
        node['authenticated'] == true ||
        node['is_authenticated'] == true) {
      return true;
    }
    if (node['isAuthenticated'] == false ||
        node['authenticated'] == false ||
        node['is_authenticated'] == false) {
      return false;
    }
    node = node['data'] ?? node['user'] ?? node['result'];
  }
  return false;
}

/// §1084: ask cms user-status from *inside* the
/// capture page itself — same live cookies the
/// user just signed in with. The §808 hidden
/// WebView leg stands on its own page and can
/// answer guest/contended while the capture page
/// is signed in; the §897 DOM proof needs the
/// sidebar open (Sign out is hidden text on
/// mobile, innerText never carries it). The
/// fetch is async, so the script caches the
/// answer on window and each readiness poll
/// reads it; a guest/error answer retries after
/// 8 s so signing in without a reload still
/// lights the check. Nothing is saved by this:
/// the manual tap still owns the save.
const String hentaiHavenUserStatusProbeScript = r'''
(() => {
  const now = Date.now();
  const cached = window.__hhUserStatus;
  if (!cached || (cached.text !== 'signed' && now - cached.at > 8000)) {
    window.__hhUserStatus = {text: cached ? cached.text : '', at: now};
    fetch('https://cms.hentaihaven.xxx/api/v1/user-status', {
      credentials: 'include',
      headers: {'accept': 'application/json, text/plain, */*'}
    }).then((r) => r.text()).then((t) => {
      let signed = false;
      try {
        const d = JSON.parse(t);
        const inner = (d && d.data) || d || {};
        signed = inner.isAuthenticated === true ||
          inner.authenticated === true;
      } catch (e) {}
      window.__hhUserStatus = {text: signed ? 'signed' : t, at: Date.now()};
    }).catch(() => {
      window.__hhUserStatus = {text: 'error', at: Date.now()};
    });
  }
  return window.__hhUserStatus.text || '';
})()
''';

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
          'Origin': 'https://hentaihaven.xxx',
          'Accept': 'application/json, text/plain, */*',
        },
      ),
    );
    if (hentaiHavenUserStatusSignedIn(status.data)) return true;
  } on Object {
    // WebView proof below.
  }
  // §808: cms over Dio is Cloudflare-walled (403 even
  // signed in); ask from inside the hidden WebView,
  // whose live cookies are the capture itself.
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  if (fetcher == null) return false;
  try {
    final String text = await fetcher(
      pageUrl: 'https://hentaihaven.xxx/',
      url: 'https://cms.hentaihaven.xxx/api/v1/user-status',
    ).timeout(const Duration(seconds: 25));
    return hentaiHavenUserStatusSignedIn(text);
  } on Object {
    return false;
  }
}

/// §804 (Okami 2026-12-20: «En las categorias no sigue
/// cargando, aunque si hay paginacion»): the catalogue
/// query behind a HentaiLa listing page — Home/Hot
/// order, an opened genre folder, or the current
/// search — so scrolling can ask page=2,3,... of the
/// SAME listing (HAR catalogo?genre=...&page=3).
/// Null where there is no paginated catalogue (the
/// genre list itself, Random, Status...).
Map<String, String>? hentaiLaCatalogueQueryFor({
  required StreamingBrowseMode mode,
  String? path,
  String searchQuery = '',
}) {
  final String q = searchQuery.trim();
  if (q.isNotEmpty) {
    return q.startsWith('genre:')
        ? {'genre': q.substring(6)}
        : q.startsWith('letter:')
        ? {'letter': q.substring(7).toUpperCase()}
        : {'search': q};
  }
  if (path != null && path.contains('catalogo')) {
    final Map<String, String> params = Map.of(
      Uri.tryParse(path)?.queryParameters ?? const {},
    )..remove('page');
    return params;
  }
  return switch (mode) {
    StreamingBrowseMode.newStreams => {'order': 'latest_added'},
    StreamingBrowseMode.popular => {'order': 'score'},
    _ => null,
  };
}

/// §804: one catalogue page; an empty page is the end
/// of the listing, not an error.
Future<List<StreamingEntry>> browseHentaiLaCataloguePage(
  StreamingSource source, {
  required Map<String, String> query,
  required int page,
  Dio? dio,
}) {
  return _browseHentaiLa(
    source,
    dio: dio,
    query: {...query, if (page > 1) 'page': '$page'},
    allowEmpty: page > 1,
  );
}

Future<List<StreamingEntry>> _browseHentaiLa(
  StreamingSource source, {
  Dio? dio,
  Map<String, String> query = const {},
  bool allowEmpty = false,
}) async {
  final Uri? base = Uri.tryParse(source.baseUrl.trim());
  final Map<String, String> params = {
    ...?base?.queryParameters,
    ...query,
    // §745: a bare catalogue call (series folder
    // regrouping the Home listing) must ask the same
    // Home order, or the opened series is not in the
    // answer and its episodes never load.
    if (!query.containsKey('genre') &&
        !query.containsKey('search') &&
        !query.containsKey('letter') &&
        !query.containsKey('order'))
      'order': 'latest_added',
    'x-sveltekit-invalidated': '001',
  };
  final Response<String> response = await (dio ?? streamingDio()).get<String>(
    'https://hentaila.com/catalogo/__data.json',
    queryParameters: params,
    options: Options(
      responseType: ResponseType.plain,
      headers: const {'User-Agent': adultSiteUserAgent},
    ),
  );
  final List<StreamingEntry> entries = parseHentaiLaCatalogoData(
    response.data ?? '',
    source,
  );
  if (entries.isEmpty && !allowEmpty) {
    throw StateError(
      'HentaiLa answered without catalogue results. '
      'Sign in with a website session or check the URL '
      'in Edit account.',
    );
  }
  return entries;
}

/// §743: adult sites behind Cloudflare (Hentai Haven,
/// Okami 2026-12-19 22:40 CST) refuse the bare
/// 'Mozilla/5.0' agent with 403 even with a valid
/// saved session, and the raw Dio 403 was disguised
/// as "refused this sign-in". Send a full browser
/// agent like the HAR captures; on 401/403 retry once
/// as guest (a stale cookie must not block the public
/// listing); if still refused, say bot check honestly
/// instead of blaming the sign-in.
const String adultSiteUserAgent =
    'Mozilla/5.0 (Linux; Android 14) '
    'AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/131.0 Mobile Safari/537.36';

/// §783: the agent the capture WebView used before it
/// switched to [adultSiteUserAgent]; a cf_clearance
/// saved then is bound to it. Empty before AppInfo is
/// ready (tests) — then that retry is skipped.
String captureUserAgent() {
  try {
    return AppInfo.instance.userAgent;
  } on Object {
    return '';
  }
}

Map<String, String> adultSiteHeaders(
  StreamingSource source, {
  bool withSession = true,
  String? referer,
  String? userAgent,
}) {
  final String session = source.secret.trim();
  return {
    'User-Agent': userAgent ?? adultSiteUserAgent,
    'Accept': 'text/html,application/xhtml+xml',
    'Accept-Language': 'en-US,en;q=0.9,es;q=0.8',
    // §783: a browser-shaped fetch, like the HAR.
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'none',
    'Upgrade-Insecure-Requests': '1',
    if (referer != null) 'Referer': referer,
    if (withSession && session.contains('=')) 'Cookie': session,
  };
}

/// §835 (Okami 2026-12-20 22:30-22:32 CST: R34
/// sections, Playlists and Favourites «no cargan
/// bien»): Hentai Haven account/R34 APIs asked like
/// the section page's own XHR (HAR shape) — bare
/// Cookie-only or document-shaped hits are walled.
Map<String, String> hentaiHavenApiHeaders(
  StreamingSource source, {
  required String referer,
}) {
  final String session = source.secret.trim();
  return {
    'User-Agent': adultSiteUserAgent,
    'Accept': 'application/json',
    'Accept-Language': 'en-US,en;q=0.9,es;q=0.8',
    'Origin': 'https://hentaihaven.xxx',
    'Referer': referer,
    'Sec-Fetch-Dest': 'empty',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Site': 'same-site',
    if (session.contains('=')) 'Cookie': session,
  };
}

/// §770: Bilibili API cards (rcmd/popular JSON):
/// data.item[] / data.list[] rows with bvid, title,
/// pic, owner.name / author. Hard block applies.
List<StreamingEntry> bilibiliEntriesFromApi(Object? data) {
  final List<StreamingEntry> entries = [];
  final Set<String> seen = {};
  void walk(Object? node, [String inheritedAuthor = '']) {
    if (node is Map) {
      // §854 (HAR Drive 2026-12-21): History rows name
      // bvid/cid/oid under history{} and the author as
      // author_name; Following archive rows sit under
      // modules.module_dynamic.major.archive with the
      // author in the sibling module_author.
      final Object? history = node['history'];
      final Map<dynamic, dynamic> historyMap = history is Map
          ? history
          : const {};
      final String bvid = '${node['bvid'] ?? historyMap['bvid'] ?? ''}';
      final String title = '${node['title'] ?? ''}'
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .trim();
      if (bvid.startsWith('BV') && title.isNotEmpty && seen.add(bvid)) {
        String pic = '${node['pic'] ?? node['cover'] ?? ''}';
        if (pic.startsWith('//')) pic = 'https:$pic';
        final Object? owner = node['owner'] ?? node['upper'];
        String author = owner is Map
            ? '${owner['name'] ?? ''}'
            : '${node['author'] ?? node['author_name'] ?? ''}';
        if (author.trim().isEmpty) author = inheritedAuthor;
        if (!adultCategoryBlocked(title)) {
          entries.add(
            StreamingEntry(
              title: title,
              // §843: carry the row's aid/cid when it
              // names them (rcmd/popular rows do), so
              // the official embed is complete without
              // a view-API round trip; rows without
              // them resolve in the player instead.
              url: () {
                final String aid =
                    '${node['aid'] ?? historyMap['oid'] ?? node['id'] ?? ''}';
                final String cid = '${node['cid'] ?? historyMap['cid'] ?? ''}';
                final List<String> query = [
                  if (RegExp(r'^\d+$').hasMatch(aid)) 'aid=$aid',
                  if (RegExp(r'^\d+$').hasMatch(cid)) 'cid=$cid',
                ];
                return 'https://www.bilibili.com/video/$bvid'
                    '${query.isEmpty ? '' : '?${query.join('&')}'}';
              }(),
              thumbnailUrl: pic,
              author: author,
              category: '${node['tname'] ?? node['typename'] ?? ''}',
              // §830: numeric aid for the favlist write;
              // rows name it aid (rcmd/arc) or id (fav
              // resources / search).
              originId: () {
                final String aid =
                    '${node['aid'] ?? historyMap['oid'] ?? node['id'] ?? ''}';
                return RegExp(r'^\d+$').hasMatch(aid) ? aid : '';
              }(),
            ),
          );
        }
      }
      String childAuthor = inheritedAuthor;
      final Object? modules = node['modules'];
      if (modules is Map && modules['module_author'] is Map) {
        final String name = '${(modules['module_author'] as Map)['name'] ?? ''}'
            .trim();
        if (name.isNotEmpty) childAuthor = name;
      }
      for (final Object? value in node.values) {
        walk(value, childAuthor);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value, inheritedAuthor);
      }
    }
  }

  walk(data);
  return entries;
}

Future<List<StreamingEntry>> _bilibiliApiEntries(
  StreamingSource source,
  String url, {
  Dio? dio,
}) async {
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    url,
    options: Options(
      headers: {
        ...adultSiteHeaders(source, referer: 'https://www.bilibili.com/'),
        'Accept': 'application/json',
      },
    ),
  );
  return bilibiliEntriesFromApi(response.data);
}

/// §854 (HAR bilibili_home de Okami, Drive
/// 2026-12-21): Home is the WBI-signed
/// x/web-interface/wbi/index/top/feed/rcmd feed
/// (fresh_type=4, ps=12, fresh_idx/brush growing on
/// scroll), not the unsigned index/top/feed/rcmd the
/// app asked before. Signed first, unsigned as the
/// fallback that already worked; page>1 is the scroll
/// continuation (fresh_idx/brush advance together).
Future<List<StreamingEntry>> _browseBilibiliApi(
  StreamingSource source, {
  required bool popular,
  Dio? dio,
  int page = 1,
}) async {
  if (popular) {
    return _bilibiliApiEntries(
      source,
      'https://api.bilibili.com/x/web-interface/popular?ps=20&pn=$page',
      dio: dio,
    );
  }
  final Map<String, String> params = {
    'fresh_type': '4',
    'feed_version': 'V8',
    'fresh_idx': '$page',
    'fresh_idx_1h': '$page',
    'brush': '$page',
    'ps': '12',
    'fetch_row': '1',
    'y_num': '4',
    'last_y_num': '4',
    'screen': '2239-1400',
    'device': 'linux',
    'homepage_ver': '1',
    'last_showlist': '',
    'uniq_id': '',
  };
  final String? signed = await _bilibiliWbiUrl(
    source,
    '/x/web-interface/wbi/index/top/feed/rcmd',
    params,
    dio: dio,
  );
  if (signed != null) {
    try {
      final List<StreamingEntry> entries = await _bilibiliApiEntries(
        source,
        signed,
        dio: dio,
      );
      if (entries.isNotEmpty) return entries;
    } on Object {
      // Unsigned fallback below.
    }
  }
  return _bilibiliApiEntries(
    source,
    'https://api.bilibili.com/x/web-interface/index/top/feed/rcmd'
    '?ps=20&fresh_type=3',
    dio: dio,
  );
}

/// §854: sign one WBI route with the nav wbi_img pair
/// (§829 machinery, shared). Null when nav names no
/// keys — callers keep their unsigned fallback.
Future<String?> _bilibiliWbiUrl(
  StreamingSource source,
  String path,
  Map<String, String> params, {
  Dio? dio,
  String referer = 'https://www.bilibili.com/',
}) async {
  final Object? nav = await _bilibiliApiJsonSafe(
    source,
    'https://api.bilibili.com/x/web-interface/nav',
    dio: dio,
    referer: referer,
  );
  final Object? wbiImg = nav is Map && nav['data'] is Map
      ? (nav['data'] as Map)['wbi_img']
      : null;
  if (wbiImg is! Map) return null;
  String keyOf(Object? url) => '${url ?? ''}'.split('/').last.split('.').first;
  final String imgKey = keyOf(wbiImg['img_url']);
  final String subKey = keyOf(wbiImg['sub_url']);
  if (imgKey.isEmpty || subKey.isEmpty) return null;
  final Map<String, String> signed = bilibiliWbiSignedParams(
    params,
    bilibiliWbiMixinKey(imgKey, subKey),
    wts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  );
  return Uri.https('api.bilibili.com', path, signed).toString();
}

/// §793 (Okami 2026-12-20 09:48 CST): Bilibili Search
/// scraped the search SPA and answered «without search
/// cards» signed in. The site's own search JSON API
/// carries the same bvid/title/pic/author rows §770
/// parses for Home.
Future<List<StreamingEntry>> searchBilibili(
  StreamingSource source,
  String query, {
  Dio? dio,
}) => _bilibiliApiEntries(
  source,
  'https://api.bilibili.com/x/web-interface/search/type'
  '?search_type=video&keyword=${Uri.encodeQueryComponent(query)}&page=1',
  dio: dio,
);

/// §792: defined category slug -> Bilibili region id
/// for the dynamic/region JSON API. Slugs without a
/// verified region id fall back to the search API for
/// that slug — real videos either way, never the one
/// generic «Bilibili» card the SPA scrape produced.
const Map<String, int> bilibiliCategoryRegionIds = {
  'douga': 1,
  'music': 3,
  'ent': 5,
  'knowledge': 36,
  'kichiku': 119,
  'dance': 129,
  'fashion': 155,
  'cinephile': 181,
  'tech': 188,
  'food': 211,
  'animal': 217,
  'car': 223,
  'sports': 234,
};

Future<List<StreamingEntry>> browseBilibiliCategory(
  StreamingSource source,
  String slug, {
  Dio? dio,
}) async {
  final int? rid = bilibiliCategoryRegionIds[slug];
  if (rid != null) {
    final List<StreamingEntry> entries = await _bilibiliApiEntries(
      source,
      'https://api.bilibili.com/x/web-interface/dynamic/region'
      '?ps=20&rid=$rid',
      dio: dio,
    );
    if (entries.isNotEmpty) return entries;
  }
  return searchBilibili(source, slug, dio: dio);
}

/// §794 (Okami 2026-12-20 09:48 CST): Bilibili
/// Following scraped t.bilibili.com SPA and answered
/// «without cards» signed in. The account dynamic
/// feed JSON carries the followed creators' videos
/// (archive bvid/title/cover rows §770 parses).
Future<List<StreamingEntry>> browseBilibiliFollowing(
  StreamingSource source, {
  Dio? dio,
  int page = 1,
  String offset = '',
}) async {
  // §854 (HAR bilibili_following): the site asks
  // type=all (archive rows parse, other dynamics
  // filter out) and paginates with offset=<cursor>
  // from data.offset; page alone is the fallback.
  final Object? data = await _bilibiliApiJson(
    source,
    'https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/all'
    '?type=all&platform=web&page=$page'
    '${offset.isEmpty ? '' : '&offset=${Uri.encodeQueryComponent(offset)}'}',
    dio: dio,
  );
  final Object? inner = data is Map ? data['data'] : null;
  _bilibiliCursors['following'] = inner is Map
      ? '${inner['offset'] ?? ''}'
      : '';
  return bilibiliEntriesFromApi(data);
}

/// §854 (HAR bilibili_my_history): Bilibili has its
/// own History — x/web-interface/history/cursor,
/// paginated by max/view_at from data.cursor. It was
/// missing from the menu entirely (§721 rule:
/// History gathers every source's own history).
Future<List<StreamingEntry>> browseBilibiliHistory(
  StreamingSource source, {
  Dio? dio,
  int page = 1,
  String cursor = '',
}) async {
  final List<String> parts = cursor.split('|');
  final String max = parts.isNotEmpty && parts.first.isNotEmpty
      ? parts.first
      : '0';
  final String viewAt = parts.length > 1 && parts[1].isNotEmpty
      ? parts[1]
      : '0';
  final Object? data = await _bilibiliApiJson(
    source,
    'https://api.bilibili.com/x/web-interface/history/cursor'
    '?max=$max&view_at=$viewAt'
    '&business=${page > 1 ? 'archive' : ''}&ps=20&type=all',
    dio: dio,
  );
  _bilibiliCursors['history'] = _bilibiliHistoryCursorOf(data);
  return bilibiliEntriesFromApi(data);
}

String _bilibiliHistoryCursorOf(Object? data) {
  final Object? inner = data is Map ? data['data'] : null;
  final Object? cursor = inner is Map ? inner['cursor'] : null;
  if (cursor is! Map) return '';
  final String max = '${cursor['max'] ?? ''}';
  final String viewAt = '${cursor['view_at'] ?? ''}';
  return max.isEmpty || max == '0' ? '' : '$max|$viewAt';
}

/// §854: scroll cursors the last first-page load
/// earned (Following offset, History max|view_at),
/// keyed by section; page 1 always resets them.
final Map<String, String> _bilibiliCursors = {};

/// §795/§796: Bilibili account uid from the saved
/// website session (DedeUserID cookie) or a numeric
/// username. Never logged.
String bilibiliAccountUid(StreamingSource source) {
  final RegExpMatch? match = RegExp(
    r'DedeUserID=(\d+)',
  ).firstMatch(source.secret);
  if (match != null) return match.group(1)!;
  final String user = source.username.trim();
  return RegExp(r'^\d+$').hasMatch(user) ? user : '';
}

Future<Object?> _bilibiliApiJson(
  StreamingSource source,
  String url, {
  Dio? dio,
}) async {
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    url,
    options: Options(
      headers: {
        ...adultSiteHeaders(source, referer: 'https://www.bilibili.com/'),
        'Accept': 'application/json',
      },
    ),
  );
  return response.data;
}

/// §796: account favourite folders = Playlists
/// (space/<uid>/favlist, §721), via the fav folder
/// JSON API; opening one lists its resources (§795).
Future<List<StreamingEntry>> browseBilibiliPlaylists(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String uid = bilibiliAccountUid(source);
  if (uid.isEmpty) return const [];
  final Object? data = await _bilibiliApiJson(
    source,
    // §849 HAR: type=2 is the video-folder list.
    'https://api.bilibili.com/x/v3/fav/folder/created/list-all'
    '?type=2&up_mid=$uid',
    dio: dio,
  );
  final List<StreamingEntry> folders = [];
  void walk(Object? node) {
    if (node is Map) {
      final String id = '${node['id'] ?? ''}';
      final String title = '${node['title'] ?? ''}'.trim();
      if (id.isNotEmpty &&
          title.isNotEmpty &&
          node.containsKey('media_count')) {
        folders.add(
          StreamingEntry(
            title: title,
            url: 'https://space.bilibili.com/$uid/favlist?fid=$id',
            isFolder: true,
            author: 'Bilibili',
            category: '${node['media_count']} videos',
          ),
        );
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(data);
  return folders;
}

Future<List<StreamingEntry>> browseBilibiliFavFolder(
  StreamingSource source,
  String mediaId, {
  Dio? dio,
}) => _bilibiliApiEntries(
  source,
  // §854 (HAR bilibili_my_playlist): ps=40 with
  // order/type/tid, the site's own folder listing.
  'https://api.bilibili.com/x/v3/fav/resource/list'
  '?media_id=$mediaId&pn=1&ps=40&order=mtime&type=0&tid=0&platform=web',
  dio: dio,
);

/// §795: Favourites = the account's first favourite
/// folder resources, not the empty local section.
Future<List<StreamingEntry>> browseBilibiliFavourites(
  StreamingSource source, {
  Dio? dio,
}) async {
  final List<StreamingEntry> folders = await browseBilibiliPlaylists(
    source,
    dio: dio,
  );
  if (folders.isEmpty) return const [];
  final String fid = Uri.parse(folders.first.url).queryParameters['fid'] ?? '';
  if (fid.isEmpty) return const [];
  return browseBilibiliFavFolder(source, fid, dio: dio);
}

/// §829: Bilibili WBI signing — the space uploads
/// route moved behind `x/space/wbi/arc/search` with a
/// `w_rid` signature; the unsigned §796 route now
/// answers risk-control (-352/-799/412, verified live
/// 2026-12-20) and Profile showed «without uploads»
/// signed in. Keys come from the nav endpoint's
/// wbi_img pair, permuted into the mixin key.
String bilibiliWbiMixinKey(String imgKey, String subKey) {
  const List<int> perm = [
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];
  final String raw = '$imgKey$subKey';
  return String.fromCharCodes(
    perm.where((i) => i < raw.length).map((i) => raw.codeUnitAt(i)),
  ).substring(0, 32);
}

Map<String, String> bilibiliWbiSignedParams(
  Map<String, String> params,
  String mixinKey, {
  required int wts,
}) {
  final Map<String, String> signed = {...params, 'wts': '$wts'};
  final List<String> keys = signed.keys.toList()..sort();
  final String query = keys
      .map((k) => '$k=${Uri.encodeQueryComponent(signed[k]!)}')
      .join('&');
  signed['w_rid'] = md5Hex('$query$mixinKey');
  return signed;
}

Future<Object?> _bilibiliApiJsonSafe(
  StreamingSource source,
  String url, {
  Dio? dio,
  String referer = 'https://www.bilibili.com/',
}) async {
  try {
    final Response<Object?> response = await (dio ?? streamingDio())
        .get<Object?>(
          url,
          options: Options(
            validateStatus: (_) => true,
            headers: {
              ...adultSiteHeaders(source, referer: referer),
              'Accept': 'application/json',
            },
          ),
        );
    return _jsonBody(response.data);
  } on Object {
    return null;
  }
}

/// §796/§829: Profile = the account's own uploads,
/// not one generic «Bilibili» card. Signed WBI route
/// first; if risk control still walls plain HTTP, the
/// same signed URL through the hidden WebView XHR
/// (real browser, live session, §808 pattern); an
/// account with no uploads (or a walled uploads
/// route) still shows its real profile card from
/// `x/web-interface/card` instead of an error.
Future<List<StreamingEntry>> browseBilibiliProfile(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String uid = bilibiliAccountUid(source);
  if (uid.isEmpty) return const [];
  final String referer = 'https://space.bilibili.com/$uid/video';
  String uploadsUrl =
      'https://api.bilibili.com/x/space/arc/search'
      '?mid=$uid&pn=1&ps=20&order=pubdate';
  final Object? nav = await _bilibiliApiJsonSafe(
    source,
    'https://api.bilibili.com/x/web-interface/nav',
    dio: dio,
    referer: referer,
  );
  final Object? wbiImg = nav is Map && nav['data'] is Map
      ? (nav['data'] as Map)['wbi_img']
      : null;
  if (wbiImg is Map) {
    String keyOf(Object? url) =>
        '${url ?? ''}'.split('/').last.split('.').first;
    final String imgKey = keyOf(wbiImg['img_url']);
    final String subKey = keyOf(wbiImg['sub_url']);
    if (imgKey.isNotEmpty && subKey.isNotEmpty) {
      final Map<String, String> params = bilibiliWbiSignedParams(
        {
          'mid': uid,
          'pn': '1',
          'ps': '20',
          'order': 'pubdate',
          'platform': 'web',
          'web_location': '333.1387',
        },
        bilibiliWbiMixinKey(imgKey, subKey),
        wts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
      uploadsUrl = Uri.https(
        'api.bilibili.com',
        '/x/space/wbi/arc/search',
        params,
      ).toString();
    }
  }
  Object? data = await _bilibiliApiJsonSafe(
    source,
    uploadsUrl,
    dio: dio,
    referer: referer,
  );
  List<StreamingEntry> uploads = bilibiliEntriesFromApi(data);
  if (uploads.isEmpty) {
    final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
    if (fetcher != null) {
      try {
        final String text = await fetcher(
          pageUrl: referer,
          url: uploadsUrl,
        ).timeout(const Duration(seconds: 25));
        data = _jsonBody(text);
        uploads = bilibiliEntriesFromApi(data);
      } on Object {
        // Profile card fallback below.
      }
    }
  }
  if (uploads.isNotEmpty) return uploads;
  final Object? cardData = await _bilibiliApiJsonSafe(
    source,
    'https://api.bilibili.com/x/web-interface/card?mid=$uid',
    dio: dio,
    referer: referer,
  );
  final Object? card = cardData is Map && cardData['data'] is Map
      ? (cardData['data'] as Map)['card']
      : null;
  if (card is Map && '${card['name'] ?? ''}'.trim().isNotEmpty) {
    final String sign = '${card['sign'] ?? ''}'.trim();
    return [
      StreamingEntry(
        title: '${card['name']}'.trim(),
        url: 'https://space.bilibili.com/$uid',
        thumbnailUrl: '${card['face'] ?? ''}',
        author: sign.isEmpty ? 'Bilibili' : sign,
        category: '${card['fans'] ?? 0} followers · no uploads yet',
        isFolder: true,
      ),
    ];
  }
  return const [];
}

/// §830 (Okami 2026-12-20 16:12 CST: «Falta el boton
/// de favoritos que envia el video al favlist de
/// bilibili»): the heart writes to the account's
/// first favourite folder (§795) through the site's
/// own fav deal route — rid=aid, type=2 (video),
/// add/del_media_ids=folder, csrf=bili_jct from the
/// saved session (never logged). Aid comes from the
/// card row (§830 originId) or the view API by bvid.
Future<void> bilibiliSetFavourite(
  StreamingSource source,
  StreamingEntry entry, {
  required bool favourite,
  Dio? dio,
}) async {
  final String csrf =
      RegExp(r'bili_jct=([^;]+)').firstMatch(source.secret)?.group(1) ?? '';
  if (csrf.isEmpty) {
    throw StateError(
      'Bilibili favourites need the website session: '
      'Reconnect in Edit account and try again.',
    );
  }
  String aid = entry.originId.trim();
  if (!RegExp(r'^\d+$').hasMatch(aid)) {
    final String bvid =
        RegExp(r'(BV[0-9A-Za-z]+)').firstMatch(entry.url)?.group(1) ?? '';
    final Object? view = bvid.isEmpty
        ? null
        : await _bilibiliApiJsonSafe(
            source,
            'https://api.bilibili.com/x/web-interface/view?bvid=$bvid',
            dio: dio,
            referer: entry.url,
          );
    final Object? viewData = view is Map ? view['data'] : null;
    aid = viewData is Map ? '${viewData['aid'] ?? ''}' : '';
  }
  if (!RegExp(r'^\d+$').hasMatch(aid)) {
    throw StateError(
      'Bilibili did not name this video\'s id, so it '
      'cannot be sent to your favlist yet.',
    );
  }
  // §849 (HAR bilibili_video_like_playlist de Okami
  // 2026-12-21 12:45 CST, «El har de reproduccion y
  // controles de video de bilibili»): like and
  // favlist are separate site actions — POST
  // x/web-interface/archive/like (aid, like=1) and
  // the fav folder picker GET
  // x/v3/fav/folder/created/list-all?type=2&rid=<aid>
  // &up_mid=<uid> naming fav_state per folder, then
  // POST x/v3/fav/resource/deal per chosen folder
  // (platform=web). The heart now syncs both: like
  // first, then the favlist; un-heart removes the
  // video from every folder whose fav_state says it
  // is in there (the HAR adds to two folders; §830
  // only ever removed from the first).
  Future<void> postForm(String url, Map<String, String> data) async {
    final Response<Object?> response = await (dio ?? streamingDio())
        .post<Object?>(
          url,
          data: data,
          options: Options(
            validateStatus: (_) => true,
            contentType: Headers.formUrlEncodedContentType,
            headers: {
              ...adultSiteHeaders(source, referer: entry.url),
              'Accept': 'application/json',
            },
          ),
        );
    final Object? body = _jsonBody(response.data);
    final int code = body is Map ? (body['code'] as num?)?.toInt() ?? -1 : -1;
    if (code != 0) {
      throw StateError(
        'Bilibili refused the favourite (code $code). '
        'Reconnect the website session in Edit account '
        'or try again; nothing was faked locally.',
      );
    }
  }

  await postForm('https://api.bilibili.com/x/web-interface/archive/like', {
    'aid': aid,
    // HAR proves like=1; 2 is the site's unlike value.
    'like': favourite ? '1' : '2',
    'csrf': csrf,
  });
  final String uid = bilibiliAccountUid(source);
  final Object? folderData = uid.isEmpty
      ? null
      : await _bilibiliApiJsonSafe(
          source,
          'https://api.bilibili.com/x/v3/fav/folder/created/list-all'
          '?type=2&rid=$aid&up_mid=$uid',
          dio: dio,
          referer: entry.url,
        );
  final List<({String id, bool favState})> folders = [];
  void walkFolders(Object? node) {
    if (node is Map) {
      final String id = '${node['id'] ?? ''}';
      if (RegExp(r'^\d+$').hasMatch(id) && node.containsKey('media_count')) {
        folders.add((id: id, favState: '${node['fav_state'] ?? ''}' == '1'));
      }
      node.values.forEach(walkFolders);
    } else if (node is List) {
      node.forEach(walkFolders);
    }
  }

  walkFolders(folderData);
  if (folders.isEmpty) {
    final List<StreamingEntry> listed = await browseBilibiliPlaylists(
      source,
      dio: dio,
    );
    for (final StreamingEntry folder in listed) {
      final String fid = Uri.parse(folder.url).queryParameters['fid'] ?? '';
      if (fid.isNotEmpty) folders.add((id: fid, favState: false));
    }
  }
  if (folders.isEmpty) {
    throw StateError(
      'Bilibili answered without a favourite folder '
      'for your account; nothing was saved.',
    );
  }
  final List<String> targets = favourite
      ? (folders.any((f) => f.favState) ? const [] : [folders.first.id])
      : () {
          final List<String> inFolders = [
            for (final f in folders)
              if (f.favState) f.id,
          ];
          return inFolders.isEmpty ? [folders.first.id] : inFolders;
        }();
  for (final String fid in targets) {
    await postForm('https://api.bilibili.com/x/v3/fav/resource/deal', {
      'rid': aid,
      'type': '2',
      'add_media_ids': favourite ? fid : '',
      'del_media_ids': favourite ? '' : fid,
      'platform': 'web',
      'csrf': csrf,
    });
  }
}

/// §808: a Cloudflare interstitial, not the page —
/// markers present and no real listing anchors. A
/// solved page may still carry the challenge script
/// (§106), so anchors win.
bool adultHtmlIsChallenge(String html) {
  final String lower = html.toLowerCase();
  final bool marker =
      lower.contains('just a moment') ||
      lower.contains('_cf_chl') ||
      lower.contains('cf-challenge') ||
      lower.contains('challenge-platform');
  if (!marker) return false;
  return !lower.contains('/watch/') &&
      !lower.contains('/videos/hentai/') &&
      !lower.contains('/media/');
}

/// §808 (Okami 2026-12-20 14:07 CST: «Hentai Haven
/// aun falla», Home 403 even as guest): Cloudflare
/// walls plain HTTP from the phone (Dio TLS) no
/// matter the agent or saved clearance — §743/§783
/// retries all answered 403. Last try is the hidden
/// WebView document reader, a real browser with the
/// live session (the FurAffinity pattern); it is
/// mounted in Streaming mode too (philomena_webview).
Future<String?> _adultHtmlViaWebView(String url) async {
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  final Uri? uri = Uri.tryParse(url);
  if (reader == null || uri == null || uri.host.isEmpty) return null;
  // §841 (Okami 2026-12-21 08:58 CST: «Cuando recien
  // abri la app Hengai Haven si cargaba, pero ahora
  // sale asi» — Home 403 even guest minutes after it
  // loaded): one pass only. When the clearance has
  // gone stale the first navigation lands on the
  // challenge, whose solved reload kills the reader
  // script (§837) or returns the interstitial, and
  // the read gave up although the clearance was now
  // live in the hidden browser. Two passes, like
  // ToonKotsu §837; each bounded (§826).
  for (int pass = 0; pass < 2; pass++) {
    try {
      final String html = await reader(
        host: 'https://${uri.host}/',
        url: url,
      ).timeout(const Duration(seconds: 25));
      if (html.trim().isNotEmpty && !adultHtmlIsChallenge(html)) {
        return html;
      }
    } on Object {
      // Second pass on the earned clearance; then the
      // honest bot-check error.
    }
  }
  return null;
}

/// §808: JSON twin of the WebView fallback — the
/// site's own XHR from inside the hidden browser
/// (credentials included), for the HAR API endpoints
/// Cloudflare also 403s over Dio (Hentai Haven
/// /api/random, /api/rule34, cms lists/favourites).
/// Returns the decoded body, or null when neither
/// transport answered JSON.
Future<Object?> adultSiteJsonGet(
  StreamingSource source,
  String url, {
  Dio? dio,
  Map<String, Object?> queryParameters = const {},
  Map<String, String>? headers,
}) async {
  Object? data;
  int status = 0;
  try {
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      url,
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
      options: Options(
        validateStatus: (_) => true,
        headers: headers ?? adultSiteHeaders(source),
      ),
    );
    status = r.statusCode ?? 0;
    data = _jsonBody(r.data);
  } on DioException catch (e) {
    status = e.response?.statusCode ?? 0;
    data = _jsonBody(e.response?.data);
  }
  if (status < 400 && data != null) return data;
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  final Uri? uri = Uri.tryParse(url);
  if (fetcher == null || uri == null) return data;
  try {
    final String full = uri
        .replace(
          queryParameters: queryParameters.isEmpty
              ? uri.queryParameters
              : {
                  ...uri.queryParameters,
                  for (final e in queryParameters.entries) e.key: '${e.value}',
                },
        )
        .toString();
    // §841: same two passes as the document reader.
    for (int pass = 0; pass < 2; pass++) {
      try {
        final String text = await fetcher(
          pageUrl: 'https://hentaihaven.xxx/',
          url: full,
        ).timeout(const Duration(seconds: 25));
        final Object? decoded = _jsonBody(text);
        if (decoded != null) return decoded;
      } on Object {
        // Second pass; then the Dio body/error.
      }
    }
    return data;
  } on Object {
    return data;
  }
}

/// §808: capture cookies merged across origins —
/// the FIRST origin (the sign-in host itself) wins
/// duplicate names. The old last-wins merge let the
/// cms subdomain's cf_clearance/__cf_bm overwrite
/// the main host's, so browse replayed a clearance
/// minted for another host and Cloudflare 403'd.
Map<String, String> mergeStreamingCaptureCookies(
  List<Map<String, String>> perOrigin,
) {
  final Map<String, String> merged = {};
  for (final Map<String, String> origin in perOrigin) {
    for (final MapEntry<String, String> e in origin.entries) {
      if (e.value.isNotEmpty) merged.putIfAbsent(e.key, () => e.value);
    }
  }
  return merged;
}

/// §892 (Okami 2026-12-21 19:43 CST, §891: YouTube
/// Home Signed in still «answered without cards»;
/// log: signed=true, Dio 200 loggedOut, poster
/// loggedOut): the capture target for YouTube is
/// accounts.google.com (§753), so its cookies were
/// merged FIRST and won every duplicate name
/// (§808 first-wins) over the youtube.com origins
/// in extraOrigins. The browser never sends
/// .google.com cookie values to youtube.com, and
/// the same names (SAPISID, __Secure-*PSID…) carry
/// different values per domain family, so the saved
/// secret presented a mismatched session and
/// Innertube answered loggedOut even signed and
/// SAPISIDHASH-signed (§889). When the target is an
/// identity-provider host, the session origins
/// (extraOrigins) win duplicates and the provider
/// only fills gaps. Other sources keep §808:
/// sign-in host first.
List<String> streamingCaptureOrigins({
  required String url,
  List<String> extraOrigins = const [],
}) {
  final Uri? uri = Uri.tryParse(url);
  final String host = uri?.host ?? '';
  final List<String> target = [
    url,
    if (host.isNotEmpty) 'https://$host/',
    if (host.isNotEmpty && !host.startsWith('www.')) 'https://www.$host/',
    // §710 Hentai Haven session lives on the cms
    // subdomain (HAR api/v1/user-status); read its
    // cookies too or the bubble never lights.
    if (host == 'hentaihaven.xxx') 'https://cms.hentaihaven.xxx/',
  ];
  final bool identityProvider = host == 'accounts.google.com';
  return {
    if (identityProvider) ...extraOrigins,
    ...target,
    if (!identityProvider) ...extraOrigins,
  }.toList();
}

Future<String> fetchAdultSiteHtml(
  StreamingSource source,
  String url, {
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
  Future<Response<String>> get(bool withSession, {String? userAgent}) =>
      client.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: adultSiteHeaders(
            source,
            withSession: withSession,
            userAgent: userAgent,
          ),
        ),
      );
  int status = 403;
  try {
    final String html = (await get(true)).data ?? '';
    if (!adultHtmlIsChallenge(html)) return html;
  } on DioException catch (error) {
    status = error.response?.statusCode ?? status;
    if (status != 401 && status != 403) rethrow;
    // §783: retry the saved session under the capture
    // agent before ever dropping to guest — a
    // cf_clearance is UA-bound.
    if (source.secret.contains('cf_clearance=') &&
        captureUserAgent().isNotEmpty) {
      try {
        final String html =
            (await get(true, userAgent: AppInfo.instance.userAgent)).data ?? '';
        if (!adultHtmlIsChallenge(html)) return html;
      } on DioException {
        // guest retry / WebView below
      }
    }
    if (source.secret.contains('=')) {
      try {
        final String html = (await get(false)).data ?? '';
        if (!adultHtmlIsChallenge(html)) return html;
      } on DioException {
        // WebView fallback below
      }
    }
  }
  // §808: plain HTTP is walled; read through the
  // hidden WebView (real browser, live session).
  final String? viaWebView = await _adultHtmlViaWebView(url);
  if (viaWebView != null) return viaWebView;
  throw StateError(
    '${source.name} answered $status (bot check) even '
    'as guest; your saved sign-in was not blamed or '
    'cleared. Open Sign in / Reconnect in Edit '
    'account so the site sees a real browser session, '
    'then try again. If it persists, a sanitized HAR '
    'of Home is needed.',
  );
}

/// §743 hard block for adult category/tag names: the
/// shared prohibitedSignals plus category slugs that
/// imply minors on an adult source (teen, young,
/// school…) are never offered, NSFW on or off.
bool adultCategoryBlocked(String label) {
  final String slug = label.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '-',
  );
  const Set<String> minorTokens = {
    'teen',
    'young',
    'school',
    'schoolgirl',
    'schoolboy',
    'loli',
    'lolicon',
    'shota',
    'shotacon',
    'child',
    'children',
    'minor',
    'minors',
    'underage',
    'preteen',
    'cub',
    'cubs',
    'escolares',
    'colegialas',
    'colegiales',
    'menores',
  };
  if (slug.split('-').any(minorTokens.contains)) return true;
  return prohibitedSignals(
    host: '',
    tags: [label],
    description: label,
    rating: Rating.e,
  );
}

/// §743 Hentai Haven cards from its Next.js pages
/// (HARs hentaihaven-*): listing anchors
/// /watch/<slug>/ and /rule34/video/<slug>/, R34
/// category/tag/artist folders, and — on an opened
/// R34 category/tag page, whose videos exist only in
/// the escaped RSC payload — rule34-video rows with
/// slug, title.rendered and thumbnail_url. Hard block
/// applies to every card and folder.
List<StreamingEntry> parseHentaiHavenCards(
  String html,
  StreamingSource source,
  String pageUrl,
) {
  final Map<String, StreamingEntry> byUrl = {};
  void add(StreamingEntry entry) {
    if (entry.title.trim().isEmpty ||
        adultCategoryBlocked(entry.title) ||
        prohibitedSignals(
          host: 'hentaihaven.xxx',
          tags: [entry.title],
          description: entry.title,
          rating: Rating.e,
        )) {
      return;
    }
    byUrl.putIfAbsent(entry.url, () => entry);
  }

  String windowAttr(String window, String name) =>
      RegExp(
        '$name\\s*=\\s*"([^"]+)"',
        caseSensitive: false,
      ).firstMatch(window)?.group(1)?.trim() ??
      '';
  String clean(String v) =>
      v.replaceAll('&amp;', '&').replaceAll('&#39;', "'").trim();
  String slugTitle(String slug) {
    final String t = slug.replaceAll('-', ' ').trim();
    return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';
  }

  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/(watch|rule34/video)/([a-z0-9-]+)/?)"',
  ).allMatches(html)) {
    final String kind = match.group(2)!;
    final String slug = match.group(3)!;
    if (slug == 'page' || slug == 'categories' || slug == 'tags') continue;
    final int start = match.start - 600 < 0 ? 0 : match.start - 600;
    final int end = match.end + 600 > html.length
        ? html.length
        : match.end + 600;
    final String window = html.substring(start, end);
    final String forward = html.substring(match.start, end);
    String title = clean(windowAttr(forward, 'alt'));
    if (title.isEmpty) title = clean(windowAttr(forward, 'title'));
    if (title.isEmpty) title = slugTitle(slug);
    String poster = windowAttr(window, 'src');
    if (!poster.startsWith('http') ||
        poster.contains('logo') ||
        poster.contains('icon')) {
      poster = windowAttr(window, 'data-src');
    }
    if (!poster.startsWith('http')) poster = '';
    add(
      StreamingEntry(
        title: title,
        url: 'https://hentaihaven.xxx/$kind/$slug/',
        author: 'Hentai Haven',
        thumbnailUrl: poster,
        nsfw: true,
      ),
    );
    if (byUrl.length >= 80) break;
  }
  // §847 (HAR hentaihaven-home 2026-12-21): the
  // Home listing rows live in the Next flight payload
  // (initial.data: slug, cms link, title.rendered,
  // meta.vraven_remote_thumbnail) — plain in an RSC
  // answer, escaped inside the document. Anchors can
  // be absent (shell/RSC read), so parse the rows
  // themselves; 20 per /watch/page/<n>/ in the HAR.
  final String flight = html.replaceAll(r'\"', '"').replaceAll(r'\/', '/');
  for (final RegExpMatch match in RegExp(
    // §878: search rows can carry more fields between
    // link and title than Home rows; the window is
    // wide enough for both, slug==link still guards.
    r'"slug":"([a-z0-9-]+)","link":"https://(?:cms\.)?hentaihaven\.xxx/watch/([a-z0-9-]+)/"'
    r'.{0,1200}?"title":\{"rendered":"([^"]*)"\}'
    r'(?:.{0,600}?"vraven_remote_thumbnail":"([^"]*)")?',
    dotAll: true,
  ).allMatches(flight)) {
    final String slug = match.group(1)!;
    if (slug != match.group(2) || slug == 'page') continue;
    final String title = clean(match.group(3) ?? '');
    String poster = (match.group(4) ?? '').trim();
    if (poster.isNotEmpty && !poster.startsWith('http')) {
      poster =
          'https://img.hentaihaven.xxx/'
          '${poster.split('/').map(Uri.encodeComponent).join('/')}';
    }
    add(
      StreamingEntry(
        title: title.isEmpty ? slugTitle(slug) : title,
        url: 'https://hentaihaven.xxx/watch/$slug/',
        author: 'Hentai Haven',
        thumbnailUrl: poster.startsWith('http') ? poster : '',
        nsfw: true,
      ),
    );
    if (byUrl.length >= 80) break;
  }
  // RSC-escaped R34 rows (opened category/tag/artist).
  for (final RegExpMatch match in RegExp(
    r'\\"slug\\":\\"([a-z0-9-]+)\\",\\"status\\":\\"publish\\",'
    r'\\"type\\":\\"rule34-video\\".{0,400}?'
    r'\\"rendered\\":\\"(.+?)\\"[},]'
    r'(?:.{0,600}?\\"thumbnail_url\\":\\"(.+?)\\")?',
    dotAll: true,
  ).allMatches(html)) {
    final String slug = match.group(1)!;
    String unescape(String v) =>
        v.replaceAll(r'\/', '/').replaceAll(r'\"', '"').replaceAll(r'\\', r'\');
    final String title = clean(unescape(match.group(2) ?? ''));
    final String poster = unescape(match.group(3) ?? '');
    add(
      StreamingEntry(
        title: title.isEmpty ? slugTitle(slug) : title,
        url: 'https://hentaihaven.xxx/rule34/video/$slug/',
        author: 'Hentai Haven',
        thumbnailUrl: poster.startsWith('http') ? poster : '',
        nsfw: true,
      ),
    );
    if (byUrl.length >= 80) break;
  }
  // R34 listing folders (categories/tags/top-artists
  // pages link each term; the opened term itself and
  // pagination never become folders).
  final Uri page = Uri.parse(pageUrl);
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/rule34/(category|tag|artist)/([a-z0-9-]+)/?)"',
  ).allMatches(html)) {
    final String kind = match.group(2)!;
    final String slug = match.group(3)!;
    if (page.path.contains('/rule34/$kind/$slug')) continue;
    final int start = match.start - 400 < 0 ? 0 : match.start - 400;
    final int end = match.end + 400 > html.length
        ? html.length
        : match.end + 400;
    final String window = html.substring(start, end);
    String title = clean(windowAttr(window, 'title'));
    if (title.isEmpty) title = slugTitle(slug);
    add(
      StreamingEntry(
        title: title,
        url: 'https://hentaihaven.xxx/rule34/$kind/$slug/',
        author: 'Hentai Haven',
        isFolder: true,
        nsfw: true,
      ),
    );
    if (byUrl.length >= 120) break;
  }
  return byUrl.values.toList();
}

/// §835: episodes of one Hentai Haven series from its
/// /watch/<slug>/ page — episode anchors
/// /watch/<slug>/episode-<n>/ (HAR open-hentai),
/// numeric order, series poster from og:image. Hard
/// block applies to the series title/slug.
List<StreamingEntry> parseHentaiHavenSeriesEpisodes(
  String html,
  StreamingSource source,
  String seriesUrl,
) {
  final Uri? uri = Uri.tryParse(seriesUrl);
  final List<String> seg =
      uri?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
  if (seg.length < 2 || seg[0] != 'watch') return const [];
  final String slug = seg[1];
  String meta(String property) =>
      RegExp(
        '<meta[^>]+(?:property|name)="$property"[^>]+content="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(html)?.group(1)?.trim() ??
      RegExp(
        '<meta[^>]+content="([^"]+)"[^>]+(?:property|name)="$property"',
        caseSensitive: false,
      ).firstMatch(html)?.group(1)?.trim() ??
      '';
  final String seriesTitle = meta(
    'og:title',
  ).replaceAll('&amp;', '&').replaceAll('&#39;', "'").trim();
  final String title = seriesTitle.isEmpty
      ? '${slug.replaceAll('-', ' ')[0].toUpperCase()}'
            '${slug.replaceAll('-', ' ').substring(1)}'
      : seriesTitle;
  if (adultCategoryBlocked(title) ||
      adultCategoryBlocked(slug) ||
      prohibitedSignals(
        host: 'hentaihaven.xxx',
        tags: [title, slug],
        description: title,
        rating: Rating.e,
      )) {
    return const [];
  }
  final String poster = meta('og:image');
  final Map<int, StreamingEntry> byNumber = {};
  for (final RegExpMatch match in RegExp(
    'href="(?:https?://[^"/]+)?/watch/${RegExp.escape(slug)}/'
    'episode-(\\d+)/?"',
  ).allMatches(html)) {
    final int n = int.parse(match.group(1)!);
    byNumber.putIfAbsent(
      n,
      () => StreamingEntry(
        title: '$title — Episode $n',
        url: 'https://hentaihaven.xxx/watch/$slug/episode-$n/',
        author: 'Hentai Haven',
        thumbnailUrl: poster.startsWith('http') ? poster : '',
        nsfw: true,
      ),
    );
  }
  final List<int> numbers = byNumber.keys.toList()..sort();
  return [for (final int n in numbers) byNumber[n]!];
}

/// §835: a series folder resolves its episodes from
/// its own page (like HentaiLa §745), never by
/// regrouping a listing. A page without episode
/// anchors plays as itself (the series page is an
/// episode page for the embedded viewer).
Future<List<StreamingEntry>> fetchHentaiHavenSeriesEpisodes(
  StreamingSource source,
  String seriesUrl, {
  Dio? dio,
}) async {
  final String html = await fetchAdultSiteHtml(source, seriesUrl, dio: dio);
  final List<StreamingEntry> episodes = parseHentaiHavenSeriesEpisodes(
    html,
    source,
    seriesUrl,
  );
  if (episodes.isNotEmpty) return episodes;
  final List<StreamingEntry> cards = parseHentaiHavenCards(
    html,
    source,
    seriesUrl,
  ).where((e) => !e.isFolder && e.url == seriesUrl).toList();
  if (cards.isNotEmpty) return cards;
  final String slug = Uri.parse(
    seriesUrl,
  ).pathSegments.where((s) => s.isNotEmpty).last;
  return [
    StreamingEntry(
      title:
          '${slug.replaceAll('-', ' ')[0].toUpperCase()}'
          '${slug.replaceAll('-', ' ').substring(1)}',
      url: seriesUrl,
      author: 'Hentai Haven',
      nsfw: true,
    ),
  ];
}

/// §835 (Okami 2026-12-20 22:26 CST: «Hentai haven ya
/// carga home pero de corta, no me deja seguir
/// scrolleando»): the listing URL behind a Hentai
/// Haven page that paginates with the site's
/// /page/<n>/ form (HARs: /browse/trending/page/2/,
/// /series/uncensored/page/2/, /rule34/page/640/,
/// /rule34/tag/furry/page/2/). Null where there is no
/// paginated listing (genre list, Random, account
/// sections, a series' seasons/episodes).
String? hentaiHavenListingUrlFor({
  required StreamingSource source,
  required StreamingBrowseMode mode,
  String? path,
  String searchQuery = '',
}) {
  if (source.kind != StreamingSourceKind.hentaiHaven) return null;
  final String q = searchQuery.trim();
  if (q.isNotEmpty) return streamingDefinedSearchUrl(source, q);
  final String p = (path ?? '').trim();
  if (p.startsWith('http')) {
    final Uri? uri = Uri.tryParse(p);
    final List<String> seg =
        uri?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
    if (seg.isEmpty) return null;
    // Genre / R34 term / trending listings paginate;
    // a series page and account pages do not.
    if (seg[0] == 'series' ||
        seg[0] == 'browse' ||
        seg[0] == 'rule34' ||
        seg[0] == 'watch') {
      return p;
    }
    return null;
  }
  return switch (mode) {
    StreamingBrowseMode.newStreams ||
    StreamingBrowseMode.popular ||
    StreamingBrowseMode.r34 => streamingDefinedSectionUrl(source, mode),
    _ => null,
  };
}

/// §835/§847: page <n> of a Hentai Haven listing,
/// the site's /page/<n>/ form (Okami 2026-12-21
/// 12:40 CST + HAR hentaihaven-home: Home is
/// /watch/?sort=latest, then /watch/page/2/ …
/// /watch/page/6/ — the site's own pagination drops
/// the sort query; §835 kept it, an extrapolation
/// the HAR disproves). Search q/genre stay.
String hentaiHavenListingPageUrl(String listingUrl, int page) {
  if (page <= 1) return listingUrl;
  final Uri uri = Uri.parse(listingUrl);
  final String path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
  // Already paginated: replace the page number.
  final String paged = path.replaceFirst(RegExp(r'page/\d+/$'), 'page/$page/');
  final Map<String, String> query = {...uri.queryParameters}..remove('sort');
  // Rebuilt, not Uri.replace: replace keeps the old
  // query when handed an empty one, sort included.
  return Uri(
    scheme: uri.scheme,
    userInfo: uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: paged == path ? '${path}page/$page/' : paged,
    queryParameters: query.isEmpty ? null : query,
    fragment: uri.fragment.isEmpty ? null : uri.fragment,
  ).toString();
}

/// §835: one more listing page; empty means the
/// listing ended (scrolling stops asking).
Future<List<StreamingEntry>> browseHentaiHavenListingPage(
  StreamingSource source, {
  required String listingUrl,
  required int page,
  Dio? dio,
}) async {
  final String url = hentaiHavenListingPageUrl(listingUrl, page);
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  final List<StreamingEntry> cards = parseHentaiHavenCards(html, source, url);
  if (cards.isNotEmpty) return cards;
  // §847: a shell answer parses empty and would end
  // the scroll for good; re-read the rendered page
  // in the hidden WebView before calling it the end
  // (the search §835 pattern). Truly empty = ended.
  final String? rendered = await _adultHtmlViaWebView(url);
  if (rendered == null) return cards;
  return parseHentaiHavenCards(rendered, source, url);
}

/// §835 (Okami 2026-12-20 22:29 CST: «La busqueda no
/// funciona» — searching «futa» showed the latest
/// listing): does any card actually match the query?
bool hentaiHavenSearchMatches(List<StreamingEntry> entries, String query) {
  String norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  final String q = norm(query);
  if (q.isEmpty) return entries.isNotEmpty;
  return entries.any(
    (e) => norm(e.title).contains(q) || norm(e.url).contains(q),
  );
}

/// §878: is [found] just the latest-uploads rail?
/// True only when every card is also on the Home
/// latest listing. Genre/tag search results need not
/// carry the term in any title («futa» → futanari
/// genre results), so title matching alone rejected
/// real results as the rail (Okami 2026-12-21
/// 17:58 CST, §877: «Da este error al buscar
/// tambien»).
bool hentaiHavenSearchIsLatestRail(
  List<StreamingEntry> found,
  List<StreamingEntry> latest,
) {
  if (found.isEmpty || latest.isEmpty) return false;
  final Set<String> latestUrls = latest.map((e) => e.url).toSet();
  return found.every((e) => latestUrls.contains(e.url));
}

/// §878: the genre a search term names, when it
/// names one — exact slug/name, or the term as a
/// prefix of one («futa» → futanari, genre 229 in
/// the definition). Null for a plain text search.
StreamingEntry? hentaiHavenGenreForQuery(
  List<StreamingEntry> genres,
  String query,
) {
  String norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  final String q = norm(query);
  if (q.length < 3) return null;
  for (final StreamingEntry genre in genres) {
    final String slug = norm(
      Uri.tryParse(
            genre.url,
          )?.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '') ??
          '',
    );
    if (slug == q || norm(genre.title) == q) return genre;
  }
  for (final StreamingEntry genre in genres) {
    final String slug = norm(
      Uri.tryParse(
            genre.url,
          )?.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '') ??
          '',
    );
    if (slug.startsWith(q) || norm(genre.title).startsWith(q)) return genre;
  }
  return null;
}

/// §835: Hentai Haven search reads the defined
/// /search/?q= route; its server HTML can carry only
/// the latest-uploads rail (results load client-side),
/// which parsed as unrelated cards. When nothing
/// matches the query, re-read the rendered page in
/// the hidden WebView and prefer its cards; if still
/// nothing matches, fail honestly instead of showing
/// the latest listing as results.
/// §878: results for a genre/tag term need not carry
/// the term in their titles, so a non-matching set
/// is compared against the real Home latest listing
/// before it is called the rail; and a term that
/// names a genre falls back to that genre's listing
/// (the Categories route that already works).
Future<List<StreamingEntry>> searchHentaiHaven(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final String url = streamingDefinedSearchUrl(source, query)!;
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  final List<StreamingEntry> found = parseHentaiHavenCards(html, source, url);
  if (hentaiHavenSearchMatches(found, query)) return found;
  // §878: a different set than Home latest is the
  // real result list, titles or not.
  if (found.isNotEmpty) {
    try {
      const String homeUrl = 'https://hentaihaven.xxx/watch/?sort=latest';
      final String homeHtml = await fetchAdultSiteHtml(
        source,
        homeUrl,
        dio: dio,
      );
      final List<StreamingEntry> latest = parseHentaiHavenCards(
        homeHtml,
        source,
        homeUrl,
      );
      if (!hentaiHavenSearchIsLatestRail(found, latest)) return found;
    } on Object {
      // Home unreadable: rendered/genre paths below.
    }
  }
  for (int pass = 0; pass < 2; pass++) {
    final String? rendered = await _adultHtmlViaWebView(url);
    if (rendered == null) break;
    final List<StreamingEntry> renderedCards = parseHentaiHavenCards(
      rendered,
      source,
      url,
    );
    if (hentaiHavenSearchMatches(renderedCards, query)) {
      return renderedCards;
    }
    // Rendered results for a tag/genre term need not
    // carry the term in their titles; a different set
    // than the latest rail is the real result list.
    final Set<String> rail = found.map((e) => e.url).toSet();
    if (renderedCards.isNotEmpty &&
        renderedCards.any((e) => !rail.contains(e.url))) {
      return renderedCards;
    }
    // The reader snapshots on page-finished, before
    // client-side results mount; one settled retry.
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  // §878: a term that names a genre («futa») reads
  // that genre's listing — the same cards Categories
  // opens — instead of erroring.
  try {
    final List<StreamingEntry> genres = await fetchHentaiHavenCategories(
      source,
      dio: dio,
    );
    final StreamingEntry? genre = hentaiHavenGenreForQuery(genres, query);
    if (genre != null) {
      final List<StreamingEntry> entries = await _browseAdultEpisodes(
        source.copyWith(baseUrl: genre.url),
        dio: dio,
      );
      if (entries.isNotEmpty) return entries;
    }
  } on Object {
    // Honest error below.
  }
  throw StateError(
    'Hentai Haven answered search «$query» with its '
    'latest listing, not results. Try again, or open '
    'the genre in Categories; if it persists, a '
    'sanitized HAR of the site search is needed.',
  );
}

/// §743 Hentai Haven Categories: the full genre list
/// from the site's own HAR endpoint /api/random/
/// (genres: id/name/slug/count, 67 in the capture),
/// each opening series/<slug>/; minor-implying genres
/// are never offered. Falls back to the genre links
/// on the home page, then to Uncensored alone only if
/// the site refuses both — never silently one folder
/// while the site answered.
Future<List<StreamingEntry>> fetchHentaiHavenCategories(
  StreamingSource source, {
  Dio? dio,
}) async {
  List<StreamingEntry> folders(Iterable<({String name, String slug})> rows) {
    final Map<String, StreamingEntry> bySlug = {};
    for (final row in rows) {
      if (row.slug.isEmpty || adultCategoryBlocked(row.name)) continue;
      if (adultCategoryBlocked(row.slug)) continue;
      bySlug.putIfAbsent(
        row.slug,
        () => StreamingEntry(
          title: row.name,
          url: 'https://hentaihaven.xxx/series/${row.slug}/',
          author: 'Hentai Haven',
          isFolder: true,
          nsfw: true,
        ),
      );
    }
    return bySlug.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  try {
    final Object? data = await adultSiteJsonGet(
      source,
      'https://hentaihaven.xxx/api/random/?locale=en',
      dio: dio,
    );
    final Object? genres = data is Map ? data['genres'] : null;
    if (genres is List) {
      final List<StreamingEntry> out = folders([
        for (final row in genres)
          if (row is Map)
            (
              name: '${row['name'] ?? ''}'.trim(),
              slug: '${row['slug'] ?? ''}'.trim(),
            ),
      ]);
      if (out.length > 1) return out;
    }
  } on Object {
    // home-page genre links below
  }
  final String html = await fetchAdultSiteHtml(
    source,
    'https://hentaihaven.xxx/',
    dio: dio,
  );
  final List<StreamingEntry> out = folders([
    for (final String slug in RegExp(
      r'href="/series/([a-z0-9-]+)/"',
    ).allMatches(html).map((m) => m.group(1)!).toSet())
      (
        name:
            '${slug.replaceAll('-', ' ')[0].toUpperCase()}'
            '${slug.replaceAll('-', ' ').substring(1)}',
        slug: slug,
      ),
  ]);
  if (out.isEmpty) {
    throw StateError(
      'Hentai Haven answered without its genre list. '
      'Try again, or Reconnect its website session in '
      'Edit account.',
    );
  }
  return out;
}

/// §743 R34 term folders from the HAR endpoint
/// /api/rule34/?resource=categories|tags|artists.
Future<List<StreamingEntry>> fetchHentaiHavenRule34Terms(
  StreamingSource source,
  String resource, {
  Dio? dio,
}) async {
  final String kind = switch (resource) {
    'categories' => 'category',
    'artists' => 'artist',
    _ => 'tag',
  };
  final Object? data = await adultSiteJsonGet(
    source,
    'https://hentaihaven.xxx/api/rule34/',
    dio: dio,
    // §835 (Okami 2026-12-20 22:30 CST: Tags stuck
    // loading): ask like the section page itself
    // (HAR search-tags), not a bare API hit.
    headers: hentaiHavenApiHeaders(
      source,
      referer: 'https://hentaihaven.xxx/rule34/$resource/',
    ),
    queryParameters: {
      'resource': resource,
      'page': 1,
      'per_page': resource == 'tags' ? 80 : 60,
      'locale': 'en',
    },
  );
  final Object? rows = data is Map ? data['data'] : null;
  final List<StreamingEntry> out = [];
  if (rows is List) {
    for (final row in rows) {
      if (row is! Map) continue;
      final String name = '${row['name'] ?? ''}'.trim();
      final String slug = '${row['slug'] ?? ''}'.trim();
      if (name.isEmpty || slug.isEmpty) continue;
      if (adultCategoryBlocked(name) || adultCategoryBlocked(slug)) continue;
      out.add(
        StreamingEntry(
          title: name,
          url: 'https://hentaihaven.xxx/rule34/$kind/$slug/',
          author: 'Hentai Haven',
          isFolder: true,
          nsfw: true,
          category: row['count'] is num ? '${row['count']} videos' : '',
        ),
      );
    }
  }
  if (out.isEmpty) {
    throw StateError(
      'Hentai Haven answered without R34 $resource. '
      'Try again in a moment.',
    );
  }
  return out;
}

/// §743 Playlist: the account lists from the HAR
/// endpoint cms…/channel/<user>/lists-page.
Future<List<StreamingEntry>> fetchHentaiHavenPlaylists(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String user = source.username.trim();
  if (user.isEmpty) {
    throw StateError(
      'Hentai Haven Playlist needs your username in '
      'Edit account (its lists live under your channel).',
    );
  }
  final String secret = source.secret.trim();
  final Object? data = await adultSiteJsonGet(
    source,
    'https://cms.hentaihaven.xxx/api/v1/channel/'
    '${Uri.encodeComponent(user)}/lists-page',
    dio: dio,
    queryParameters: {'after': 0},
    headers: hentaiHavenApiHeaders(
      source,
      referer: 'https://hentaihaven.xxx/library/lists/',
    ),
  );
  final Object? inner = data is Map ? data['data'] : null;
  final Object? items = inner is Map ? inner['items'] : null;
  final List<StreamingEntry> out = [];
  if (items is List) {
    for (final row in items) {
      if (row is! Map) continue;
      final String name = '${row['name'] ?? ''}'.trim();
      final String slug = '${row['slug'] ?? ''}'.trim();
      if (name.isEmpty || slug.isEmpty) continue;
      final String thumb = '${row['thumbnail'] ?? ''}'.trim();
      out.add(
        StreamingEntry(
          title: name,
          url: 'https://hentaihaven.xxx/library/lists/$slug/',
          author: 'Hentai Haven',
          isFolder: true,
          nsfw: true,
          thumbnailUrl: thumb.startsWith('http') ? thumb : '',
        ),
      );
    }
  }
  if (out.isEmpty) {
    throw StateError(
      'Hentai Haven answered without your lists. '
      'Reconnect its website session in Edit account '
      'and try again.',
    );
  }
  return out;
}

/// §744 Hanime catalogue from its HAR guest endpoint
/// guest.freeanimehentai.net/api/v11/search_hvs: the
/// defined Home (search?order=created_at_desc) and
/// Search pages are JS shells with no cards in HTML,
/// so Home/Hot/Random/Search/Categories read the
/// catalogue the site itself loads. Cached 10 min.
List<Map<String, Object?>>? _hanimeCatalogueCache;
DateTime? _hanimeCatalogueAt;

Future<List<Map<String, Object?>>> fetchHanimeCatalogue({
  Dio? dio,
  bool force = false,
}) async {
  if (!force &&
      _hanimeCatalogueCache != null &&
      _hanimeCatalogueAt != null &&
      DateTime.now().difference(_hanimeCatalogueAt!) <
          const Duration(minutes: 10)) {
    return _hanimeCatalogueCache!;
  }
  final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
    'https://guest.freeanimehentai.net/api/v11/search_hvs',
    options: Options(
      headers: const {
        'User-Agent': adultSiteUserAgent,
        'Referer': 'https://hanime.tv/',
      },
    ),
  );
  final Object? data = _jsonBody(r.data);
  final Object? rows = data is Map ? data['data'] : null;
  final List<Map<String, Object?>> out = [
    if (rows is List)
      for (final row in rows)
        if (row is Map) row.map((k, v) => MapEntry('$k', v as Object?)),
  ];
  if (out.isEmpty) {
    throw StateError(
      'Hanime answered without its catalogue. '
      'Try again in a moment.',
    );
  }
  _hanimeCatalogueCache = out;
  _hanimeCatalogueAt = DateTime.now();
  return out;
}

StreamingEntry? hanimeEntryFromRow(Map<String, Object?> row) {
  final String slug = '${row['slug'] ?? ''}'.trim();
  final String name = '${row['name'] ?? ''}'.trim();
  if (slug.isEmpty || name.isEmpty) return null;
  final List<String> tags = [
    if (row['tags'] is List)
      for (final t in row['tags'] as List) '$t'.trim(),
  ];
  if (adultCategoryBlocked(name) ||
      tags.any(adultCategoryBlocked) ||
      prohibitedSignals(
        host: 'hanime.tv',
        tags: [name, ...tags],
        description: name,
        rating: Rating.e,
      )) {
    return null;
  }
  final String cover = '${row['cover_url'] ?? row['poster_url'] ?? ''}'.trim();
  return StreamingEntry(
    title: name,
    url: 'https://hanime.tv/videos/hentai/$slug',
    author: '${row['brand'] ?? 'Hanime'}'.trim().isEmpty
        ? 'Hanime'
        : '${row['brand']}'.trim(),
    thumbnailUrl: cover.startsWith('http') ? cover : '',
    nsfw: true,
    originId: '${row['id'] ?? ''}',
    category: tags.take(3).join(' / '),
  );
}

List<StreamingEntry> hanimeEntries(
  List<Map<String, Object?>> rows, {
  int take = 60,
}) => [
  for (final row in rows.take(take * 2))
    if (hanimeEntryFromRow(row) case final StreamingEntry e) e,
].take(take).toList();

/// §744 Hanime Categories: the source's tags with
/// counts (browse page / catalogue tags), each
/// opening its videos; never a video grid in
/// Categories (Okami 2026-12-19 22:43 CST).
List<StreamingEntry> hanimeCategoryFolders(
  List<Map<String, Object?>> catalogue,
) {
  final Map<String, int> counts = {};
  for (final row in catalogue) {
    if (row['tags'] is! List) continue;
    for (final t in row['tags'] as List) {
      final String tag = '$t'.trim().toLowerCase();
      if (tag.isEmpty || adultCategoryBlocked(tag)) continue;
      counts[tag] = (counts[tag] ?? 0) + 1;
    }
  }
  final List<MapEntry<String, int>> sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [
    for (final e in sorted)
      StreamingEntry(
        title: '${e.key[0].toUpperCase()}${e.key.substring(1)}',
        url:
            'https://hanime.tv/browse/tags/'
            '${Uri.encodeComponent(e.key)}',
        author: 'Hanime',
        isFolder: true,
        nsfw: true,
        category: '${e.value} videos',
      ),
  ];
}

/// §777 (Okami 2026-12-20 00:53 CST: «Se salta
/// algunas categorias»): the /hub page carries no
/// genre links at all, so Categories only ever showed
/// a partial list. The full genre list rides the
/// catalogue __data.json the site itself loads (HAR
/// hentaila-alphabetical: 41 genres, devalue flat
/// nodes with name/slug index pairs). Minor-implying
/// genres (Escolares, Shota…) stay hard-blocked.
List<StreamingEntry> parseHentaiLaGenres(String body) {
  final Map<String, StreamingEntry> bySlug = {};
  void add(String name, String slug) {
    name = name.trim();
    slug = slug.trim().toLowerCase();
    if (name.isEmpty || slug.isEmpty) return;
    if (adultCategoryBlocked(name) || adultCategoryBlocked(slug)) return;
    bySlug.putIfAbsent(
      slug,
      () => StreamingEntry(
        title: name,
        url: 'https://hentaila.com/catalogo?genre=$slug',
        author: 'HentaiLa',
        isFolder: true,
        nsfw: true,
      ),
    );
  }

  try {
    final Object? decoded = jsonDecode(body);
    final List<Object?> nodes = decoded is Map && decoded['nodes'] is List
        ? (decoded['nodes'] as List).cast<Object?>()
        : const [];
    for (final Object? node in nodes) {
      final Object? flat = node is Map ? node['data'] : null;
      if (flat is! List) continue;
      for (final Object? item in flat) {
        if (item is! Map) continue;
        final Object? nameRef = item['name'];
        final Object? slugRef = item['slug'];
        if (nameRef is int &&
            slugRef is int &&
            nameRef < flat.length &&
            slugRef < flat.length &&
            flat[nameRef] is String &&
            flat[slugRef] is String) {
          add(flat[nameRef] as String, flat[slugRef] as String);
        } else if (nameRef is String && slugRef is String) {
          add(nameRef, slugRef);
        }
      }
    }
  } on Object {
    // Not JSON: hub-link fallback below.
  }
  if (bySlug.isEmpty) {
    for (final RegExpMatch match in RegExp(
      r'genre=([a-z0-9-]+)',
    ).allMatches(body)) {
      final String slug = match.group(1)!;
      final String name = slug.replaceAll('-', ' ');
      add('${name[0].toUpperCase()}${name.substring(1)}', slug);
    }
  }
  return bySlug.values.toList()
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

Future<List<StreamingEntry>> fetchHentaiLaCategories(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
  try {
    final Response<String> response = await client.get<String>(
      'https://hentaila.com/catalogo/__data.json',
      queryParameters: const {'x-sveltekit-invalidated': '001'},
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'User-Agent': adultSiteUserAgent},
      ),
    );
    final List<StreamingEntry> genres = parseHentaiLaGenres(
      response.data ?? '',
    );
    if (genres.isNotEmpty) return genres;
  } on Object {
    // Fall through to the hub page.
  }
  final String html = await fetchAdultSiteHtml(
    source,
    'https://hentaila.com/hub',
    dio: dio,
  );
  final List<StreamingEntry> genres = parseHentaiLaGenres(html);
  if (genres.isEmpty) {
    throw StateError(
      'HentaiLa answered without its genre list. '
      'Try again in a moment.',
    );
  }
  return genres;
}

/// §745 HentaiLa series episodes (Okami 2026-12-19
/// 22:50 CST: opening a series said "answered without
/// episodes… search the series name"): resolve the
/// series by searching its title in the catalogue,
/// then read the episode links off its media page
/// (HAR hentaila-open-and-play: /media/<slug>/1 links
/// /media/<slug>/<n>). Never ask Okami to search by
/// hand; guest works, session rides along.
Future<List<StreamingEntry>> fetchHentaiLaSeriesEpisodes(
  StreamingSource source,
  String titleKey, {
  Dio? dio,
}) async {
  // §746: resolve through the exact Search route
  // Okami confirmed plays (2026-12-19 22:52 CST), so
  // Home/Categories/Search open the same series entry
  // (media/<slug>/1) and play it the same way.
  final List<StreamingEntry> found = await searchStreamingSource(
    source,
    titleKey,
    dio: dio,
  );
  StreamingEntry? series;
  for (final StreamingEntry entry in found) {
    if (streamingSeriesKey(entry) == titleKey) {
      series = entry;
      break;
    }
  }
  series ??= found.isEmpty ? null : found.first;
  if (series == null) {
    throw StateError(
      'HentaiLa answered without this series. '
      'Try again in a moment.',
    );
  }
  final Uri uri = Uri.parse(series.url);
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final String slug = segments.length >= 2 ? segments[1] : '';
  if (slug.isEmpty) return [series];
  final String html = await fetchAdultSiteHtml(
    source,
    'https://hentaila.com/media/$slug/1',
    dio: dio,
  );
  final Set<int> numbers = {
    for (final RegExpMatch match in RegExp(
      '/media/${RegExp.escape(slug)}/(\\d+)',
    ).allMatches(html))
      int.parse(match.group(1)!),
  };
  if (numbers.isEmpty) return [series];
  final List<int> sorted = numbers.toList()..sort();
  return [
    for (final int n in sorted)
      StreamingEntry(
        title: '${series.title} — Episode $n',
        url: 'https://hentaila.com/media/$slug/$n',
        author: 'HentaiLa',
        thumbnailUrl: series.thumbnailUrl,
        nsfw: true,
        category: 'Episode $n',
      ),
  ];
}

Future<List<StreamingEntry>> _browseAdultEpisodes(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
}) async {
  if (follows && source.kind == StreamingSourceKind.hentaiHaven) {
    return fetchHentaiHavenFavourites(source, dio: dio);
  }
  // §744: Hanime listings come from its catalogue
  // endpoint; the defined pages are JS shells.
  if (source.kind == StreamingSourceKind.hanime) {
    return _browseHanime(source, dio: dio);
  }
  final String home = source.baseUrl.trim().isEmpty
      ? switch (source.kind) {
          StreamingSourceKind.hentaiHaven => 'https://hentaihaven.xxx',
          _ => 'https://hentaila.com',
        }
      : source.baseUrl.trim();
  // §743: R34 term listings and account lists use the
  // site's HAR API endpoints, not scraped shells.
  if (source.kind == StreamingSourceKind.hentaiHaven) {
    final Uri uri = Uri.parse(home);
    final String path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (path == '/rule34/categories' ||
        path == '/rule34/tags' ||
        path == '/rule34/top-artists') {
      return fetchHentaiHavenRule34Terms(
        source,
        path.split('/').last == 'top-artists'
            ? 'artists'
            : path.split('/').last,
        dio: dio,
      );
    }
    final RegExpMatch? listMatch = RegExp(
      r'^/library/lists/([a-z0-9-]+)$',
    ).firstMatch(path);
    if (listMatch != null) {
      return _fetchHentaiHavenList(source, listMatch.group(1)!, dio: dio);
    }
    if (path == '/library/lists') {
      return fetchHentaiHavenPlaylists(source, dio: dio);
    }
    if (path == '/library/favorites') {
      return fetchHentaiHavenFavourites(source, dio: dio);
    }
  }
  // §835 (Okami 2026-12-20 22:27 CST: selecting a
  // series errored «answered without episodes for
  // this series in that listing»): a Hentai Haven
  // series page resolves its own episodes, never a
  // regrouped listing. Episode subroutes play below.
  if (source.kind == StreamingSourceKind.hentaiHaven &&
      RegExp(
        r'^/watch/[a-z0-9-]+$',
      ).hasMatch(Uri.parse(home).path.replaceAll(RegExp(r'/+$'), ''))) {
    return fetchHentaiHavenSeriesEpisodes(source, home, dio: dio);
  }
  // A single episode/video URL plays as itself
  // (§878: an R34 video URL too, never a listing of
  // its related videos).
  if (home.contains('/ver/') ||
      home.contains('/videos/hentai/') ||
      home.contains('/watch/') ||
      hentaiHavenRule34VideoUrl(home)) {
    final List<StreamingEntry> single = parseAdultEpisodeCards(
      '<a href="$home">episode</a>',
      source,
    );
    if (single.isNotEmpty) return single;
  }
  // §743: full browser agent + guest retry on 403;
  // the saved session travels only to this host.
  final String html = await fetchAdultSiteHtml(source, home, dio: dio);
  final List<StreamingEntry> entries =
      source.kind == StreamingSourceKind.hentaiHaven
      ? parseHentaiHavenCards(html, source, home)
      : parseAdultEpisodeCards(html, source);
  if (entries.isEmpty) {
    throw StateError(
      '${source.name} answered without episode cards. '
      'Try again, or Reconnect its website session in '
      'Edit account.',
    );
  }
  return entries;
}

Future<List<StreamingEntry>> _fetchHentaiHavenList(
  StreamingSource source,
  String slug, {
  Dio? dio,
}) async {
  final String user = source.username.trim();
  if (user.isEmpty) {
    throw StateError(
      'Hentai Haven lists need your username in '
      'Edit account.',
    );
  }
  final String secret = source.secret.trim();
  final Object? data = await adultSiteJsonGet(
    source,
    'https://cms.hentaihaven.xxx/api/v1/channel/'
    '${Uri.encodeComponent(user)}/list/${Uri.encodeComponent(slug)}',
    dio: dio,
    headers: hentaiHavenApiHeaders(
      source,
      referer: 'https://hentaihaven.xxx/library/lists/',
    ),
  );
  final Object? inner = data is Map ? data['data'] : null;
  final Object? episodes = inner is Map ? inner['episodes'] : null;
  final List<StreamingEntry> out = parseHentaiHavenFavourites({
    'data': episodes,
  }, source).where((e) => !adultCategoryBlocked(e.title)).toList();
  if (out.isEmpty) {
    throw StateError(
      'Hentai Haven answered without episodes for '
      'this list. Reconnect its website session and '
      'try again.',
    );
  }
  return out;
}

/// §744 Hanime browse/search from the catalogue:
/// Home = newest (created_at_desc), Hot = most
/// viewed, Random = one title, tag:<tag> and
/// browse/tags/<tag> filter by tag, q filters
/// name/search titles/tags. Playlist URLs keep the
/// existing page route.
Future<List<StreamingEntry>> _browseHanime(
  StreamingSource source, {
  Dio? dio,
  String? query,
}) async {
  final String url = source.baseUrl.trim();
  if (url.contains('/playlists/')) {
    final String html = await fetchAdultSiteHtml(source, url, dio: dio);
    final List<StreamingEntry> entries = parseAdultEpisodeCards(
      html,
      source.copyWith(baseUrl: url),
    );
    if (entries.isEmpty) {
      throw StateError(
        'Hanime answered without playlist cards. '
        'Try again in a moment.',
      );
    }
    return entries;
  }
  final List<Map<String, Object?>> catalogue = await fetchHanimeCatalogue(
    dio: dio,
  );
  num numOf(Map<String, Object?> row, String key) =>
      row[key] is num ? row[key] as num : 0;
  List<Map<String, Object?>> rows = List.of(catalogue);
  final String q = (query ?? '').trim();
  final Uri? uri = Uri.tryParse(url);
  final String path = uri?.path ?? '';
  String tag = '';
  if (q.startsWith('tag:')) tag = q.substring(4).trim().toLowerCase();
  final RegExpMatch? tagMatch = RegExp(
    r'/browse/tags/([^/]+)',
  ).firstMatch(path);
  if (tagMatch != null) {
    tag = Uri.decodeComponent(tagMatch.group(1)!).toLowerCase();
  }
  if (tag.isNotEmpty) {
    if (adultCategoryBlocked(tag)) return const [];
    rows = rows
        .where(
          (row) =>
              row['tags'] is List &&
              (row['tags'] as List).any(
                (t) => '$t'.trim().toLowerCase() == tag,
              ),
        )
        .toList();
    rows.sort(
      (a, b) =>
          numOf(b, 'created_at_unix').compareTo(numOf(a, 'created_at_unix')),
    );
  } else if (q.isNotEmpty && q != 'random' && q != 'trending') {
    final String needle = q.toLowerCase();
    rows = rows.where((row) {
      final String hay =
          '${row['name'] ?? ''} ${row['search_titles'] ?? ''} '
                  '${row['tags'] is List ? (row['tags'] as List).join(' ') : ''}'
              .toLowerCase();
      return hay.contains(needle);
    }).toList();
    rows.sort((a, b) => numOf(b, 'views').compareTo(numOf(a, 'views')));
  } else if (path.contains('/browse/random') || q == 'random') {
    rows.shuffle();
    final List<StreamingEntry> one = hanimeEntries(rows, take: 1);
    if (one.isEmpty) {
      throw StateError('Hanime answered without a random title.');
    }
    return one;
  } else if (path.contains('/browse/trending') || q == 'trending') {
    rows.sort((a, b) => numOf(b, 'views').compareTo(numOf(a, 'views')));
  } else {
    // Home: search?order=created_at_desc.
    rows.sort(
      (a, b) =>
          numOf(b, 'created_at_unix').compareTo(numOf(a, 'created_at_unix')),
    );
  }
  // §782: a category lists all its videos (the site
  // paginates 178 for one tag); the 60-card cap made
  // Categories look incomplete. Other listings keep
  // the cap.
  final List<StreamingEntry> entries = hanimeEntries(
    rows,
    take: tag.isNotEmpty ? rows.length : 60,
  );
  if (entries.isEmpty) {
    throw StateError(
      'Hanime answered without cards for this '
      'section. Try again in a moment.',
    );
  }
  return entries;
}

/// §1097 Hanimu (hanimu.tv) Streaming face: public
/// catalogue API for Home/Hot/Random/Search/
/// Categories, account library (/api/me) for
/// Favourites/Following/Playlist/History/Profile.
/// Series are folders opening their episodes; an
/// episode entry carries only the official embed URL
/// (`/embed/<slug>?controls=0`) — streams play
/// through the site's own player, never a scraped
/// manifest. NSFW always; hard block applied in the
/// parsers before anything paints.
String _hanimuCookie(StreamingSource source) =>
    source.secret.trim().contains('=') ? source.secret.trim() : '';

StreamingEntry hanimuEpisodeEntry(HanimuVideo video) => StreamingEntry(
  title: video.title,
  url: video.embedUrl,
  author: video.studioName.isNotEmpty ? video.studioName : 'Hanimu',
  thumbnailUrl: video.thumbnailUrl.isNotEmpty
      ? video.thumbnailUrl
      : video.coverUrl,
  nsfw: true,
  originId: video.slug,
  creatorId: video.seriesSlug,
  category: [
    if (video.episode.isNotEmpty) 'Episode ${video.episode}',
    ...video.tags.take(3),
  ].join(' / '),
  description: video.description,
  tags: video.tags,
);

StreamingEntry hanimuSeriesFolderEntry(HanimuVideo video) => StreamingEntry(
  title: video.seriesName,
  url:
      'fluffy-hanimu://series/'
      '${Uri.encodeComponent(video.seriesSlug)}',
  isFolder: true,
  isGroupFolder: true,
  author: video.studioName.isNotEmpty ? video.studioName : 'Hanimu',
  thumbnailUrl: video.coverUrl.isNotEmpty ? video.coverUrl : video.thumbnailUrl,
  nsfw: true,
  creatorId: video.seriesSlug,
  category: 'Series',
  description: video.description,
  tags: video.tags,
);

/// Catalogue listings paint series cover folders
/// (deduped by series slug, first/newest episode
/// covers it); a video with no series stays a
/// playable episode entry.
List<StreamingEntry> hanimuSeriesFolders(List<HanimuVideo> videos) {
  final Set<String> seen = {};
  return [
    for (final HanimuVideo video in videos)
      if (video.seriesSlug.isEmpty)
        hanimuEpisodeEntry(video)
      else if (seen.add(video.seriesSlug))
        hanimuSeriesFolderEntry(video),
  ];
}

StreamingEntry hanimuTagFolder(String tag, {int count = 0}) => StreamingEntry(
  title: tag,
  url: 'fluffy-hanimu://tag/${Uri.encodeComponent(tag)}',
  isFolder: true,
  isGroupFolder: true,
  author: 'Hanimu',
  nsfw: true,
  category: count > 0 ? 'Tag · $count videos' : 'Tag',
);

StreamingEntry hanimuStudioFolder(String slug, String name, {int count = 0}) =>
    StreamingEntry(
      title: name.isNotEmpty ? name : slug,
      url: 'fluffy-hanimu://studio/${Uri.encodeComponent(slug)}',
      isFolder: true,
      isGroupFolder: true,
      author: 'Hanimu',
      nsfw: true,
      category: count > 0 ? 'Studio · $count' : 'Studio',
    );

/// §1097 search grammar: free text is the catalogue
/// `q`; `tag:<tag>` (repeatable, AND) is the tag
/// filter a tag click sends — never folded into `q`;
/// `studio:`/`series:` carry their catalogue filters.
/// A tag value runs to the next prefix, so a clicked
/// multi-word tag stays one tag.
({String text, List<String> tags, String studio, String series})
hanimuSearchQueryParse(String query) {
  final String q = query.trim();
  final RegExp prefix = RegExp(
    r'(?:^|\s)(tag|studio|series):',
    caseSensitive: false,
  );
  final List<RegExpMatch> matches = prefix.allMatches(q).toList();
  if (matches.isEmpty) {
    return (text: q, tags: const [], studio: '', series: '');
  }
  final List<String> tags = [];
  String studio = '';
  String series = '';
  for (int i = 0; i < matches.length; i++) {
    final int end = i + 1 < matches.length ? matches[i + 1].start : q.length;
    final String value = q.substring(matches[i].end, end).trim();
    if (value.isEmpty) continue;
    switch (matches[i].group(1)!.toLowerCase()) {
      case 'tag':
        tags.add(value);
      case 'studio':
        studio = value;
      case 'series':
        series = value;
    }
  }
  return (
    text: q.substring(0, matches.first.start).trim(),
    tags: tags,
    studio: studio,
    series: series,
  );
}

/// Resolve account slugs (liked/history/playlist) to
/// full episode entries through the detail route,
/// in site order, blocked/gone slugs dropped.
Future<List<StreamingEntry>> _hanimuEntriesForSlugs(
  List<String> slugs, {
  Dio? dio,
}) async {
  final List<String> capped = slugs.take(60).toList();
  final List<StreamingEntry> out = [];
  for (int i = 0; i < capped.length; i += 10) {
    final List<HanimuVideo?> videos = await Future.wait([
      for (final String slug in capped.skip(i).take(10))
        hanimuVideoBySlug(slug, dio: dio),
    ]);
    out.addAll([
      for (final HanimuVideo? video in videos)
        if (video != null) hanimuEpisodeEntry(video),
    ]);
  }
  return out;
}

Future<HanimuMeLibrary> _hanimuMeOrThrow(
  StreamingSource source, {
  required String section,
  Dio? dio,
}) async {
  final String cookie = _hanimuCookie(source);
  if (cookie.isEmpty) {
    throw StateError(
      'Hanimu $section needs your website session. '
      'Sign in on Hanimu inside FluffyHoofs; Bookmarks '
      'keeps your local saves without an account.',
    );
  }
  final HanimuMeLibrary? me = await hanimuMe(cookie, dio: dio);
  if (me == null) {
    throw StateError(
      'Hanimu did not accept the saved session for '
      '$section; reconnect its website session in '
      'Edit account and try again.',
    );
  }
  return me;
}

Future<List<StreamingEntry>> _hanimuFollowingFolders(
  StreamingSource source, {
  Dio? dio,
}) async {
  final HanimuMeLibrary me = await _hanimuMeOrThrow(
    source,
    section: 'Following',
    dio: dio,
  );
  String humanize(String slug) {
    final String text = slug.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return text.isEmpty ? slug : '${text[0].toUpperCase()}${text.substring(1)}';
  }

  StreamingEntry? folderFor(String target) {
    if (target.startsWith('tag:')) {
      final String tag = target.substring(4);
      return hanimuSearchTermBlocked(tag) ? null : hanimuTagFolder(tag);
    }
    if (target.startsWith('studio:')) {
      final String studio = target.substring(7);
      return hanimuStudioFolder(studio, studio);
    }
    if (target.contains(':')) return null;
    return StreamingEntry(
      title: humanize(target),
      url: 'fluffy-hanimu://series/${Uri.encodeComponent(target)}',
      isFolder: true,
      isGroupFolder: true,
      author: 'Hanimu',
      nsfw: true,
      creatorId: target,
      category: 'Following · Series',
    );
  }

  return [
    for (final String target in me.follows)
      if (folderFor(target) case final StreamingEntry folder) folder,
  ];
}

Future<List<StreamingEntry>> _browseHanimu(
  StreamingSource source, {
  Dio? dio,
  String? path,
}) async {
  final String p = (path ?? '').trim();
  if (p == 'follows') return _hanimuFollowingFolders(source, dio: dio);
  final Uri? uri = Uri.tryParse(p);
  if (uri != null && uri.scheme == 'fluffy-hanimu') {
    final List<String> seg = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    switch (uri.host) {
      case 'series':
        if (seg.isEmpty) return const [];
        final List<HanimuVideo> episodes = await hanimuSeriesEpisodes(
          seg.join('/'),
          dio: dio,
        );
        if (episodes.isEmpty) {
          throw StateError(
            'Hanimu answered without episodes for this '
            'series. Try again in a moment.',
          );
        }
        return [for (final HanimuVideo v in episodes) hanimuEpisodeEntry(v)];
      case 'tag':
        final String tag = seg.join('/');
        if (tag.isEmpty || hanimuSearchTermBlocked(tag)) return const [];
        final HanimuCataloguePage page = await hanimuCatalogue(
          tags: [tag],
          section: 'categories',
          dio: dio,
        );
        return hanimuSeriesFolders(page.items);
      case 'studio':
        final String studio = seg.join('/');
        if (studio.isEmpty) return const [];
        final HanimuCataloguePage page = await hanimuCatalogue(
          studio: studio,
          section: 'categories',
          dio: dio,
        );
        return hanimuSeriesFolders(page.items);
      case 'categories':
        if (seg.isNotEmpty && seg.first == 'studios') {
          return [
            for (final HanimuStudio studio in await hanimuStudios(dio: dio))
              hanimuStudioFolder(studio.slug, studio.name, count: studio.count),
          ];
        }
        return [
          for (final ({String name, int count}) tag in await hanimuTags(
            dio: dio,
          ))
            hanimuTagFolder(tag.name, count: tag.count),
        ];
      case 'playlist':
        if (seg.isEmpty) return const [];
        final HanimuMeLibrary me = await _hanimuMeOrThrow(
          source,
          section: 'Playlist',
          dio: dio,
        );
        for (final HanimuPlaylist playlist in me.playlists) {
          if (playlist.id == seg.join('/')) {
            return _hanimuEntriesForSlugs(playlist.slugs, dio: dio);
          }
        }
        throw StateError(
          'Hanimu answered without that playlist on '
          'your account. Reconnect its website session '
          'and try again.',
        );
      case 'public-playlist':
        final List<String> slugs = [
          for (final String slug in (uri.queryParameters['slugs'] ?? '').split(
            ',',
          ))
            if (slug.trim().isNotEmpty) Uri.decodeComponent(slug.trim()),
        ];
        return _hanimuEntriesForSlugs(slugs, dio: dio);
    }
  }
  // A reopened embed (bookmark/personal copy) resolves
  // to its one episode entry, never a listing.
  if (uri != null &&
      (uri.host == 'hanimu.tv' || uri.host.endsWith('.hanimu.tv')) &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'embed') {
    final HanimuVideo? video = await hanimuVideoBySlug(
      uri.pathSegments[1],
      dio: dio,
    );
    return video == null ? const [] : [hanimuEpisodeEntry(video)];
  }
  final bool popular = p == 'popular';
  final HanimuCataloguePage page = await hanimuCatalogue(
    sort: popular ? 'popular' : 'latest',
    section: popular ? 'hot' : 'home',
    dio: dio,
  );
  final List<StreamingEntry> entries = hanimuSeriesFolders(page.items);
  if (entries.isEmpty) {
    throw StateError(
      'Hanimu answered without cards for this section. '
      'Try again in a moment.',
    );
  }
  return entries;
}

Future<List<StreamingEntry>> _searchHanimu(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final parsed = hanimuSearchQueryParse(query);
  // A prohibited term/tag answers empty and never
  // navigates; the catalogue is not even asked.
  if (hanimuSearchTermBlocked(parsed.text) ||
      parsed.tags.any(hanimuSearchTermBlocked)) {
    return const [];
  }
  final HanimuCataloguePage page = await hanimuCatalogue(
    query: parsed.text,
    tags: parsed.tags,
    studio: parsed.studio,
    series: parsed.series,
    section: 'search',
    dio: dio,
  );
  return hanimuSeriesFolders(page.items);
}

Future<List<StreamingEntry>> _browseHanimuSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  int page = 1,
}) async {
  switch (mode) {
    case StreamingBrowseMode.newStreams:
    case StreamingBrowseMode.popular:
      final bool popular = mode == StreamingBrowseMode.popular;
      final HanimuCataloguePage result = await hanimuCatalogue(
        sort: popular ? 'popular' : 'latest',
        offset: page > 1 ? (page - 1) * 60 : 0,
        section: popular ? 'hot' : 'home',
        dio: dio,
      );
      final List<StreamingEntry> entries = hanimuSeriesFolders(result.items);
      if (entries.isEmpty && page <= 1) {
        throw StateError(
          'Hanimu answered without cards for this '
          'section. Try again in a moment.',
        );
      }
      return entries;
    case StreamingBrowseMode.random:
      // Imitated Random: the catalogue has no random
      // route, so draw one offset over its total —
      // marked imitated in the log, never claimed as
      // a site section.
      final HanimuCataloguePage probe = await hanimuCatalogue(
        limit: 1,
        section: 'random',
        dio: dio,
      );
      if (probe.total <= 0) {
        throw StateError('Hanimu answered without a random title.');
      }
      HanimuCataloguePage draw = await hanimuCatalogue(
        limit: 1,
        offset: Random().nextInt(probe.total),
        section: 'random',
        dio: dio,
      );
      if (draw.items.isEmpty) draw = probe;
      if (draw.items.isEmpty) {
        throw StateError('Hanimu answered without a random title.');
      }
      Logger(
        'Hanimu',
      ).info('Hanimu leg face=video section=random outcome=ok-imitated');
      return [hanimuEpisodeEntry(draw.items.first)];
    case StreamingBrowseMode.categories:
      return const [
        StreamingEntry(
          title: 'Tags',
          url: 'fluffy-hanimu://categories/tags',
          isFolder: true,
          isGroupFolder: true,
          author: 'Hanimu',
          nsfw: true,
          category: 'Categories',
        ),
        StreamingEntry(
          title: 'Studios',
          url: 'fluffy-hanimu://categories/studios',
          isFolder: true,
          isGroupFolder: true,
          author: 'Hanimu',
          nsfw: true,
          category: 'Categories',
        ),
      ];
    case StreamingBrowseMode.favourites:
      final HanimuMeLibrary me = await _hanimuMeOrThrow(
        source,
        section: 'Favourites',
        dio: dio,
      );
      return _hanimuEntriesForSlugs(me.likedSlugs, dio: dio);
    case StreamingBrowseMode.history:
      final HanimuMeLibrary me = await _hanimuMeOrThrow(
        source,
        section: 'History',
        dio: dio,
      );
      return _hanimuEntriesForSlugs(me.historySlugs, dio: dio);
    case StreamingBrowseMode.follows:
      return _hanimuFollowingFolders(source, dio: dio);
    case StreamingBrowseMode.playlists:
      // Account lists (own + Watch Later) merge beside
      // the local folders in the widget; public lists
      // join labelled, only when the answer carries
      // their items (no invented route to open one).
      final List<StreamingEntry> folders = [];
      final String cookie = _hanimuCookie(source);
      if (cookie.isNotEmpty) {
        final HanimuMeLibrary me = await _hanimuMeOrThrow(
          source,
          section: 'Playlist',
          dio: dio,
        );
        final List<HanimuPlaylist> own = [...me.playlists]
          ..sort(
            (a, b) =>
                (b.isWatchLater ? 1 : 0).compareTo(a.isWatchLater ? 1 : 0),
          );
        folders.addAll([
          for (final HanimuPlaylist playlist in own)
            StreamingEntry(
              title: playlist.name.isNotEmpty
                  ? playlist.name
                  : playlist.isWatchLater
                  ? 'Watch Later'
                  : 'Playlist',
              url:
                  'fluffy-hanimu://playlist/'
                  '${Uri.encodeComponent(playlist.id)}',
              isFolder: true,
              isGroupFolder: true,
              author: 'Hanimu',
              nsfw: true,
              category: playlist.isWatchLater
                  ? 'Watch Later · ${playlist.slugs.length} videos'
                  : 'Account playlist · ${playlist.slugs.length} videos',
            ),
        ]);
      }
      try {
        for (final HanimuPlaylist playlist in await hanimuPublicPlaylists(
          cookie: cookie,
          dio: dio,
        )) {
          if (playlist.slugs.isEmpty) continue;
          folders.add(
            StreamingEntry(
              title: playlist.name.isNotEmpty
                  ? playlist.name
                  : 'Public playlist',
              url:
                  'fluffy-hanimu://public-playlist?slugs='
                  '${playlist.slugs.map(Uri.encodeComponent).join(',')}',
              isFolder: true,
              isGroupFolder: true,
              author: 'Hanimu',
              nsfw: true,
              category: 'Public playlist · ${playlist.slugs.length} videos',
            ),
          );
        }
      } on Object {
        // Public lists are a bonus beside the account
        // ones; their failure never hides the account's.
      }
      return folders;
    case StreamingBrowseMode.profile:
      if (_hanimuCookie(source).isEmpty) {
        return const [
          StreamingEntry(
            title: 'Hanimu',
            url: 'https://hanimu.tv',
            author: 'Hanimu',
            category: 'Guest — sign in for your library',
            needsSignIn: true,
            nsfw: true,
          ),
        ];
      }
      final HanimuMeLibrary me = await _hanimuMeOrThrow(
        source,
        section: 'Profile',
        dio: dio,
      );
      return [
        StreamingEntry(
          title: me.username.isNotEmpty ? me.username : 'Hanimu',
          url: 'https://hanimu.tv',
          author: 'Hanimu',
          category:
              'Liked ${me.likedSlugs.length} · '
              'Playlists ${me.playlists.length} · '
              'Following ${me.follows.length} · '
              'History ${me.historySlugs.length}',
          nsfw: true,
        ),
      ];
    default:
      return _browseHanimu(source, dio: dio);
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
      return _browseAniPm(source, dio: dio, query: q, path: path);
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
                headers: const {'User-Agent': adultSiteUserAgent},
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
      // letter:<X> alphabetical. §1126: an empty title
      // search retries as the site genre it names
      // («incest» → genre incesto); still empty returns
      // honest empty, never the sign-in catalogue error.
      if (q.startsWith('genre:') || q.startsWith('letter:')) {
        return _browseHentaiLa(
          source,
          dio: dio,
          query: q.startsWith('genre:')
              ? {'genre': q.substring(6)}
              : {'letter': q.substring(7).toUpperCase()},
          allowEmpty: true,
        );
      }
      final List<StreamingEntry> found = await _browseHentaiLa(
        source,
        dio: dio,
        query: {'search': q},
        allowEmpty: true,
      );
      if (found.isNotEmpty) {
        Logger(
          'HentaiLa',
        ).info('HentaiLa leg section=search outcome=ok cards=${found.length}');
        return found;
      }
      try {
        final String? slug = hentaiLaGenreSlugForQuery(
          q,
          await fetchHentaiLaCategories(source, dio: dio),
        );
        if (slug != null) {
          final List<StreamingEntry> byGenre = await _browseHentaiLa(
            source,
            dio: dio,
            query: {'genre': slug},
            allowEmpty: true,
          );
          Logger('HentaiLa').info(
            'HentaiLa leg section=search outcome=genre cards=${byGenre.length}',
          );
          return byGenre;
        }
      } on Object {
        // Genre list unreachable: honest empty below.
      }
      Logger(
        'HentaiLa',
      ).info('HentaiLa leg section=search outcome=empty cards=0');
      return const [];
    case StreamingSourceKind.hanime:
      // §744: search/tag/random/trending read the
      // catalogue the site loads (search page is a
      // JS shell); seasons/playlist keep page routes.
      if (q.startsWith('seasons:') || q.startsWith('playlist:')) {
        return browseStreamingSource(
          source.copyWith(baseUrl: hanimeSearchUrl(q)),
          dio: dio,
        );
      }
      return _browseHanime(source, dio: dio, query: q);
    case StreamingSourceKind.twitch:
      // §742: Twitch search is Helix, never the SPA
      // search page scraped for links (Okami: searching
      // returned favicon/settings.js/core.css assets as
      // posts). §741: no guest, sign-in required.
      return _searchTwitch(source, q, dio: dio);
    case StreamingSourceKind.picarto:
      // §751 (Okami 2026-12-19 23:10 CST): searching
      // Picarto returned favicon.ico/logo192.png as
      // lives — the search SPA scraped for links.
      // Search the official online API instead.
      return _searchPicarto(source, q, dio: dio);
    case StreamingSourceKind.kick:
      // §752 (Okami 2026-12-19 23:14 CST): Kick search
      // returned kick-logo.svg assets — the search SPA
      // scraped for links. Use the HAR search API.
      return _searchKick(source, q, dio: dio);
    case StreamingSourceKind.bilibili:
      // §793: search JSON API, never the SPA scrape.
      final List<StreamingEntry> found = await searchBilibili(
        source,
        q,
        dio: dio,
      );
      if (found.isEmpty) {
        throw StateError(
          'Bilibili answered without search cards for '
          '«$q». Try again or reconnect the website '
          'session in Edit account.',
        );
      }
      return found;
    case StreamingSourceKind.hentaiDb:
      return _browseHentaiDb(source, dio: dio, query: q);
    case StreamingSourceKind.hanimu:
      return _searchHanimu(source, q, dio: dio);
    case StreamingSourceKind.ponyFm:
      return _searchPonyFm(source, q, dio: dio);
    case StreamingSourceKind.hentaiHaven:
      // §835: never the latest rail as «results».
      return searchHentaiHaven(source, q, dio: dio);
    case StreamingSourceKind.tiktok:
      // §856: HAR search API tabs first (general/
      // video/user/photo); Live search keeps its
      // defined page. Embedded scrape is fallback
      // inside searchTikTok.
      if (!tiktokIsLive(source)) {
        final List<StreamingEntry> found = await searchTikTok(
          source,
          q,
          dio: dio,
        );
        if (found.isNotEmpty) return found;
        throw StateError(
          '${source.name} answered without search cards. '
          'Sign in with a website session or try again.',
        );
      }
      final String? url = streamingDefinedSearchUrl(source, q);
      if (url == null) return browseStreamingSource(source, dio: dio);
      final String html = await fetchAdultSiteHtml(source, url, dio: dio);
      final List<StreamingEntry> found = parseStreamingDefinedCards(
        html,
        source,
        url,
      );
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

/// §1422 (HARs Okami 2027-01-01 18:09 CST, login
/// included): Pony.fm is a Laravel/Inertia app.
/// Catalogue reads are Inertia JSON props
/// (`X-Inertia: true`): Home GET /tracks?page=<n>,
/// Hot GET /tracks/popular (page 2+ =
/// /tracks?filter=sort-trending&page=<n>), Albums
/// /albums, Playlists /playlists, Artists /artists,
/// album /albums/<id>-<slug> (album.tracks),
/// playlist /playlist/<id>-<slug>
/// (playlist.tracks), artist /<slug>/content
/// (singles+albumTracks), Favourites
/// /<user>/favourites. Search GET
/// /api/web/search?query=<q> (tracks/albums/
/// playlists/users). Playback is the track's own
/// stream (streams.mp3, else opus — HAR played
/// /t<id>/stream.opus). Heart POST
/// /api/web/favourites/toggle {type,id} confirmed
/// by is_favourited; account writes ride the saved
/// website session cookie plus its XSRF-TOKEN as
/// x-xsrf-token (HAR shape), values never logged.
/// Guest catalogue is public; Favourites/heart need
/// the session, never a local like.
const String ponyFmOrigin = 'https://pony.fm';

/// §1444: Inertia asset version, learned from the
/// public page (HAR requests carry X-Inertia-Version;
/// without it guest catalogue answers 409). Never
/// hardcoded: it rotates with site deploys.
String _ponyFmInertiaVersion = '';
Future<String>? _ponyFmVersionFlight;

void ponyFmResetInertiaVersionForTest() {
  _ponyFmInertiaVersion = '';
  _ponyFmVersionFlight = null;
}

String ponyFmInertiaVersionFromHtml(String html) {
  final RegExpMatch? m = RegExp(
    r'<script[^>]*data-page="app"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  if (m == null) return '';
  try {
    final Object? page = jsonDecode(m.group(1)!);
    return page is Map ? '${page['version'] ?? ''}'.trim() : '';
  } on Object {
    return '';
  }
}

Future<String> _ponyFmVersion(
  StreamingSource source,
  Dio client, {
  bool refresh = false,
}) {
  if (!refresh && _ponyFmInertiaVersion.isNotEmpty) {
    return Future<String>.value(_ponyFmInertiaVersion);
  }
  return _ponyFmVersionFlight ??= () async {
    try {
      final Response<Object?> r = await client.get<Object?>(
        '$ponyFmOrigin/',
        options: Options(
          headers: {
            'Accept': 'text/html',
            'Referer': '$ponyFmOrigin/',
            if (source.secret.trim().contains('='))
              'Cookie': source.secret.trim(),
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final String version = ponyFmInertiaVersionFromHtml('${r.data ?? ''}');
      if (version.isNotEmpty) _ponyFmInertiaVersion = version;
      Logger('PonyFm').info(
        'PonyFm leg section=version outcome='
        '${version.isEmpty ? 'empty' : 'ok'} '
        'status=${r.statusCode} signed=${source.isSignedIn}',
      );
      return _ponyFmInertiaVersion;
    } finally {
      _ponyFmVersionFlight = null;
    }
  }();
}

Map<String, String> ponyFmHeaders(
  StreamingSource source, {
  bool inertia = true,
}) {
  final String secret = source.secret.trim();
  final bool hasCookie = secret.contains('=');
  String xsrf = '';
  if (hasCookie) {
    for (final String pair in secret.split(';')) {
      final int eq = pair.indexOf('=');
      if (eq <= 0) continue;
      if (pair.substring(0, eq).trim() == 'XSRF-TOKEN') {
        xsrf = Uri.decodeComponent(pair.substring(eq + 1).trim());
      }
    }
  }
  return {
    'Accept': 'application/json',
    'X-Requested-With': 'XMLHttpRequest',
    if (inertia) 'X-Inertia': 'true',
    if (inertia && _ponyFmInertiaVersion.isNotEmpty)
      'X-Inertia-Version': _ponyFmInertiaVersion,
    'Referer': '$ponyFmOrigin/',
    if (hasCookie) 'Cookie': secret,
    if (xsrf.isNotEmpty) 'x-xsrf-token': xsrf,
  };
}

Map<String, dynamic> _ponyFmMap(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> _ponyFmRows(Object? value) => [
  for (final Object? row in value is List ? value : const [])
    if (row is Map) row.cast<String, dynamic>(),
];

String _ponyFmStr(Map<String, dynamic> row, String key) =>
    row[key]?.toString().trim() ?? '';

bool _ponyFmBlocked(String title, List<String> tags) => prohibitedSignals(
  host: 'pony.fm',
  tags: [title, ...tags],
  description: title,
  rating: Rating.e,
);

/// §1422: one track prop -> playable audio entry.
/// Hard block judged on title+genre, no unlock.
StreamingEntry? ponyFmTrackEntry(
  Map<String, dynamic> track,
  StreamingSource source,
) {
  final String title = _ponyFmStr(track, 'title');
  final Map<String, dynamic> streams = _ponyFmMap(track['streams']);
  final String stream = [
    _ponyFmStr(streams, 'mp3'),
    _ponyFmStr(streams, 'opus'),
  ].firstWhere((url) => url.startsWith('http'), orElse: () => '');
  if (title.isEmpty || stream.isEmpty) return null;
  final Map<String, dynamic> genre = _ponyFmMap(track['genre']);
  final String genreName = _ponyFmStr(genre, 'name');
  if (_ponyFmBlocked(title, [if (genreName.isNotEmpty) genreName])) {
    return null;
  }
  final Map<String, dynamic> covers = _ponyFmMap(track['covers']);
  final Map<String, dynamic> user = _ponyFmMap(track['user']);
  return StreamingEntry(
    title: title,
    url: stream,
    mediaKind: PlaylistMediaKind.audio,
    thumbnailUrl: [
      _ponyFmStr(covers, 'normal'),
      _ponyFmStr(covers, 'small'),
      _ponyFmStr(covers, 'thumbnail'),
    ].firstWhere((url) => url.startsWith('http'), orElse: () => ''),
    nsfw: track['is_explicit'] == true,
    author: _ponyFmStr(user, 'name'),
    category: genreName,
    creatorId: _ponyFmStr(user, 'url'),
    originId: 'track:${track['id']}',
    liked:
        _ponyFmMap(track['user_data'])['is_favourited'] == true ||
        track['is_favourited'] == true,
    tags: [if (genreName.isNotEmpty) genreName],
  );
}

StreamingEntry? ponyFmCollectionFolder(
  Map<String, dynamic> row,
  StreamingSource source, {
  required String type,
}) {
  final String title = _ponyFmStr(row, 'title');
  final String url = _ponyFmStr(row, 'url');
  if (title.isEmpty || !url.startsWith('http')) return null;
  if (_ponyFmBlocked(title, const [])) return null;
  final Map<String, dynamic> covers = _ponyFmMap(row['covers']);
  final Map<String, dynamic> user = _ponyFmMap(row['user']);
  return StreamingEntry(
    title: title,
    url: url,
    isFolder: true,
    mediaKind: PlaylistMediaKind.audio,
    thumbnailUrl: [
      _ponyFmStr(covers, 'normal'),
      _ponyFmStr(covers, 'small'),
    ].firstWhere((u) => u.startsWith('http'), orElse: () => ''),
    author: _ponyFmStr(user, 'name'),
    category: type == 'album' ? 'Album' : 'Playlist',
    originId: '$type:${row['id']}',
    liked:
        _ponyFmMap(row['user_data'])['is_favourited'] == true ||
        row['is_favourited'] == true,
  );
}

StreamingEntry? ponyFmArtistFolder(Map<String, dynamic> row) {
  final String name = _ponyFmStr(row, 'name');
  final String slug = _ponyFmStr(row, 'slug');
  if (name.isEmpty || slug.isEmpty) return null;
  if (_ponyFmBlocked(name, const [])) return null;
  final Map<String, dynamic> avatars = _ponyFmMap(row['avatars']);
  return StreamingEntry(
    title: name,
    url: '$ponyFmOrigin/$slug/content',
    isFolder: true,
    mediaKind: PlaylistMediaKind.audio,
    thumbnailUrl: [
      _ponyFmStr(avatars, 'normal'),
      _ponyFmStr(avatars, 'small'),
    ].firstWhere((u) => u.startsWith('http'), orElse: () => ''),
    category: 'Artist',
    creatorId: slug,
    originId: 'artist:${row['id']}',
  );
}

Future<Map<String, dynamic>> _ponyFmProps(
  StreamingSource source,
  String url, {
  Dio? dio,
  String section = 'home',
}) async {
  final Dio client = dio ?? streamingDio();
  await _ponyFmVersion(source, client);
  Future<Response<Object?>> fetch() => client.get<Object?>(
    url,
    options: Options(
      headers: ponyFmHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  Response<Object?> r = await fetch();
  if (r.statusCode == 409) {
    // Asset version rotated since bootstrap: relearn
    // from the public page and retry exactly once.
    await _ponyFmVersion(source, client, refresh: true);
    r = await fetch();
  }
  final Object? body = r.data is String ? _jsonBody(r.data) : r.data;
  final Map<String, dynamic> props = _ponyFmMap(_ponyFmMap(body)['props']);
  final String version = '${_ponyFmMap(body)['version'] ?? ''}'.trim();
  if (version.isNotEmpty) _ponyFmInertiaVersion = version;
  Logger('PonyFm').info(
    'PonyFm leg section=$section outcome='
    '${props.isEmpty ? 'empty' : 'ok'} status=${r.statusCode} '
    'signed=${source.isSignedIn}',
  );
  if ((r.statusCode ?? 500) >= 400 || props.isEmpty) {
    throw StateError(
      'Pony.fm answered without catalogue data '
      '(${r.statusCode}). Try again'
      '${source.isSignedIn ? ', or reconnect the website session in Edit account' : ''}.',
    );
  }
  return props;
}

List<StreamingEntry> _ponyFmTracks(Object? rows, StreamingSource source) => [
  for (final Map<String, dynamic> row in _ponyFmRows(rows))
    if (ponyFmTrackEntry(row, source) case final StreamingEntry entry) entry,
];

Future<List<StreamingEntry>> _browsePonyFm(
  StreamingSource source, {
  Dio? dio,
  String? path,
}) async {
  if (path == 'popular') {
    return _browsePonyFmSection(source, StreamingBrowseMode.popular, dio: dio);
  }
  if (path != null && path.startsWith('http')) {
    final Uri uri = Uri.parse(path);
    final Map<String, dynamic> props = await _ponyFmProps(
      source,
      path,
      dio: dio,
      section: 'folder',
    );
    if (uri.path == '/albums') {
      return [
        for (final row in _ponyFmRows(props['albums']))
          if (ponyFmCollectionFolder(row, source, type: 'album')
              case final StreamingEntry e)
            e,
      ];
    }
    if (uri.path == '/playlists') {
      return [
        for (final row in _ponyFmRows(props['playlists']))
          if (ponyFmCollectionFolder(row, source, type: 'playlist')
              case final StreamingEntry e)
            e,
      ];
    }
    if (uri.path == '/artists') {
      return [
        for (final row in _ponyFmRows(props['artists']))
          if (ponyFmArtistFolder(row) case final StreamingEntry e) e,
      ];
    }
    final Map<String, dynamic> album = _ponyFmMap(props['album']);
    if (album.isNotEmpty) return _ponyFmTracks(album['tracks'], source);
    final Map<String, dynamic> playlist = _ponyFmMap(props['playlist']);
    if (playlist.isNotEmpty) {
      return _ponyFmTracks(playlist['tracks'], source);
    }
    return [
      ..._ponyFmTracks(props['singles'], source),
      ..._ponyFmTracks(props['albumTracks'], source),
      ..._ponyFmTracks(props['latestTracks'], source),
      ..._ponyFmTracks(props['tracks'], source),
    ];
  }
  return _browsePonyFmSection(source, StreamingBrowseMode.newStreams, dio: dio);
}

/// §1457 (Okami 2027-01-02 10:13 CST): top buttons
/// above the Pony.fm listing — Songs / Albums /
/// Playlists / Artists / Favoritos — instead of only
/// songs with the rest buried in side-menu Categories.
/// Routes are the HAR ones (tracks, albums, playlists,
/// artists, <user>/favourites); Favoritos is the
/// account section, guest gets its sign-in notice,
/// never a local-like list.
const List<(String, String)> ponyFmTopTabs = [
  ('Songs', 'songs'),
  ('Albums', 'albums'),
  ('Playlists', 'playlists'),
  ('Artists', 'artists'),
  ('Favoritos', 'favourites'),
];

Future<List<StreamingEntry>> browsePonyFmTab(
  StreamingSource source,
  String tab, {
  Dio? dio,
}) => switch (tab) {
  'albums' => _browsePonyFm(source, dio: dio, path: '$ponyFmOrigin/albums'),
  'playlists' => _browsePonyFm(
    source,
    dio: dio,
    path: '$ponyFmOrigin/playlists',
  ),
  'artists' => _browsePonyFm(source, dio: dio, path: '$ponyFmOrigin/artists'),
  'favourites' => _browsePonyFmSection(
    source,
    StreamingBrowseMode.favourites,
    dio: dio,
  ),
  _ => _browsePonyFmSection(source, StreamingBrowseMode.newStreams, dio: dio),
};

Future<List<StreamingEntry>> _browsePonyFmSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  int page = 1,
}) async {
  switch (mode) {
    case StreamingBrowseMode.categories:
      return const [
        StreamingEntry(
          title: 'Albums',
          url: '$ponyFmOrigin/albums',
          isFolder: true,
          mediaKind: PlaylistMediaKind.audio,
          category: 'Categories',
          author: 'Pony.fm',
        ),
        StreamingEntry(
          title: 'Playlists',
          url: '$ponyFmOrigin/playlists',
          isFolder: true,
          mediaKind: PlaylistMediaKind.audio,
          category: 'Categories',
          author: 'Pony.fm',
        ),
        StreamingEntry(
          title: 'Artists',
          url: '$ponyFmOrigin/artists',
          isFolder: true,
          mediaKind: PlaylistMediaKind.audio,
          category: 'Categories',
          author: 'Pony.fm',
        ),
      ];
    case StreamingBrowseMode.favourites:
      final String user = source.username.trim();
      if (!source.isSignedIn || user.isEmpty) {
        throw StateError(
          'Pony.fm Favourites needs your website '
          'session and username. Sign in on Pony.fm '
          'inside FluffyHoofs; Bookmarks keeps local '
          'saves without an account.',
        );
      }
      final Map<String, dynamic> props = await _ponyFmProps(
        source,
        '$ponyFmOrigin/${Uri.encodeComponent(user)}/favourites',
        dio: dio,
        section: 'favourites',
      );
      return [
        ..._ponyFmTracks(props['tracks'], source),
        for (final row in _ponyFmRows(props['albums']))
          if (ponyFmCollectionFolder(row, source, type: 'album')
              case final StreamingEntry e)
            e,
        for (final row in _ponyFmRows(props['playlists']))
          if (ponyFmCollectionFolder(row, source, type: 'playlist')
              case final StreamingEntry e)
            e,
      ];
    case StreamingBrowseMode.profile:
      final String user = source.username.trim();
      return [
        StreamingEntry(
          title: user.isEmpty ? source.name : user,
          url: user.isEmpty ? ponyFmOrigin : '$ponyFmOrigin/$user',
          mediaKind: PlaylistMediaKind.audio,
          author: 'Pony.fm',
          needsSignIn: !source.isSignedIn,
        ),
      ];
    case StreamingBrowseMode.popular:
      final String url = page <= 1
          ? '$ponyFmOrigin/tracks/popular'
          : '$ponyFmOrigin/tracks?filter=sort-trending&page=$page';
      final Map<String, dynamic> props = await _ponyFmProps(
        source,
        url,
        dio: dio,
        section: 'hot',
      );
      return _ponyFmTracks(props['tracks'], source);
    default:
      final Map<String, dynamic> props = await _ponyFmProps(
        source,
        '$ponyFmOrigin/tracks?page=$page',
        dio: dio,
        section: 'home',
      );
      return _ponyFmTracks(props['tracks'], source);
  }
}

Future<List<StreamingEntry>> _searchPonyFm(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
    '$ponyFmOrigin/api/web/search',
    queryParameters: {'query': query},
    options: Options(
      headers: ponyFmHeaders(source, inertia: false),
      validateStatus: (_) => true,
    ),
  );
  final Object? body = r.data is String ? _jsonBody(r.data) : r.data;
  final Map<String, dynamic> results = _ponyFmMap(_ponyFmMap(body)['results']);
  final List<StreamingEntry> entries = [
    ..._ponyFmTracks(results['tracks'], source),
    for (final row in _ponyFmRows(results['albums']))
      if (ponyFmCollectionFolder(row, source, type: 'album')
          case final StreamingEntry e)
        e,
    for (final row in _ponyFmRows(results['playlists']))
      if (ponyFmCollectionFolder(row, source, type: 'playlist')
          case final StreamingEntry e)
        e,
    for (final row in _ponyFmRows(results['users']))
      if (ponyFmArtistFolder(row) case final StreamingEntry e) e,
  ];
  Logger('PonyFm').info(
    'PonyFm leg section=search outcome='
    '${entries.isEmpty ? 'empty' : 'ok'} cards=${entries.length} '
    'status=${r.statusCode}',
  );
  return entries;
}

/// §1422: heart = account favourite toggle (HAR
/// POST /api/web/favourites/toggle {type,id}),
/// painted only when is_favourited confirms.
Future<void> ponyFmSetFavourite(
  StreamingSource source,
  StreamingEntry entry, {
  required bool favourite,
  Dio? dio,
}) async {
  if (!source.isSignedIn) {
    throw StateError(
      'Pony.fm favourites need your website session; '
      'sign in in Edit account. Bookmarks saves '
      'locally meanwhile.',
    );
  }
  final List<String> parts = entry.originId.split(':');
  final int? id = parts.length == 2 ? int.tryParse(parts[1]) : null;
  if (id == null ||
      !const {'track', 'album', 'playlist'}.contains(parts.first)) {
    throw StateError('This Pony.fm entry has no favourite target.');
  }
  final Response<Object?> r = await (dio ?? streamingDio()).post<Object?>(
    '$ponyFmOrigin/api/web/favourites/toggle',
    data: {'type': parts.first, 'id': id},
    options: Options(
      headers: {
        ...ponyFmHeaders(source, inertia: false),
        'Content-Type': 'application/json',
        'Origin': ponyFmOrigin,
      },
      validateStatus: (_) => true,
    ),
  );
  final Object? body = r.data is String ? _jsonBody(r.data) : r.data;
  final Object? confirmed = _ponyFmMap(body)['is_favourited'];
  Logger('PonyFm').info(
    'PonyFmLike leg outcome='
    '${confirmed == favourite ? 'ok' : 'unconfirmed'} '
    'status=${r.statusCode} type=${parts.first}',
  );
  if (confirmed != favourite) {
    throw StateError(
      'Pony.fm did not confirm the favourite '
      '(${r.statusCode}). Your saved session was not '
      'deleted; reconnect it in Edit account if it '
      'persists.',
    );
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

/// §755: Jellyfin client headers — both the current
/// Authorization and the legacy X-Emby-Authorization
/// spelling, which some server versions and reverse
/// proxies still require to accept the login.
Map<String, String> jellyfinHeaders({String token = ''}) {
  final String auth =
      'MediaBrowser Client="FluffyHoofs", '
      'Device="FluffyHoofs", DeviceId="fluffyhoofs", '
      'Version="1.0"'
      '${token.isEmpty ? '' : ', Token="$token"'}';
  return {
    'Authorization': auth,
    'X-Emby-Authorization': auth,
    if (token.isNotEmpty) 'X-Emby-Token': token,
  };
}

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
        headers: {'Content-Type': 'application/json', ...jellyfinHeaders()},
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

/// §755: resolve any Jellyfin credential the form can
/// hold to the user id + token browse needs.
/// - username+password ('password'): AuthenticateByName.
/// - API key ('api-key'): /Users/Me first (access
///   token), then /Users (admin API key) matched by
///   the typed username — a key is never sent as Pw.
/// - legacy 'pat' (Okami 2026-12-19 23:28 CST: server
///   token + plain username failed as «could not
///   reach»): token paths first, password last, so
///   whichever the secret really is, it signs in.
/// Transport failures propagate immediately with their
/// real cause; only 401/403 fall through to the next
/// credential shape.
Future<({String userId, String token})> jellyfinResolveAuth(
  StreamingSource source, {
  Dio? dio,
}) async {
  final StreamingSource normalized = normalizedOwnServerSource(source);
  final String base = normalized.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? streamingDio();
  if (source.authKind == 'password') {
    return jellyfinAuthenticate(source, dio: client);
  }
  Future<Object?> getJson(String path) async {
    final Response<Object?> response = await client.get<Object?>(
      '$base$path',
      options: Options(headers: jellyfinHeaders(token: source.secret)),
    );
    Object? data = response.data;
    if (data is String && data.isNotEmpty) data = jsonDecode(data);
    return data;
  }

  bool rejected(Object error) =>
      error is DioException &&
      (error.response?.statusCode == 401 || error.response?.statusCode == 403);
  try {
    final Object? me = await getJson('/Users/Me');
    final String id = me is Map ? '${me['Id'] ?? ''}' : '';
    if (id.isNotEmpty) return (userId: id, token: source.secret);
  } on DioException catch (e) {
    if (!rejected(e)) {
      throw StateError(ownServerErrorMessage(normalized, e));
    }
  }
  return jellyfinResolveAuthFallback(source, dio: client);
}

/// §755: second half of [jellyfinResolveAuth], split so
/// the /Users/Me rejection can fall through cleanly.
Future<({String userId, String token})> jellyfinResolveAuthFallback(
  StreamingSource source, {
  Dio? dio,
}) async {
  final StreamingSource normalized = normalizedOwnServerSource(source);
  final String base = normalized.baseUrl.replaceAll(RegExp(r'/+$'), '');
  final Dio client = dio ?? streamingDio();
  final String username = source.username.trim();
  if (jellyfinUsernameIsId(username)) {
    await _ownServerCall(
      normalized,
      () => client.get<Object?>(
        '$base/System/Info',
        options: Options(headers: jellyfinHeaders(token: source.secret)),
      ),
    );
    return (userId: username, token: source.secret);
  }
  try {
    final Response<Object?> response = await client.get<Object?>(
      '$base/Users',
      options: Options(headers: jellyfinHeaders(token: source.secret)),
    );
    Object? data = response.data;
    if (data is String && data.isNotEmpty) data = jsonDecode(data);
    final List<Object?> users = data is List ? data.cast<Object?>() : const [];
    for (final Object? raw in users) {
      if (raw is Map &&
          '${raw['Name'] ?? ''}'.toLowerCase() == username.toLowerCase()) {
        final String id = '${raw['Id'] ?? ''}';
        if (id.isNotEmpty) return (userId: id, token: source.secret);
      }
    }
    if (users.isNotEmpty && username.isEmpty) {
      throw StateError(
        'That Jellyfin API key works, but FluffyHoofs '
        'needs your Jellyfin username to pick your '
        'library. Sign in again with username plus '
        'the API key.',
      );
    }
    if (users.isNotEmpty) {
      throw StateError(
        'That Jellyfin API key works, but no user '
        'named "$username" exists on the server. '
        'Check the username, then sign in again.',
      );
    }
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status != 401 && status != 403) {
      throw StateError(ownServerErrorMessage(normalized, e));
    }
    // Rejected as a token: legacy 'pat' may really be
    // the account password; an explicit API key may not.
    if (source.authKind == 'api-key') {
      throw StateError(ownServerErrorMessage(normalized, e));
    }
  }
  return jellyfinAuthenticate(source, dio: client);
}

/// §786: parse one Jellyfin Items answer (Map, JSON
/// string, or bare list) into playable entries. Series/
/// Season/Folder containers are not playable cards;
/// audio streams from /Audio/, video from /Videos/;
/// a thumbnail only when the item really has a Primary
/// image. The token rides in the URL (secretUrl, never
/// persisted/exported), as before.
List<StreamingEntry> parseJellyfinItems(
  Object? rawData, {
  required String base,
  required String token,
  required bool nsfw,
}) {
  Object? data = rawData;
  if (data is String && data.isNotEmpty) {
    try {
      data = jsonDecode(data);
    } on Object {
      return const [];
    }
  }
  final List<Object?> items = data is Map && data['Items'] is List
      ? (data['Items'] as List).cast<Object?>()
      : data is List
      ? data.cast<Object?>()
      : const [];
  const Set<String> playable = {
    'Movie',
    'Episode',
    'Video',
    'MusicVideo',
    'Audio',
  };
  return [
    for (final Object? raw in items)
      if (raw is Map && playable.contains('${raw['Type'] ?? ''}'))
        StreamingEntry(
          title: '${raw['Name'] ?? 'Untitled'}',
          url: raw['Type'] == 'Audio'
              ? '$base/Audio/${raw['Id']}/stream?static=true'
                    '&api_key=$token'
              : '$base/Videos/${raw['Id']}/stream?static=true'
                    '&api_key=$token',
          mediaKind: raw['Type'] == 'Audio'
              ? PlaylistMediaKind.audio
              : PlaylistMediaKind.video,
          thumbnailUrl:
              raw['ImageTags'] is Map &&
                  (raw['ImageTags'] as Map)['Primary'] != null
              ? '$base/Items/${raw['Id']}/Images/Primary'
                    '?api_key=$token'
              : '',
          author: '${raw['SeriesName'] ?? raw['AlbumArtist'] ?? ''}',
          category: '${raw['Type'] ?? ''}',
          nsfw: nsfw,
          secretUrl: true,
        ),
  ];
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
  if (!jellyfinUsernameIsId(source.username)) {
    // §755: legacy saved password/token accounts
    // resolve the same way sign-in does.
    final auth = await jellyfinResolveAuth(source, dio: client);
    source = source.copyWith(username: auth.userId, secret: auth.token);
  }
  // §786 (Okami 2026-12-20 01:13 CST): Signed in but
  // Home «Nothing here yet». One mixed Audio+Video
  // query capped at 200 let a music library crowd out
  // every video, and Streaming then filtered the audio
  // away. Video and audio now query separately on the
  // current /Items endpoint, newest first; a legacy
  // unfiltered query is the fallback before an honest
  // empty library.
  Future<List<StreamingEntry>> fetchItems(
    String path,
    Map<String, Object?> params,
  ) async {
    final Response<Object?> response = await _ownServerCall(
      source,
      () => client.get<Object?>(
        '$base$path',
        queryParameters: params,
        options: Options(headers: jellyfinHeaders(token: source.secret)),
      ),
    );
    return parseJellyfinItems(
      response.data,
      base: base,
      token: source.secret,
      nsfw: source.nsfw,
    );
  }

  Map<String, Object?> params(String types) => {
    'userId': source.username,
    'Recursive': true,
    'IncludeItemTypes': types,
    'SortBy': 'DateCreated',
    'SortOrder': 'Descending',
    'Limit': 500,
    // §671: server-side search of the whole library.
    if (query.trim().isNotEmpty) 'SearchTerm': query.trim(),
  };
  final List<StreamingEntry> video = await fetchItems(
    '/Items',
    params('Movie,Episode,Video,MusicVideo'),
  );
  final List<StreamingEntry> audio = await fetchItems(
    '/Items',
    params('Audio'),
  );
  if (video.isNotEmpty || audio.isNotEmpty) {
    return [...video, ...audio];
  }
  try {
    return await fetchItems('/Users/${source.username}/Items', {
      'Recursive': true,
      'Limit': 500,
      if (query.trim().isNotEmpty) 'SearchTerm': query.trim(),
    });
  } on Object {
    // The current endpoint already answered honestly
    // empty; a legacy-route failure must not turn an
    // empty library into an error.
    return const [];
  }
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
    // §754: never the raw DAV route as Artist; the
    // folder inside the user's files, or the source.
    author: cleanFileParentDisplay(entry.parentPath).isEmpty
        ? source.name
        : cleanFileParentDisplay(entry.parentPath),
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
      host == 'hanimu.tv' ||
      host.endsWith('.hanimu.tv') ||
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
  String? path,
}) async {
  final Dio client = dio ?? streamingDio();
  // §972 (Okami 2026-12-24 14:45 CST: Home thumbnails
  // load now, but clicking a Mix answered the «Add a
  // YouTube creator or your API key» placeholder): an
  // opened folder carries its playlist/channel URL as
  // [path], and this route ignored it, browsing the
  // bare source URL instead. The opened URL is the
  // input; a Mix/playlist/channel lists its real
  // videos through the signed Innertube session —
  // no API key is invented or asked for.
  String input =
      (path != null && path.startsWith('http') ? path : source.baseUrl).trim();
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
  final Uri? inputUri = Uri.tryParse(input);
  final String listId = inputUri?.queryParameters['list'] ?? '';
  if (listId.isNotEmpty) {
    // §972: Mix (RD…) has no RSS feed and its VL
    // browse answers empty (verified live guest
    // 2026-12-24); the watch-next endpoint with the
    // playlistId names its videos. Plain playlists
    // browse VL<list>. Both ride the saved session.
    try {
      final Object? data = listId.startsWith('RD')
          ? await youTubeInnertubePost(source, 'next', {
              'playlistId': listId,
            }, dio: client)
          : await youTubeInnertubePost(source, 'browse', {
              'browseId': 'VL$listId',
            }, dio: client);
      final List<StreamingEntry> entries = parseYouTubeInnertubeCards(
        data,
        source,
      ).where((entry) => !entry.isFolder).toList();
      if (entries.isNotEmpty) return entries;
    } on Object {
      // RSS fallback below for plain playlists.
    }
    if (listId.startsWith('RD')) {
      throw StateError(
        'YouTube answered without videos for this Mix '
        'with your saved session. Reconnect YouTube in '
        'Edit account or try again; no API key is '
        'needed.',
      );
    }
  }
  final List<String> segments =
      inputUri?.pathSegments.where((part) => part.isNotEmpty).toList() ??
      const [];
  if (segments.length >= 2 && segments.first == 'channel') {
    final Object? data = await youTubeInnertubePost(source, 'browse', {
      'browseId': segments[1],
    }, dio: client);
    final List<StreamingEntry> entries = parseYouTubeInnertubeCards(
      data,
      source,
    );
    if (entries.isNotEmpty) return entries;
  }
  if (segments.isNotEmpty && segments.first.startsWith('@')) {
    // §972: a handle folder resolves to its channel id
    // through the site's own resolve route, then
    // browses that channel — never the placeholder.
    try {
      final Object? resolved = await youTubeInnertubePost(
        source,
        'navigation/resolve_url',
        {'url': input},
        dio: client,
      );
      String browseId = '';
      void find(Object? node) {
        if (browseId.isNotEmpty) return;
        if (node is Map) {
          final Object? endpoint = node['browseEndpoint'];
          if (endpoint is Map) {
            browseId = '${endpoint['browseId'] ?? ''}';
            if (browseId.isNotEmpty) return;
          }
          node.values.forEach(find);
        } else if (node is List) {
          node.forEach(find);
        }
      }

      find(resolved);
      if (browseId.startsWith('UC')) {
        final Object? data = await youTubeInnertubePost(source, 'browse', {
          'browseId': browseId,
        }, dio: client);
        final List<StreamingEntry> entries = parseYouTubeInnertubeCards(
          data,
          source,
        );
        if (entries.isNotEmpty) return entries;
      }
    } on Object {
      // Feed fallback below.
    }
  }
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
  final List<String> uriSegments =
      uri?.pathSegments.where((part) => part.isNotEmpty).toList() ?? const [];
  final String? videoId =
      uri?.queryParameters['v'] ??
      (uri != null && uri.host == 'youtu.be' && uriSegments.isNotEmpty
          ? uriSegments.first
          : uriSegments.length >= 2 &&
                const {
                  'shorts',
                  'live',
                  'embed',
                  'v',
                }.contains(uriSegments.first)
          ? uriSegments[1]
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
  // §972: signed in, the bare source is Home (the
  // defined section), never the guest placeholder.
  if (source.isSignedIn && source.authKind != 'api-key') {
    return browseYouTubeSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: client,
    );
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
  /// optional (Picarto/YouTube/Kick discovery). Twitch
  /// is NOT here: §741, it forces sign-in on device.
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
/// §756: TikTok Video and TikTok Live are both
/// Streaming sources now (like YouTube/Bilibili
/// Video), so category alone no longer tells them
/// apart. Live is the /live base URL (or the Live
/// preset name, or a legacy streaming-category row
/// with no URL); everything else is TikTok normal.
/// §970 (Okami 2026-12-24 13:22 CST): TikTok Video
/// leaves the desktop sources — its autoplay web
/// session made ghost audio on PC from merely
/// selecting the source, with nothing playing.
/// TikTok Live stays everywhere; Android keeps
/// TikTok Video. Saved desktop rows are hidden, not
/// deleted, so nothing is lost on other platforms.
bool get streamingIsDesktop =>
    Platform.isLinux || Platform.isWindows || Platform.isMacOS;

bool tiktokVideoPresetRemoved(StreamingPreset preset, {bool? desktop}) =>
    (desktop ?? streamingIsDesktop) &&
    preset.kind == StreamingSourceKind.tiktok &&
    preset.name == 'TikTok Video';

bool tiktokVideoSourceRemoved(StreamingSource source, {bool? desktop}) =>
    (desktop ?? streamingIsDesktop) &&
    source.kind == StreamingSourceKind.tiktok &&
    !tiktokIsLive(source);

/// §980 (Okami 2026-12-24 16:14 CST: «No funciona
/// tiktok live, asi que va para afuera», decision
/// 15:42 CST if this build still failed): TikTok
/// Live leaves the sources on every platform — it
/// never loaded cards even signed in (§970/§973).
/// Preset and saved rows are hidden, not deleted;
/// TikTok Video stays on Android (§970 desktop
/// removal unchanged), so no TikTok web session is
/// selected from a Live row and no ghost audio.
bool tiktokLivePresetRemoved(StreamingPreset preset) =>
    preset.kind == StreamingSourceKind.tiktok && preset.name == 'TikTok Live';

bool tiktokLiveSourceRemoved(StreamingSource source) =>
    source.kind == StreamingSourceKind.tiktok && tiktokIsLive(source);

/// §989 (Okami 2026-12-24 19:15 CST: «Lastima,
/// animeonsen si va para afuera», discard build
/// §980-§987 still answered 401 signed in, no
/// thumbnails; decision 16:39 CST same as TikTok
/// Live §980): AnimeOnsen leaves the sources on
/// every platform. Preset and saved rows are
/// hidden, not deleted; Anikoto/AniPM stay, and
/// AnimeFenix is not added yet (investigation
/// only, Okami 19:02 CST).
bool animeOnsenPresetRemoved(StreamingPreset preset) =>
    preset.kind == StreamingSourceKind.animeonsen;

bool animeOnsenSourceRemoved(StreamingSource source) =>
    source.kind == StreamingSourceKind.animeonsen;

bool tiktokIsLive(StreamingSource source) {
  if (source.kind != StreamingSourceKind.tiktok) return false;
  final String path = Uri.tryParse(source.baseUrl)?.path ?? '';
  if (path == '/live' || path.startsWith('/live/')) return true;
  if (source.name.toLowerCase().contains('live')) return true;
  return source.category == MultimediaSourceCategory.streaming &&
      source.baseUrl.trim().isEmpty;
}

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
  final clips = item('Clips', StreamingBrowseMode.clips);
  final events = item('Events', StreamingBrowseMode.events);
  // §824 (Okami 2026-12-20 15:33 CST: «No hay
  // bookmarks en el menu»): Bookmarks is the local
  // save on every Streaming source (§800), so every
  // menu carries it, not only HentaiLa/Anikoto.
  final bookmarks = item('Bookmarks', StreamingBrowseMode.bookmarks);
  switch (source.kind) {
    case StreamingSourceKind.hentaila:
      // §779 (Okami 2026-12-20 00:58 CST): local
      // Subscriptions and Bookmarks like the sister
      // sources — they were missing from the menu and
      // no card offered saving a bookmark.
      return [
        home,
        hot,
        random,
        categories,
        search,
        subs,
        status,
        // §781 (Okami 2026-12-20 01:01 CST): playlists
        // can be created new (local) or synced with the
        // account where the source has them.
        playlist,
        bookmarks,
      ];
    case StreamingSourceKind.hanime:
      // §780 (Okami 2026-12-20 01:00 CST): local Status
      // for anime/hentai sources without one of their
      // own — Hanime has none, so the full local lists.
      return [
        home,
        hot,
        random,
        categories,
        search,
        status,
        playlist,
        bookmarks,
      ];
    case StreamingSourceKind.hanimu:
      // §1097: every section is a real route — Home
      // (sort=latest), Hot (sort=popular), Random
      // (imitated offset draw), Categories (tags +
      // studios), Favourites (account liked votes),
      // Following (account follows), Playlist (own +
      // Watch Later + public), History (account),
      // local Status (no Status of its own, never
      // faked as sync), Bookmarks, Profile (/api/me).
      return [
        home,
        hot,
        random,
        categories,
        search,
        favourites,
        following,
        playlist,
        history,
        status,
        bookmarks,
        profile,
      ];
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
        // §780: Hentai Haven has no Status of its own
        // (its lists are Playlist) — local Status joins
        // the menu, Playlist/Favourites untouched.
        status,
        bookmarks,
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
        playlist,
        status,
        history,
        profile,
        bookmarks,
      ];
    case StreamingSourceKind.animeonsen:
      return [
        home,
        categories,
        search,
        random,
        playlist,
        status,
        bookmarks,
        profile,
      ];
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
        bookmarks,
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
        bookmarks,
        profile,
      ];
    case StreamingSourceKind.tiktok:
      // §756: Video vs Live by variant, not category.
      if (tiktokIsLive(source)) {
        return [
          home,
          categories,
          search,
          subs,
          following,
          events,
          bookmarks,
          profile,
        ];
      }
      return [
        home,
        hot,
        search,
        following,
        favourites,
        playlists,
        bookmarks,
        profile,
      ];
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
        // §854: own History proven by HAR
        // (history/cursor); it was missing.
        history,
        bookmarks,
        profile,
      ];
    case StreamingSourceKind.picarto:
      // §867: Recommended is extractable now — the
      // HAR (Okami 2026-12-21) proves
      // recommended-channels/<userId>, so the §721
      // "only if it can be extracted" section returns.
      return [
        home,
        item('Recommended', StreamingBrowseMode.recommended),
        categories,
        search,
        subs,
        following,
        clips,
        bookmarks,
        profile,
      ];
    case StreamingSourceKind.twitch:
      return [
        home,
        categories,
        search,
        subs,
        following,
        clips,
        bookmarks,
        profile,
      ];
    case StreamingSourceKind.kick:
      return [
        home,
        categories,
        search,
        subs,
        following,
        clips,
        events,
        bookmarks,
        profile,
      ];
    case StreamingSourceKind.ponyFm:
      // §1422 (HARs Okami 2027-01-01 18:09 CST):
      // Home=/tracks, Hot=/tracks/popular,
      // Categories=Albums/Playlists/Artists folders,
      // Favourites=account /<user>/favourites.
      return [home, hot, categories, search, favourites, bookmarks, profile];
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
      clips,
      bookmarks,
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
      bookmarks,
      profile,
    ],
    StreamingMenuFamily.video => [
      home,
      search,
      subs,
      following,
      favourites,
      bookmarks,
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

/// §824: a saved copy tagged only `bookmark` belongs
/// to Bookmarks, never to Playlist (Okami 2026-12-20
/// 15:33 CST: «los bookmarks se estan mandando a
/// playlists»). A copy also filed into a named
/// playlist (`playlist:<name>`) shows in both.
bool streamingItemIsBookmarkOnly(List<String> tags) =>
    tags.contains('bookmark') &&
    !tags.any((tag) => tag.startsWith('playlist:'));

/// §749 (Okami 2026-12-19 23:08 CST): My Categories
/// is not a side-menu button; it is a top button
/// inside Categories (like AniPM Anime/Episodes) on
/// the Live sources that have it — Twitch/Kick real
/// followed categories, Picarto/TikTok Live local.
bool streamingHasMyCategories(StreamingSource source) => switch (source.kind) {
  StreamingSourceKind.twitch ||
  StreamingSourceKind.kick ||
  StreamingSourceKind.picarto => true,
  StreamingSourceKind.tiktok => tiktokIsLive(source),
  _ => false,
};

/// §710 (Okami 2026-12-18 23:50 CST): the §708 menu
/// buttons live in the side menu (drawer/rail), not
/// as chips above the listing. The drawer is static,
/// so the last opened Streaming source is remembered
/// as `id|kind|name|category` (no secret, no URL) and
/// its family decides which sections the menu shows.
/// §723: the category rides along because TikTok Video
/// and TikTok Live share one kind with two menus;
/// legacy `id|kind|name` rows still parse (category
/// null — such a row was only ever written for a
/// streaming-category source, so TikTok means Live).
String streamingActiveSourceRow(StreamingSource source) =>
    '${source.id ?? ''}|${source.kind.name}|'
    '${source.name.replaceAll('|', ' ')}|${source.category.name}'
    // §756: TikTok variant rides along — Video and
    // Live share kind and Streaming category now.
    '${source.kind == StreamingSourceKind.tiktok ? '|${tiktokIsLive(source) ? 'live' : 'video'}' : ''}';

({
  int? id,
  StreamingSourceKind? kind,
  String name,
  MultimediaSourceCategory? category,
  String? variant,
})
streamingActiveSourceParse(String row) {
  final List<String> parts = row.split('|');
  if (parts.length < 2) {
    return (id: null, kind: null, name: '', category: null, variant: null);
  }
  // §756: optional trailing TikTok variant (live/video)
  // after the category; legacy rows end at category
  // (or at the name, pre-§723).
  final String? variant =
      parts.length > 4 && (parts.last == 'live' || parts.last == 'video')
      ? parts.last
      : null;
  final List<String> rest = variant == null
      ? parts
      : parts.sublist(0, parts.length - 1);
  final MultimediaSourceCategory? category = rest.length > 3
      ? MultimediaSourceCategory.values
            .where((candidate) => candidate.name == rest.last)
            .firstOrNull
      : null;
  return (
    id: int.tryParse(parts[0]),
    kind: StreamingSourceKind.values
        .where((kind) => kind.name == parts[1])
        .firstOrNull,
    name: rest.length > 2
        ? rest.sublist(2, category == null ? null : rest.length - 1).join('|')
        : '',
    category: category,
    variant: variant,
  );
}

/// §723: the exact menu of the active source, from the
/// remembered kind (+ category for TikTok's two menus).
List<StreamingMenuItem> streamingActiveMenu(
  StreamingSourceKind kind,
  MultimediaSourceCategory? category, {
  String? variant,
}) => streamingMenuFor(
  StreamingSource(
    name: kind == StreamingSourceKind.tiktok && variant == 'live'
        ? 'TikTok Live'
        : kind.name,
    kind: kind,
    baseUrl: kind == StreamingSourceKind.tiktok
        ? (variant == 'live'
              ? 'https://www.tiktok.com/live'
              : variant == 'video'
              ? 'https://www.tiktok.com/foryou'
              : '')
        : '',
    categoryOverride: kind == StreamingSourceKind.tiktok
        ? (category ?? MultimediaSourceCategory.streaming)
        : category,
  ),
);

/// §723 (Okami 2026-12-19 20:01 CST, Twitch menu with
/// Home/Categories/Search/Following/Profile ×3): one
/// drawer section is visible only when it belongs to
/// the active source's own family AND its exact menu.
/// The §721 visibility ignored the family, so the
/// live/series/video copies of the same section all
/// showed at once.
bool streamingDrawerSectionVisible({
  required StreamingSourceKind? activeKind,
  required MultimediaSourceCategory? activeCategory,
  String? activeVariant,
  required StreamingMenuFamily family,
  required StreamingMenuItem item,
}) {
  if (activeKind == null) return false;
  if (family != streamingMenuFamily(activeKind)) return false;
  return streamingActiveMenu(
    activeKind,
    activeCategory,
    variant: activeVariant,
  ).any(
    (candidate) => candidate.label == item.label && candidate.mode == item.mode,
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
      StreamingSourceKind.hanimu,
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
  // §723: canonical order inside each family (the union
  // of its sources' menus, topologically merged), so
  // the static drawer order never depends on which
  // representative happened to introduce a section.
  // The navigation layer still re-sorts by the active
  // source's exact menu (AnimeOnsen's Random sits after
  // Search, unlike the other series sources).
  const Map<StreamingMenuFamily, List<StreamingBrowseMode?>> canonical = {
    StreamingMenuFamily.live: [
      StreamingBrowseMode.newStreams,
      StreamingBrowseMode.recommended,
      StreamingBrowseMode.categories,
      null, // Search
      StreamingBrowseMode.subscriptions,
      StreamingBrowseMode.follows,
      StreamingBrowseMode.clips,
      StreamingBrowseMode.events,
      StreamingBrowseMode.profile,
    ],
    StreamingMenuFamily.series: [
      StreamingBrowseMode.newStreams,
      StreamingBrowseMode.popular,
      StreamingBrowseMode.recommended,
      StreamingBrowseMode.random,
      StreamingBrowseMode.categories,
      null, // Search
      StreamingBrowseMode.subscriptions,
      StreamingBrowseMode.r34,
      StreamingBrowseMode.playlists,
      StreamingBrowseMode.favourites,
      StreamingBrowseMode.follows,
      StreamingBrowseMode.weekly,
      StreamingBrowseMode.watch2gether,
      StreamingBrowseMode.status,
      StreamingBrowseMode.history,
      StreamingBrowseMode.profile,
      StreamingBrowseMode.bookmarks,
    ],
    StreamingMenuFamily.video: [
      StreamingBrowseMode.newStreams,
      StreamingBrowseMode.popular,
      StreamingBrowseMode.categories,
      null, // Search
      StreamingBrowseMode.subscriptions,
      StreamingBrowseMode.follows,
      StreamingBrowseMode.favourites,
      StreamingBrowseMode.watchLater,
      StreamingBrowseMode.playlists,
      StreamingBrowseMode.history,
      StreamingBrowseMode.events,
      StreamingBrowseMode.profile,
    ],
    StreamingMenuFamily.other: [],
  };
  final List<
    ({StreamingMenuFamily family, StreamingMenuItem item, String path})
  >
  sections = byPath.values.toList();
  int rank(
    ({StreamingMenuFamily family, StreamingMenuItem item, String path}) section,
  ) {
    final int index = canonical[section.family]!.indexOf(section.item.mode);
    return index < 0 ? canonical[section.family]!.length : index;
  }

  sections.sort((a, b) {
    final int family = a.family.index.compareTo(b.family.index);
    if (family != 0) return family;
    final int order = rank(a).compareTo(rank(b));
    return order != 0 ? order : a.path.compareTo(b.path);
  });
  return sections;
}

/// §723: drawer paths of the active source's menu, in
/// its exact defined order — the navigation layer
/// sorts the visible sections by this, so each source
/// keeps its own order (not the family union's).
List<String> streamingDrawerOrderFor(
  StreamingSourceKind kind,
  MultimediaSourceCategory? category, {
  String? variant,
}) {
  final StreamingMenuFamily family = streamingMenuFamily(kind);
  return [
    for (final StreamingMenuItem item in streamingActiveMenu(
      kind,
      category,
      variant: variant,
    ))
      streamingDrawerPath(family, item),
  ];
}

/// §724 (Okami 2026-12-19 20:04 CST): entering the
/// Streaming mode opens the Home of the last selected
/// Streaming source, like Gallery/Manga — no Personal
/// folder. The remembered source wins; with none
/// remembered (or it was removed) the first added
/// Streaming source opens and becomes the remembered
/// one; with none added the mode shows its honest
/// empty state. NSFW sources never auto-open while
/// NSFW is hidden.
StreamingSource? streamingHomeSource(
  List<StreamingSource> sources,
  String activeRow, {
  required bool hideNsfw,
}) {
  final active = streamingActiveSourceParse(activeRow);
  final List<StreamingSource> streaming = [
    for (final StreamingSource source in sources)
      if (source.category == MultimediaSourceCategory.streaming) source,
  ];
  for (final StreamingSource source in streaming) {
    if (active.id != null
        ? source.id == active.id
        : active.kind != null && source.kind == active.kind) {
      return source;
    }
  }
  for (final StreamingSource source in streaming) {
    if (!hideNsfw || !source.nsfw) return source;
  }
  return null;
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
    // §1097: Hanimu sections read its JSON API in
    // browseStreamingDefinedSection; these URLs only
    // mark the account/catalogue routes as defined
    // (Favourites/Playlist gating), never scraped.
    // Status stays null: local, no account route.
    (StreamingSourceKind.hanimu, StreamingBrowseMode.newStreams) =>
      'https://hanimu.tv/api/v1/videos?sort=latest',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.popular) =>
      'https://hanimu.tv/api/v1/videos?sort=popular',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.random) =>
      'https://hanimu.tv/api/v1/videos?sort=latest',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.categories) =>
      'https://hanimu.tv/api/v1/tags',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.favourites) =>
      'https://hanimu.tv/api/me',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.follows) =>
      'https://hanimu.tv/api/me',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.playlists) =>
      'https://hanimu.tv/api/me',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.history) =>
      'https://hanimu.tv/api/me',
    (StreamingSourceKind.hanimu, StreamingBrowseMode.profile) =>
      'https://hanimu.tv/api/me',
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
    (StreamingSourceKind.animeonsen, StreamingBrowseMode.status) =>
      'https://www.animeonsen.xyz/account',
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
    // §855: Profile = feed/you (FElibrary HAR).
    (StreamingSourceKind.youtube, StreamingBrowseMode.profile) =>
      'https://www.youtube.com/feed/you',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.newStreams) =>
      tiktokIsLive(source)
          ? 'https://www.tiktok.com/live'
          : 'https://www.tiktok.com/foryou',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.popular) =>
      'https://www.tiktok.com/discover',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.follows) =>
      tiktokIsLive(source)
          ? 'https://www.tiktok.com/live/following'
          : 'https://www.tiktok.com/following',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.categories) =>
      'https://www.tiktok.com/live/category',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.events) =>
      'https://www.tiktok.com/live/event',
    (StreamingSourceKind.tiktok, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://www.tiktok.com/@$user',
    // §856: Playlists = collections (HAR
    // collection_list); Favourites tabs are profile
    // routes, defined so the account section loads.
    (StreamingSourceKind.tiktok, StreamingBrowseMode.playlists) =>
      tiktokIsLive(source)
          ? null
          : (user.isEmpty
                ? 'https://www.tiktok.com/'
                : 'https://www.tiktok.com/@$user'),
    (StreamingSourceKind.tiktok, StreamingBrowseMode.favourites) =>
      tiktokIsLive(source)
          ? null
          : (user.isEmpty
                ? 'https://www.tiktok.com/'
                : 'https://www.tiktok.com/@$user'),
    (StreamingSourceKind.bilibili, StreamingBrowseMode.newStreams) =>
      'https://www.bilibili.com/',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.popular) =>
      'https://www.bilibili.com/v/popular/all',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.follows) =>
      'https://t.bilibili.com/',
    // §795/§796 account sections via JSON API below.
    (StreamingSourceKind.bilibili, StreamingBrowseMode.favourites) =>
      'https://space.bilibili.com/',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.playlists) =>
      'https://space.bilibili.com/',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.profile) =>
      'https://space.bilibili.com/',
    (StreamingSourceKind.bilibili, StreamingBrowseMode.history) =>
      'https://www.bilibili.com/history',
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
    // §1422: Pony.fm Inertia routes (HAR); the
    // defined-section browse reads props, never
    // scrapes the SPA shell.
    (StreamingSourceKind.ponyFm, StreamingBrowseMode.newStreams) =>
      'https://pony.fm/tracks',
    (StreamingSourceKind.ponyFm, StreamingBrowseMode.popular) =>
      'https://pony.fm/tracks/popular',
    (StreamingSourceKind.ponyFm, StreamingBrowseMode.categories) =>
      'https://pony.fm/albums',
    (StreamingSourceKind.ponyFm, StreamingBrowseMode.favourites) =>
      user.isEmpty ? null : 'https://pony.fm/$user/favourites',
    (StreamingSourceKind.ponyFm, StreamingBrowseMode.profile) =>
      user.isEmpty ? null : 'https://pony.fm/$user',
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
    // §1097: tag: is the catalogue tag filter, never
    // folded into the free-text q.
    StreamingSourceKind.hanimu =>
      prefix == 'tag'
          ? 'https://hanimu.tv/api/v1/videos?tag=${enc(rest)}'
          : 'https://hanimu.tv/api/v1/videos?q=${enc(q)}',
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
        'https://www.youtube.com/results?search_query=${enc(rest)}&sp=EgIQAw%3D%3D',
      'channel' =>
        'https://www.youtube.com/results?search_query=${enc(rest)}&sp=EgIQAg%3D%3D',
      'shorts' =>
        'https://www.youtube.com/results?search_query=${enc(rest)}&sp=EgIQCQ%3D%3D',
      _ => 'https://www.youtube.com/results?search_query=${enc(q)}',
    },
    StreamingSourceKind.tiktok => switch (prefix) {
      'user' => 'https://www.tiktok.com/search/user?q=${enc(rest)}',
      'video' => 'https://www.tiktok.com/search/video?q=${enc(rest)}',
      'live' => 'https://www.tiktok.com/search/live?q=${enc(rest)}',
      'photo' => 'https://www.tiktok.com/search/photo?q=${enc(rest)}',
      _ =>
        tiktokIsLive(source)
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
          // §776: site slugs drop '&' (action-adventure,
          // sci-fi-fantasy in the HAR genre links); the
          // 'and' form 404s.
          '${name.toLowerCase().replaceAll('&', '').replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '')}',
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
    // §1108 (Okami 2026-12-27 02:31 CST): HentaiDB
    // Categories repeated Home because no defined
    // categories existed and the section fell through
    // to the mixed listing. Its real kinds are the
    // three video faces (§1009/§1071) — Anime H, R34
    // and 3D, each opening only its own leg, never
    // Manga cards. NSFW-only source: no folders with
    // NSFW off.
    StreamingSourceKind.hentaiDb =>
      nsfwAllowed
          ? [
              folder(
                'Anime H',
                'fluffy-hentaidb://categories/anime',
                adult: true,
              ),
              folder('R34', 'fluffy-hentaidb://categories/r34', adult: true),
              folder('3D', 'fluffy-hentaidb://categories/3d', adult: true),
            ]
          : const [],
    _ => const [],
  };
}

/// §721: generic cards from a defined section page
/// (YouTube/TikTok/Bilibili/Kick/Twitch/Picarto/Haven
/// listings). Only real links of that source, hard
/// block applied; no invented entries.
/// §807 (Okami 2026-12-20 14:03 CST): TikTok Video
/// Home signed in answered «without cards» — the
/// /foryou page is an SPA shell with no /@user/video
/// anchors at all (verified live: zero hrefs); the
/// videos live in the embedded rehydration JSON
/// (__DEFAULT_SCOPE__/webapp.foryou.video/itemList,
/// each item id + desc + author.uniqueId +
/// video.cover). Parse that state — and the older
/// SIGI_STATE ItemModule shape — for every TikTok
/// section sharing this scrape (Home/Friends, Hot,
/// Search, Following, Favourites, Profile), never
/// inventing entries the page did not carry.
List<StreamingEntry> parseTikTokEmbeddedCards(
  String html,
  StreamingSource source,
) {
  final Map<String, StreamingEntry> byUrl = {};
  void consider(Map<dynamic, dynamic> item) {
    final Object? authorRaw = item['author'];
    final Map<dynamic, dynamic> author = authorRaw is Map
        ? authorRaw
        : const {};
    final String uniqueId = _pick(author, const ['uniqueId']).trim();
    if (uniqueId.isEmpty) return;
    final Object? videoRaw = item['video'];
    final Map<dynamic, dynamic> video = videoRaw is Map ? videoRaw : const {};
    final String id = _pick(item, const ['id']).trim();
    final bool live =
        item.containsKey('liveRoomInfo') ||
        item.containsKey('liveRoom') ||
        _pick(item, const ['itemType']).toLowerCase() == 'live';
    if (!live && !RegExp(r'^\d+$').hasMatch(id)) return;
    final String url = live
        ? 'https://www.tiktok.com/@$uniqueId/live'
        : 'https://www.tiktok.com/@$uniqueId/video/$id';
    if (byUrl.containsKey(url)) return;
    String title = _pick(item, const ['desc', 'title']).trim();
    if (title.isEmpty) title = '@$uniqueId';
    if (prohibitedSignals(
      host: 'tiktok.com',
      tags: [title],
      description: title,
      rating: source.nsfw ? Rating.e : Rating.s,
    )) {
      return;
    }
    String poster = _pick(video, const [
      'cover',
      'originCover',
      'dynamicCover',
      'reflowCover',
    ]);
    if (!poster.startsWith('http')) {
      poster = _pick(item, const ['cover', 'thumbnailUrl']);
    }
    if (!poster.startsWith('http')) poster = '';
    byUrl[url] = StreamingEntry(
      title: title,
      url: url,
      author: uniqueId,
      thumbnailUrl: poster,
      nsfw: source.nsfw,
      isLive: live,
    );
  }

  void walk(Object? node, int depth) {
    if (depth > 12 || byUrl.length >= 60) return;
    if (node is Map) {
      if (node['author'] is Map &&
          (node['video'] is Map || node.containsKey('liveRoomInfo'))) {
        consider(node);
      }
      for (final Object? value in node.values) {
        walk(value, depth + 1);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value, depth + 1);
      }
    }
  }

  for (final String marker in const [
    '__UNIVERSAL_DATA_FOR_REHYDRATION__',
    'SIGI_STATE',
  ]) {
    final RegExpMatch? match = RegExp(
      'id="$marker"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    final String raw = match?.group(1)?.trim() ?? '';
    if (raw.isEmpty) continue;
    walk(_jsonBody(raw), 0);
  }
  return byUrl.values.toList();
}

/// §856 (HARs tiktok_* de Okami, Drive 2026-12-21):
/// API itemList rows share the embedded-state item
/// shape §807 parses (id/desc/author.uniqueId/
/// video.cover), so one consider() serves both.
/// Search answers item_list/user_list, collections
/// collectionList, playlists playList — none parsed
/// before, so those sections answered without cards.
List<StreamingEntry> parseTikTokApiCards(Object? data, StreamingSource source) {
  final Map<String, StreamingEntry> byUrl = {};
  void add(StreamingEntry entry) {
    if (prohibitedSignals(
      host: 'tiktok.com',
      tags: [entry.title],
      description: entry.title,
      rating: source.nsfw ? Rating.e : Rating.s,
    )) {
      return;
    }
    byUrl.putIfAbsent(entry.url, () => entry);
  }

  void considerItem(Map<dynamic, dynamic> item) {
    final Object? authorRaw = item['author'];
    final Map<dynamic, dynamic> author = authorRaw is Map
        ? authorRaw
        : const {};
    final String uniqueId = _pick(author, const ['uniqueId']).trim();
    final String id = _pick(item, const ['id']).trim();
    if (uniqueId.isEmpty || !RegExp(r'^\d+$').hasMatch(id)) return;
    final Object? videoRaw = item['video'];
    final Map<dynamic, dynamic> video = videoRaw is Map ? videoRaw : const {};
    String title = _pick(item, const ['desc', 'title']).trim();
    if (title.isEmpty) title = '@$uniqueId';
    String poster = _pick(video, const [
      'cover',
      'originCover',
      'dynamicCover',
      'reflowCover',
    ]);
    if (!poster.startsWith('http')) {
      poster = _pick(item, const ['cover', 'thumbnailUrl']);
    }
    add(
      StreamingEntry(
        title: title,
        url: 'https://www.tiktok.com/@$uniqueId/video/$id',
        author: uniqueId,
        thumbnailUrl: poster.startsWith('http') ? poster : '',
        nsfw: source.nsfw,
        originId: id,
        creatorId: _pick(author, const ['id', 'secUid']),
      ),
    );
  }

  void considerUser(Map<dynamic, dynamic> row) {
    final Object? infoRaw = row['user_info'] ?? row['userInfo'] ?? row;
    final Map<dynamic, dynamic> info = infoRaw is Map ? infoRaw : const {};
    final String uniqueId = _pick(info, const ['unique_id', 'uniqueId']).trim();
    if (uniqueId.isEmpty) return;
    final String nickname = _pick(info, const ['nickname']).trim();
    String avatar = _pick(info, const [
      'avatar_thumb',
      'avatarThumb',
      'avatarLarger',
      'avatarMedium',
    ]);
    if (avatar.isEmpty && info['avatar_thumb'] is Map) {
      final Object? urls = (info['avatar_thumb'] as Map)['url_list'];
      if (urls is List && urls.isNotEmpty) avatar = '${urls.first}';
    }
    add(
      StreamingEntry(
        title: nickname.isEmpty ? '@$uniqueId' : nickname,
        url: 'https://www.tiktok.com/@$uniqueId',
        author: '@$uniqueId',
        thumbnailUrl: avatar.startsWith('http') ? avatar : '',
        nsfw: source.nsfw,
        isFolder: true,
        category: 'Creator',
        creatorId: _pick(info, const ['uid', 'id', 'sec_uid', 'secUid']),
        originId: _pick(info, const ['sec_uid', 'secUid']),
      ),
    );
  }

  void considerCollection(Map<dynamic, dynamic> row) {
    final String id = _pick(row, const ['collectionId', 'id']).trim();
    final String name = _pick(row, const ['name', 'mixName']).trim();
    if (id.isEmpty || name.isEmpty) return;
    final String userName = _pick(row, const ['userName']).trim();
    add(
      StreamingEntry(
        title: name,
        url: userName.isEmpty
            ? 'https://www.tiktok.com/collection/$name-$id'
            : 'https://www.tiktok.com/@$userName/collection/$name-$id',
        author: userName.isEmpty ? 'TikTok' : userName,
        thumbnailUrl: _pick(row, const ['cover']),
        nsfw: source.nsfw,
        isFolder: true,
        category: '${_pick(row, const ['total', 'videoCount'])} videos',
        originId: id,
      ),
    );
  }

  void walk(Object? node, int depth) {
    if (depth > 10 || byUrl.length >= 120) return;
    if (node is Map) {
      if (node['author'] is Map && node['video'] is Map) {
        considerItem(node);
      }
      if (node.containsKey('user_info') || node.containsKey('unique_id')) {
        considerUser(node);
      }
      if (node.containsKey('collectionId') ||
          (node.containsKey('mixId') && node.containsKey('mixName'))) {
        considerCollection(node);
      }
      for (final Object? value in node.values) {
        walk(value, depth + 1);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value, depth + 1);
      }
    }
  }

  walk(data, 0);
  return byUrl.values.toList();
}

/// §856: cursor of a TikTok API page (cursor /
/// maxCursor / minCursor), '' when exhausted.
String tiktokCursorOf(Object? data) {
  if (data is Map) {
    if ('${data['hasMore'] ?? data['has_more'] ?? ''}' == 'false') {
      return '';
    }
    for (final String key in const ['cursor', 'maxCursor', 'minCursor']) {
      final String value = '${data[key] ?? ''}'.trim();
      if (value.isNotEmpty && value != '0') return value;
    }
  }
  return '';
}

/// §856: one TikTok API GET. The HAR query carries
/// site-JS signature params the app cannot invent or
/// copy; the request goes from inside the hidden
/// WebView first (live session, site origin) and over
/// Dio with the saved session as fallback, with only
/// the essential params. Whether TikTok answers
/// unsigned is phone-only; failure is honest.
Future<Object?> tiktokApiGet(
  StreamingSource source,
  String path,
  Map<String, String> params, {
  Dio? dio,
  String pageUrl = 'https://www.tiktok.com/foryou',
}) async {
  final Uri uri = Uri.https('www.tiktok.com', path, {
    'aid': '1988',
    'app_name': 'tiktok_web',
    'device_platform': 'web_pc',
    ...params,
  });
  // §973 (Okami 2026-12-24 14:49 CST: TikTok Live
  // and AnimeOnsen are the only sources not even
  // reaching thumbnails): a hidden-session answer
  // that decodes but carries no rows used to end the
  // request, so the Dio leg with the saved session
  // never ran. Both legs run; first payload with
  // rows wins, each leg logged by name.
  Object? empty;
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  if (fetcher != null && dio == null) {
    try {
      final String text = await fetcher(
        pageUrl: pageUrl,
        url: uri.toString(),
        headers: const {},
      ).timeout(const Duration(seconds: 25));
      final Object? decoded = _jsonBody(text);
      Logger('TikTokLive').info(
        'TikTokApi leg path={path} leg=hidden outcome={outcome}',
        {
          'path': path,
          'outcome': tiktokPayloadHasRows(decoded) ? 'ok' : 'empty',
        },
      );
      if (tiktokPayloadHasRows(decoded)) return decoded;
      empty = decoded;
    } on Object {
      Logger('TikTokLive').info(
        'TikTokApi leg path={path} leg=hidden outcome=error',
        {'path': path},
      );
    }
  }
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    uri.toString(),
    options: Options(
      validateStatus: (_) => true,
      headers: {
        ...adultSiteHeaders(source, referer: pageUrl),
        'Accept': 'application/json',
      },
    ),
  );
  final Object? decoded = _jsonBody(response.data);
  Logger('TikTokLive').info(
    'TikTokApi leg path={path} leg=dio outcome={outcome} status={status}',
    {
      'path': path,
      'outcome': tiktokPayloadHasRows(decoded) ? 'ok' : 'empty',
      'status': response.statusCode ?? 0,
    },
  );
  return tiktokPayloadHasRows(decoded) ? decoded : (empty ?? decoded);
}

/// §973: a TikTok payload counts only when it carries
/// rows (data/itemList/events/sub_tabs non-empty) or
/// an explicit ok status with a data map.
bool tiktokPayloadHasRows(Object? data) {
  if (data is! Map) return false;
  for (final String key in const [
    'data',
    'itemList',
    'events',
    'sub_tabs',
    'item_list',
  ]) {
    final Object? rows = data[key];
    if (rows is List && rows.isNotEmpty) return true;
    if (rows is Map && rows.isNotEmpty) return true;
  }
  return false;
}

Future<Object?> tiktokApiPost(
  StreamingSource source,
  String path,
  Map<String, String> params, {
  Dio? dio,
  String pageUrl = 'https://www.tiktok.com/foryou',
}) async {
  final Uri uri = Uri.https('www.tiktok.com', path, {
    'aid': '1988',
    'app_name': 'tiktok_web',
    'device_platform': 'web_pc',
    ...params,
  });
  final WebsiteJsonPoster? poster = websiteJsonPoster;
  if (poster != null && dio == null) {
    try {
      final String text = await poster(
        pageUrl: pageUrl,
        url: uri.toString(),
        body: '',
        csrfTokenFromPage: false,
      ).timeout(const Duration(seconds: 60));
      final Object? decoded = _jsonBody(text);
      if (decoded != null) return decoded;
    } on Object {
      // Dio fallback below.
    }
  }
  final Response<Object?> response = await (dio ?? streamingDio())
      .post<Object?>(
        uri.toString(),
        options: Options(
          validateStatus: (_) => true,
          headers: {
            ...adultSiteHeaders(source, referer: pageUrl),
            'Accept': 'application/json',
          },
        ),
      );
  return _jsonBody(response.data);
}

bool _tiktokOk(Object? data) =>
    data is Map &&
    ('${data['statusCode'] ?? data['status_code'] ?? ''}' == '0' ||
        data.containsKey('itemList') ||
        data.containsKey('data'));

/// §856: own secUid, needed by profile-tab routes.
/// From the saved session username page state when
/// present, else the user/detail route by uniqueId.
Future<String> tiktokOwnSecUid(StreamingSource source, {Dio? dio}) async {
  final String user = source.username.trim().replaceFirst('@', '');
  if (user.isEmpty) return '';
  try {
    final String html = await fetchAdultSiteHtml(
      source,
      'https://www.tiktok.com/@$user',
      dio: dio,
    );
    final RegExpMatch? m = RegExp(r'"secUid"\s*:\s*"([^"]+)"').firstMatch(html);
    if (m != null) return m.group(1)!;
  } on Object {
    // Honest empty below.
  }
  return '';
}

final Map<String, String> _tiktokCursors = {};

/// §856: TikTok Video defined sections from the HAR
/// routes. First page also tries the embedded page
/// state (already proven §807) when the API answers
/// empty, so a signature wall never regresses Home.
Future<List<StreamingEntry>> browseTikTokSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  int page = 1,
  String variant = '',
  String searchQuery = '',
}) async {
  final String key = '${mode.name}|$variant|$searchQuery';
  final String cursor = page > 1 ? (_tiktokCursors[key] ?? '') : '';
  if (page > 1 && cursor.isEmpty && mode != StreamingBrowseMode.newStreams) {
    // pullType feeds page without a cursor.
    if (mode != StreamingBrowseMode.popular &&
        mode != StreamingBrowseMode.follows) {
      return const [];
    }
  }
  if (page <= 1) _tiktokCursors.remove(key);
  final String user = source.username.trim().replaceFirst('@', '');
  Future<List<StreamingEntry>> api(
    String path,
    Map<String, String> params, {
    String pageUrl = 'https://www.tiktok.com/foryou',
  }) async {
    final Object? data = await tiktokApiGet(
      source,
      path,
      params,
      dio: dio,
      pageUrl: pageUrl,
    );
    _tiktokCursors[key] = tiktokCursorOf(data);
    return parseTikTokApiCards(data, source);
  }

  switch (mode) {
    case StreamingBrowseMode.newStreams:
      if (variant == 'friends') {
        return api('/api/friends/item_list/', {
          'count': '9',
          'pullType': page > 1 ? '2' : '1',
        }, pageUrl: 'https://www.tiktok.com/friends');
      }
      // §807 proven path first on page 1 (embedded
      // state); API is the scroll/fallback route.
      if (page > 1) {
        return api('/api/recommend/item_list/', {
          'count': '16',
          'pullType': '2',
        });
      }
      break;
    case StreamingBrowseMode.popular:
      if (page > 1) {
        return api('/api/explore/item_list/', {
          'count': '8',
          'pullType': '2',
        }, pageUrl: 'https://www.tiktok.com/explore');
      }
      break;
    case StreamingBrowseMode.follows:
      if (variant == 'manageFollows') {
        return api('/api/user/list/', {
          'count': '25',
          'scene': '21',
          if (cursor.isNotEmpty) 'minCursor': cursor,
        }, pageUrl: 'https://www.tiktok.com/following');
      }
      final List<StreamingEntry> entries =
          await api('/api/following/item_list/', {
            'count': '9',
            'cursor': cursor.isEmpty ? '0' : cursor,
            'pullType': page > 1 ? '2' : '1',
          }, pageUrl: 'https://www.tiktok.com/following');
      if (entries.isNotEmpty || page > 1) return entries;
      break;
    case StreamingBrowseMode.favourites:
      // §856: Compartidos/Favoritos/Me gusta tabs,
      // HAR routes repost/collect/favorite item_list.
      final String secUid = await tiktokOwnSecUid(source, dio: dio);
      if (secUid.isEmpty) {
        throw StateError(
          'TikTok Favourites needs your @username in '
          'Edit account to read your profile tabs.',
        );
      }
      final String path = switch (variant) {
        'shared' => '/api/repost/item_list/',
        'liked' => '/api/favorite/item_list/',
        _ => '/api/user/collect/item_list/',
      };
      return api(path, {
        'count': '16',
        'cursor': cursor.isEmpty ? '0' : cursor,
        'secUid': secUid,
      }, pageUrl: 'https://www.tiktok.com/@$user');
    case StreamingBrowseMode.playlists:
      final String secUid = await tiktokOwnSecUid(source, dio: dio);
      if (secUid.isEmpty) return const [];
      return api('/api/user/collection_list/', {
        'count': '30',
        'cursor': cursor.isEmpty ? '0' : cursor,
        'secUid': secUid,
      }, pageUrl: 'https://www.tiktok.com/@$user');
    case StreamingBrowseMode.profile:
      if (user.isEmpty) return const [];
      final String secUid = await tiktokOwnSecUid(source, dio: dio);
      if (secUid.isNotEmpty) {
        final List<StreamingEntry> entries = await api('/api/post/item_list/', {
          'count': '16',
          'cursor': cursor.isEmpty ? '0' : cursor,
          'secUid': secUid,
        }, pageUrl: 'https://www.tiktok.com/@$user');
        if (entries.isNotEmpty || page > 1) return entries;
      }
      break;
    default:
      break;
  }
  // Embedded-state fallback (first page only).
  if (page > 1) return const [];
  final String? url = streamingDefinedSectionUrl(source, mode);
  if (url == null) return const [];
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  final List<StreamingEntry> embedded = parseStreamingDefinedCards(
    html,
    source,
    url,
  );
  if (embedded.isNotEmpty) return embedded;
  // §883 (Okami 2026-12-21 18:14 CST: TikTok Video
  // Home «answered without cards» Signed in): page 1
  // Home/Hot read only the embedded state and the
  // HAR API ran only from page 2, so an empty SPA
  // shell errored even though the API route exists.
  // Empty embedded now falls through to that API.
  return switch (mode) {
    StreamingBrowseMode.newStreams => api('/api/recommend/item_list/', {
      'count': '16',
      'pullType': '1',
    }),
    StreamingBrowseMode.popular => api('/api/explore/item_list/', {
      'count': '8',
      'pullType': '1',
    }, pageUrl: 'https://www.tiktok.com/explore'),
    StreamingBrowseMode.follows => api('/api/following/item_list/', {
      'count': '9',
      'cursor': '0',
      'pullType': '1',
    }, pageUrl: 'https://www.tiktok.com/following'),
    _ => embedded,
  };
}

/// §856: search by tab (HAR search general/video/
/// user/photo full routes).
Future<List<StreamingEntry>> searchTikTok(
  StreamingSource source,
  String query, {
  Dio? dio,
  int page = 1,
}) async {
  final (String prefix, String rest) = () {
    final int i = query.indexOf(':');
    if (i <= 0) return ('', query);
    return (query.substring(0, i).toLowerCase(), query.substring(i + 1).trim());
  }();
  final String path = switch (prefix) {
    'video' => '/api/search/item/full/',
    'user' => '/api/search/user/full/',
    'photo' => '/api/search/photo/full/',
    _ => '/api/search/general/full/',
  };
  final int offset = (page - 1) * 12;
  final Object? data = await tiktokApiGet(
    source,
    path,
    {'keyword': rest, 'count': '12', 'cursor': '$offset', 'offset': '$offset'},
    dio: dio,
    pageUrl:
        'https://www.tiktok.com/search?q=${Uri.encodeQueryComponent(rest)}',
  );
  final List<StreamingEntry> entries = parseTikTokApiCards(data, source);
  if (entries.isNotEmpty || page > 1) return entries;
  final String? url = streamingDefinedSearchUrl(source, query);
  if (url == null) return entries;
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  return parseStreamingDefinedCards(html, source, url);
}

/// §856 (HARs like/favourite): heart = digg
/// (type=1/0) + collect (action=1/2) on the account.
Future<void> tiktokSetLike(
  StreamingSource source,
  StreamingEntry entry, {
  required bool liked,
  Dio? dio,
}) async {
  String id = entry.originId.trim();
  if (!RegExp(r'^\d+$').hasMatch(id)) {
    id = RegExp(r'/video/(\d+)').firstMatch(entry.url)?.group(1) ?? '';
  }
  if (id.isEmpty) {
    throw StateError('TikTok did not name this video id to like.');
  }
  final Object? digg = await tiktokApiPost(source, '/api/commit/item/digg/', {
    'aweme_id': id,
    'type': liked ? '1' : '0',
    'from_page': 'following',
  }, dio: dio);
  if (!_tiktokOk(digg)) {
    throw StateError(
      'TikTok refused the like with your saved session; '
      'it was not faked locally. Reconnect TikTok in '
      'Edit account or try again.',
    );
  }
  final Object? collect = await tiktokApiPost(source, '/api/item/collect/', {
    'itemId': id,
    'action': liked ? '1' : '2',
    'from_page': 'following',
  }, dio: dio);
  if (!_tiktokOk(collect)) {
    throw StateError(
      'TikTok liked the video but refused the favourite '
      'collect; check Favoritos on TikTok.',
    );
  }
}

/// §856/§857: follow write. Video uses the relation
/// route family; Live HAR proves
/// POST webcast/user/relation/update/ with
/// follow_type + to_user_id. The same endpoint is
/// used for both variants (one TikTok account).
Future<void> tiktokSetFollow(
  StreamingSource source,
  StreamingEntry entry, {
  required bool follow,
  Dio? dio,
}) async {
  String userId = entry.creatorId.trim();
  if (!RegExp(r'^\d+$').hasMatch(userId)) userId = '';
  if (userId.isEmpty) {
    throw StateError(
      'TikTok follow needs the creator id; open the '
      'creator from Manage follows and try again.',
    );
  }
  final Object? data = await tiktokApiPost(
    source,
    '/webcast/user/relation/update/',
    {'follow_type': follow ? '1' : '2', 'to_user_id': userId},
    dio: dio,
    pageUrl: 'https://www.tiktok.com/live',
  );
  if (!_tiktokOk(data)) {
    throw StateError(
      'TikTok refused the follow with your saved '
      'session; nothing was faked locally.',
    );
  }
}

/// §857 (HARs tiktok_live_*): Home/Following/
/// Categories lives come from webcast/feed/ with a
/// channel_id per surface (86 Home suggested, 88/1111006
/// Following, 89 Gaming, 1222001 Lifestyle, 1111009
/// opened game category), paginated by max_time in
/// extra. Categories tree is feed/drawer_tabs/
/// (scene=2) sub_tabs with cover/viewer_count.
/// Rows: data[] {type,rid,data:{id,title,user_count,
/// cover.url_list, owner...}}.
List<StreamingEntry> parseTikTokLiveFeed(Object? data, StreamingSource source) {
  final Map<String, StreamingEntry> byUrl = {};
  final Object? rows = data is Map ? data['data'] : null;
  if (rows is! List) return const [];
  for (final Object? row in rows) {
    if (row is! Map) continue;
    Object? inner = row['data'];
    // §973: some channels nest the room one level
    // deeper (data.data) or carry it on the row.
    if (inner is Map && inner['data'] is Map && inner['title'] == null) {
      inner = inner['data'];
    }
    if (inner is! Map) inner = row;
    if (inner is! Map) continue;
    final Map<dynamic, dynamic> room = inner;
    final String title = '${room['title'] ?? ''}'.trim();
    final Object? owner = room['owner'];
    String uniqueId = '';
    String nickname = '';
    String userId = '${room['owner_user_id'] ?? ''}';
    if (owner is Map) {
      uniqueId = _pick(owner, const ['unique_id', 'uniqueId']).trim();
      nickname = _pick(owner, const ['nickname']).trim();
      if (userId.isEmpty) userId = _pick(owner, const ['id', 'id_str']);
    }
    if (title.isEmpty && uniqueId.isEmpty) continue;
    String cover = '';
    final Object? coverRaw = room['cover'];
    if (coverRaw is Map) {
      final Object? urls = coverRaw['url_list'] ?? coverRaw['urlList'];
      if (urls is List && urls.isNotEmpty) cover = '${urls.first}';
    } else if (coverRaw is String) {
      cover = coverRaw;
    }
    if (cover.isEmpty) {
      cover = _pick(room, const ['cover_url', 'coverUrl', 'image_url']);
    }
    final String url = uniqueId.isEmpty
        ? 'https://www.tiktok.com/live'
        : 'https://www.tiktok.com/@$uniqueId/live';
    if (prohibitedSignals(
      host: 'tiktok.com',
      tags: [title],
      description: title,
      rating: source.nsfw ? Rating.e : Rating.s,
    )) {
      continue;
    }
    byUrl.putIfAbsent(
      url,
      () => StreamingEntry(
        title: title.isEmpty ? '@$uniqueId' : title,
        url: url,
        author: nickname.isEmpty ? uniqueId : nickname,
        thumbnailUrl: cover.startsWith('http') ? cover : '',
        nsfw: source.nsfw,
        isLive: true,
        category: '${room['user_count'] ?? ''} watching',
        creatorId: userId,
        originId: '${room['id_str'] ?? room['id'] ?? ''}',
      ),
    );
  }
  return byUrl.values.toList();
}

List<StreamingEntry> parseTikTokLiveDrawerTabs(
  Object? data,
  StreamingSource source,
) {
  final Map<String, StreamingEntry> byTitle = {};
  final Object? rows = data is Map ? data['data'] : null;
  if (rows is! List) return const [];
  for (final Object? row in rows) {
    if (row is! Map) continue;
    final Object? subTabs = row['sub_tabs'];
    if (subTabs is! List) continue;
    for (final Object? tab in subTabs) {
      if (tab is! Map) continue;
      final String name = '${tab['tab_name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      if (prohibitedSignals(
        host: 'tiktok.com',
        tags: [name],
        description: name,
        rating: source.nsfw ? Rating.e : Rating.s,
      )) {
        continue;
      }
      byTitle.putIfAbsent(
        name.toLowerCase(),
        () => StreamingEntry(
          title: name,
          url:
              'https://www.tiktok.com/live/category/'
              '${Uri.encodeComponent(name.toLowerCase().replaceAll(' ', '-'))}',
          author: 'TikTok Live',
          thumbnailUrl: '${tab['cover_url'] ?? ''}',
          nsfw: source.nsfw,
          isFolder: true,
          category: '${tab['viewer_count'] ?? ''} watching',
        ),
      );
    }
  }
  return byTitle.values.toList();
}

final Map<String, String> _tiktokLiveMaxTime = {};

Future<List<StreamingEntry>> browseTikTokLiveSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  int page = 1,
  String variant = '',
  String? urlOverride,
}) async {
  final String key = '${mode.name}|${urlOverride ?? ''}';
  if (page <= 1) _tiktokLiveMaxTime.remove(key);
  if (mode == StreamingBrowseMode.categories && urlOverride == null) {
    final Object? data = await tiktokApiGet(
      source,
      '/webcast/feed/drawer_tabs/',
      {'scene': '2'},
      dio: dio,
      pageUrl: 'https://www.tiktok.com/live/category',
    );
    final List<StreamingEntry> folders = parseTikTokLiveDrawerTabs(
      data,
      source,
    );
    if (folders.isNotEmpty) return folders;
    // Fall through to the page tree scrape (§756).
    final String html = await fetchAdultSiteHtml(
      source,
      'https://www.tiktok.com/live/category',
      dio: dio,
    );
    return parseTikTokLiveCategoryFolders(
      html,
      'https://www.tiktok.com/live/category',
    );
  }
  if (mode == StreamingBrowseMode.events) {
    final Object? data = await tiktokApiGet(
      source,
      '/tiktok/event/recommend/v1',
      {'count': '4'},
      dio: dio,
      pageUrl: 'https://www.tiktok.com/live/event',
    );
    final List<StreamingEntry> events = parseTikTokLiveEvents(data, source);
    if (events.isNotEmpty || page > 1) return events;
  }
  // §970 (Okami 2026-12-24 13:23 CST, TikTok Live
  // Signed in «answered without cards» on PC): the
  // HAR Home/Following surfaces ask more than one
  // channel (86 then 42 Home, 1111006 then 88
  // Following); one signed-out-shaped answer no
  // longer ends the section. Each leg is logged by
  // name, without values.
  final List<String> channelIds = switch (mode) {
    StreamingBrowseMode.follows => const ['1111006', '88'],
    StreamingBrowseMode.categories => const ['1111009'],
    _ => const ['86', '42'],
  };
  List<StreamingEntry> entries = const [];
  for (final String channelId in channelIds) {
    final Object? data = await tiktokApiGet(
      source,
      '/webcast/feed/',
      {
        'channel_id': channelId,
        'max_time': page > 1 ? (_tiktokLiveMaxTime[key] ?? '0') : '0',
        if (mode == StreamingBrowseMode.follows) 'from_page': 'following',
      },
      dio: dio,
      pageUrl: mode == StreamingBrowseMode.follows
          ? 'https://www.tiktok.com/live/following'
          : 'https://www.tiktok.com/live',
    );
    if (data is Map && data['extra'] is Map) {
      _tiktokLiveMaxTime[key] = '${(data['extra'] as Map)['max_time'] ?? ''}';
    }
    entries = parseTikTokLiveFeed(data, source);
    Logger('TikTokLive').info(
      'TikTokLive leg mode={mode} channel={channel} '
      'outcome={outcome} cards={cards}',
      {
        'mode': mode.name,
        'channel': channelId,
        'outcome': entries.isEmpty ? 'empty' : 'ok',
        'cards': entries.length,
      },
    );
    if (entries.isNotEmpty || page > 1) break;
  }
  if (entries.isNotEmpty || page > 1) return entries;
  // Embedded fallback first page.
  final String? url = urlOverride ?? streamingDefinedSectionUrl(source, mode);
  if (url == null) return entries;
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  return parseStreamingDefinedCards(html, source, url);
}

List<StreamingEntry> parseTikTokLiveEvents(
  Object? data,
  StreamingSource source,
) {
  final Object? rows = data is Map ? data['events'] : null;
  if (rows is! List) return const [];
  return [
    for (final Object? row in rows)
      if (row is Map &&
          '${row['title'] ?? row['name'] ?? ''}'.trim().isNotEmpty)
        StreamingEntry(
          title: '${row['title'] ?? row['name']}'.trim(),
          url: 'https://www.tiktok.com/live/event',
          author: 'TikTok Live',
          thumbnailUrl: _pick(row, const [
            'cover_url',
            'cover',
            'image_url',
            'banner_url',
          ]),
          nsfw: source.nsfw,
          category: 'Event',
          originId: '${row['id'] ?? row['event_id'] ?? ''}',
        ),
  ];
}

/// §857 (HAR bilibili_my_follows): Manage follows =
/// x/relation/followings (ps=24, gaia_source=main_web);
/// follow write = x/relation/modify (act=1/2, csrf).
Future<List<StreamingEntry>> browseBilibiliManageFollows(
  StreamingSource source, {
  Dio? dio,
  int page = 1,
}) async {
  final String uid = bilibiliAccountUid(source);
  if (uid.isEmpty) return const [];
  final Object? data = await _bilibiliApiJson(
    source,
    'https://api.bilibili.com/x/relation/followings'
    '?order=desc&order_type=&vmid=$uid&pn=$page&ps=24'
    '&gaia_source=main_web',
    dio: dio,
  );
  final List<StreamingEntry> entries = [];
  void walk(Object? node) {
    if (node is Map) {
      final String mid = '${node['mid'] ?? ''}';
      final String uname = '${node['uname'] ?? ''}'.trim();
      if (RegExp(r'^\d+$').hasMatch(mid) && uname.isNotEmpty) {
        entries.add(
          StreamingEntry(
            title: uname,
            url: 'https://space.bilibili.com/$mid',
            author: '${node['sign'] ?? 'Bilibili'}',
            thumbnailUrl: '${node['face'] ?? ''}',
            isFolder: true,
            category: 'Creator',
            creatorId: mid,
            originId: mid,
          ),
        );
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(data);
  return entries;
}

Future<void> bilibiliSetFollow(
  StreamingSource source,
  StreamingEntry entry, {
  required bool follow,
  Dio? dio,
}) async {
  final String csrf =
      RegExp(r'bili_jct=([^;]+)').firstMatch(source.secret)?.group(1) ?? '';
  String mid = entry.creatorId.trim();
  if (!RegExp(r'^\d+$').hasMatch(mid)) {
    mid =
        RegExp(r'space\.bilibili\.com/(\d+)').firstMatch(entry.url)?.group(1) ??
        '';
  }
  if (csrf.isEmpty || mid.isEmpty) {
    throw StateError(
      'Bilibili follow needs the website session and '
      'the creator id; reconnect in Edit account.',
    );
  }
  final Response<Object?> response = await (dio ?? streamingDio())
      .post<Object?>(
        'https://api.bilibili.com/x/relation/modify',
        data: {
          'fid': mid,
          'act': follow ? '1' : '2',
          're_src': '11',
          'csrf': csrf,
        },
        options: Options(
          validateStatus: (_) => true,
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            ...adultSiteHeaders(source, referer: entry.url),
            'Accept': 'application/json',
          },
        ),
      );
  final Object? body = _jsonBody(response.data);
  final int code = body is Map ? (body['code'] as num?)?.toInt() ?? -1 : -1;
  if (code != 0) {
    throw StateError(
      'Bilibili refused the follow (code $code); '
      'nothing was faked locally.',
    );
  }
}

/// §855 (HARs youtube_* de Okami, Drive 2026-12-21):
/// the modern cards are lockupViewModel (contentId +
/// contentType VIDEO/PLAYLIST, title in
/// metadata.lockupMetadataViewModel.title.content,
/// author in metadataRows, cover in
/// contentImage.thumbnailViewModel /
/// collectionThumbnailViewModel), shortsLockupViewModel
/// (videoId in onTap reelWatchEndpoint / entityId),
/// channelRenderer (FEchannels Manage follows) and
/// playlistVideoRenderer (Watch Later VLWL). The §809
/// parser only knew videoId+title renderers, so
/// Following/Likes/Playlists answered ~zero cards.
/// One shared parser for embedded ytInitialData and
/// Innertube browse responses; ads never become cards.
List<StreamingEntry> parseYouTubeInnertubeCards(
  Object? data,
  StreamingSource source, {
  int limit = 120,
}) {
  String textOf(Object? node) {
    if (node is Map) {
      final String content = '${node['content'] ?? ''}'.trim();
      if (content.isNotEmpty) return content;
      final String simple = '${node['simpleText'] ?? ''}'.trim();
      if (simple.isNotEmpty) return simple;
      final Object? runs = node['runs'];
      if (runs is List) {
        return runs
            .map((r) => r is Map ? '${r['text'] ?? ''}' : '')
            .join()
            .trim();
      }
    }
    return '';
  }

  String thumbOf(Object? node) {
    if (node is Map) {
      final Object? sources = node['sources'];
      if (sources is List && sources.isNotEmpty && sources.last is Map) {
        final String url = '${(sources.last as Map)['url'] ?? ''}';
        if (url.startsWith('http')) return url;
        if (url.startsWith('//')) return 'https:$url';
      }
      final Object? thumbs = node['thumbnails'];
      if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
        String url = '${(thumbs.last as Map)['url'] ?? ''}';
        if (url.startsWith('//')) url = 'https:$url';
        if (url.startsWith('http')) return url;
      }
      for (final Object? value in node.values) {
        final String found = thumbOf(value);
        if (found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final Object? value in node) {
        final String found = thumbOf(value);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  final Map<String, StreamingEntry> byUrl = {};
  void add(StreamingEntry entry) {
    if (byUrl.length >= limit) return;
    if (prohibitedSignals(
      host: 'youtube.com',
      tags: [entry.title],
      description: entry.title,
      rating: source.nsfw ? Rating.e : Rating.s,
    )) {
      return;
    }
    byUrl.putIfAbsent(entry.url, () => entry);
  }

  void considerLockup(Map<dynamic, dynamic> node) {
    final String contentId = '${node['contentId'] ?? ''}'.trim();
    final String type = '${node['contentType'] ?? ''}';
    final Object? metadata = node['metadata'];
    final Object? lockupMeta = metadata is Map
        ? metadata['lockupMetadataViewModel']
        : null;
    final String title = lockupMeta is Map ? textOf(lockupMeta['title']) : '';
    if (contentId.isEmpty || title.isEmpty) return;
    String author = '';
    final Object? rows = lockupMeta is Map ? lockupMeta['metadata'] : null;
    final Object? metaRows = rows is Map
        ? (rows['contentMetadataViewModel'] is Map
              ? (rows['contentMetadataViewModel'] as Map)['metadataRows']
              : null)
        : null;
    if (metaRows is List && metaRows.isNotEmpty && metaRows.first is Map) {
      final Object? parts = (metaRows.first as Map)['metadataParts'];
      if (parts is List && parts.isNotEmpty && parts.first is Map) {
        author = textOf((parts.first as Map)['text']);
      }
    }
    if (author.isEmpty && lockupMeta is Map) {
      final String label =
          '${(lockupMeta['image'] is Map ? (lockupMeta['image'] as Map)['decoratedAvatarViewModel'] : null)}';
      final RegExpMatch? m = RegExp(
        r'(?:Ir al canal|Go to channel)\s+([^,]+)',
      ).firstMatch(label);
      if (m != null) author = m.group(1)!.trim();
    }
    final String thumb = thumbOf(node['contentImage']);
    final bool live = '${node['metadata']}'.contains('liveBadgeText');
    if (type.contains('PLAYLIST') || contentId.startsWith('PL')) {
      add(
        StreamingEntry(
          title: title,
          url: 'https://www.youtube.com/playlist?list=$contentId',
          author: author.isEmpty ? 'YouTube' : author,
          thumbnailUrl: thumb,
          nsfw: source.nsfw,
          isFolder: true,
          category: 'Playlist',
          originId: contentId,
        ),
      );
    } else if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(contentId)) {
      add(
        StreamingEntry(
          title: title,
          url: 'https://www.youtube.com/watch?v=$contentId',
          author: author.isEmpty ? 'YouTube' : author,
          thumbnailUrl: thumb.isEmpty
              ? 'https://i.ytimg.com/vi/$contentId/hqdefault.jpg'
              : thumb,
          nsfw: source.nsfw,
          isLive: live,
          originId: contentId,
        ),
      );
    }
  }

  void considerShorts(Map<dynamic, dynamic> node) {
    String videoId = '';
    final Object? onTap = node['onTap'];
    final String flat = '$onTap';
    final RegExpMatch? m = RegExp(
      r'/shorts/([A-Za-z0-9_-]{11})',
    ).firstMatch(flat);
    if (m != null) videoId = m.group(1)!;
    if (videoId.isEmpty) {
      final String entity = '${node['entityId'] ?? ''}';
      final RegExpMatch? e = RegExp(r'([A-Za-z0-9_-]{11})$').firstMatch(entity);
      if (e != null) videoId = e.group(1)!;
    }
    if (videoId.isEmpty) return;
    String title = '';
    final Object? overlay = node['overlayMetadata'];
    if (overlay is Map) {
      title = textOf(
        (overlay['primaryText'] is Map)
            ? (overlay['primaryText'] as Map)
            : null,
      );
      if (title.isEmpty) title = '${overlay['primaryText'] ?? ''}'.trim();
    }
    if (title.isEmpty) {
      title = '${node['accessibilityText'] ?? ''}'.split(',').first.trim();
    }
    if (title.isEmpty) title = 'Short';
    final String thumb = thumbOf(node['thumbnailViewModel']);
    add(
      StreamingEntry(
        title: title,
        url: 'https://www.youtube.com/shorts/$videoId',
        author: 'YouTube',
        thumbnailUrl: thumb.isEmpty
            ? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg'
            : thumb,
        nsfw: source.nsfw,
        category: 'Shorts',
        originId: videoId,
      ),
    );
  }

  void considerChannel(Map<dynamic, dynamic> node) {
    final String channelId = '${node['channelId'] ?? ''}'.trim();
    final String title = textOf(node['title']);
    if (!channelId.startsWith('UC') || title.isEmpty) return;
    String handle = '';
    final Object? nav = node['navigationEndpoint'];
    if (nav is Map && nav['browseEndpoint'] is Map) {
      handle = '${(nav['browseEndpoint'] as Map)['canonicalBaseUrl'] ?? ''}';
    }
    add(
      StreamingEntry(
        title: title,
        url: handle.startsWith('/@')
            ? 'https://www.youtube.com$handle'
            : 'https://www.youtube.com/channel/$channelId',
        author: handle.isEmpty ? 'YouTube' : handle,
        thumbnailUrl: thumbOf(node['thumbnail']),
        nsfw: source.nsfw,
        isFolder: true,
        category: 'Channel',
        creatorId: channelId,
        originId: channelId,
      ),
    );
  }

  void considerVideo(Map<dynamic, dynamic> node) {
    final String videoId = '${node['videoId'] ?? ''}'.trim();
    final String title = textOf(node['title']);
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId) || title.isEmpty) {
      return;
    }
    String author = textOf(node['ownerText']);
    if (author.isEmpty) author = textOf(node['longBylineText']);
    if (author.isEmpty) author = textOf(node['shortBylineText']);
    String thumb = thumbOf(node['thumbnail']);
    if (thumb.isEmpty) {
      thumb = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    }
    add(
      StreamingEntry(
        title: title,
        url: 'https://www.youtube.com/watch?v=$videoId',
        author: author.isEmpty ? 'YouTube' : author,
        thumbnailUrl: thumb,
        nsfw: source.nsfw,
        isLive:
            '${node['badges']}'.contains('LIVE') ||
            node.containsKey('liveBroadcastDetails'),
        originId: videoId,
      ),
    );
  }

  void walk(Object? node, String parentKey, int depth) {
    if (depth > 18 || byUrl.length >= limit) return;
    if (node is Map) {
      final String key = parentKey.toLowerCase();
      final bool ad = key.contains('promoted') || key.contains('adslot');
      if (!ad) {
        if (parentKey == 'lockupViewModel') considerLockup(node);
        if (parentKey == 'shortsLockupViewModel') considerShorts(node);
        if (parentKey == 'channelRenderer') considerChannel(node);
        if (node.containsKey('videoId') && node.containsKey('title')) {
          considerVideo(node);
        }
      }
      for (final MapEntry<dynamic, dynamic> e in node.entries) {
        walk(e.value, '${e.key}', depth + 1);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value, parentKey, depth + 1);
      }
    }
  }

  walk(data, '', 0);
  return byUrl.values.toList();
}

/// §855: Innertube continuation token of a browse
/// response / embedded state (scroll pagination).
String youTubeContinuationOf(Object? data) {
  String found = '';
  void walk(Object? node, int depth) {
    if (found.isNotEmpty || depth > 18) return;
    if (node is Map) {
      final Object? cont = node['continuationItemRenderer'];
      if (cont is Map) {
        final Object? endpoint = cont['continuationEndpoint'];
        final Object? command = endpoint is Map
            ? endpoint['continuationCommand']
            : null;
        if (command is Map) found = '${command['token'] ?? ''}';
        if (found.isNotEmpty) return;
      }
      for (final Object? value in node.values) {
        walk(value, depth + 1);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value, depth + 1);
      }
    }
  }

  walk(data, 0);
  return found;
}

/// §855: browseId per defined section, from the HARs
/// (FEsubscriptions, VLLL, VLWL,
/// FEplaylist_aggregation, FEhistory, FElibrary+you,
/// FEchannels Manage follows). Home has no browseId
/// in its HAR (document + continuation), so Home
/// reads the www document and paginates by its
/// continuation.
({String browseId, String params})? youTubeBrowseTarget(
  StreamingBrowseMode mode, {
  String variant = '',
}) {
  if (variant == 'manageFollows') {
    return (browseId: 'FEchannels', params: '');
  }
  return switch (mode) {
    StreamingBrowseMode.follows => (browseId: 'FEsubscriptions', params: ''),
    StreamingBrowseMode.favourites => (browseId: 'VLLL', params: ''),
    StreamingBrowseMode.watchLater => (browseId: 'VLWL', params: ''),
    StreamingBrowseMode.playlists => (
      browseId: 'FEplaylist_aggregation',
      params: '',
    ),
    StreamingBrowseMode.history => (browseId: 'FEhistory', params: ''),
    StreamingBrowseMode.profile => (browseId: 'FElibrary', params: 'KgN5b3U='),
    _ => null,
  };
}

Map<String, Object?> _youTubeInnertubeBody(Map<String, Object?> extra) => {
  'context': {
    'client': {
      'clientName': 'WEB',
      // HAR clientVersion 2026-12-20; the shape is
      // what the site checks, not the exact build.
      'clientVersion': '2.20261217.11.00',
      'hl': 'es-419',
      'gl': 'MX',
      'platform': 'DESKTOP',
    },
  },
  ...extra,
};

Object? _youTubeJsonBody(Object? data) {
  if (data is String) {
    String text = data.trim();
    // Innertube anti-XSSI prefix.
    if (text.startsWith(")]}'")) {
      text = text.substring(text.indexOf('{'));
    }
    return _jsonBody(text);
  }
  return data;
}

/// §889 (Okami 2026-12-21 18:55 CST, §888: YouTube
/// Home Signed in still «answered without cards»):
/// Innertube does not authenticate on cookies alone.
/// Verified live guest: browse FEwhat_to_watch with
/// the app's exact shape answers 200 loggedOut with
/// only the «Busca algo para comenzar» feedNudge —
/// zero cards — and the www document under the
/// mobile agent is the same nudge shell. The site
/// signs its own requests SAPISIDHASH (the HARs'
/// x-goog-authuser / bootstrap-logged-in shape):
/// Authorization carries sha1 of
/// "<ts> <SAPISID> <origin>" per SAPISID cookie
/// variant. Without it the saved session was never
/// presented, so Home (and every Innertube section,
/// like and follow) read as logged out. The cookie
/// value only feeds the hash; nothing is logged.
Map<String, String> youTubeAuthHeaders(
  String cookieHeader, {
  int? timestampSeconds,
}) {
  String cookie(String name) {
    for (final String part in cookieHeader.split(';')) {
      final int eq = part.indexOf('=');
      if (eq > 0 && part.substring(0, eq).trim() == name) {
        return part.substring(eq + 1).trim();
      }
    }
    return '';
  }

  const String origin = 'https://www.youtube.com';
  final int ts =
      timestampSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final List<String> hashes = [];
  for (final (String scheme, String name) in const [
    ('SAPISIDHASH', 'SAPISID'),
    ('SAPISID1PHASH', '__Secure-1PAPISID'),
    ('SAPISID3PHASH', '__Secure-3PAPISID'),
  ]) {
    final String value = cookie(name);
    if (value.isEmpty) continue;
    hashes.add('$scheme ${ts}_${sha1Hex(utf8.encode('$ts $value $origin'))}');
  }
  if (hashes.isEmpty) return const {};
  return {
    'Authorization': hashes.join(' '),
    'X-Origin': origin,
    'X-Goog-AuthUser': '0',
  };
}

/// §889: an Innertube answer that proves the request
/// was read logged out (or refused) must not
/// short-circuit the signed Dio route.
bool youTubeInnertubeLoggedOut(Object? data) {
  if (data is! Map) return true;
  if (data.containsKey('error')) return true;
  final Object? context = data['responseContext'];
  final Object? main = context is Map
      ? context['mainAppWebResponseContext']
      : null;
  return main is Map && main['loggedOut'] == true;
}

/// §855: one Innertube POST — inside the hidden
/// WebView first (live session, site origin, the
/// §312 poster), Dio with the saved session as the
/// fallback. §889: the poster fetch carries cookies
/// but cannot sign SAPISIDHASH (HttpOnly), so a
/// loggedOut/error answer falls through to the
/// signed Dio route instead of returning cardless.
/// §890 (Okami 2026-12-21 19:23 CST, §889: Home
/// «Se queda cargando»): that fall-through still
/// paid the poster first on EVERY call — a full
/// hidden navigation to the heavy youtube.com SPA
/// (up to its 20 s timeout) whose unsigned answer
/// §889 then discarded — and Home paid it twice
/// plus the document fallback, so the hexagon spun
/// for minutes instead of landing in cards or the
/// honest error. When the saved session can sign,
/// the signed Dio route goes FIRST and the poster
/// is only the fallback if Dio throws or answers
/// loggedOut/error; without a signature the poster
/// keeps its §855 first place (live WebView session
/// is the only chance then). Every leg is bounded:
/// Dio overall [timeout], poster 25 s.
/// §891 (log de Okami 2026-12-21 19:28 CST): that
/// log carried no YouTube line at all — only
/// Pawchive availability 404s — because this route
/// logged nothing, so a hanging/empty Home left no
/// evidence to diagnose from. Each leg now logs
/// path, signed-or-not, outcome and duration (and
/// the Dio status), never cookie/header values, so
/// the next exported log names the failing leg.
Future<Object?> youTubeInnertubePost(
  StreamingSource source,
  String path,
  Map<String, Object?> extra, {
  Dio? dio,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final String url =
      'https://www.youtube.com/youtubei/v1/$path'
      '?prettyPrint=false';
  final Map<String, Object?> body = _youTubeInnertubeBody(extra);
  final Map<String, String> auth = youTubeAuthHeaders(source.secret);
  final WebsiteJsonPoster? poster = websiteJsonPoster;
  final Logger logger = Logger('YouTubeInnertube');
  final Stopwatch watch = Stopwatch()..start();
  // §892: the HARs' own XHR shape (youtube_home.har
  // browse): no Authorization header at all — the
  // site authenticates on cookies plus
  // x-goog-authuser, x-origin and
  // x-youtube-bootstrap-logged-in, under a desktop
  // agent matching the WEB/DESKTOP client context.
  // §889–§891 sent a mobile agent, no bootstrap
  // header, and the poster sent none of them; both
  // legs answered loggedOut on device (log
  // 2026-12-21 19:43 CST, signed=true). Both legs
  // now carry the HAR shape; SAPISIDHASH stays.
  const String youTubeDesktopUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Safari/537.36';
  final Map<String, String> siteHeaders = {
    'X-Goog-AuthUser': '0',
    'X-Origin': 'https://www.youtube.com',
    if (auth.isNotEmpty) 'X-YouTube-Bootstrap-Logged-In': 'true',
    'X-YouTube-Client-Name': '1',
    'X-YouTube-Client-Version': '2.20261217.11.00',
  };
  // §892: cookie NAMES present in the saved secret
  // (never values), so the next log proves whether
  // the session family survived capture (§892
  // origin merge) instead of guessing.
  bool hasCookie(String name) =>
      RegExp('(^|;\\s*)${RegExp.escape(name)}=').hasMatch(source.secret);

  void leg(String name, String outcome, [int? status]) {
    logger.info('Innertube {path} {leg} {outcome}', {
      'path': path,
      'leg': name,
      'outcome': outcome,
      'signed': auth.isNotEmpty,
      'status': status,
      'duration_ms': watch.elapsedMilliseconds,
      'has_login_info': hasCookie('LOGIN_INFO'),
      'has_sid': hasCookie('SID'),
      'has_secure_3psid': hasCookie('__Secure-3PSID'),
      'has_sapisid': hasCookie('SAPISID'),
    });
  }

  String outcomeOf(Object? data) => data == null
      ? 'empty'
      : youTubeInnertubeLoggedOut(data)
      ? 'loggedOut'
      : 'ok';

  Future<Object?> viaPoster() async {
    try {
      final String text = await poster!(
        pageUrl: 'https://www.youtube.com/',
        url: url,
        body: jsonEncode(body),
        csrfTokenFromPage: false,
        // §892: HAR XHR shape inside the WebView too.
        headers: siteHeaders,
      ).timeout(const Duration(seconds: 60));
      final Object? decoded = _youTubeJsonBody(text);
      leg('poster', outcomeOf(decoded));
      return decoded;
    } on Object {
      leg('poster', 'error');
      rethrow;
    }
  }

  Future<Object?> viaDio() async {
    try {
      final Response<String> response = await (dio ?? streamingDio())
          .post<String>(
            url,
            data: body,
            options: Options(
              validateStatus: (_) => true,
              // §855: plain, Dio's JSON transformer chokes
              // on the )]}' anti-XSSI prefix.
              responseType: ResponseType.plain,
              contentType: Headers.jsonContentType,
              headers: {
                // §892: desktop agent matching the
                // WEB/DESKTOP context + HAR site headers.
                'User-Agent': youTubeDesktopUserAgent,
                'Accept': 'application/json',
                'Accept-Language': 'es-419,es;q=0.9',
                'Origin': 'https://www.youtube.com',
                'Referer': 'https://www.youtube.com/',
                ...siteHeaders,
                if (source.secret.contains('=')) 'Cookie': source.secret.trim(),
                // §889: sign the saved session (see
                // youTubeAuthHeaders); cookies alone read
                // loggedOut and Home answered cardless.
                ...auth,
              },
            ),
          )
          .timeout(timeout);
      final Object? decoded = _youTubeJsonBody(response.data);
      leg('dio', outcomeOf(decoded), response.statusCode);
      return decoded;
    } on Object {
      leg('dio', 'error');
      rethrow;
    }
  }

  bool usable(Object? data) => data != null && !youTubeInnertubeLoggedOut(data);

  if (auth.isEmpty) {
    // §855 order: no signature to present, so the
    // live WebView session tries first.
    if (poster != null) {
      try {
        final Object? decoded = await viaPoster();
        if (decoded != null) return decoded;
      } on Object {
        // Dio fallback below.
      }
    }
    return viaDio();
  }
  Object? signed;
  Object? signedError;
  StackTrace? signedStack;
  try {
    signed = await viaDio();
    if (usable(signed)) return signed;
  } on Object catch (error, stack) {
    signedError = error;
    signedStack = stack;
  }
  if (poster != null) {
    try {
      final Object? decoded = await viaPoster();
      if (usable(decoded)) return decoded;
    } on Object {
      // Keep the signed answer/error below.
    }
  }
  if (signedError != null) {
    Error.throwWithStackTrace(signedError, signedStack ?? StackTrace.current);
  }
  return signed;
}

/// §855: scroll continuations earned by the last
/// first-page load, keyed by section/variant.
final Map<String, String> _youTubeContinuations = {};

Future<List<StreamingEntry>> browseYouTubeSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  int page = 1,
  String variant = '',
}) async {
  final String key = '${mode.name}|$variant';
  if (page > 1) {
    final String token = _youTubeContinuations[key] ?? '';
    if (token.isEmpty) return const [];
    final Object? data = await youTubeInnertubePost(source, 'browse', {
      'continuation': token,
    }, dio: dio);
    _youTubeContinuations[key] = youTubeContinuationOf(data);
    return parseYouTubeInnertubeCards(data, source);
  }
  _youTubeContinuations.remove(key);
  final ({String browseId, String params})? target = youTubeBrowseTarget(
    mode,
    variant: variant,
  );
  if (target == null) {
    // §884/§889 Home: FEwhat_to_watch Innertube first,
    // signed with the saved session (§889 — unsigned
    // it answers the loggedOut feedNudge, zero cards,
    // verified live guest, and §888 still failed on
    // device). The www document under the mobile
    // agent is that same nudge shell, so it is only
    // the fallback now, never the first read.
    try {
      final Object? data = await youTubeInnertubePost(source, 'browse', {
        'browseId': 'FEwhat_to_watch',
      }, dio: dio);
      final List<StreamingEntry> entries = parseYouTubeInnertubeCards(
        data,
        source,
      );
      if (entries.isNotEmpty) {
        _youTubeContinuations[key] = youTubeContinuationOf(data);
        return entries;
      }
    } on Object {
      // Document fallback below.
    }
    // §890: the document leg is bounded too (its
    // WebView fallback alone can burn 2×25 s), and
    // the old final leg re-asked the exact
    // FEwhat_to_watch request that just answered
    // empty — Home paid the whole chain twice and
    // «se queda cargando» (§889 report). One signed
    // ask, one bounded document, then the honest
    // empty the caller turns into its error screen.
    final String html = await fetchAdultSiteHtml(
      source,
      'https://www.youtube.com/',
      dio: dio,
    ).timeout(const Duration(seconds: 30));
    final Object? state = youTubeEmbeddedData(html);
    _youTubeContinuations[key] = youTubeContinuationOf(state);
    final List<StreamingEntry> entries = parseYouTubeInnertubeCards(
      state,
      source,
    );
    if (entries.isNotEmpty) return entries;
    return parseYouTubeEmbeddedCards(html, source);
  }
  final Object? data = await youTubeInnertubePost(source, 'browse', {
    'browseId': target.browseId,
    if (target.params.isNotEmpty) 'params': target.params,
  }, dio: dio);
  _youTubeContinuations[key] = youTubeContinuationOf(data);
  return parseYouTubeInnertubeCards(data, source);
}

/// §855 (HAR youtube_like): like/removelike write to
/// the account. The HAR params are per-video opaque
/// button params; without them the endpoint is tried
/// as-is and a refusal is an honest error, never a
/// local-only heart.
Future<void> youTubeSetLike(
  StreamingSource source,
  StreamingEntry entry, {
  required bool liked,
  Dio? dio,
}) async {
  String videoId = entry.originId.trim();
  if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
    videoId =
        RegExp(
          r'(?:v=|/shorts/|/embed/)([A-Za-z0-9_-]{11})',
        ).firstMatch(entry.url)?.group(1) ??
        '';
  }
  if (videoId.isEmpty) {
    throw StateError('YouTube did not name this video id to like.');
  }
  final Object? data = await youTubeInnertubePost(
    source,
    liked ? 'like/like' : 'like/removelike',
    {
      'target': {'videoId': videoId},
    },
    dio: dio,
  );
  if (data == null || (data is Map && data.containsKey('error'))) {
    throw StateError(
      'YouTube refused the like with your saved session; '
      'it was not faked locally. Reconnect YouTube in '
      'Edit account or try again.',
    );
  }
}

/// §855 (HAR youtube_follow_channel):
/// subscription/subscribe|unsubscribe by channelIds.
Future<void> youTubeSetFollow(
  StreamingSource source,
  StreamingEntry entry, {
  required bool follow,
  Dio? dio,
}) async {
  String channelId = entry.creatorId.trim();
  if (!channelId.startsWith('UC')) {
    channelId =
        RegExp(
          r'/channel/(UC[A-Za-z0-9_-]+)',
        ).firstMatch(entry.url)?.group(1) ??
        '';
  }
  if (channelId.isEmpty) {
    throw StateError(
      'YouTube follow needs the channel id; open the '
      'channel from Manage follows and try again.',
    );
  }
  final Object? data = await youTubeInnertubePost(
    source,
    follow ? 'subscription/subscribe' : 'subscription/unsubscribe',
    {
      'channelIds': [channelId],
    },
    dio: dio,
  );
  if (data == null || (data is Map && data.containsKey('error'))) {
    throw StateError(
      'YouTube refused the follow with your saved '
      'session; nothing was faked locally.',
    );
  }
}

/// §809 (Okami 2026-12-20 14:08 CST: YouTube Home
/// Signed in «without cards»): m.youtube.com is an
/// SPA shell — verified live, zero /watch hrefs in
/// the HTML; the videos ride the embedded
/// ytInitialData (hex-escaped JSON string on mobile,
/// plain object on desktop), like TikTok §807.
/// Walk its renderers: videoId + title runs, author
/// from the byline, thumbnail from the renderer or
/// the canonical i.ytimg cover. Ads never become
/// cards; the hard block applies.
/// §855: the ytInitialData object of a YouTube page
/// (hex-escaped on mobile, plain on desktop), shared
/// by the card parser and Home continuation.
Object? youTubeEmbeddedData(String html) {
  Object? data;
  final int marker = html.indexOf('ytInitialData');
  if (marker >= 0) {
    final int eq = html.indexOf('=', marker);
    if (eq > marker) {
      int i = eq + 1;
      while (i < html.length && ' \t\n\r'.contains(html[i])) {
        i++;
      }
      if (i < html.length && html[i] == "'") {
        // Hex-escaped JSON string: decode \xNN to
        // bytes, everything else as UTF-8, so titles
        // keep their accents.
        final List<int> bytes = [];
        i++;
        while (i < html.length && html[i] != "'") {
          if (html[i] == '\\' && i + 1 < html.length) {
            if (html[i + 1] == 'x' && i + 3 < html.length) {
              final int? byte = int.tryParse(
                html.substring(i + 2, i + 4),
                radix: 16,
              );
              if (byte != null) {
                bytes.add(byte);
                i += 4;
                continue;
              }
            }
            bytes.addAll(utf8.encode(html[i + 1]));
            i += 2;
            continue;
          }
          bytes.addAll(utf8.encode(html[i]));
          i++;
        }
        data = _jsonBody(utf8.decode(bytes, allowMalformed: true));
      } else if (i < html.length && html[i] == '{') {
        int depth = 0;
        bool inString = false;
        int j = i;
        for (; j < html.length; j++) {
          final String c = html[j];
          if (inString) {
            if (c == '\\') {
              j++;
            } else if (c == '"') {
              inString = false;
            }
          } else if (c == '"') {
            inString = true;
          } else if (c == '{') {
            depth++;
          } else if (c == '}' && --depth == 0) {
            j++;
            break;
          }
        }
        data = _jsonBody(html.substring(i, j));
      }
    }
  }
  return data;
}

List<StreamingEntry> parseYouTubeEmbeddedCards(
  String html,
  StreamingSource source,
) => parseYouTubeInnertubeCards(youTubeEmbeddedData(html), source);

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
    // §756: TikTok Live Home showed worker .js assets
    // as lives — only real @user, @user/video/<id>,
    // @user/live and the live category tree match now.
    StreamingSourceKind.tiktok => RegExp(
      r'href="((?:https?://(?:www\.)?tiktok\.com)?/(?:@[A-Za-z0-9_.-]+(?:/video/\d+|/live)?|live/(?:category|gaming|lifestyle|event)(?:/[^"#]+)?)(?:\?[^"#]*)?)"',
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
  // §742: only this source's own hosts; a scraped SPA
  // page links its assets (assets.twitch.tv favicon/js/
  // css) and those are never posts.
  final Set<String> ownHosts = switch (source.kind) {
    StreamingSourceKind.youtube => {'youtube.com', 'youtu.be'},
    StreamingSourceKind.tiktok => {'tiktok.com'},
    StreamingSourceKind.bilibili => {'bilibili.com'},
    StreamingSourceKind.twitch => {'twitch.tv'},
    StreamingSourceKind.kick => {'kick.com'},
    StreamingSourceKind.picarto => {'picarto.tv'},
    StreamingSourceKind.hentaiHaven => {'hentaihaven.xxx'},
    _ => {base.host},
  };
  bool ownHost(String host) =>
      ownHosts.any((own) => host == own || host.endsWith('.$own'));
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
    if (!ownHost(uri.host) || streamingUrlIsSiteAsset(uri)) continue;
    final List<String> segments = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) continue;
    if (segments.length == 1 && skipSegments.contains(segments.first)) {
      continue;
    }
    // §756: navigation links (…/following, …/category)
    // are never cards, whatever their depth.
    if (skipSegments.contains(segments.last) &&
        !segments.first.startsWith('@')) {
      continue;
    }
    final String url = uri.toString();
    if (byUrl.containsKey(url)) continue;
    // §756: title/alt from this anchor onward — the
    // old ±500 window borrowed the previous card's
    // title (repeated «following»/«category» cards).
    final int start = match.start;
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
    // §756: a card titled like a site asset file
    // (veworker….js) is an asset, whatever its URL.
    if (RegExp(
      r'\.(js|css|xml|json|ico|svg|png|jpe?g|gif|webp|woff2?|map)$',
      caseSensitive: false,
    ).hasMatch(title)) {
      continue;
    }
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
  // §807: TikTok sections are SPA shells; the real
  // cards are the embedded-state videos, hrefs only
  // add what the state did not carry.
  // §809: YouTube sections are SPA shells too; the
  // embedded ytInitialData videos come first.
  if (source.kind == StreamingSourceKind.youtube) {
    final Map<String, StreamingEntry> merged = {
      for (final StreamingEntry e in parseYouTubeEmbeddedCards(html, source))
        e.url: e,
    };
    for (final StreamingEntry e in byUrl.values) {
      merged.putIfAbsent(e.url, () => e);
    }
    return merged.values.take(60).toList();
  }
  if (source.kind == StreamingSourceKind.tiktok) {
    final Map<String, StreamingEntry> merged = {
      for (final StreamingEntry e in parseTikTokEmbeddedCards(html, source))
        e.url: e,
    };
    for (final StreamingEntry e in byUrl.values) {
      merged.putIfAbsent(e.url, () => e);
    }
    return merged.values.take(60).toList();
  }
  return byUrl.values.toList();
}

/// §859 Anikoto Watch2gether rooms (HARs Drive
/// 2026-12-21: anikototv-watch2gether{,-my-rooms,
/// -join-episode,-start-room}): the listing is server
/// HTML — `.w2g-item.<status>` cards linking
/// `/watch2gether/<id>` with poster, anime name,
/// EP/sub-dub/duration meta, Live now/Ended time and
/// the host row; pagination is `?page=<n>`, status
/// tabs `?status=live|scheduled|waiting|ended`, and
/// My Rooms is `/watch2gether/my-rooms`. A room page
/// runs the site's own socket.io sync + embed, so it
/// opens embedded whole (chat/host panel included),
/// never isolated to just the player.
List<StreamingEntry> parseAnikotoWatchRooms(
  String html,
  StreamingSource source,
) {
  String clean(String value) => anikotoDecodeEntities(
    value.replaceAll(RegExp(r'<[^>]+>'), ' '),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch card in RegExp(
    r'<div class="w2g-item\s+(\w+)"[^>]*>(.*?)</a>\s*</div>',
    dotAll: true,
  ).allMatches(html)) {
    final String status = (card.group(1) ?? '').trim();
    final String body = card.group(2) ?? '';
    final String id =
        RegExp(r'href="/watch2gether/(\d+)"').firstMatch(body)?.group(1) ?? '';
    if (id.isEmpty) continue;
    final String url = 'https://anikoto.cz/watch2gether/$id';
    if (byUrl.containsKey(url)) continue;
    final String title = clean(
      RegExp(r'<div class="name">([^<]+)</div>').firstMatch(body)?.group(1) ??
          '',
    );
    final String meta = clean(
      RegExp(
            r'<div class="meta">(.*?)</div>',
            dotAll: true,
          ).firstMatch(body)?.group(1) ??
          '',
    );
    final String time = clean(
      RegExp(
            r'<div class="time">\s*<span>([^<]+)</span>',
          ).firstMatch(body)?.group(1) ??
          '',
    );
    final List<String> names = [
      for (final RegExpMatch m in RegExp(
        r'<div class="name">([^<]+)</div>',
      ).allMatches(body))
        clean(m.group(1) ?? ''),
    ];
    final String host = names.length > 1 ? names[1] : '';
    final String poster =
        RegExp(r'<img src="(https?://[^"]+)"').firstMatch(body)?.group(1) ?? '';
    final String avatar =
        RegExp(
          r'<div class="avatar">\s*<img src="(https?://[^"]+)"',
        ).firstMatch(body)?.group(1) ??
        '';
    byUrl[url] = StreamingEntry(
      title: title.isEmpty ? 'Watch2gether room' : title,
      url: url,
      author: host,
      avatarUrl: avatar,
      thumbnailUrl: poster,
      isLive: status == 'live',
      category: [
        if (meta.isNotEmpty) meta,
        if (time.isNotEmpty) time else status,
      ].join(' · '),
      nsfw: source.nsfw,
    );
  }
  return byUrl.values.toList();
}

Future<List<StreamingEntry>> fetchAnikotoWatchRooms(
  StreamingSource source, {
  Dio? dio,
  String variant = '',
  int page = 1,
}) async {
  final bool mine = variant == 'myRooms';
  if (mine && !anikotoHasWebSession(source)) {
    throw StateError(
      'Anikoto My Rooms needs sign-in. Sign in on '
      'Anikoto inside FluffyHoofs first; Browse stays '
      'available as guest.',
    );
  }
  final String base = mine
      ? 'https://anikoto.cz/watch2gether/my-rooms'
      : 'https://anikoto.cz/watch2gether';
  final String url = page > 1 ? '$base?page=$page' : base;
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  final List<StreamingEntry> rooms = parseAnikotoWatchRooms(html, source);
  if (rooms.isEmpty && !mine && page <= 1) {
    throw StateError(
      'Anikoto Watch2gether answered without rooms. '
      'Try again in a moment or sign in with a website '
      'session.',
    );
  }
  return rooms;
}

/// §859: creating an Anikoto room is opening
/// `/watch2gether/create/<slug>` signed in (HAR
/// start-room referer); the site redirects to the new
/// room with its host panel (Start Live, episodes).
/// The slug comes from the series/episode watch URL.
String? anikotoWatchRoomCreateUrl(String entryUrl) {
  final Uri? uri = Uri.tryParse(entryUrl.trim());
  if (uri == null || !isAnikotoHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments.first != 'watch') return null;
  return 'https://anikoto.cz/watch2gether/create/'
      '${Uri.encodeComponent(segments[1])}';
}

/// §860 AniPM Watch Together rooms (HARs Drive
/// 2026-12-21: anipm-watch2gether{,-join-episode,
/// -start-room,-start-room-2,-join-by-code}):
/// `GET /api/watch/rooms` lists public rooms
/// ({code,name,title{title,cover,adult},episode,lang,
/// playing,members,hostName,hostAvatar,locked});
/// a room page is `/watch-together/<code>` and the
/// SPA joins/syncs itself (POST .../join, long-poll
/// GET .../<code>?after=&v=&sig=&wait=1, POST
/// .../state), so it opens embedded whole.
List<StreamingEntry> parseAniPmWatchRooms(
  Object? data,
  StreamingSource source,
) {
  final Object? rows = data is Map ? data['rooms'] : data;
  return [
    if (rows is List)
      for (final Object? item in rows)
        if (item is Map && '${item['code'] ?? ''}'.trim().isNotEmpty)
          () {
            final Map<dynamic, dynamic> title = item['title'] is Map
                ? item['title'] as Map
                : const {};
            final String anime = '${title['title'] ?? ''}'.trim();
            final String name = '${item['name'] ?? ''}'.trim();
            final int members = (item['members'] as num? ?? 0).round();
            return StreamingEntry(
              title: name.isEmpty ? anime : name,
              url: aniPmWatchRoomUrl('${item['code']}'),
              author: '${item['hostName'] ?? ''}'.trim(),
              avatarUrl: '${item['hostAvatar'] ?? ''}'.trim().isEmpty
                  ? ''
                  : _aniPmAbsolute('${item['hostAvatar']}'),
              thumbnailUrl: '${title['cover'] ?? ''}'.trim().isEmpty
                  ? ''
                  : _aniPmAbsolute('${title['cover']}'),
              isLive: item['playing'] == true,
              category: [
                if (anime.isNotEmpty && anime != name) anime,
                if ((item['episode'] as num? ?? 0) > 0)
                  'EP ${(item['episode'] as num).round()}',
                if ('${item['lang'] ?? ''}'.trim().isNotEmpty)
                  '${item['lang']}'.trim().toUpperCase(),
                if (members > 0) '$members watching',
                if (item['locked'] == true) 'Locked',
              ].join(' · '),
              nsfw: source.nsfw || title['adult'] == true,
            );
          }(),
  ];
}

String aniPmWatchRoomUrl(String code) =>
    'https://anipm.pk/watch-together/'
    '${Uri.encodeComponent(code.trim())}';

/// §860: a join-by-code entry accepts the bare code
/// or a pasted room link; anything else is refused
/// instead of opening a guessed page.
String? aniPmWatchRoomCodeFromInput(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty) {
    if (!uri.host.toLowerCase().endsWith('anipm.pk')) return null;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length >= 2 && segments.first == 'watch-together') {
      return segments[1];
    }
    return null;
  }
  return RegExp(r'^[A-Za-z0-9_-]{4,32}$').hasMatch(trimmed) ? trimmed : null;
}

Map<String, String> aniPmApiHeaders(StreamingSource source) => {
  'User-Agent': adultSiteUserAgent,
  'Accept': 'application/json',
  'Referer': 'https://anipm.pk/watch-together',
  if (source.secret.trim().contains('=')) 'Cookie': source.secret.trim(),
};

Future<Object?> _aniPmJsonGet(
  StreamingSource source,
  String url, {
  Dio? dio,
}) async {
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    url,
    options: Options(headers: aniPmApiHeaders(source)),
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  return data;
}

Future<List<StreamingEntry>> fetchAniPmWatchRooms(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Object? data = await _aniPmJsonGet(
    source,
    'https://anipm.pk/api/watch/rooms',
    dio: dio,
  );
  // No public rooms right now is a real empty state,
  // never a faked listing.
  return parseAniPmWatchRooms(data, source);
}

/// §860: creating an AniPM room is
/// `POST /api/watch/rooms {anilistId,episode,lang,
/// isPublic}` signed in (HAR start-room), answering
/// `{code}`. The card carries the series id; its
/// anilistId comes from the series API the HAR reads.
Future<String> createAniPmWatchRoom(
  StreamingSource source, {
  required String seriesId,
  required int episode,
  String lang = 'sub',
  Dio? dio,
}) async {
  if (!source.secret.trim().contains('=')) {
    throw StateError(
      'AniPM Watch Together needs sign-in to create a '
      'room. Sign in on AniPM inside FluffyHoofs first; '
      'joining a public room stays available.',
    );
  }
  final Dio client = dio ?? streamingDio();
  final Object? series = await _aniPmJsonGet(
    source,
    'https://anipm.pk/api/anime/series/$seriesId?routes=e4',
    dio: client,
  );
  final String anilistId = series is Map
      ? '${series['anilistId'] ?? ''}'.trim()
      : '';
  if (anilistId.isEmpty || anilistId == 'null') {
    throw StateError(
      'AniPM answered without the AniList id for this '
      'anime, so no room was created.',
    );
  }
  final Response<Object?> response = await client.post<Object?>(
    'https://anipm.pk/api/watch/rooms',
    data: {
      'anilistId': anilistId,
      'episode': episode,
      'lang': lang,
      'isPublic': true,
    },
    options: Options(
      headers: {
        ...aniPmApiHeaders(source),
        'Content-Type': 'application/json',
        'Origin': 'https://anipm.pk',
      },
    ),
  );
  Object? data = response.data;
  if (data is String) data = jsonDecode(data);
  final String code = data is Map ? '${data['code'] ?? ''}'.trim() : '';
  if (code.isEmpty) {
    throw StateError(
      'AniPM did not return a room code. The room was '
      'not created; try again signed in.',
    );
  }
  return aniPmWatchRoomUrl(code);
}

/// §861 AniPM Weekly / Calendario (HAR anipm-weekly
/// 2026-12-21, in the index): `GET
/// /api/anime/airing-week` items carry title, poster,
/// routeId, episode, kind sub/dub, airingAt (ms) and
/// adult. Cards are the series folder with the air
/// day/time, episode and kind; variant sub/dub is the
/// site's Todo/Sub/Dub filter.
List<StreamingEntry> parseAniPmWeekly(
  Object? data,
  StreamingSource source, {
  String variant = '',
}) {
  final Object? rows = data is Map ? data['items'] : data;
  final List<Map<dynamic, dynamic>> items =
      [
        if (rows is List)
          for (final Object? item in rows)
            if (item is Map &&
                '${item['title'] ?? ''}'.trim().isNotEmpty &&
                (variant != 'sub' && variant != 'dub' ||
                    '${item['kind'] ?? ''}'.trim().toLowerCase() == variant))
              item,
      ]..sort(
        (a, b) => ((a['airingAt'] as num? ?? 0)).compareTo(
          b['airingAt'] as num? ?? 0,
        ),
      );
  const List<String> days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return [
    for (final Map<dynamic, dynamic> item in items)
      () {
        final int airingAt = (item['airingAt'] as num? ?? 0).round();
        final DateTime? when = airingAt > 0
            ? DateTime.fromMillisecondsSinceEpoch(airingAt).toLocal()
            : null;
        final String routeId = '${item['routeId'] ?? item['id'] ?? ''}'.trim();
        return StreamingEntry(
          originId: '${item['id'] ?? ''}',
          title: '${item['title']}',
          url: 'https://anipm.pk/anime/$routeId',
          isFolder: true,
          author: 'AniPM',
          thumbnailUrl: '${item['poster'] ?? ''}'.trim().isEmpty
              ? ''
              : _aniPmAbsolute('${item['poster']}'),
          category: [
            if (when != null)
              '${days[when.weekday - 1]} '
                  '${when.hour.toString().padLeft(2, '0')}:'
                  '${when.minute.toString().padLeft(2, '0')}',
            if ((item['episode'] as num? ?? 0) > 0)
              'EP ${(item['episode'] as num).round()}',
            if ('${item['kind'] ?? ''}'.trim().isNotEmpty)
              '${item['kind']}'.trim().toUpperCase(),
            if (item['delayed'] == true) 'Delayed',
            if (item['final'] == true) 'Final',
          ].join(' · '),
          nsfw: source.nsfw || item['adult'] == true,
        );
      }(),
  ];
}

Future<List<StreamingEntry>> fetchAniPmWeekly(
  StreamingSource source, {
  Dio? dio,
  String variant = '',
}) async {
  final Object? data = await _aniPmJsonGet(
    source,
    'https://anipm.pk/api/anime/airing-week',
    dio: dio,
  );
  final List<StreamingEntry> entries = parseAniPmWeekly(
    data,
    source,
    variant: variant,
  );
  if (entries.isEmpty) {
    throw StateError(
      'AniPM Weekly answered without airing cards'
      '${variant == 'sub' || variant == 'dub' ? ' for ${variant.toUpperCase()}' : ''}. '
      'Try again in a moment.',
    );
  }
  return entries;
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
  String variant = '',
  // §854: scroll page for the HAR sources that
  // paginate (Bilibili/YouTube/TikTok); 1 = first.
  int page = 1,
}) async {
  // §756 (Okami 2026-12-19 23:31 CST): Hot/Discover
  // is TikTok Video (§721), never TikTok Live — no
  // fake «TikTok Live» card for a section Live does
  // not have. Friends is Video-only too (widget).
  // §756 (Okami 2026-12-19 23:31–23:32 CST): TikTok
  // Live Following in guest showed repeated fake
  // «following» cards, and Favourites with
  // Compartidos/Favoritos/Me gusta — both belong to
  // TikTok Video / a signed-in account, never Live
  // guest. Honest sign-in, never fake cards.
  if (source.kind == StreamingSourceKind.tiktok &&
      tiktokIsLive(source) &&
      mode == StreamingBrowseMode.follows &&
      !source.secret.contains('=')) {
    throw StateError(
      'TikTok Live Following needs your website '
      'session. Sign in on TikTok inside FluffyHoofs; '
      'Subscriptions keeps your local creators '
      'without an account.',
    );
  }
  if (source.kind == StreamingSourceKind.tiktok &&
      tiktokIsLive(source) &&
      (mode == StreamingBrowseMode.favourites ||
          mode == StreamingBrowseMode.clips)) {
    throw StateError(
      'Favourites and Clips belong to TikTok Video, '
      'not TikTok Live. Add TikTok Video for '
      'Compartidos / Favoritos / Me gusta.',
    );
  }
  if (source.kind == StreamingSourceKind.tiktok &&
      tiktokIsLive(source) &&
      mode == StreamingBrowseMode.popular) {
    throw StateError(
      'Hot (Discover) belongs to TikTok Video, not '
      'TikTok Live. Add TikTok Video for Hot and '
      'Friends; Live keeps Home, Categories, Search, '
      'Following, Events and Profile.',
    );
  }
  // §1097: Hanimu sections read its JSON API (public
  // catalogue + account library), never a scraped
  // page. Status/Bookmarks stay local in the widget
  // and never reach here.
  if (source.kind == StreamingSourceKind.hanimu &&
      const {
        StreamingBrowseMode.newStreams,
        StreamingBrowseMode.popular,
        StreamingBrowseMode.random,
        StreamingBrowseMode.categories,
        StreamingBrowseMode.favourites,
        StreamingBrowseMode.follows,
        StreamingBrowseMode.playlists,
        StreamingBrowseMode.history,
        StreamingBrowseMode.profile,
      }.contains(mode)) {
    return _browseHanimuSection(source, mode, dio: dio, page: page);
  }
  // §1422: Pony.fm sections read Inertia props /
  // /api/web JSON (HARs), never the SPA shell.
  if (source.kind == StreamingSourceKind.ponyFm &&
      const {
        StreamingBrowseMode.newStreams,
        StreamingBrowseMode.popular,
        StreamingBrowseMode.categories,
        StreamingBrowseMode.favourites,
        StreamingBrowseMode.profile,
      }.contains(mode)) {
    return _browsePonyFmSection(source, mode, dio: dio, page: page);
  }
  // §749: Twitch My Categories are the categories the
  // account really follows (HAR FollowingGames), never
  // scraped SPA links titled "following".
  if (source.kind == StreamingSourceKind.twitch &&
      mode == StreamingBrowseMode.myCategories) {
    return fetchTwitchFollowedCategories(source, dio: dio);
  }
  // §752: Kick Events are real events (HAR
  // web.kick.com/api/v1/events/browse), never assets.
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.events) {
    final Response<Object?> r = await kickPublicGet(
      source,
      'https://web.kick.com/api/v1/events/browse',
      referer: 'https://kick.com/events',
      dio: dio,
    );
    final Object? body = _jsonBody(r.data);
    final Object? inner = body is Map ? body['data'] : null;
    final List<StreamingEntry> events = [
      for (final Map<dynamic, dynamic> row in _mapRows(inner, const ['events']))
        if (_pick(row, const ['title', 'slug']).isNotEmpty)
          StreamingEntry(
            title: _pick(row, const ['title', 'slug']),
            url:
                'https://kick.com/events/'
                '${Uri.encodeComponent(_pick(row, const ['slug', 'id']))}',
            thumbnailUrl: row['assets'] is Map
                ? _pick(row['assets'] as Map, const [
                    'thumbnail',
                    'banner',
                    'background',
                  ])
                : '',
            author: row['organiser'] is Map
                ? _pick(row['organiser'] as Map, const [
                    'username',
                    'slug',
                    'name',
                  ])
                : 'Kick',
            category: row['category'] is Map
                ? _pick(row['category'] as Map, const ['name', 'slug'])
                : 'Event',
            isLive: _pick(row, const ['phase']).toLowerCase() == 'live',
            nsfw: source.nsfw,
          ),
    ];
    if (events.isEmpty) {
      throw StateError(
        'Kick answered without events (${r.statusCode}). '
        'Try again in a moment.',
      );
    }
    return events;
  }
  // §752: Kick Profile is the own channel with its
  // real live/offline state, never a fake live card.
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.profile) {
    final String user = source.username.trim();
    if (user.isEmpty) {
      throw StateError(
        'Kick Profile needs your channel name; sign in '
        'or set it in Edit account.',
      );
    }
    return browseStreamingChannel(source, user, dio: dio);
  }
  // §752: Kick Clips are real clips (HAR
  // web.kick.com/api/v1/clips), never browse/clips
  // SPA assets.
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.clips) {
    final Response<Object?> r = await kickPublicGet(
      source,
      'https://web.kick.com/api/v1/clips',
      referer: 'https://kick.com/browse/clips',
      queryParameters: {'limit': 24},
      dio: dio,
    );
    final List<StreamingEntry> clips = parseKickClips(r.data, source);
    if (clips.isEmpty) {
      throw StateError(
        'Kick answered without clips (${r.statusCode}). '
        'Sign in or try again.',
      );
    }
    return clips;
  }
  // §752: Kick My Categories are the account's
  // categories (HAR user/categories/top), never the
  // following#categories SPA assets.
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.myCategories) {
    if (source.secret.trim().isEmpty) {
      throw StateError(
        'Kick My Categories needs sign-in; your saved '
        'source has no session yet.',
      );
    }
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      'https://kick.com/api/v1/user/categories/top',
      options: Options(
        headers: kickApiHeaders(source, 'https://kick.com/following'),
        validateStatus: (_) => true,
      ),
    );
    if (r.statusCode == 401 || r.statusCode == 403) {
      final Object? data = await kickWebViewJson(
        'https://kick.com/api/v1/user/categories/top',
      );
      if (data != null) return parseKickCategories(data, source);
    }
    if ((r.statusCode ?? 500) >= 400) {
      throw StateError(
        'Kick My Categories failed (${r.statusCode}) '
        'with your saved session; it was not deleted. '
        'Reconnect Kick in Edit account if it persists.',
      );
    }
    return parseKickCategories(r.data, source);
  }
  // §752: Kick Following is the followed-channels
  // route with the saved session, never the SPA page
  // scraped (which answered 401 and blamed the
  // sign-in while Signed in).
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.follows) {
    return _browseKick(source, dio: dio, follows: true);
  }
  // §752: Kick Categories are real subcategories
  // (HAR kick-categories), never scraped logo/css.
  if (source.kind == StreamingSourceKind.kick &&
      mode == StreamingBrowseMode.categories) {
    return fetchKickCategories(source, dio: dio);
  }
  // §750: Twitch Videos (top button in Clips) are real
  // Helix VODs, never the directory SPA's favicon
  // assets. Clips itself already loads and is untouched.
  if (source.kind == StreamingSourceKind.twitch &&
      mode == StreamingBrowseMode.clips &&
      variant == 'videos') {
    return fetchTwitchVideos(source, dio: dio);
  }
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
    // §743/§744: Hentai Haven genres and Hanime tags
    // are the source's real category lists, fetched
    // live — never one folder, never a video grid.
    if (source.kind == StreamingSourceKind.hentaiHaven) {
      return fetchHentaiHavenCategories(source, dio: dio);
    }
    if (source.kind == StreamingSourceKind.hanime) {
      return hanimeCategoryFolders(await fetchHanimeCatalogue(dio: dio));
    }
    if (source.kind == StreamingSourceKind.hentaila) {
      return fetchHentaiLaCategories(source, dio: dio);
    }
    // §756 (Okami 2026-12-19 23:30 CST): TikTok Live
    // Categories showed repeated fake «category»
    // cards. The real tree lives at live/category
    // (gaming/lifestyle and their subcategories,
    // §721); folders open deeper, leaves open lives.
    if (source.kind == StreamingSourceKind.tiktok && tiktokIsLive(source)) {
      // §970: drawer_tabs API first (HAR), page scrape
      // only as fallback — the scrape alone answered
      // without cards signed in on PC.
      final List<StreamingEntry> api = await browseTikTokLiveSection(
        source,
        mode,
        dio: dio,
        page: page,
        urlOverride: urlOverride,
      );
      if (api.isNotEmpty) return api;
      final String url = urlOverride ?? 'https://www.tiktok.com/live/category';
      final String html = await fetchAdultSiteHtml(source, url, dio: dio);
      final List<StreamingEntry> folders = parseTikTokLiveCategoryFolders(
        html,
        url,
      );
      if (folders.isNotEmpty) return folders;
      final List<StreamingEntry> lives = parseStreamingDefinedCards(
        html,
        source,
        url,
      );
      if (lives.isNotEmpty) return lives;
      throw StateError(
        'TikTok Live answered without its category '
        'tree. Sign in with a website session or try '
        'again.',
      );
    }
    // §792: an opened Bilibili category folder lists
    // its videos (region/search API), never the
    // category list again or one generic card.
    if (source.kind == StreamingSourceKind.bilibili &&
        (urlOverride ?? '').contains('/c/')) {
      final String slug = Uri.parse(
        urlOverride!,
      ).pathSegments.where((segment) => segment.isNotEmpty).last;
      final List<StreamingEntry> entries = await browseBilibiliCategory(
        source,
        slug,
        dio: dio,
      );
      if (entries.isNotEmpty) return entries;
      throw StateError(
        'Bilibili answered without cards for category '
        '«$slug» even with your saved session. '
        'Reconnect the website session in Edit account '
        'or try again.',
      );
    }
    final List<StreamingEntry> defined = streamingDefinedCategories(
      source,
      nsfwAllowed: nsfwAllowed,
    );
    if (defined.isNotEmpty) return defined;
    // §1108: HentaiDB Categories is its three kind
    // folders or, NSFW off, honestly empty — never the
    // mixed Home listing under the Categories name.
    if (source.kind == StreamingSourceKind.hentaiDb) return defined;
  }
  // §743 Hentai Haven account sections via HAR API.
  if (source.kind == StreamingSourceKind.hentaiHaven) {
    if (mode == StreamingBrowseMode.favourites) {
      return fetchHentaiHavenFavourites(source, dio: dio);
    }
    if (mode == StreamingBrowseMode.playlists) {
      return fetchHentaiHavenPlaylists(source, dio: dio);
    }
    if (mode == StreamingBrowseMode.profile) {
      final String user = source.username.trim();
      if (user.isEmpty) {
        throw StateError(
          'Hentai Haven Profile needs your username '
          'in Edit account.',
        );
      }
      final String html = await fetchAdultSiteHtml(
        source,
        'https://hentaihaven.xxx/channel/'
        '${Uri.encodeComponent(user)}/',
        dio: dio,
      );
      final List<StreamingEntry> entries = parseHentaiHavenCards(
        html,
        source,
        'https://hentaihaven.xxx/channel/$user/',
      );
      if (entries.isEmpty) {
        return [
          StreamingEntry(
            title: user,
            url: 'https://hentaihaven.xxx/channel/$user/',
            author: 'Hentai Haven',
            nsfw: true,
            category: 'Profile',
          ),
        ];
      }
      return entries;
    }
  }
  // §747 AnimeOnsen Status/Profile: watch list in
  // /account, never the catalogue in disguise.
  if (source.kind == StreamingSourceKind.animeonsen &&
      (mode == StreamingBrowseMode.status ||
          mode == StreamingBrowseMode.profile)) {
    return fetchAnimeOnsenAccount(source, dio: dio);
  }
  // §861 AniPM Weekly (HAR anipm-weekly 2026-12-21:
  // «el calendar de anipm esta en el index»): the
  // Calendario block reads GET /api/anime/airing-week;
  // variant sub/dub is its Todo/Sub/Dub filter.
  if (source.kind == StreamingSourceKind.anipm &&
      mode == StreamingBrowseMode.weekly) {
    return fetchAniPmWeekly(source, dio: dio, variant: variant);
  }
  // §748 AniPM History (library#history): guest is
  // honestly empty, never the SPA's favicon/js/css
  // assets as folders (Okami 2026-12-19 23:03 CST;
  // §742 filter covers the scrape, and only real
  // anime cards parse here). Signed in, the library
  // page's own anime cards are the history.
  if (source.kind == StreamingSourceKind.anipm &&
      mode == StreamingBrowseMode.history) {
    if (!source.secret.contains('=')) return const [];
    final String html = await fetchAdultSiteHtml(
      source,
      'https://anipm.pk/library#history',
      dio: dio,
    );
    return parseAniPmCards(html, source);
  }
  // §744 Hanime Home/Hot/Random from the catalogue.
  if (source.kind == StreamingSourceKind.hanime &&
      (mode == StreamingBrowseMode.newStreams ||
          mode == StreamingBrowseMode.popular ||
          mode == StreamingBrowseMode.random)) {
    return _browseHanime(
      source.copyWith(
        baseUrl:
            streamingDefinedSectionUrl(source, mode) ??
            'https://hanime.tv/search?order=created_at_desc',
      ),
      dio: dio,
    );
  }
  if (mode == StreamingBrowseMode.r34 &&
      source.kind == StreamingSourceKind.hentaiHaven) {
    // §835: the three defined section folders first,
    // then the root /rule34/ video listing itself
    // (definition 2026-12-19: raíz + Categories/
    // Tags/Artistas). A walled root still leaves the
    // sections reachable.
    const List<StreamingEntry> sections = [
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
    try {
      final String html = await fetchAdultSiteHtml(
        source,
        'https://hentaihaven.xxx/rule34/',
        dio: dio,
      );
      final List<StreamingEntry> videos = parseHentaiHavenCards(
        html,
        source,
        'https://hentaihaven.xxx/rule34/',
      ).where((e) => e.url.contains('/rule34/video/')).toList();
      return [...sections, ...videos];
    } on Object {
      return sections;
    }
  }
  // §859/§860 Watch2gether (HARs Drive 2026-12-21:
  // abrir la sección, abrir un room, crear un room y,
  // en AniPM, unirse por código). Anikoto lists rooms
  // in server HTML (/watch2gether, /my-rooms, ?page=);
  // AniPM lists them at GET /api/watch/rooms. Opening
  // a room loads the site's own room page embedded, so
  // its chat/host sync runs as on the site.
  if (mode == StreamingBrowseMode.watch2gether) {
    if (source.kind == StreamingSourceKind.anikoto) {
      return fetchAnikotoWatchRooms(
        source,
        dio: dio,
        variant: variant,
        page: page,
      );
    }
    if (source.kind == StreamingSourceKind.anipm) {
      return fetchAniPmWatchRooms(source, dio: dio);
    }
    throw StateError('Watch2gether is not a section of ${source.name}.');
  }
  // §865-§867 Picarto from Okami's HARs (2026-12-21,
  // following + home filters): Home/Following are the
  // explore/stream filter_params API on ptvintern,
  // Manage follows is /api/following/<userId>,
  // Recommended is recommended-channels/<userId>,
  // Categories is languages-categories, and Clips is
  // explore type=video (explore/videos recordings).
  if (source.kind == StreamingSourceKind.picarto &&
      (mode == StreamingBrowseMode.newStreams ||
          mode == StreamingBrowseMode.follows ||
          mode == StreamingBrowseMode.recommended ||
          mode == StreamingBrowseMode.clips ||
          mode == StreamingBrowseMode.categories)) {
    return browsePicartoSection(
      source,
      mode,
      dio: dio,
      nsfwAllowed: nsfwAllowed,
      variant: variant,
      page: page,
      urlOverride: urlOverride,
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
  // §868 AnimeOnsen Home (HAR Okami 2026-12-21
  // «home de animeonsen»): spotlight + index paginated
  // start/limit=30, guest shape (no auth header in
  // the HAR); saved session still rides §805.
  if (source.kind == StreamingSourceKind.animeonsen &&
      mode == StreamingBrowseMode.newStreams) {
    return fetchAnimeOnsenHome(source, dio: dio, page: page);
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
  // §770 (Okami 2026-12-20 00:35 CST): Bilibili
  // session confirmed (§757) but Home answered
  // «without cards» — the home/popular pages are SPA
  // shells with no /video/ anchors in the HTML. Read
  // the site's own JSON API with the saved session
  // instead of scraping the shell.
  // §795/§796: Favourites/Playlists/Profile via the
  // account JSON APIs; an opened fav folder lists
  // its resources.
  if (source.kind == StreamingSourceKind.bilibili && url.contains('favlist')) {
    final String fid = Uri.parse(url).queryParameters['fid'] ?? '';
    if (fid.isNotEmpty) {
      return browseBilibiliFavFolder(source, fid, dio: dio);
    }
  }
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.favourites) {
    return browseBilibiliFavourites(source, dio: dio);
  }
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.playlists) {
    return browseBilibiliPlaylists(source, dio: dio);
  }
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.profile) {
    final List<StreamingEntry> uploads = await browseBilibiliProfile(
      source,
      dio: dio,
    );
    if (uploads.isNotEmpty) return uploads;
    throw StateError(
      'Bilibili Profile answered without uploads even '
      'with your saved session. Reconnect the website '
      'session in Edit account or try again.',
    );
  }
  // §854: History via history/cursor (above).
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.history) {
    if (page <= 1) _bilibiliCursors.remove('history');
    final List<StreamingEntry> entries = await browseBilibiliHistory(
      source,
      dio: dio,
      page: page,
      cursor: page > 1 ? (_bilibiliCursors['history'] ?? '') : '',
    );
    if (entries.isNotEmpty || page > 1) return entries;
    throw StateError(
      'Bilibili History answered without cards even '
      'with your saved session. Reconnect the website '
      'session in Edit account or try again.',
    );
  }
  // §794: Following via dynamic feed API (above).
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.follows) {
    if (page <= 1) _bilibiliCursors.remove('following');
    final List<StreamingEntry> entries = await browseBilibiliFollowing(
      source,
      dio: dio,
      page: page,
      offset: page > 1 ? (_bilibiliCursors['following'] ?? '') : '',
    );
    if (entries.isNotEmpty) return entries;
    throw StateError(
      'Bilibili Following answered without cards even '
      'with your saved session. Reconnect the website '
      'session in Edit account or try again.',
    );
  }
  // §792 (Okami 2026-12-20 09:48 CST): opening a
  // Bilibili category (kichiku, fashion) scraped the
  // /c/<slug>/ SPA and showed one generic «Bilibili»
  // card. Region/search JSON API instead.
  if (source.kind == StreamingSourceKind.bilibili && url.contains('/c/')) {
    final String slug = Uri.parse(
      url,
    ).pathSegments.where((segment) => segment.isNotEmpty).last;
    final List<StreamingEntry> entries = await browseBilibiliCategory(
      source,
      slug,
      dio: dio,
    );
    if (entries.isNotEmpty) return entries;
    throw StateError(
      'Bilibili answered without cards for category '
      '«$slug» even with your saved session. '
      'Reconnect the website session in Edit account '
      'or try again.',
    );
  }
  if (source.kind == StreamingSourceKind.bilibili &&
      (mode == StreamingBrowseMode.newStreams ||
          mode == StreamingBrowseMode.popular)) {
    final List<StreamingEntry> entries = await _browseBilibiliApi(
      source,
      popular: mode == StreamingBrowseMode.popular,
      dio: dio,
      page: page,
    );
    if (entries.isNotEmpty) return entries;
    throw StateError(
      'Bilibili answered without cards for this '
      'section even with your saved session. '
      'Reconnect the website session in Edit account '
      'or try again.',
    );
  }
  // §772 (Okami 2026-12-20 00:37 CST): Twitch
  // Categories scraped the directory SPA and answered
  // «without cards» signed in. Helix games/top is
  // the real category list with the OAuth token.
  if (source.kind == StreamingSourceKind.twitch &&
      mode == StreamingBrowseMode.categories) {
    return fetchTwitchCategories(source, dio: dio);
  }
  // §855: YouTube defined sections read Innertube
  // browse (HAR browseIds) / www Home state, never
  // the m.youtube.com SPA scrape that missed lockup
  // cards. Empty Innertube falls back to the scrape.
  if (source.kind == StreamingSourceKind.youtube &&
      (mode == StreamingBrowseMode.newStreams ||
          mode == StreamingBrowseMode.follows ||
          mode == StreamingBrowseMode.favourites ||
          mode == StreamingBrowseMode.watchLater ||
          mode == StreamingBrowseMode.playlists ||
          mode == StreamingBrowseMode.history ||
          mode == StreamingBrowseMode.profile)) {
    try {
      final List<StreamingEntry> entries = await browseYouTubeSection(
        source,
        mode,
        dio: dio,
        page: page,
        variant: variant,
      );
      if (entries.isNotEmpty || page > 1) return entries;
    } on Object {
      if (page > 1) rethrow;
      // First page scrape fallback below.
    }
  }
  // §856/§857: TikTok Video/Live defined sections
  // read the HAR API routes first; embedded-state
  // scrape stays as first-page fallback inside.
  if (source.kind == StreamingSourceKind.tiktok &&
      (mode == StreamingBrowseMode.newStreams ||
          mode == StreamingBrowseMode.popular ||
          mode == StreamingBrowseMode.follows ||
          mode == StreamingBrowseMode.favourites ||
          mode == StreamingBrowseMode.playlists ||
          mode == StreamingBrowseMode.profile ||
          mode == StreamingBrowseMode.categories ||
          mode == StreamingBrowseMode.events)) {
    final List<StreamingEntry> entries = tiktokIsLive(source)
        ? await browseTikTokLiveSection(
            source,
            mode,
            dio: dio,
            page: page,
            variant: variant,
            urlOverride: urlOverride,
          )
        : await browseTikTokSection(
            source,
            mode,
            dio: dio,
            page: page,
            variant: variant,
          );
    if (entries.isNotEmpty || page > 1) return entries;
    if (mode == StreamingBrowseMode.favourites ||
        mode == StreamingBrowseMode.playlists) {
      return entries;
    }
  }
  // §857: Bilibili Manage follows variant.
  if (source.kind == StreamingSourceKind.bilibili &&
      mode == StreamingBrowseMode.follows &&
      variant == 'manageFollows') {
    return browseBilibiliManageFollows(source, dio: dio, page: page);
  }
  final String html = await fetchAdultSiteHtml(source, url, dio: dio);
  List<StreamingEntry> entries = source.kind == StreamingSourceKind.hentaiHaven
      ? parseHentaiHavenCards(html, source, url)
      : source.kind == StreamingSourceKind.hanime
      ? parseAdultEpisodeCards(html, source.copyWith(baseUrl: url))
      : parseStreamingDefinedCards(html, source, url);
  if (entries.isEmpty &&
      (mode == StreamingBrowseMode.categories ||
          mode == StreamingBrowseMode.myCategories ||
          mode == StreamingBrowseMode.clips)) {
    entries = parseStreamingCategoryLinks(html, source);
  }
  if (entries.isEmpty) {
    // §807: never blame a saved TikTok session for an
    // empty SPA shell; reconnect/HAR is the honest ask.
    if ((source.kind == StreamingSourceKind.tiktok ||
            source.kind == StreamingSourceKind.youtube) &&
        source.secret.contains('=')) {
      throw StateError(
        '${source.name} respondió sin tarjetas en esta '
        'sección aun con tu sesión guardada; no se '
        'borró. Reintenta en un momento o reconecta la '
        'sesión web en Editar cuenta si sigue.',
      );
    }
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
  // §1097: Hot = catalogue sort=popular.
  StreamingSourceKind.hanimu,
  StreamingSourceKind.hentaiHaven,
  StreamingSourceKind.anikoto,
  StreamingSourceKind.anipm,
  StreamingSourceKind.tiktok,
  StreamingSourceKind.bilibili,
  // §1422: Hot = /tracks/popular (HAR).
  StreamingSourceKind.ponyFm,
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
/// §756: TikTok Live category tree folders from a
/// live/category page — real subcategory names from
/// the last path segment, never repeated «category»
/// cards. The current page itself is excluded.
List<StreamingEntry> parseTikTokLiveCategoryFolders(
  String html,
  String pageUrl,
) {
  final String current = Uri.parse(pageUrl).path.replaceAll(RegExp(r'/+$'), '');
  final Map<String, StreamingEntry> byUrl = {};
  final RegExp pattern = RegExp(
    r'href="((?:https?://(?:www\.)?tiktok\.com)?/live/(?:category|gaming|lifestyle)/[^"#?]+)"',
  );
  for (final RegExpMatch match in pattern.allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.isEmpty) continue;
    final Uri uri = Uri.parse(pageUrl).resolve(href);
    final String path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (path == current || path == '/live/category') continue;
    if (streamingUrlIsSiteAsset(uri)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 3) continue;
    final String label = Uri.decodeComponent(
      segments.last,
    ).replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (label.isEmpty || label.toLowerCase() == 'category') continue;
    byUrl.putIfAbsent(
      uri.toString(),
      () => StreamingEntry(
        title: label[0].toUpperCase() + label.substring(1),
        url: uri.toString(),
        isFolder: true,
        author: 'TikTok Live',
        category: segments.length > 3
            ? Uri.decodeComponent(
                segments[segments.length - 2],
              ).replaceAll(RegExp(r'[_-]+'), ' ')
            : 'Categories',
      ),
    );
  }
  return byUrl.values.toList()
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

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
      (slug) => 'https://anikoto.cz/genre/$slug',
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
    StreamingSourceKind.anikoto => 'https://anikoto.cz/latest-updated',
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
  StreamingSourceKind.hanimu => 'tag:',
  _ => null,
};

enum StreamingWatchStatus {
  watching,
  planToWatch,
  completed,
  onHold,
  rewatching,
  dropped,
}

extension StreamingWatchStatusLabel on StreamingWatchStatus {
  String get label => switch (this) {
    StreamingWatchStatus.watching => 'Watching',
    StreamingWatchStatus.planToWatch => 'Plan to watch',
    StreamingWatchStatus.completed => 'Completed',
    StreamingWatchStatus.onHold => 'On hold',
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

/// §778: statuses a source actually defines. HentaiLa
/// Mis Listas is Viendo / Por Ver / Completado /
/// Pausado / Descartado (no Playlist section there);
/// AniPM is only Todo / Viendo / Completado; Anikoto's
/// Watch List has no Rewatching. Nothing invented.
/// §780 (Okami 2026-12-20 01:00 CST): anime/hentai
/// sources with no Status of their own — Hanime and
/// Hentai Haven (its lists stay Playlist), plus
/// AnimeAV1/Anivexa whose series menu already carried
/// Status with no engine behind it — get the full
/// local lists on the §778 engine, guest included,
/// never faked as account sync.
List<StreamingWatchStatus> streamingStatusesFor(StreamingSourceKind kind) =>
    switch (kind) {
      StreamingSourceKind.hentaila ||
      StreamingSourceKind.hanime ||
      // §1097: no Status of its own — the full local
      // lists, guest included, never faked as sync.
      StreamingSourceKind.hanimu ||
      StreamingSourceKind.hentaiDb ||
      StreamingSourceKind.hentaiHaven ||
      StreamingSourceKind.animeonsen ||
      StreamingSourceKind.animeav1 ||
      StreamingSourceKind.anivexa => const [
        StreamingWatchStatus.watching,
        StreamingWatchStatus.planToWatch,
        StreamingWatchStatus.completed,
        StreamingWatchStatus.onHold,
        StreamingWatchStatus.dropped,
      ],
      StreamingSourceKind.anipm => const [
        StreamingWatchStatus.watching,
        StreamingWatchStatus.completed,
      ],
      StreamingSourceKind.anikoto => const [
        StreamingWatchStatus.watching,
        StreamingWatchStatus.onHold,
        StreamingWatchStatus.planToWatch,
        StreamingWatchStatus.dropped,
        StreamingWatchStatus.completed,
      ],
      _ => const [],
    };

/// §778: local Status list folders, always shown (guest
/// included) so Status is never a bare «Nothing here
/// yet» — Todo plus each defined list, with its saved
/// count. Opening one filters the local saved entries.
List<StreamingEntry> streamingStatusFolders(
  StreamingSource source, {
  Map<StreamingWatchStatus, int> counts = const {},
}) {
  final bool hentaila = source.kind == StreamingSourceKind.hentaila;
  String title(StreamingWatchStatus? status) => switch (status) {
    null => hentaila ? 'Todo' : 'All',
    StreamingWatchStatus.watching => hentaila ? 'Viendo' : 'Watching',
    StreamingWatchStatus.planToWatch => hentaila ? 'Por Ver' : 'Plan to watch',
    StreamingWatchStatus.completed => hentaila ? 'Completado' : 'Completed',
    StreamingWatchStatus.onHold => hentaila ? 'Pausado' : 'On hold',
    StreamingWatchStatus.rewatching => 'Rewatching',
    StreamingWatchStatus.dropped => hentaila ? 'Descartado' : 'Dropped',
  };
  final int total = counts.values.fold(0, (sum, n) => sum + n);
  StreamingEntry folder(StreamingWatchStatus? status) => StreamingEntry(
    title: title(status),
    url: 'fluffy-status://${status?.name ?? 'all'}',
    isFolder: true,
    isGroupFolder: true,
    author: source.name,
    category:
        '${hentaila ? 'Mis Listas' : 'Status'} · '
        '${status == null ? total : counts[status] ?? 0}',
    nsfw: source.nsfw,
  );
  return [
    folder(null),
    for (final StreamingWatchStatus status in streamingStatusesFor(source.kind))
      folder(status),
  ];
}

/// §778: a series/episode can be filed into Status;
/// navigation folders (a status list itself, a season,
/// a category/playlist folder) cannot.
bool streamingEntryCanSetStatus(
  StreamingEntry entry,
  StreamingSourceKind kind,
) {
  if (streamingStatusesFor(kind).isEmpty) return false;
  final String url = entry.url.trim();
  if (url.startsWith('fluffy-status://') ||
      url.startsWith('fluffy-playlist://') ||
      url.startsWith('fluffy-category://') ||
      streamingIsCategoryFolderUrl(url)) {
    return false;
  }
  if (streamingIsGroupPath(url) &&
      (streamingGroupPathParams(url)['season'] ?? '').isNotEmpty) {
    return false;
  }
  return true;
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

/// §729 (Okami 2026-12-19 20:08 CST): Anikoto's
/// current domain is anikoto.cz (Home latest-updated,
/// definition 2026-12-19); the site itself announces
/// anikoto.site for domain updates and old accounts
/// still carry anikototv.bz. All three hosts are the
/// same source: saved accounts migrate by canonical
/// URL, never deleted, and card hrefs from any of
/// them parse (the §721 preset moved to .cz while the
/// parser still rejected non-.bz hosts, so guest
/// browse answered "without anime cards").
const String anikotoHost = 'anikoto.cz';

bool isAnikotoHost(String host) {
  final String lower = host.toLowerCase();
  return lower == anikotoHost ||
      lower.endsWith('.$anikotoHost') ||
      lower == 'anikototv.bz' ||
      lower.endsWith('.anikototv.bz') ||
      lower == 'anikoto.site' ||
      lower.endsWith('.anikoto.site');
}

/// Canonical Anikoto URL: old/announced hosts become
/// anikoto.cz and the old /home becomes the defined
/// Home, /latest-updated.
String anikotoCanonicalUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !isAnikotoHost(uri.host)) return url;
  return uri
      .replace(
        scheme: 'https',
        host: anikotoHost,
        path: uri.path == '/home' || uri.path.isEmpty
            ? '/latest-updated'
            : uri.path,
      )
      .toString();
}

/// §700: Anikoto account library (Okami 2026-12-18
/// 19:50 CST). HAR panel proves the member routes:
/// Watch List (/member/watch-list) and Continue
/// Watching (/member/continue-watching, widget
/// /ajax/user/playing/widget/home). A captured website
/// session (cookie header) is sent as Cookie only to
/// Anikoto hosts; guest browse sends nothing.
bool anikotoHasWebSession(StreamingSource source) =>
    source.kind == StreamingSourceKind.anikoto &&
    source.secret.trim().contains('=');

Map<String, String> anikotoAuthHeaders(StreamingSource source) =>
    anikotoHasWebSession(source) ? {'Cookie': source.secret.trim()} : const {};

/// §728: Anikoto session proof is its own user panel
/// (HAR /auth/ajax/user/panel: signed-in html carries
/// the member links) — never page load, guest cookies
/// or hidden menu hrefs, which lit the checkmark
/// while the site still showed Sign in (Okami
/// 2026-12-19 20:07 CST).
Future<bool> anikotoSessionAuthenticated(
  Map<String, String> cookies, {
  Dio? dio,
}) async {
  if (cookies.isEmpty) return false;
  try {
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      'https://anikoto.cz/auth/ajax/user/panel',
      options: Options(
        headers: {
          // §776 (Okami 2026-12-20 00:50 CST: signed in,
          // avatar + Continue Watching visible, check
          // stayed opaque): the panel ajax needs the
          // HAR request shape — full browser agent,
          // Referer and XHR — or it answers the guest
          // panel/bot wall for a real session.
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/131.0.0.0 Safari/537.36',
          'Referer': 'https://anikoto.cz/',
          'X-Requested-With': 'XMLHttpRequest',
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
        },
        validateStatus: (_) => true,
      ),
    );
    final Object? body = _jsonBody(r.data);
    final Object? result = body is Map ? body['result'] : null;
    final String html = result is Map
        ? '${result['html'] ?? ''}'
        : result is String
        ? result
        : '';
    // §776: logout plus any member route is the proof
    // (HAR panel carries watch-list, continue-watching,
    // profile…); guest panel has none of them (§728).
    return (r.statusCode ?? 500) < 400 &&
        html.contains('/auth/logout') &&
        html.contains('/member/');
  } on Object {
    return false;
  }
}

/// §700: validate a captured Anikoto web session
/// against the site's own user panel before it is
/// saved as Signed in.
Future<void> anikotoValidateWebSession(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Map<String, String> cookies = {
    for (final String part in source.secret.trim().split(';'))
      if (part.contains('='))
        part.split('=').first.trim(): part
            .substring(part.indexOf('=') + 1)
            .trim(),
  };
  final bool ok = await anikotoSessionAuthenticated(cookies, dio: dio);
  if (!ok) {
    throw StateError(
      'Anikoto did not accept that website session. '
      'Sign in on anikoto.cz inside FluffyHoofs and '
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

/// §800 (Okami 2026-12-20: «no hay like en local, para
/// eso eran los bookmarks, y los likes no se sincronizan
/// aunque ya estoy en sign in»): a Streaming heart only
/// exists where the like really writes to the account.
/// Today that is Hentai Haven signed in (verified write
/// route); every other source — Anikoto included, whose
/// account sync is Status/Watch List + local Bookmarks,
/// no Favourites — shows a Bookmarks button instead of
/// a local-only heart. Never claim a sync that no write
/// route backs (the old helper equated like with
/// follow, so YouTube/Twitch/Kick hearts stayed local
/// while the message claimed otherwise).
bool streamingLikeSyncsWithAccount(StreamingSource source) =>
    source.isSignedIn &&
    (source.kind == StreamingSourceKind.hentaiHaven ||
        // §830: Bilibili heart = send to the account
        // favlist (bilibiliSetFavourite), a real write.
        source.kind == StreamingSourceKind.bilibili ||
        // §855: YouTube heart = Innertube like/like
        // (HAR youtube_like), a real account write.
        source.kind == StreamingSourceKind.youtube ||
        // §856: TikTok heart = digg/collect writes
        // (HARs like/favourite), account only.
        (source.kind == StreamingSourceKind.tiktok && !tiktokIsLive(source)) ||
        // §1003: Hanime heart = liked_videos_reaction
        // on the account (HAR hanime-play like/
        // dislike/playlist), written by the site's
        // own signed page script, never local.
        source.kind == StreamingSourceKind.hanime ||
        // §1097: Hanimu heart = account vote
        // (PUT /api/library/votes/<slug>), confirmed
        // by the site's 204; guest keeps Bookmarks.
        source.kind == StreamingSourceKind.hanimu ||
        // §1422: heart = POST /api/web/favourites/toggle
        // confirmed by is_favourited (HAR), account only.
        source.kind == StreamingSourceKind.ponyFm);

/// §1456 (Okami 2027-01-02 10:11 CST: «Las canciones
/// de pony fm no traen like»): a Pony.fm track/album/
/// playlist always carries its heart — guest included —
/// because the favourite write is real (HAR toggle);
/// tapping it guest signs in first, then writes, never
/// a local like. Artist folders have no favourite
/// target in the HAR, so no heart there. Every other
/// source keeps the §800 gate above.
bool streamingHeartVisible(StreamingSource source, [StreamingEntry? entry]) {
  if (streamingLikeSyncsWithAccount(source)) return true;
  if (source.kind != StreamingSourceKind.ponyFm || entry == null) {
    return false;
  }
  final List<String> parts = entry.originId.split(':');
  return parts.length == 2 &&
      const {'track', 'album', 'playlist'}.contains(parts.first) &&
      int.tryParse(parts[1]) != null;
}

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

Object? _jsonBody(Object? data) {
  if (data is! String) return data;
  try {
    return jsonDecode(data);
  } on Object {
    return null;
  }
}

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
///
/// §865 (HARs Okami 2026-12-21, following + home
/// filters): the site's own explore/stream list is
/// `GET ptvintern.picarto.tv/api/explore?first=40&
/// page=<n>&order_by[field]=viewers&order_by[order]=
/// DESC&type=stream` with `filter_params[<name>]=true`
/// toggles — adult (includes adult; without it adult
/// channels are excluded), gaming, multistream,
/// commissions and following (the Siguiendo filter).
/// Rows carry name/title/adult/online/viewers/avatar/
/// image_thumbnail/categories[{id,name}]/tags. The
/// same endpoint with type=video is explore/videos
/// (recordings; it ignores filter_params in the HAR).
/// Following list is `/api/following/<userId>` and
/// Recommended is `/api/recommended-channels/<userId>`
/// (first=10, optional filter_params[adult]=true);
/// Categories is `/api/languages-categories`.
/// The HARs carry no Cookie/Authorization headers
/// (sanitized), so the saved web-session cookie /
/// OAuth token rides exactly like the other Picarto
/// routes; whether ptvintern accepts it is phone-only.
/// §899 (Okami 2026-12-21 21:22 CST, desktop
/// Recommended: «Picarto did not name your account
/// with the saved session» while Signed in): the
/// HARs' OPTIONS preflights prove ptvintern requests
/// carry `authorization` (access-control-request-
/// headers: authorization,cache-control,lang) — the
/// SPA authenticates with a Bearer token from Web
/// Storage, not the cookie alone (guest `me` answers
/// Unauthenticated/me:null, verified live). The
/// capture now stores that token beside the cookies
/// under the §805 pseudo-cookie, like AnimeOnsen;
/// headers lift it into Authorization and never send
/// it as a cookie. Reconnect once to capture it.
Map<String, String> picartoApiHeaders(StreamingSource source) {
  String bearer = streamingTokenSecret(source);
  final List<String> cookies = [];
  for (final String part in source.secret.trim().split(';')) {
    final String trimmed = part.trim();
    if (trimmed.startsWith('$animeOnsenBearerCookie=')) {
      bearer = trimmed.substring(animeOnsenBearerCookie.length + 1).trim();
    } else if (trimmed.contains('=')) {
      cookies.add(trimmed);
    }
  }
  return {
    'Accept': 'application/json',
    'Origin': 'https://picarto.tv',
    'Referer': 'https://picarto.tv/explore/stream',
    'lang': 'es',
    if (cookies.isNotEmpty) 'Cookie': cookies.join('; '),
    if (bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
  };
}

/// §899: whether the saved Picarto session carries
/// the Bearer the API actually authenticates with
/// (names only, for the log/error below).
bool picartoSessionHasBearer(StreamingSource source) =>
    picartoApiHeaders(source).containsKey('Authorization');

String _picartoRowCategory(Map<dynamic, dynamic> row) {
  final String flat = _pick(row, const ['category']);
  if (flat.isNotEmpty) return flat;
  final Object? categories = row['categories'];
  if (categories is List && categories.isNotEmpty) {
    final Object? first = categories.first;
    if (first is Map) return _pick(first, const ['name', 'label']);
    return '$first'.trim();
  }
  return '';
}

StreamingEntry? _picartoChannelEntry(
  Map<dynamic, dynamic> row,
  StreamingSource source, {
  bool? liveOverride,
}) {
  final String name = _pick(row, const [
    'name',
    'channel_name',
    'channel',
    'username',
  ]);
  if (name.isEmpty) return null;
  final String streamTitle = _pick(row, const ['title', 'stream_title']);
  // §730: thumbnails.web carries the real preview,
  // web_large the placeholder; explore rows carry
  // image_thumbnail directly.
  final String thumbnail = row['thumbnails'] is Map
      ? _pick(row['thumbnails'] as Map, const [
          'web',
          'tablet',
          'mobile',
          'web_large',
        ])
      : _pick(row, const ['image_thumbnail', 'thumbnail', 'preview', 'avatar']);
  return StreamingEntry(
    title: [
      name,
      if (streamTitle.isNotEmpty && streamTitle != name) streamTitle,
    ].join(' — '),
    url: 'https://picarto.tv/${Uri.encodeComponent(name)}',
    thumbnailUrl: picartoLiveThumbnailUrl(thumbnail),
    author: name,
    avatarUrl: _pick(row, const ['avatar', 'avatar_url']),
    category: _picartoRowCategory(row),
    isLive: liveOverride ?? _truthy(row['online'] ?? true),
    nsfw:
        source.nsfw ||
        _truthy(row['adult']) ||
        _truthy(row['nsfw']) ||
        _truthy(row['is_adult']),
    creatorId: _pick(row, const ['id']),
  );
}

List<StreamingEntry> parsePicartoOnline(Object? data, StreamingSource source) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const [
      'data',
      'channels',
      'online',
      'results',
      'following',
      'recommendedChannels',
    ]))
      ?_picartoChannelEntry(row, source),
  ];
}

/// §865: explore query in the HAR's exact shape.
Map<String, Object> picartoExploreQuery({
  Set<String> filters = const {},
  int page = 1,
  String type = 'stream',
  String categoryId = '',
}) => {
  'first': 40,
  'page': page,
  for (final String filter in filters) 'filter_params[$filter]': 'true',
  if (categoryId.isNotEmpty) 'filter_params[category]': categoryId,
  'order_by[field]': 'viewers',
  'order_by[order]': 'DESC',
  'type': type,
};

Future<List<StreamingEntry>> fetchPicartoExplore(
  StreamingSource source, {
  Dio? dio,
  Set<String> filters = const {},
  int page = 1,
  String type = 'stream',
  String categoryId = '',
  bool nsfwAllowed = false,
}) async {
  final Dio client = dio ?? streamingDio();
  final Response<Object?> response = await client.get<Object?>(
    'https://ptvintern.picarto.tv/api/explore',
    queryParameters: picartoExploreQuery(
      filters: {
        ...filters,
        // §721 definition: Contenido adulto is a site
        // filter, off by default; app NSFW on turns it on.
        if (nsfwAllowed && type == 'stream') 'adult',
      },
      page: page,
      type: type,
      categoryId: categoryId,
    ),
    options: Options(
      headers: picartoApiHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Picarto explore answered HTTP ${response.statusCode}. '
      'Reconnect the website session in Edit account or '
      'try again.',
    );
  }
  final List<StreamingEntry> entries = type == 'video'
      ? parsePicartoVideoRows(response.data, source)
      : parsePicartoOnline(response.data, source);
  // type=video ignores filter_params in the HAR, so
  // adult recordings are hidden here when NSFW is off.
  return nsfwAllowed
      ? entries
      : entries.where((e) => !e.nsfw || source.nsfw).toList();
}

/// §866: explore/videos recording rows (type=video):
/// {id,title,adult,channel{name,avatar},category{name},
/// video_recording_image_url,created_at,tags}.
List<StreamingEntry> parsePicartoVideoRows(
  Object? data,
  StreamingSource source,
) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const ['data']))
      if (_pick(row, const ['title', 'name']).isNotEmpty)
        () {
          final Map<dynamic, dynamic> channel = row['channel'] is Map
              ? row['channel'] as Map
              : const {};
          final String author = _pick(channel, const ['name']);
          final String id = _pick(row, const ['id']);
          return StreamingEntry(
            title: _pick(row, const ['title', 'name']),
            url: author.isNotEmpty && id.isNotEmpty
                ? 'https://picarto.tv/${Uri.encodeComponent(author)}'
                      '/videos/${Uri.encodeComponent(id)}'
                : 'https://picarto.tv/explore/videos',
            thumbnailUrl: _pick(row, const [
              'video_recording_image_url',
              'thumbnail',
              'image_thumbnail',
            ]),
            author: author,
            avatarUrl: _pick(channel, const ['avatar']),
            category: row['category'] is Map
                ? _pick(row['category'] as Map, const ['name'])
                : 'Clip',
            nsfw: source.nsfw || _truthy(row['adult']),
          );
        }(),
  ];
}

/// §905: names the saved Picarto account may be
/// addressed by — username first, then the display
/// name and its spaceless channel form. The preset
/// label alone never addresses an account.
List<String> picartoAccountNameCandidates(StreamingSource source) {
  final List<String> out = [];
  for (final String raw in [
    source.username,
    source.name,
    source.name.replaceAll(RegExp(r'\s+'), ''),
  ]) {
    final String name = raw.trim();
    if (name.isEmpty || name.toLowerCase() == 'picarto') continue;
    if (!out.any((e) => e.toLowerCase() == name.toLowerCase())) {
      out.add(name);
    }
  }
  return out;
}

String _picartoNameKey(String name) =>
    name.replaceAll(RegExp(r'\s+'), '').toLowerCase();

/// §905: following/recommended authenticate with the
/// Bearer §899 captures on Reconnect; without it the
/// endpoints answer 500 guest (verified live), so the
/// error names that one Reconnect instead of a bare
/// HTTP code.
String picartoReconnectHint(StreamingSource source) =>
    picartoSessionHasBearer(source)
    ? 'Reconnect the website session in Edit account '
          'or try again.'
    : 'Reconnect the website session once in Edit '
          'account so FluffyHoofs captures the Picarto '
          'sign-in token, then try again.';

/// §865: the signed-in user's numeric id, from the
/// site's GraphQL `me` (HAR GetUserDetails) with the
/// saved session. Never logged or persisted.
Future<String> fetchPicartoUserId(StreamingSource source, {Dio? dio}) async {
  final Dio client = dio ?? streamingDio();
  final Response<Object?> response = await client.post<Object?>(
    'https://ptvintern.picarto.tv/ptvapi',
    data: {
      'query': 'query { me { id channel { name } } }',
      'variables': <String, Object?>{},
    },
    options: Options(
      headers: picartoApiHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  final Object? body = _jsonBody(response.data);
  final Object? me = body is Map && body['data'] is Map
      ? (body['data'] as Map)['me']
      : null;
  final String id = me is Map ? _pick(me, const ['id']) : '';
  // §899: names/outcome only, never values — the next
  // exported log says whether the Bearer rode at all.
  Logger('PicartoAccount').info(
    'me status=${response.statusCode} '
    'has_bearer=${picartoSessionHasBearer(source)} '
    'outcome=${id.isNotEmpty ? 'ok' : 'unauthenticated'}',
  );
  if (id.isNotEmpty) return id;
  // §899 fallback: the public channel detail names
  // the account id for the saved username (guest,
  // verified live), so Recommended/Following can
  // still address the account when `me` refuses the
  // session shape; those endpoints still authenticate
  // on their own and error honestly without it.
  // §905 (Okami 2026-12-22 00:28 CST, Manage follows
  // on §901: «Picarto did not name your account» while
  // Signed in): the saved source name is the display
  // name «Okami Arata» — with a space — so the §899
  // fallback skipped itself entirely, and the spaced
  // detail route answers no channel (verified live:
  // detail/okamiarata names the account, the spaced
  // form does not). Try the username, the name, and
  // the name without spaces; a detail only counts
  // when it names the same account, spaces aside.
  for (final String name in picartoAccountNameCandidates(source)) {
    try {
      final Response<Object?> detail = await client.get<Object?>(
        'https://ptvintern.picarto.tv/api/channel/detail/'
        '${Uri.encodeComponent(name)}',
        options: Options(
          headers: picartoApiHeaders(source),
          validateStatus: (_) => true,
        ),
      );
      final Object? detailBody = _jsonBody(detail.data);
      final Object? channel = detailBody is Map ? detailBody['channel'] : null;
      final String channelId = channel is Map
          ? _pick(channel, const ['id'])
          : '';
      final String channelName = channel is Map
          ? _pick(channel, const ['name'])
          : '';
      if (channelId.isNotEmpty &&
          _picartoNameKey(channelName) == _picartoNameKey(name)) {
        return channelId;
      }
    } on Object {
      // Try the next candidate, then the honest error.
    }
  }
  throw StateError(
    'Picarto did not name your account with the saved '
    'session. Reconnect the website session in Edit '
    'account and try again.',
  );
}

Future<List<StreamingEntry>> fetchPicartoFollowingList(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String userId = await fetchPicartoUserId(source, dio: dio);
  final Dio client = dio ?? streamingDio();
  final Response<Object?> response = await client.get<Object?>(
    'https://ptvintern.picarto.tv/api/following/$userId',
    options: Options(
      headers: picartoApiHeaders(source),
      validateStatus: (_) => true,
    ),
  );
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Picarto following answered HTTP '
      '${response.statusCode}. '
      '${picartoReconnectHint(source)}',
    );
  }
  return parsePicartoOnline(response.data, source);
}

/// §865-§867: Picarto defined sections from the HARs.
Future<List<StreamingEntry>> browsePicartoSection(
  StreamingSource source,
  StreamingBrowseMode mode, {
  Dio? dio,
  bool nsfwAllowed = false,
  String variant = '',
  int page = 1,
  String? urlOverride,
}) async {
  switch (mode) {
    case StreamingBrowseMode.newStreams:
      final Set<String> filters = variant
          .split(',')
          .map((f) => f.trim())
          .where(
            (f) => const {'gaming', 'multistream', 'commissions'}.contains(f),
          )
          .toSet();
      try {
        final List<StreamingEntry> entries = await fetchPicartoExplore(
          source,
          dio: dio,
          filters: filters,
          page: page,
          nsfwAllowed: nsfwAllowed,
        );
        if (entries.isNotEmpty || filters.isNotEmpty || page > 1) {
          return entries;
        }
      } on Object {
        if (filters.isNotEmpty) rethrow;
        // Guest-proven online API stays the fallback
        // for the unfiltered Home (§662).
      }
      return _browsePicarto(source, dio: dio);
    case StreamingBrowseMode.follows:
      if (!source.isSignedIn) {
        throw StateError(
          'Sign in on Picarto to see Following. '
          'Subscriptions keeps your local creators '
          'without an account.',
        );
      }
      if (variant == 'manageFollows') {
        final List<StreamingEntry> followed = await fetchPicartoFollowingList(
          source,
          dio: dio,
        );
        if (followed.isEmpty) {
          throw StateError(
            'Picarto says you are not following any '
            'channel yet. Follow one on the site and it '
            'will show here.',
          );
        }
        // Live first, then the rest of the list.
        return [
          ...followed.where((e) => e.isLive),
          ...followed.where((e) => !e.isLive),
        ];
      }
      final List<StreamingEntry> live = await fetchPicartoExplore(
        source,
        dio: dio,
        filters: const {'following'},
        page: page,
        nsfwAllowed: nsfwAllowed,
      );
      if (live.isNotEmpty || page > 1) return live;
      // The HAR only captured following combined with
      // every other filter (empty intersection). If the
      // lone Siguiendo filter answers empty, the
      // following list's online channels are the same
      // section, never a faked feed.
      final List<StreamingEntry> followed = await fetchPicartoFollowingList(
        source,
        dio: dio,
      );
      final List<StreamingEntry> online = followed
          .where((e) => e.isLive)
          .toList();
      if (online.isNotEmpty) return online;
      throw StateError(
        followed.isEmpty
            ? 'Picarto says you are not following any '
                  'channel yet. Manage follows shows your '
                  'list once you follow someone.'
            : 'None of the channels you follow on '
                  'Picarto is live right now. Manage '
                  'follows shows the full list.',
      );
    case StreamingBrowseMode.recommended:
      if (!source.isSignedIn) {
        throw StateError(
          'Sign in on Picarto to see Recommended '
          'channels for your account.',
        );
      }
      final String userId = await fetchPicartoUserId(source, dio: dio);
      final Dio client = dio ?? streamingDio();
      final Response<Object?> response = await client.get<Object?>(
        'https://ptvintern.picarto.tv/api/'
        'recommended-channels/$userId',
        queryParameters: {
          'first': 10,
          if (nsfwAllowed) 'filter_params[adult]': 'true',
        },
        options: Options(
          headers: picartoApiHeaders(source),
          validateStatus: (_) => true,
        ),
      );
      if ((response.statusCode ?? 500) >= 400) {
        throw StateError(
          'Picarto Recommended answered HTTP '
          '${response.statusCode}. '
          '${picartoReconnectHint(source)}',
        );
      }
      final List<StreamingEntry> entries = parsePicartoOnline(
        response.data,
        source,
      );
      return nsfwAllowed
          ? entries
          : entries.where((e) => !e.nsfw || source.nsfw).toList();
    case StreamingBrowseMode.clips:
      return fetchPicartoClips(
        source,
        dio: dio,
        page: page,
        nsfwAllowed: nsfwAllowed,
      );
    case StreamingBrowseMode.categories:
      final Uri? opened = Uri.tryParse(urlOverride ?? '');
      final String categoryName =
          opened?.queryParameters['category_name'] ?? '';
      final String categoryId = opened?.queryParameters['category_id'] ?? '';
      if (categoryName.isEmpty && categoryId.isEmpty) {
        return fetchPicartoCategoryFolders(
          source,
          dio: dio,
          nsfwAllowed: nsfwAllowed,
        );
      }
      // Opened category: explore with the category
      // filter (debuts proves filter_params[category]);
      // if the endpoint ignores it, rows that do not
      // match are dropped locally, and an empty answer
      // falls back to filtering the online list (§801).
      try {
        final List<StreamingEntry> entries = await fetchPicartoExplore(
          source,
          dio: dio,
          page: page,
          categoryId: categoryId,
          nsfwAllowed: nsfwAllowed,
        );
        final List<StreamingEntry> matching = categoryName.isEmpty
            ? entries
            : entries
                  .where(
                    (e) =>
                        e.category.toLowerCase() == categoryName.toLowerCase(),
                  )
                  .toList();
        if (matching.isNotEmpty || page > 1) return matching;
      } on Object {
        if (page > 1) rethrow;
      }
      final List<StreamingEntry> live = await _browsePicarto(source, dio: dio);
      return live
          .where((e) => e.category.toLowerCase() == categoryName.toLowerCase())
          .toList();
    default:
      throw StateError('${mode.name} is not a Picarto section.');
  }
}

/// §866: category folders from languages-categories
/// (real ids + online counts), falling back to
/// grouping the online list (§774) if it fails.
Future<List<StreamingEntry>> fetchPicartoCategoryFolders(
  StreamingSource source, {
  Dio? dio,
  bool nsfwAllowed = false,
}) async {
  try {
    final Dio client = dio ?? streamingDio();
    final Response<Object?> response = await client.get<Object?>(
      'https://ptvintern.picarto.tv/api/languages-categories',
      options: Options(
        headers: picartoApiHeaders(source),
        validateStatus: (_) => true,
      ),
    );
    if ((response.statusCode ?? 500) < 400) {
      final List<StreamingEntry> folders = parsePicartoCategoryFolders(
        response.data,
        source,
        nsfwAllowed: nsfwAllowed,
      );
      if (folders.isNotEmpty) return folders;
    }
  } on Object {
    // Fall through to the online-list grouping.
  }
  final List<StreamingEntry> live = await _browsePicarto(source, dio: dio);
  return picartoCategoryFolders(live, source);
}

List<StreamingEntry> parsePicartoCategoryFolders(
  Object? data,
  StreamingSource source, {
  bool nsfwAllowed = false,
}) {
  final Object? body = _jsonBody(data);
  final Object? categories = body is Map ? body['categories'] : null;
  final List<Map<dynamic, dynamic>> rows = _mapRows(categories, const [])
    ..sort((a, b) {
      final num av = a['online_channels'] is num
          ? a['online_channels'] as num
          : 0;
      final num bv = b['online_channels'] is num
          ? b['online_channels'] as num
          : 0;
      return bv.compareTo(av);
    });
  return [
    for (final Map<dynamic, dynamic> row in rows)
      if (_pick(row, const ['label', 'name']).isNotEmpty &&
          (nsfwAllowed ||
              !const {
                'adult',
                'hentai',
              }.contains(_pick(row, const ['label', 'name']).toLowerCase())))
        StreamingEntry(
          title: _pick(row, const ['label', 'name']),
          url:
              'https://picarto.tv/explore/categories'
              '/${_pick(row, const ['id'])}'
              '/${Uri.encodeComponent(_pick(row, const ['label', 'name']))}'
              '?category_name='
              '${Uri.encodeComponent(_pick(row, const ['label', 'name']))}'
              '&category_id=${_pick(row, const ['id'])}',
          isFolder: true,
          author: 'Picarto',
          category: '${row['online_channels'] ?? 0} live',
          nsfw:
              source.nsfw ||
              const {
                'adult',
                'hentai',
              }.contains(_pick(row, const ['label', 'name']).toLowerCase()),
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
  // §1248: literal `golive+<channel>` like the site
  // player (intermittent per stream per Okami
  // 16:53 CST, %2B not proven cause alone).
  return 'https://$host/stream/hls/'
      '${picartoHlsStreamNamePath(streamName)}/index.m3u8';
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

/// §751: Picarto search (search?q= / tag search?q=&
/// tag=true defined §721) over the official online
/// API: live channels whose name, title, category or
/// tags match; an exact channel name also resolves
/// through channel/name. Never scraped SPA assets.
Future<List<StreamingEntry>> _searchPicarto(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final bool tag = query.toLowerCase().startsWith('tag:');
  final String term = (tag ? query.substring(4) : query).trim();
  final String needle = term.toLowerCase();
  final Dio client = dio ?? streamingDio();
  final Options options = Options(
    headers: {
      'Accept': 'application/json',
      if (streamingTokenSecret(source).isNotEmpty)
        'Authorization': 'Bearer ${streamingTokenSecret(source)}',
    },
    validateStatus: (_) => true,
  );
  final Response<Object?> response = await client.get<Object?>(
    'https://api.picarto.tv/api/v1/online',
    queryParameters: {'adult': source.nsfw, 'gaming': false},
    options: options,
  );
  final List<StreamingEntry> live = parsePicartoOnline(response.data, source);
  bool matches(StreamingEntry entry) {
    final String haystack = '${entry.title} ${entry.author} ${entry.category}'
        .toLowerCase();
    return tag
        ? entry.category.toLowerCase() == needle ||
              haystack.split(RegExp(r'[^a-z0-9]+')).contains(needle)
        : haystack.contains(needle);
  }

  final List<StreamingEntry> found = live.where(matches).toList();
  if (found.isEmpty && !tag) {
    // Exact channel (may be offline): channel/name.
    final Response<Object?> channel = await client.get<Object?>(
      'https://api.picarto.tv/api/v1/channel/name/'
      '${Uri.encodeComponent(term)}',
      options: options,
    );
    found.addAll(parsePicartoOnline(channel.data, source));
  }
  if (found.isEmpty) {
    throw StateError(
      'Picarto answered without live channels matching '
      '"$term". Try another search.',
    );
  }
  return found;
}

/// §774: Picarto category folders from the online
/// list's real categories, with live counts.
List<StreamingEntry> picartoCategoryFolders(
  List<StreamingEntry> live,
  StreamingSource source,
) {
  final Map<String, List<StreamingEntry>> byCategory = {};
  for (final StreamingEntry entry in live) {
    final String category = entry.category.trim();
    if (category.isEmpty) continue;
    byCategory.putIfAbsent(category, () => []).add(entry);
  }
  final List<MapEntry<String, List<StreamingEntry>>> sorted =
      byCategory.entries.toList()
        ..sort((a, b) => b.value.length.compareTo(a.value.length));
  return [
    for (final MapEntry<String, List<StreamingEntry>> group in sorted)
      StreamingEntry(
        title: group.key,
        url:
            'https://picarto.tv/explore/categories'
            '?category_name=${Uri.encodeComponent(group.key)}',
        isFolder: true,
        thumbnailUrl: group.value.first.thumbnailUrl,
        author: 'Picarto',
        category: '${group.value.length} live',
        nsfw: source.nsfw,
      ),
  ];
}

/// §774/§802: Picarto clip/video rows. The channel
/// payload carries no videos[] (Okami 2026-12-20:
/// «without clips from the live channels»); the
/// official API's channel-videos route answers a bare
/// list of {title, file, duration, views, adult} rows
/// (Video model in the public API wrappers), sometimes
/// wrapped in videos/data. A row opens its video page
/// when it carries an id, else its file.
List<StreamingEntry> picartoClipEntries(
  Object? data,
  StreamingSource source,
  String channel,
) {
  final Object? body = _jsonBody(data);
  final Object? videos = body is Map
      ? (body['videos'] ?? body['data'] ?? body['results'])
      : body;
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(videos, const []))
      if (_pick(row, const ['title', 'name']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['title', 'name']),
          url: _pick(row, const ['url']).isNotEmpty
              ? _pick(row, const ['url'])
              : _pick(row, const ['id', 'video_id']).isNotEmpty
              ? 'https://picarto.tv/${Uri.encodeComponent(channel)}'
                    '/videos/${Uri.encodeComponent(_pick(row, const ['id', 'video_id']))}'
              : _pick(row, const ['file']).isNotEmpty
              ? _pick(row, const ['file'])
              : 'https://picarto.tv/${Uri.encodeComponent(channel)}/profile/videos',
          thumbnailUrl: _pick(row, const [
            'thumbnail',
            'thumbnail_url',
            'preview',
            'image',
            'video_recording_image_url',
          ]),
          author: _pick(row, const ['channel', 'name_channel']).isNotEmpty
              ? _pick(row, const ['channel', 'name_channel'])
              : channel,
          category: 'Clip',
          nsfw: source.nsfw || _truthy(row['adult']),
        ),
  ];
}

Future<List<StreamingEntry>> fetchPicartoClips(
  StreamingSource source, {
  Dio? dio,
  int page = 1,
  bool nsfwAllowed = false,
}) async {
  // §866: Clips is explore/videos — explore type=video
  // recordings, paginated 40 at a time (HAR). The
  // §802 live-channel videos route stays the fallback
  // if explore answers empty/fails on page 1.
  try {
    final List<StreamingEntry> recordings = await fetchPicartoExplore(
      source,
      dio: dio,
      page: page,
      type: 'video',
      nsfwAllowed: nsfwAllowed,
    );
    if (recordings.isNotEmpty || page > 1) return recordings;
  } on Object {
    if (page > 1) rethrow;
  }
  final List<StreamingEntry> live = await _browsePicarto(source, dio: dio);
  final Dio client = dio ?? streamingDio();
  final Options options = Options(
    headers: {
      'Accept': 'application/json',
      if (streamingTokenSecret(source).isNotEmpty)
        'Authorization': 'Bearer ${streamingTokenSecret(source)}',
    },
    validateStatus: (_) => true,
  );
  final List<StreamingEntry> clips = [];
  for (final StreamingEntry channel in live.take(12)) {
    try {
      final Response<Object?> response = await client.get<Object?>(
        'https://api.picarto.tv/api/v1/channel/name/'
        '${Uri.encodeComponent(channel.author)}/videos',
        options: options,
      );
      if ((response.statusCode ?? 500) < 400) {
        clips.addAll(picartoClipEntries(response.data, source, channel.author));
      }
    } on Object {
      continue;
    }
    if (clips.length >= 40) break;
  }
  if (clips.isEmpty) {
    throw StateError(
      'Picarto answered without clips right now. '
      'Nothing is faked meanwhile.',
    );
  }
  return nsfwAllowed
      ? clips
      : clips.where((e) => !e.nsfw || source.nsfw).toList();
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

/// §742: site asset URLs (favicon, JS/CSS bundles,
/// opensearch, fonts, manifests) are never posts, in
/// any source that scrapes HTML listings.
bool streamingUrlIsSiteAsset(Uri uri) {
  final String host = uri.host.toLowerCase();
  final String path = uri.path.toLowerCase();
  final String file = path.split('/').last;
  if (host.startsWith('assets.') ||
      host.startsWith('static.') ||
      host.contains('.cdn.') ||
      path.contains('/assets/') ||
      file.startsWith('favicon') ||
      file.startsWith('opensearch') ||
      file.startsWith('manifest')) {
    return true;
  }
  const Set<String> assetExtensions = {
    'js',
    'css',
    'xml',
    'json',
    'ico',
    'svg',
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'woff',
    'woff2',
    'ttf',
    'otf',
    'map',
    'txt',
    'webmanifest',
  };
  final int dot = file.lastIndexOf('.');
  return dot > 0 && assetExtensions.contains(file.substring(dot + 1));
}

/// §742: Twitch search results are real channels (live
/// ones flagged) from Helix search/channels, the same
/// OAuth session §741 requires. A website-session-only
/// account gets an honest reconnect message, never
/// scraped assets dressed as posts.
List<StreamingEntry> parseTwitchSearchChannels(
  Object? data,
  StreamingSource source,
) {
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(data, const ['data']))
      if (_pick(row, const ['broadcaster_login']).isNotEmpty)
        StreamingEntry(
          title: [
            _pick(row, const ['display_name', 'broadcaster_login']),
            _pick(row, const ['title']),
          ].where((part) => part.isNotEmpty).join(' — '),
          url:
              'https://www.twitch.tv/'
              '${Uri.encodeComponent(_pick(row, const ['broadcaster_login']))}',
          thumbnailUrl: _pick(row, const ['thumbnail_url']),
          nsfw: source.nsfw,
          isLive: _truthy(row['is_live']),
          author: _pick(row, const ['display_name', 'broadcaster_login']),
          creatorId: _pick(row, const ['id']),
          category: _pick(row, const ['game_name']),
        ),
  ];
}

Future<List<StreamingEntry>> _searchTwitch(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final String token = streamingTokenSecret(source);
  if (token.isEmpty) {
    throw StateError(
      'Twitch search needs the OAuth sign-in; Twitch '
      'has no guest mode. Reconnect Twitch in Edit '
      'account and try again.',
    );
  }
  final bool tagSearch = query.toLowerCase().startsWith('tag:');
  final String term = tagSearch ? query.substring(4).trim() : query;
  if (term.isEmpty) {
    throw StateError('Type a Twitch tag after tag: to search.');
  }
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    'https://api.twitch.tv/helix/search/channels',
    queryParameters: {
      'query': term,
      'first': 50,
      if (tagSearch) 'live_only': true,
    },
    options: Options(
      headers: {
        'Authorization': 'Bearer $token',
        'Client-Id': twitchOAuthClientId,
      },
      validateStatus: (_) => true,
    ),
  );
  if (response.statusCode == 401) {
    throw StateError(
      'Twitch rejected the saved sign-in (401). '
      'Reconnect Twitch in Edit account and try again.',
    );
  }
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Twitch search failed (${response.statusCode}). '
      'Try again in a moment.',
    );
  }
  final List<StreamingEntry> entries = parseTwitchSearchChannels(
    response.data,
    source,
  );
  if (entries.isEmpty) {
    throw StateError(
      'Twitch answered without channels for "$term". '
      'Try another search.',
    );
  }
  return entries;
}

/// §797 (Okami 2026-12-20 09:52 CST): searching
/// inside Twitch Videos/Clips gave the normal
/// channel search. Twitch allows tag/category search
/// in Videos and Clips: resolve the term to a Helix
/// category, then list that category's videos or
/// clips only — never channels, never general Search.
/// §828 (Okami 2026-12-20 16:07 CST: «Al buscar en
/// videos sigue apareciendo la busqueda normal»):
/// §797 wired the tag route, but submitting a search
/// forced the page back to Home (newStreams), so the
/// Clips branch was never reached and the general
/// channel search answered. Searching inside Twitch
/// Videos/Clips stays in that section.
StreamingBrowseMode streamingSearchModeAfterSubmit(
  StreamingSourceKind kind,
  StreamingBrowseMode current,
) =>
    // §842 (Okami 2026-12-21 09:01 CST: «Si busco en
    // categorias me muestra streams y no categorias»;
    // 09:02: «Debe mostrar categorias filtradas por
    // tags cuando se busque en categorias»): the same
    // §828 class — submitting inside Categories / My
    // Categories forced Home, so the general stream
    // search answered. Category search stays in
    // Categories on every source and shows categories
    // filtered by the term, never streams.
    current == StreamingBrowseMode.categories ||
        current == StreamingBrowseMode.myCategories
    ? current
    : kind == StreamingSourceKind.twitch && current == StreamingBrowseMode.clips
    ? StreamingBrowseMode.clips
    : StreamingBrowseMode.newStreams;

/// §842: category folders from Helix category rows
/// (games/top and search/categories share the shape).
List<StreamingEntry> parseTwitchCategoryRows(
  Object? data,
  StreamingSource source,
) {
  final Object? body = _jsonBody(data);
  final Object? rows = body is Map ? body['data'] : null;
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(rows, const []))
      if (_pick(row, const ['name']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['name']),
          url:
              'https://www.twitch.tv/directory/category/'
              '${Uri.encodeComponent(_pick(row, const ['name']).toLowerCase().replaceAll(' ', '-'))}'
              '?game_id=${Uri.encodeComponent(_pick(row, const ['id']))}',
          isFolder: true,
          thumbnailUrl: _pick(row, const [
            'box_art_url',
          ]).replaceAll('{width}', '285').replaceAll('{height}', '380'),
          author: 'Twitch',
          creatorId: _pick(row, const ['id']),
          category: 'Category',
          nsfw: source.nsfw,
        ),
  ];
}

bool streamingCategoryMatchesQuery(StreamingEntry entry, String query) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return entry.title.toLowerCase().contains(q) ||
      entry.category.toLowerCase().contains(q);
}

/// §842: searching inside Categories shows categories
/// filtered by the term/tag, never streams. Twitch
/// asks Helix search/categories (the top-50 list alone
/// would miss most terms); Kick keeps only the
/// category folders of its search API; My Categories
/// filters the followed list; every other source
/// filters its own defined Categories folders.
Future<List<StreamingEntry>> searchStreamingCategories(
  StreamingSource source,
  String query, {
  bool myCategories = false,
  Dio? dio,
}) async {
  final String term = query
      .trim()
      .replaceFirst(RegExp(r'^tag:', caseSensitive: false), '')
      .trim();
  if (term.isEmpty) {
    return browseStreamingDefinedSection(
      source,
      myCategories
          ? StreamingBrowseMode.myCategories
          : StreamingBrowseMode.categories,
      dio: dio,
    );
  }
  if (source.kind == StreamingSourceKind.twitch && !myCategories) {
    final String token = streamingTokenSecret(source);
    if (token.isEmpty) {
      throw StateError(
        'Twitch Categories search needs the OAuth '
        'sign-in; Twitch has no guest mode. Reconnect '
        'Twitch in Edit account and try again.',
      );
    }
    final Response<Object?> response = await (dio ?? streamingDio())
        .get<Object?>(
          'https://api.twitch.tv/helix/search/categories',
          queryParameters: {'query': term, 'first': 50},
          options: Options(
            headers: {
              'Authorization': 'Bearer $token',
              'Client-Id': twitchOAuthClientId,
            },
            validateStatus: (_) => true,
          ),
        );
    if ((response.statusCode ?? 500) >= 400) {
      throw StateError(
        'Twitch Categories search failed '
        '(${response.statusCode}). Try again.',
      );
    }
    return parseTwitchCategoryRows(response.data, source);
  }
  if (source.kind == StreamingSourceKind.kick && !myCategories) {
    final List<StreamingEntry> found = await _searchKick(
      source,
      term,
      dio: dio,
    );
    return [
      for (final StreamingEntry e in found)
        if (e.isFolder) e,
    ];
  }
  final List<StreamingEntry> folders = await browseStreamingDefinedSection(
    source,
    myCategories
        ? StreamingBrowseMode.myCategories
        : StreamingBrowseMode.categories,
    dio: dio,
  );
  return [
    for (final StreamingEntry e in folders)
      if (streamingCategoryMatchesQuery(e, term)) e,
  ];
}

Future<List<StreamingEntry>> searchTwitchVideosClips(
  StreamingSource source,
  String query, {
  required bool videos,
  Dio? dio,
}) async {
  final String token = streamingTokenSecret(source);
  if (token.isEmpty) {
    throw StateError(
      'Twitch Videos/Clips search needs the OAuth '
      'sign-in; Twitch has no guest mode. Reconnect '
      'Twitch in Edit account and try again.',
    );
  }
  final String term = query
      .trim()
      .replaceFirst(RegExp(r'^tag:', caseSensitive: false), '')
      .trim();
  final Dio client = dio ?? streamingDio();
  final Options options = Options(
    headers: {
      'Authorization': 'Bearer $token',
      'Client-Id': twitchOAuthClientId,
    },
    validateStatus: (_) => true,
  );
  final Response<Object?> categories = await client.get<Object?>(
    'https://api.twitch.tv/helix/search/categories',
    queryParameters: {'query': term, 'first': 5},
    options: options,
  );
  if ((categories.statusCode ?? 500) >= 400) {
    throw StateError(
      'Twitch tag search failed '
      '(${categories.statusCode}). Try again.',
    );
  }
  final List<Map<dynamic, dynamic>> rows = _mapRows(categories.data, const [
    'data',
  ]);
  if (rows.isEmpty) {
    throw StateError(
      'Twitch has no tag/category «$term» for '
      '${videos ? 'Videos' : 'Clips'}.',
    );
  }
  final String gameId = _pick(rows.first, const ['id']);
  final String gameName = _pick(rows.first, const ['name']);
  final Response<Object?> response = await client.get<Object?>(
    videos
        ? 'https://api.twitch.tv/helix/videos'
        : 'https://api.twitch.tv/helix/clips',
    queryParameters: {'game_id': gameId, 'first': 20},
    options: options,
  );
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Twitch ${videos ? 'Videos' : 'Clips'} tag '
      'search failed (${response.statusCode}).',
    );
  }
  final List<StreamingEntry> entries = videos
      ? parseTwitchVideos(response.data, source, gameName)
      : parseTwitchClips(response.data, source, gameName);
  if (entries.isEmpty) {
    throw StateError(
      'Twitch answered without '
      '${videos ? 'videos' : 'clips'} for «$term».',
    );
  }
  return entries;
}

/// §749: followed categories from the HAR operation
/// FollowingGames_CurrentUser (twitch-following.har).
/// Helix has no followed-games endpoint, so this uses
/// the same persisted GraphQL the site itself loads,
/// with the §741 OAuth token (like the §697 follow
/// writes). No token = honest reconnect error, never
/// scraped "following" cards.
List<StreamingEntry> parseTwitchFollowedCategories(
  Object? data,
  StreamingSource source,
) {
  final Object? body = _jsonBody(data);
  final Object? root = body is List && body.isNotEmpty ? body.first : body;
  final Object? currentUser = root is Map
      ? (root['data'] is Map ? (root['data'] as Map)['currentUser'] : null)
      : null;
  final Object? followed = currentUser is Map
      ? currentUser['followedGames']
      : null;
  return [
    for (final Map<dynamic, dynamic> row in _mapRows(followed, const ['nodes']))
      if (_pick(row, const ['slug', 'name']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['displayName', 'name']),
          url:
              'https://www.twitch.tv/directory/category/'
              '${Uri.encodeComponent(_pick(row, const ['slug']))}'
              '?game_id=${Uri.encodeComponent(_pick(row, const ['id']))}',
          isFolder: true,
          thumbnailUrl: _pick(row, const ['boxArtURL', 'box_art_url']),
          author: 'Twitch',
          creatorId: _pick(row, const ['id']),
          category: () {
            final int viewers =
                int.tryParse('${row['viewersCount'] ?? ''}') ?? 0;
            return viewers > 0 ? '$viewers viewers' : 'Category';
          }(),
          nsfw: source.nsfw,
        ),
  ];
}

/// §772: Twitch Categories from Helix games/top.
Future<List<StreamingEntry>> fetchTwitchCategories(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String token = streamingTokenSecret(source);
  if (token.isEmpty) {
    throw StateError(
      'Twitch Categories needs the OAuth sign-in; '
      'Twitch has no guest mode. Reconnect Twitch in '
      'Edit account and try again.',
    );
  }
  final Response<Object?> response = await (dio ?? streamingDio()).get<Object?>(
    'https://api.twitch.tv/helix/games/top?first=50',
    options: Options(
      headers: {
        'Authorization': 'Bearer $token',
        'Client-Id': twitchOAuthClientId,
      },
      validateStatus: (_) => true,
    ),
  );
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Twitch Categories failed (${response.statusCode}). '
      'Reconnect Twitch in Edit account and try again.',
    );
  }
  return parseTwitchCategoryRows(response.data, source);
}

Future<List<StreamingEntry>> fetchTwitchFollowedCategories(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String token = streamingTokenSecret(source);
  if (token.isEmpty) {
    throw StateError(
      'My Categories needs the Twitch OAuth sign-in; '
      'Twitch has no guest mode. Reconnect Twitch in '
      'Edit account and try again.',
    );
  }
  final Response<Object?> response = await (dio ?? streamingDio())
      .post<Object?>(
        'https://gql.twitch.tv/gql',
        // §772: the persisted hash answered 400 on
        // device; send the full query text instead.
        data: {
          'operationName': 'FollowingGames_CurrentUser',
          'query':
              'query FollowingGames_CurrentUser(\$limit: Int, '
              '\$type: FollowedGamesType) { currentUser { '
              'followedGames(first: \$limit, type: \$type) { '
              'nodes { id slug displayName name boxArtURL '
              'viewersCount } } } }',
          'variables': {'limit': 100, 'type': 'LIVE'},
        },
        options: Options(
          headers: {
            'Authorization': 'Bearer $token',
            'Client-Id': twitchOAuthClientId,
            'Content-Type': 'application/json',
          },
          validateStatus: (_) => true,
        ),
      );
  if (response.statusCode == 401 || response.statusCode == 403) {
    throw StateError(
      'Twitch rejected the saved sign-in '
      '(${response.statusCode}). Reconnect Twitch in '
      'Edit account and try again.',
    );
  }
  if ((response.statusCode ?? 500) >= 400) {
    throw StateError(
      'Twitch My Categories failed '
      '(${response.statusCode}). Try again in a moment.',
    );
  }
  final Object? body = _jsonBody(response.data);
  if (body is Map && body['errors'] != null) {
    throw StateError(
      'Twitch refused My Categories; reconnect Twitch '
      'sign-in and try again.',
    );
  }
  return parseTwitchFollowedCategories(response.data, source);
}

/// §750: Twitch Videos are real Helix VODs from the
/// channels live now (followed first when the account
/// follows someone live), with thumbnails and authors.
/// The directory SPA scrape that returned favicon
/// assets as cards is gone for Videos; Clips keeps
/// loading as it already did (Okami 2026-12-19).
Future<List<StreamingEntry>> fetchTwitchVideos(
  StreamingSource source, {
  Dio? dio,
}) async {
  final String token = streamingTokenSecret(source);
  if (token.isEmpty) {
    throw StateError(
      'Twitch Videos needs the OAuth sign-in; Twitch '
      'has no guest mode. Reconnect Twitch in Edit '
      'account and try again.',
    );
  }
  final Dio client = dio ?? streamingDio();
  final Options options = Options(
    headers: {
      'Authorization': 'Bearer $token',
      'Client-Id': twitchOAuthClientId,
    },
    validateStatus: (_) => true,
  );
  Future<List<StreamingEntry>> liveStreams(bool followed) async {
    final Response<Object?> r = await client.get<Object?>(
      followed
          ? 'https://api.twitch.tv/helix/streams/followed'
          : 'https://api.twitch.tv/helix/streams',
      queryParameters: {
        'first': 20,
        if (followed) 'user_id': source.username.trim(),
      },
      options: options,
    );
    if (r.statusCode == 401) {
      throw StateError(
        'Twitch rejected the saved sign-in (401). '
        'Reconnect Twitch in Edit account and try again.',
      );
    }
    if ((r.statusCode ?? 500) >= 400) return const [];
    return parseTwitchStreams(r.data, source);
  }

  List<StreamingEntry> live = source.username.trim().isEmpty
      ? const []
      : await liveStreams(true);
  if (live.isEmpty) live = await liveStreams(false);
  final List<StreamingEntry> videos = [];
  final Set<String> seenChannels = {};
  for (final StreamingEntry stream in live) {
    final String channelId = stream.creatorId.trim();
    if (channelId.isEmpty || !seenChannels.add(channelId)) continue;
    if (seenChannels.length > 5) break;
    final Response<Object?> r = await client.get<Object?>(
      'https://api.twitch.tv/helix/videos',
      queryParameters: {'user_id': channelId, 'first': 10},
      options: options,
    );
    if ((r.statusCode ?? 500) >= 400) continue;
    videos.addAll(parseTwitchVideos(r.data, source, stream.author));
  }
  if (videos.isEmpty) {
    throw StateError(
      'Twitch answered without videos right now. '
      'Try again in a moment.',
    );
  }
  return videos;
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
/// §833: the shared helper owns the official forms —
/// live/VOD on player.twitch.tv (VOD id with its `v`
/// prefix), clips on clips.twitch.tv/embed; the old
/// `player.twitch.tv/?clip=…` form is not a valid
/// argument set and Twitch refused searched clips
/// (Okami 2026-12-20 21:21 CST). No HLS is scraped
/// and no mp4 is faked.
String twitchEmbedUrl(String channel) => twitchOfficialEmbedUrl(
  'https://www.twitch.tv/${Uri.encodeComponent(channel)}',
)!;

/// §698: official embed for a Twitch VOD/clip URL from
/// a channel profile or a Videos/Clips search; null for
/// a plain channel page (that is the live embed).
String? twitchVodClipEmbedUrl(String url) {
  final String? embed = twitchOfficialEmbedUrl(url);
  if (embed == null || embed.contains('channel=')) return null;
  return embed;
}

Future<List<StreamingEntry>> _browseTwitch(
  StreamingSource source, {
  Dio? dio,
  bool follows = false,
  String? path,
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
      // §749: a followed-category folder opens that
      // category's live streams (game_id rides in the
      // folder URL), never the whole directory again.
      if (!follows && (path ?? '').contains('game_id='))
        'game_id': Uri.tryParse(path!)?.queryParameters['game_id'] ?? '',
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
          // §773: a numeric id/slug is never a title
          // (playback bar showed a bare number).
          title:
              [
                    _pick(row, const ['username', 'channel_slug', 'slug']),
                    if (row['channel'] is Map)
                      _pick(row['channel'] as Map, const [
                        'username',
                        'name',
                        'slug',
                      ]),
                    _pick(row, const [
                      'stream_title',
                      'title',
                      'session_title',
                    ]),
                  ]
                  .where(
                    (part) =>
                        part.isNotEmpty &&
                        !RegExp(r'^\d+$').hasMatch(part.trim()),
                  )
                  .join(' — '),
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
        'clips',
        'videos',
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

/// §773 (Okami 2026-12-20 00:40 CST): Kick My
/// Categories and Following answered 403 with the
/// saved session — kick.com/api bot-checks the bare
/// mobile agent. The HAR requests carry a desktop
/// browser agent plus x-app-platform/sec-ch-ua.
/// §827 (Okami 2026-12-20 16:05 CST: «Kick sigue sin
/// funcionar, pero hubo una build donde si funciono»,
/// 403 even guest): §773's desktop shape claimed
/// sec-fetch-site same-origin for web.kick.com /
/// search.kick.com calls issued from kick.com and
/// sent no Origin — fetch metadata no real browser
/// produces (HAR kick-home: Origin https://kick.com,
/// sec-fetch-site same-site, display_language=es).
/// The bot check flags the inconsistency. Emit the
/// HAR shape: Origin from the referer and the real
/// fetch-site relation between referer and target.
String kickFetchSite(String referer, String? url) {
  final Uri? from = Uri.tryParse(referer);
  final Uri? to = url == null ? null : Uri.tryParse(url);
  if (from == null || to == null || to.host.isEmpty) {
    return 'same-origin';
  }
  if (from.host == to.host) return 'same-origin';
  String registrable(String host) {
    final List<String> parts = host.split('.');
    return parts.length <= 2 ? host : parts.sublist(parts.length - 2).join('.');
  }

  return registrable(from.host) == registrable(to.host)
      ? 'same-site'
      : 'cross-site';
}

Map<String, String> kickApiHeaders(
  StreamingSource source,
  String referer, {
  String? url,
}) {
  final Uri? ref = Uri.tryParse(referer);
  return {
    ...kickAuthHeaders(source),
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36',
    'Referer': referer,
    if (ref != null && ref.host.isNotEmpty)
      'Origin': '${ref.scheme}://${ref.host}',
    'Accept': 'application/json',
    'Accept-Language': 'es-MX,es-US;q=0.9,es;q=0.8,en-US;q=0.7,en;q=0.6',
    // §848 HAR kick-home: every Home XHR carries it.
    'Cache-Control': 'max-age=0',
    'x-app-platform': 'web',
    'sec-ch-ua': '"Chromium";v="131", "Google Chrome";v="131"',
    'sec-ch-ua-mobile': '?0',
    'sec-ch-ua-platform': '"Windows"',
    'sec-fetch-dest': 'empty',
    'sec-fetch-mode': 'cors',
    'sec-fetch-site': kickFetchSite(referer, url),
  };
}

/// §803 (Okami 2026-12-20: «Ya no carga kick», Home
/// 403 signed in): Kick's bot check rejects the saved
/// cookie form on public routes. A public route must
/// not die blaming the sign-in: retry the same route
/// guest (browser headers, no cookie/token) before
/// giving up. Account-only routes (Following, My
/// Categories) never use this — guest there would fake
/// an empty account.
Future<Response<Object?>> kickPublicGet(
  StreamingSource source,
  String url, {
  required String referer,
  Map<String, Object?>? queryParameters,
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
  Response<Object?> response = await client.get<Object?>(
    url,
    queryParameters: queryParameters,
    options: Options(
      headers: kickApiHeaders(source, referer, url: url),
      validateStatus: (_) => true,
    ),
  );
  if ((response.statusCode == 401 || response.statusCode == 403) &&
      source.secret.trim().isNotEmpty) {
    final StreamingSource guest = source.copyWith(secret: '');
    response = await client.get<Object?>(
      url,
      queryParameters: queryParameters,
      options: Options(
        headers: kickApiHeaders(guest, referer, url: url),
        validateStatus: (_) => true,
      ),
    );
  }
  if (response.statusCode == 401 || response.statusCode == 403) {
    final Object? data = await kickWebViewJson(
      url,
      queryParameters: queryParameters,
    );
    if (data != null) {
      return Response<Object?>(
        requestOptions: response.requestOptions,
        statusCode: 200,
        data: data,
      );
    }
  }
  return response;
}

/// §840 (Okami 2026-12-21 08:56 CST, Kick Home 403
/// even guest on §837): the §827 WebView fallback
/// fetched without the HAR's `x-app-platform: web`
/// header (every kick-home/search/categories XHR
/// carries it; the preflight even lists it), so the
/// site's own XHR shape was incomplete and the bot
/// check answered the fallback exactly like plain
/// HTTP. It also ran once, on the challenge page
/// itself when Cloudflare was still solving — the
/// §837 lesson. Two passes with the HAR header; the
/// second mounts on the clearance the first earned.
/// Returns decoded JSON, or null honestly.
Future<Object?> kickWebViewJson(
  String url, {
  Map<String, Object?>? queryParameters,
}) async {
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  final Uri? uri = Uri.tryParse(url);
  if (fetcher == null || uri == null) return null;
  final String full = uri
      .replace(
        queryParameters: queryParameters == null
            ? uri.queryParameters
            : {
                ...uri.queryParameters,
                for (final e in queryParameters.entries) e.key: '${e.value}',
              },
      )
      .toString();
  for (int pass = 0; pass < 2; pass++) {
    try {
      final String text = await fetcher(
        pageUrl: 'https://kick.com/',
        url: full,
        headers: const {'x-app-platform': 'web'},
      ).timeout(const Duration(seconds: 25));
      final Object? data = _jsonBody(text);
      if (data != null) return data;
    } on Object {
      // Second pass on the earned clearance; then the
      // caller's honest 403.
    }
  }
  return null;
}

/// §957 (Okami 2026-12-24 10:35 CST: «Ahora ya no
/// quiere cargar kick y hace rato si cargaba», Home
/// 403 signed in): Kick's bot check cuts in after a
/// working load, and every Retry hammered all three
/// routes (session + guest + hidden session each),
/// keeping the check hot. Last good Home is kept in
/// memory and served while Kick refuses, with a
/// one-minute cooldown before asking again; the
/// error no longer asks for the Home HAR Okami
/// already supplied (§848) and speaks Spanish.
final Map<String, ({List<StreamingEntry> live, DateTime at})> _kickHomeCache =
    {};
final Map<String, DateTime> _kickHomeRefusedAt = {};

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

/// §728: Kick's real session proof (Okami 2026-12-19
/// 20:10 CST: guest Kick with Iniciar sesión visible
/// lit the checkmark) — the site's own session route
/// answers a session_id only for a signed-in cookie.
Future<bool> kickSessionAuthenticated(
  Map<String, String> cookies, {
  Dio? dio,
}) async {
  if (cookies.isEmpty) return false;
  try {
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      'https://web.kick.com/api/v1/user/session',
      options: Options(
        headers: {
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
        },
        validateStatus: (_) => true,
      ),
    );
    final Object? body = _jsonBody(r.data);
    final Object? data = body is Map ? body['data'] : null;
    return (r.statusCode ?? 500) < 400 &&
        data is Map &&
        '${data['session_id'] ?? ''}'.trim().isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// §698: validate a captured Kick web session against
/// the site's own session route (HAR
/// web.kick.com/api/v1/user/session) before it is
/// saved as Signed in. Throws honestly on refusal.
Future<void> kickValidateWebSession(StreamingSource source, {Dio? dio}) async {
  final Map<String, String> cookies = <String, String>{};
  for (final String part in source.secret.split(';')) {
    final int eq = part.indexOf('=');
    if (eq > 0) {
      cookies[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
    }
  }
  final bool ok = await kickSessionAuthenticated(cookies, dio: dio);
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
  String? path,
}) async {
  if (follows) {
    if (source.secret.trim().isEmpty) {
      throw StateError(
        'Kick Following needs sign-in; your saved '
        'source has no session yet.',
      );
    }
    final Response<Object?> r = await (dio ?? streamingDio()).get<Object?>(
      'https://kick.com/api/v2/channels/followed',
      queryParameters: {'limit': 50},
      options: Options(
        headers: kickApiHeaders(
          source,
          'https://kick.com/following',
          url: 'https://kick.com/api/v2/channels/followed',
        ),
        validateStatus: (_) => true,
      ),
    );
    if (r.statusCode == 401 || r.statusCode == 403) {
      // §840: account route, same bot check — the
      // hidden WebView carries the live session (never
      // a guest retry, which would fake empty).
      final Object? data = await kickWebViewJson(
        'https://kick.com/api/v2/channels/followed',
        queryParameters: {'limit': 50},
      );
      if (data != null) return parseKickLivestreams(data, source);
      // §752: never blame/delete a saved session that
      // Edit shows as Signed in; the route rejected
      // this request form.
      throw StateError(
        'Kick rejected the Following request '
        '(${r.statusCode}) with your saved session. '
        'Your session was not deleted; reconnect Kick '
        'in Edit account if it keeps happening.',
      );
    }
    if ((r.statusCode ?? 500) >= 400) {
      throw StateError(
        'Kick Following failed (${r.statusCode}). '
        'Try again in a moment.',
      );
    }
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
  // §848 (HAR kick-home de Okami 2026-12-21 12:44 CST,
  // «el har de la home de kick»): Home's real route is
  // web.kick.com/api/v1/recommendations/livestreams/list
  // ?limit=24&display_language=es (+ cursor/next_cursor
  // pagination), Referer kick.com/, Origin kick.com,
  // x-app-platform web — never the §698 guessed
  // /api/v1/livestreams?sort=viewer_count_desc, which
  // the bot check kept 403ing (§803/§827/§840). The
  // guessed routes stay as fallbacks only.
  // §803: validate + guest retry; a 403 bot check on the
  // cookie form must not kill Home blaming the sign-in.
  final List<({String url, String referer, Map<String, Object?> query})>
  routes = web
      ? const [
          (
            url:
                'https://web.kick.com/api/v1/recommendations/'
                'livestreams/list',
            referer: 'https://kick.com/',
            query: {'limit': 24, 'display_language': 'es'},
          ),
          (
            url: 'https://web.kick.com/api/v1/livestreams',
            referer: 'https://kick.com/',
            query: {
              'limit': 24,
              'sort': 'viewer_count_desc',
              'display_language': 'es',
            },
          ),
          (
            url: 'https://kick.com/api/v2/livestreams',
            referer: 'https://kick.com/browse',
            query: {
              'limit': 24,
              'sort': 'viewer_count_desc',
              'display_language': 'es',
            },
          ),
        ]
      : const [
          (
            url: 'https://api.kick.com/public/v2/livestreams',
            referer: 'https://kick.com/',
            query: {'limit': 50},
          ),
        ];
  final String cacheKey = '${source.name}|${source.baseUrl}';
  final ({List<StreamingEntry> live, DateTime at})? cached =
      _kickHomeCache[cacheKey];
  final DateTime? refusedAt = _kickHomeRefusedAt[cacheKey];
  final bool plainHome = !(path ?? '').contains('category_name=');
  if (plainHome &&
      cached != null &&
      refusedAt != null &&
      DateTime.now().difference(refusedAt) < const Duration(minutes: 1)) {
    Logger('KickHome').info('KickHome leg outcome=stale-cache-cooldown');
    return cached.live;
  }
  Response<Object?>? response;
  List<StreamingEntry> live = const [];
  for (final route in routes) {
    response = await kickPublicGet(
      source,
      route.url,
      referer: route.referer,
      queryParameters: route.query,
      dio: dio,
    );
    live = parseKickLivestreams(response.data, source);
    if (live.isNotEmpty) break;
  }
  if (live.isEmpty) {
    _kickHomeRefusedAt[cacheKey] = DateTime.now();
    if (plainHome && cached != null) {
      Logger('KickHome').info(
        'KickHome leg outcome=stale-cache status='
        '${response?.statusCode}',
      );
      return cached.live;
    }
    Logger('KickHome').info(
      'KickHome leg outcome=refused status='
      '${response?.statusCode}',
    );
    throw StateError(
      'Kick no dejó cargar los canales en vivo '
      '(${response?.statusCode}), ni como invitado. '
      'Tu sesión guardada no se borró. Espera un '
      'minuto y toca Reintentar; si sigue, reconecta '
      'Kick en Editar cuenta.',
    );
  }
  _kickHomeCache[cacheKey] = (live: live, at: DateTime.now());
  _kickHomeRefusedAt.remove(cacheKey);
  // §752: a category folder opens that category's
  // lives, filtered by the category name it carries.
  final String? categoryName = Uri.tryParse(
    path ?? '',
  )?.queryParameters['category_name'];
  if (categoryName != null && categoryName.isNotEmpty) {
    return live
        .where(
          (entry) => entry.category.toLowerCase() == categoryName.toLowerCase(),
        )
        .toList();
  }
  return live;
}

/// §752: Kick category folders from subcategories
/// (name, banner, viewers), shared by Categories and
/// search category results.
List<StreamingEntry> parseKickCategories(Object? data, StreamingSource source) {
  final Object? body = _jsonBody(data);
  final Object? inner = body is Map ? body['data'] : body;
  final List<Map<dynamic, dynamic>> rows = inner is Map
      ? _mapRows(inner, const ['categories'])
      : _mapRows(data, const ['data', 'categories']);
  return [
    for (final Map<dynamic, dynamic> row in rows)
      if (_pick(row, const ['slug', 'name']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['name', 'slug']),
          url:
              'https://kick.com/category/'
              '${Uri.encodeComponent(_pick(row, const ['slug']))}'
              '?category_name=${Uri.encodeComponent(_pick(row, const ['name', 'slug']))}',
          isFolder: true,
          thumbnailUrl: row['banner'] is Map
              ? _pick(row['banner'] as Map, const ['url', 'src'])
              : row['thumbnail'] is Map
              ? _pick(row['thumbnail'] as Map, const ['src', 'url'])
              : _pick(row, const ['banner', 'thumbnail']),
          author: 'Kick',
          category: () {
            final int viewers =
                int.tryParse(
                  '${row['viewers'] ?? row['viewer_count'] ?? ''}',
                ) ??
                0;
            return viewers > 0 ? '$viewers viewers' : 'Category';
          }(),
          nsfw: source.nsfw || _truthy(row['is_mature']),
        ),
  ];
}

Future<List<StreamingEntry>> fetchKickCategories(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Response<Object?> response = await kickPublicGet(
    source,
    'https://kick.com/api/v1/subcategories',
    referer: 'https://kick.com/browse/categories',
    queryParameters: {'limit': 32, 'page': 1},
    dio: dio,
  );
  final List<StreamingEntry> categories = parseKickCategories(
    response.data,
    source,
  );
  if (categories.isEmpty) {
    throw StateError(
      'Kick answered without categories '
      '(${response.statusCode}). Sign in or try again.',
    );
  }
  return categories;
}

/// §752: Kick search via search.kick.com (HAR
/// kick-search): livestreams, channels and categories,
/// never scraped assets.
Future<List<StreamingEntry>> _searchKick(
  StreamingSource source,
  String query, {
  Dio? dio,
}) async {
  final Response<Object?> response = await kickPublicGet(
    source,
    'https://search.kick.com/api/v2/search',
    referer: 'https://kick.com/search',
    queryParameters: {
      'query': query,
      'livestreams_limit': 24,
      'channels_limit': 24,
      'categories_limit': 12,
    },
    dio: dio,
  );
  final Object? body = _jsonBody(response.data);
  final Object? inner = body is Map ? body['data'] : null;
  if (inner is! Map) {
    throw StateError(
      'Kick search answered without results '
      '(${response.statusCode}). Try again.',
    );
  }
  final List<StreamingEntry> found = [
    ...parseKickLivestreams({'data': inner['livestreams']}, source),
    for (final Map<dynamic, dynamic> row in _mapRows(inner, const ['channels']))
      if (_pick(row, const ['slug', 'username']).isNotEmpty)
        StreamingEntry(
          title: _pick(row, const ['username', 'slug']),
          url:
              'https://kick.com/'
              '${Uri.encodeComponent(_pick(row, const ['slug', 'username']))}',
          author: _pick(row, const ['slug', 'username']),
          avatarUrl: _pick(row, const ['profile_picture']),
          thumbnailUrl: _pick(row, const ['profile_picture']),
          isLive: _truthy(row['is_live']),
          nsfw: source.nsfw,
        ),
    ...parseKickCategories(response.data, source),
  ];
  if (found.isEmpty) {
    throw StateError('Kick answered without results for "$query".');
  }
  return found;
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
      // §752: channel info says whether it is live;
      // offline never gets a fake live card that
      // "could not play".
      bool? isLive;
      String avatar = '';
      String liveTitle = '';
      String liveThumb = '';
      try {
        // §840: public route through the shared helper
        // (guest retry + WebView), not bare Dio.
        final Response<Object?> info = await kickPublicGet(
          source,
          'https://kick.com/api/v2/channels/'
          '${Uri.encodeComponent(name)}/info',
          referer: 'https://kick.com/',
          dio: client,
        );
        final Object? body = _jsonBody(info.data);
        if (body is Map) {
          final Object? stream = body['livestream'];
          isLive = stream is Map;
          avatar = _pick(body, const [
            'profile_picture',
            'profile_pic',
            'avatar',
          ]);
          if (body['user'] is Map) {
            avatar = avatar.isEmpty
                ? _pick(body['user'] as Map, const [
                    'profile_picture',
                    'profile_pic',
                  ])
                : avatar;
          }
          if (stream is Map) {
            liveTitle = _pick(stream, const [
              'session_title',
              'title',
              'stream_title',
            ]);
            liveThumb = stream['thumbnail'] is Map
                ? _pick(stream['thumbnail'] as Map, const ['src', 'url'])
                : _pick(stream, const ['thumbnail', 'thumbnail_url']);
          }
        }
      } catch (_) {
        isLive = null;
      }
      final StreamingEntry channelEntry = StreamingEntry(
        title: liveTitle.isEmpty ? name : '$name — $liveTitle',
        url: 'https://kick.com/${Uri.encodeComponent(name)}',
        author: name,
        creatorId: name,
        avatarUrl: avatar,
        thumbnailUrl: liveThumb.isEmpty ? avatar : liveThumb,
        category: isLive == false ? 'Offline' : '',
        isLive: isLive ?? true,
        nsfw: source.nsfw,
      );
      if (!kickHasWebSession(source)) return [channelEntry];
      final List<StreamingEntry> entries = [channelEntry];
      // HAR: web.kick.com/api/v1/clips lists clips with
      // their channel; keep only this channel's.
      final Response<Object?> clips = await kickPublicGet(
        source,
        'https://web.kick.com/api/v1/clips',
        referer: 'https://kick.com/',
        queryParameters: {'sort': 'views', 'time': 'week'},
        dio: client,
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
      () {
        final String author = row['channel'] is Map
            ? _pick(row['channel'] as Map, const ['username', 'slug'])
            : _pick(row, const ['username', 'slug']);
        final String creatorId = row['channel'] is Map
            ? _pick(row['channel'] as Map, const ['slug', 'username'])
            : _pick(row, const ['slug', 'username']);
        final String channel = creatorId.isNotEmpty ? creatorId : author;
        return StreamingEntry(
          title: _pick(row, const ['title']).isEmpty
              ? 'Clip'
              : _pick(row, const ['title']),
          // §956: canonical clip page is
          // kick.com/<channel>/clips/<id>; the old
          // kick.com/clips/<id> was read as the live
          // channel named clips.
          url: channel.isEmpty
              ? 'https://kick.com/clips/${Uri.encodeComponent(_pick(row, const ['id']))}'
              : 'https://kick.com/${Uri.encodeComponent(channel)}/clips/${Uri.encodeComponent(_pick(row, const ['id']))}',
          thumbnailUrl: _pick(row, const ['thumbnail_url', 'thumbnail']),
          author: author,
          creatorId: creatorId,
          category: 'Clip',
          nsfw: source.nsfw || _truthy(row['is_mature']),
        );
      }(),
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
        headers: const {'User-Agent': adultSiteUserAgent},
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
        headers: const {'User-Agent': adultSiteUserAgent},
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
/// https://anikoto.cz/latest-updated loads guest
/// and episode pages are /watch/<slug>/ep-<n> (search
/// results 2026-12-18). Cards parse from the public
/// home/search/watch HTML; an episode opens embedded
/// in the viewer (§685) so the site's own player keeps
/// its subtitle/dub choice — no HLS scraping, no fake
/// subtitle tracks, no API key (none exists to ask).
/// §776: Anikoto titles carry raw entities
/// (Kusunoki&#039;s, Academy&#39;s) — decode all of
/// them, numeric and hex too, like §765 Newgrounds.
String anikotoDecodeEntities(String value) {
  String out = value
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final int? code = int.tryParse(m.group(1) ?? '');
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  out = out.replaceAllMapped(RegExp(r'&#[xX]([0-9a-fA-F]+);'), (m) {
    final int? code = int.tryParse(m.group(1) ?? '', radix: 16);
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  return out.replaceAll('&amp;', '&');
}

List<StreamingEntry> parseAnikotoCards(
  String html,
  StreamingSource source, {
  bool seriesFolders = true,
}) {
  final Uri base = Uri.parse('https://anikoto.cz');
  final Map<String, StreamingEntry> byUrl = {};
  // §776 (Okami 2026-12-20 00:45 CST): Home and Hot
  // looked identical — every listing page opens with
  // the same spotlight carousel (ak-*) and rank
  // sidebar, and the parser took those watch links
  // first. The section's own cards are the
  // `ani poster` listing; when present, only those
  // parse. Their hrefs point at the latest episode
  // (/ep-<n>); the card is the series folder.
  final bool hasMainListing = html.contains('ani poster');
  for (final RegExpMatch match in RegExp(
    r'href="((?:https?://[^"/]+)?/watch/[^"#?]+)"',
  ).allMatches(html)) {
    final String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.isEmpty) continue;
    final Uri uri = base.resolve(href);
    // §729: any Anikoto host (cz/bz/site) parses;
    // entry URLs canonicalize to anikoto.cz.
    if (!isAnikotoHost(uri.host)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'watch') continue;
    final int backStart0 = match.start - 200 < 0 ? 0 : match.start - 200;
    final bool isMainCard = html
        .substring(backStart0, match.start)
        .contains('ani poster');
    if (hasMainListing && !isMainCard) continue;
    final bool isEpisode =
        segments.length >= 3 && RegExp(r'^ep-?\d+$').hasMatch(segments[2]);
    final bool asSeries = isMainCard && seriesFolders;
    final String url = asSeries && isEpisode
        ? 'https://anikoto.cz/watch/${segments[1]}'
        : anikotoCanonicalUrl(
            Uri(scheme: 'https', host: uri.host, path: uri.path).toString(),
          );
    if (byUrl.containsKey(url)) continue;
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
    title = anikotoDecodeEntities(title).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) continue;
    if (isEpisode && !asSeries && !title.toLowerCase().contains('episode')) {
      title =
          '$title — Episode ${segments[2].replaceAll(RegExp(r'^ep-?'), '')}';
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
      isFolder: asSeries || !isEpisode,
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
    title = anikotoDecodeEntities(title).trim();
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
    RegExp(
      r'"(?:anime_id|animeId|manga_id)"\s*:\s*"?(\d+)',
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

/// §776 Weekly: /schedule is a shell with no cards;
/// the site loads the week from /ajax/schedule/page
/// (HAR anikototv-weekly), sc-card anchors carrying
/// title, episode, SUB/DUB and poster.
List<StreamingEntry> parseAnikotoSchedule(
  String html,
  StreamingSource source, {
  String dayLabel = '',
}) {
  final Map<String, StreamingEntry> byUrl = {};
  for (final RegExpMatch match in RegExp(
    r'<a class="sc-card" href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    final String body = match.group(2) ?? '';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null || !isAnikotoHost(uri.host)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'watch') continue;
    String textOf(String cls) => anikotoDecodeEntities(
      RegExp(
            'class="$cls[^"]*"[^>]*>(.*?)</div>',
            dotAll: true,
          ).firstMatch(body)?.group(1)?.replaceAll(RegExp(r'<[^>]+>'), ' ') ??
          '',
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    final String title = textOf('sc-name');
    if (title.isEmpty) continue;
    final String episode = anikotoDecodeEntities(
      RegExp(
            r'class="sc-ep"[^>]*>(.*?)</span>',
            dotAll: true,
          ).firstMatch(body)?.group(1)?.replaceAll(RegExp(r'<[^>]+>'), ' ') ??
          '',
    ).trim();
    final String type =
        RegExp(
          r'data-type="([^"]+)"',
        ).firstMatch(match.group(0) ?? '')?.group(1) ??
        '';
    final String url = 'https://anikoto.cz/watch/${segments[1]}';
    byUrl.putIfAbsent(
      '$url|$episode',
      () => StreamingEntry(
        title: title,
        url: url,
        isFolder: true,
        author: 'Anikoto',
        category: [
          if (dayLabel.isNotEmpty) dayLabel,
          if (episode.isNotEmpty) episode,
          if (type.isNotEmpty) type.toUpperCase(),
        ].join(' · '),
        thumbnailUrl:
            RegExp(r'<img src="([^"]+)"').firstMatch(body)?.group(1) ?? '',
        originId:
            RegExp(
              r'data-tip="(\d+)"',
            ).firstMatch(match.group(0) ?? '')?.group(1) ??
            '',
        nsfw: source.nsfw,
      ),
    );
  }
  return byUrl.values.toList();
}

Future<List<StreamingEntry>> _browseAnikoto(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String? query,
  bool library = false,
}) async {
  final Dio client = dio ?? streamingDio();
  Future<String> fetchHtml(
    String url, {
    String? referer,
    bool xhr = false,
  }) async {
    final Response<String> response = await client.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          // §776: bare 'Mozilla/5.0' gets the bot wall
          // on watch/ajax (same lesson as §743/§747);
          // the HAR requests carry a full browser agent.
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/131.0.0.0 Safari/537.36',
          'Accept-Language': 'en-US,en;q=0.9,es;q=0.8',
          if (referer != null) 'Referer': referer,
          if (xhr) 'X-Requested-With': 'XMLHttpRequest',
          // §700: the captured website session rides
          // only to anikoto.cz, as Cookie — never as
          // a token/API key, never to another host.
          if (isAnikotoHost(Uri.tryParse(url)?.host ?? ''))
            ...anikotoAuthHeaders(source),
        },
      ),
    );
    return response.data ?? '';
  }

  Future<List<StreamingEntry>> fetch(
    String url, {
    bool seriesFolders = true,
  }) async => parseAnikotoCards(
    await fetchHtml(url),
    source,
    seriesFolders: seriesFolders,
  );

  // §700: account library — Watch List plus Continue
  // Watching (member routes from the HAR user panel),
  // read with the website session. No session, no
  // faked library: honest sign-in error.
  if (library) {
    if (!anikotoHasWebSession(source)) {
      throw StateError(
        'Anikoto library needs sign-in. Sign in on '
        'anikoto.cz inside FluffyHoofs first; guest '
        'browse stays available in New.',
      );
    }
    final Map<String, StreamingEntry> byUrl = {};
    for (final String url in const [
      'https://anikoto.cz/member/watch-list',
      'https://anikoto.cz/member/continue-watching',
    ]) {
      for (final StreamingEntry entry in await fetch(
        url,
        seriesFolders: false,
      )) {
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
    final String watchPath = anikotoCanonicalUrl(path);
    final String watchHtml = await fetchHtml(watchPath);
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
      // §776: the HAR ajax carries Referer + XHR; without
      // them the list answered empty and opening a series
      // died «without episodes». Plain path is the
      // second try; a failed ajax falls through to the
      // direct ep links below instead of throwing.
      String body = '';
      for (final String ajaxUrl in [
        'https://anikoto.cz/ajax/episode/list/$animeId'
            '?style=&vrf=${Uri.encodeQueryComponent(vrf)}',
        'https://anikoto.cz/ajax/episode/list/$animeId',
      ]) {
        try {
          body = await fetchHtml(ajaxUrl, referer: watchPath, xhr: true);
        } on Object {
          body = '';
        }
        if (body.contains('data-num')) break;
      }
      String listHtml = body;
      try {
        final Object? decoded = jsonDecode(body);
        if (decoded is Map && decoded['result'] is String) {
          listHtml = decoded['result'] as String;
        }
      } on Object {
        // Plain HTML answer: parse it as-is.
      }
      episodes = parseAnikotoEpisodes(
        listHtml,
        watchPath,
        source,
        poster: poster,
      );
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
  // §729: saved old-domain accounts migrate by
  // canonical URL; the account itself is untouched.
  final String stored = anikotoCanonicalUrl(source.baseUrl.trim());
  final String url = terms.isNotEmpty
      ? 'https://anikoto.cz/search?keyword='
            '${Uri.encodeQueryComponent(terms)}'
      // §711: a category folder opens its genre/status
      // page (HAR anikototv-categories /genre/<slug>).
      : path != null && (path.contains('/genre/') || path.contains('/status/'))
      ? anikotoCanonicalUrl(path)
      : stored.startsWith('http')
      ? stored
      : 'https://anikoto.cz/latest-updated';
  // §776 Weekly (Okami 2026-12-20 00:49 CST): the
  // /schedule shell has no cards guest; read the
  // site's own schedule ajax (HAR) instead.
  if (terms.isEmpty && Uri.tryParse(url)?.path.endsWith('/schedule') == true) {
    final int tz = DateTime.now().timeZoneOffset.inHours;
    final String body = await fetchHtml(
      'https://anikoto.cz/ajax/schedule/page?tz=$tz',
      referer: 'https://anikoto.cz/schedule',
      xhr: true,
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
    // §862 (HAR anikototv-weekly 2026-12-21): the page
    // ajax only carries today; the week strip lists
    // each day (sc-day data-time/data-label) and
    // /ajax/schedule/page/date?tz=&time=<day> returns
    // that day's cards. Read the whole week, day by
    // day; a day that fails keeps today's cards.
    final List<(String, String)> days = [
      for (final RegExpMatch day in RegExp(
        r'class="sc-day[^"]*" data-time="(\d+)" '
        r'data-label="([^"]+)"',
      ).allMatches(listHtml))
        (day.group(1) ?? '', day.group(2) ?? ''),
    ];
    List<StreamingEntry> entries = parseAnikotoSchedule(listHtml, source);
    if (days.length > 1) {
      final List<StreamingEntry> week = [];
      for (final (String time, String label) in days) {
        try {
          final String dayBody = await fetchHtml(
            'https://anikoto.cz/ajax/schedule/page/date'
            '?tz=$tz&time=$time',
            referer: 'https://anikoto.cz/schedule',
            xhr: true,
          );
          String dayHtml = dayBody;
          try {
            final Object? decoded = jsonDecode(dayBody);
            if (decoded is Map && decoded['result'] is String) {
              dayHtml = decoded['result'] as String;
            }
          } on Object {
            // Plain HTML answer: parse it as-is.
          }
          week.addAll(parseAnikotoSchedule(dayHtml, source, dayLabel: label));
        } on Object {
          // One day failing never empties the week.
        }
      }
      if (week.isNotEmpty) entries = week;
    }
    if (entries.isEmpty) {
      throw StateError(
        'Anikoto Weekly answered without schedule cards. '
        'Try again in a moment; guest schedule needs no '
        'sign-in.',
      );
    }
    return entries;
  }
  // §776 (Okami 2026-12-20 00:46 CST): Random showed
  // the Hot/Home grid. /random is the site's own
  // random title — one series, never a listing. When
  // it lands on a watch page, that anime is the entry;
  // when it answers a listing, one card is drawn.
  if (terms.isEmpty &&
      (Uri.tryParse(path ?? '')?.path.endsWith('/random') == true ||
          Uri.tryParse(url)?.path.endsWith('/random') == true)) {
    final String html = await fetchHtml(url);
    final String watchUrl =
        RegExp(
          r'watch-wrap[^>]*data-url="([^"]+/watch/[^"]+)"',
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'property="og:url" content="([^"]+/watch/[^"]+)"',
        ).firstMatch(html)?.group(1) ??
        '';
    if (watchUrl.isNotEmpty) {
      final String title = anikotoDecodeEntities(
        RegExp(
              r'property="og:title" content="([^"]+)"',
            ).firstMatch(html)?.group(1) ??
            '',
      ).trim();
      return [
        StreamingEntry(
          title: title.isEmpty ? 'Random anime' : title,
          url: anikotoCanonicalUrl(watchUrl),
          isFolder: true,
          author: 'Anikoto',
          thumbnailUrl:
              RegExp(
                r'property="og:image" content="([^"]+)"',
              ).firstMatch(html)?.group(1) ??
              '',
          nsfw: source.nsfw,
        ),
      ];
    }
    final List<StreamingEntry> cards = parseAnikotoCards(html, source);
    if (cards.isEmpty) {
      throw StateError('Anikoto answered without a random anime.');
    }
    return [cards[Random().nextInt(cards.length)]];
  }
  List<StreamingEntry> entries = await fetch(url);
  if (entries.isEmpty && terms.isNotEmpty) {
    // Honest second route some Anikoto mirrors use.
    entries = await fetch(
      'https://anikoto.cz/filter?keyword='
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
                // §868: spotlight rows carry
                // content_title as [original, english].
                if (item['content_title'] is List)
                  ...(item['content_title'] as List)
                      .map((t) => '$t'.trim())
                      .toList()
                      .reversed
                else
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

/// §747 (Okami 2026-12-19 22:55 CST): AnimeOnsen
/// answered 401 in Home, Random, category and Search
/// alike, shown as "Sign-in expired or the token is
/// not valid" even signed in. The §700 HAR catalogue
/// needs no auth header, but the requests went out
/// with a bare 'Mozilla/5.0' agent, no site
/// Origin/Referer and never the saved website
/// session — the API now refuses that shape. Send a
/// full browser agent with the site's own
/// Origin/Referer and the saved cookie when there is
/// one; on 401/403 retry once as guest (an expired
/// token must not block the public catalogue); if
/// guest is refused too, say so honestly without
/// blaming or clearing the sign-in.
/// §805 (Okami 2026-12-20 11:12 CST): AnimeOnsen
/// still answered 401 signed in and guest. Its API
/// no longer accepts the public shape §700 recorded
/// (verified live 2026-12-20: the index answers 401
/// with no auth), and the site session is a Bearer
/// token the SPA keeps in Web Storage — the capture
/// probe read it as login proof but only cookies
/// were saved, so browse never sent it. The capture
/// now stores that token beside the cookies under a
/// private pseudo-cookie name; headers below lift
/// it into Authorization and never send it as a
/// cookie. Reconnect once to capture it.
const String animeOnsenBearerCookie = '__fluffy_bearer';

String animeOnsenWebSessionSecret(
  String cookieHeader,
  Map<String, String> webStorage,
) {
  final String? encoded = encodeCustomHostWebStorageSession(webStorage);
  // §982: prefer a JWT-shaped entry — storage also
  // carries user/profile ids that rank like a token
  // and 401 as Authorization.
  String? token;
  if (encoded != null) {
    final Object? decoded = jsonDecode(encoded);
    if (decoded is Map) {
      final RegExp jwt = RegExp(
        r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
      );
      for (final Object? value in decoded.values) {
        if (value is String && jwt.hasMatch(value.trim())) {
          token = value.trim();
          break;
        }
      }
    }
    token ??= customHostBearerToken({
      customHostWebStorageSessionHeader: encoded,
    });
  }
  if (token == null || token.isEmpty) return cookieHeader;
  return [
    if (cookieHeader.trim().isNotEmpty) cookieHeader.trim(),
    '$animeOnsenBearerCookie=$token',
  ].join('; ');
}

Map<String, String> animeOnsenHeaders(
  StreamingSource source, {
  bool withSession = true,
  String? userAgent,
}) {
  final String session = source.secret.trim();
  String bearer = '';
  final List<String> cookies = [];
  for (final String part in session.split(';')) {
    final String trimmed = part.trim();
    if (trimmed.startsWith('$animeOnsenBearerCookie=')) {
      bearer = trimmed.substring(animeOnsenBearerCookie.length + 1).trim();
    } else if (trimmed.contains('=')) {
      cookies.add(trimmed);
    }
  }
  if (bearer.isEmpty && session.isNotEmpty && !session.contains('=')) {
    bearer = session;
  }
  // §881 (Okami 2026-12-21 18:08 CST: «Animeonsen
  // sigue dando error», 401 signed in and guest on
  // §877): the HAR's guest XHR carries the full
  // browser shape — Accept json/text/plain, sec-fetch
  // cors/same-site, sec-ch-ua — and the app sent none
  // of it, so the API refused the app shape even
  // though the same guest request answers 200 in the
  // browser. Send the HAR shape (mobile values for
  // the Android agent).
  return {
    'User-Agent': userAgent ?? adultSiteUserAgent,
    'Accept': 'application/json, text/plain, */*',
    'Accept-Language': 'en-US,en;q=0.9,es;q=0.8',
    'Origin': 'https://www.animeonsen.xyz',
    'Referer': 'https://www.animeonsen.xyz/',
    'sec-ch-ua-mobile': '?1',
    'sec-ch-ua-platform': '"Android"',
    'sec-fetch-dest': 'empty',
    'sec-fetch-mode': 'cors',
    'sec-fetch-site': 'same-site',
    if (withSession && cookies.isNotEmpty) 'Cookie': cookies.join('; '),
    if (withSession && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
  };
}

/// §982 (Okami 2026-12-24 16:19 CST: «Animeonsen
/// tampoco se deja», 401 aun con sesión guardada en
/// build §971–§979): the §973 hidden leg was a raw
/// fetch from the hidden page — the SPA attaches its
/// Bearer <redacted> by interceptor, a raw fetch does not,
/// and when the saved secret carries no bearer both
/// legs went out guest and 401'd. Run the request as
/// a page script instead: it reads the live token
/// from the page's own Web Storage (never leaving
/// the page except as its own Authorization header)
/// and posts back only status + token presence +
/// body. Saved bearer is the in-page fallback.
String animeOnsenHiddenScript({
  required String url,
  Map<String, Object?>? postBody,
  String savedAuthorization = '',
}) =>
    '''
    const findToken = () => {
      const jwt = /^[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\$/;
      const scan = (value, depth) => {
        if (depth > 5 || value == null) return '';
        if (typeof value === 'string') {
          const t = value.trim().replace(/^Bearer\\s+/i, '');
          if (jwt.test(t)) return t;
          if ((t.startsWith('{') || t.startsWith('[')) && depth < 5) {
            try { return scan(JSON.parse(t), depth + 1); } catch (e) {}
          }
          return '';
        }
        if (typeof value === 'object') {
          for (const k of Object.keys(value)) {
            const hit = scan(value[k], depth + 1);
            if (hit) return hit;
          }
        }
        return '';
      };
      for (const store of [window.localStorage, window.sessionStorage]) {
        try {
          for (let i = 0; i < store.length; i++) {
            const key = store.key(i) || '';
            if (!/(token|auth|session|jwt|persist|redux|vuex|pinia|state|user|account)/i.test(key)) continue;
            const hit = scan(store.getItem(key), 0);
            if (hit) return hit;
          }
        } catch (e) {}
      }
      return '';
    };
    let token = findToken();
    if (!token) {
      await new Promise((r) => setTimeout(r, 1500));
      token = findToken();
    }
    const headers = {'accept': 'application/json, text/plain, */*'};
    const saved = ${jsonEncode(savedAuthorization)};
    if (token) headers['Authorization'] = 'Bearer ' + token;
    else if (saved) headers['Authorization'] = saved;
    ${postBody == null ? '' : "headers['content-type'] = 'application/json';"}
    try {
      const res = await fetch(${jsonEncode(url)}, {
        method: ${jsonEncode(postBody == null ? 'GET' : 'POST')},
        credentials: 'include',
        headers: headers,
        ${postBody == null ? '' : 'body: ${jsonEncode(jsonEncode(postBody))},'}
      });
      const text = await res.text();
      post(JSON.stringify({
        status: res.status,
        hasToken: !!token,
        body: text,
      }));
    } catch (e) {
      post(JSON.stringify({status: 0, hasToken: !!token, body: ''}));
    }
    ''';

Future<Response<Object?>> _animeOnsenRequest(
  StreamingSource source,
  Dio client,
  Future<Response<Object?>> Function(Map<String, String> headers) send, {
  // §881: the request URL (and JSON body for search)
  // so a 401/403 that survives session+guest can be
  // retried as the site's own XHR from the hidden
  // WebView, like Kick §840 / Hentai Haven §841.
  String? url,
  Map<String, Object?>? postBody,
}) async {
  // §973 (Okami 2026-12-24 14:49 CST): AnimeOnsen
  // 401 signed in and guest on PC while its hidden
  // session answers ok. The site's own XHR from the
  // hidden WebView (live cookies/token shape) is the
  // first leg now, not the last retry; Dio with the
  // saved session is the fallback. Each leg logged.
  if (url != null &&
      (websitePageScriptRunner != null ||
          websiteJsonFetcher != null ||
          websiteJsonPoster != null)) {
    final Map<String, String> sessionHeaders = animeOnsenHeaders(source);
    final Map<String, String> extra = {
      if (sessionHeaders['Authorization'] != null)
        'Authorization': sessionHeaders['Authorization']!,
    };
    try {
      // §982: page script first (live token from the
      // page's own storage); raw fetcher only where no
      // runner is registered.
      String? text;
      int hiddenStatus = 0;
      bool hasToken = extra.isNotEmpty;
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      if (runner != null) {
        final String envelope = await runner(
          pageUrl: 'https://www.animeonsen.xyz/',
          script: animeOnsenHiddenScript(
            url: url,
            postBody: postBody,
            savedAuthorization: extra['Authorization'] ?? '',
          ),
        ).timeout(const Duration(seconds: 30));
        final Object? decoded = _jsonBody(envelope);
        if (decoded is Map) {
          hiddenStatus = decoded['status'] is num
              ? (decoded['status'] as num).round()
              : 0;
          hasToken = decoded['hasToken'] == true || hasToken;
          text = decoded['body']?.toString();
        }
      } else {
        text = postBody == null
            ? await websiteJsonFetcher
                  ?.call(
                    pageUrl: 'https://www.animeonsen.xyz/',
                    url: url,
                    headers: extra,
                  )
                  .timeout(const Duration(seconds: 25))
            : await websiteJsonPoster
                  ?.call(
                    pageUrl: 'https://www.animeonsen.xyz/',
                    url: url,
                    body: jsonEncode(postBody),
                  )
                  .timeout(const Duration(seconds: 60));
      }
      final Object? data = text == null ? null : _jsonBody(text);
      final bool hasRows =
          data is Map &&
          ((data['content'] is List && (data['content'] as List).isNotEmpty) ||
              (data['hits'] is List && (data['hits'] as List).isNotEmpty) ||
              data['metadata'] is Map);
      Logger('AnimeOnsen').info(
        'AnimeOnsen leg leg=hidden outcome={outcome} '
        'status={status} token={token}',
        {
          'outcome': hasRows
              ? 'ok'
              : hiddenStatus != 0 && hiddenStatus != 200
              ? 'refused'
              : 'empty',
          'status': hiddenStatus,
          'token': hasToken ? 'present' : 'none',
        },
      );
      if (hasRows) {
        return Response<Object?>(
          requestOptions: RequestOptions(path: url),
          statusCode: 200,
          data: data,
        );
      }
    } on Object {
      Logger(
        'AnimeOnsen',
      ).info('AnimeOnsen leg leg=hidden outcome=error', const {});
    }
  }
  try {
    final Response<Object?> response = await send(animeOnsenHeaders(source));
    Logger('AnimeOnsen').info(
      'AnimeOnsen leg leg=dio outcome=ok status={status}',
      {'status': response.statusCode ?? 0},
    );
    return response;
  } on DioException catch (error) {
    final int? status = error.response?.statusCode;
    if (status != 401 && status != 403) rethrow;
    // §783 (Okami 2026-12-20 01:06 CST, corrected
    // 01:07: AnimeOnsen, not Hentai Haven): Home 403
    // signed in and guest, and the embedded sign-in
    // stayed black. The saved cf_clearance was issued
    // to the capture WebView's old agent; replaying
    // it under the Chrome agent is what Cloudflare
    // rejects. Retry the saved session under the
    // capture agent before dropping to guest.
    if (source.secret.contains('cf_clearance=') &&
        captureUserAgent().isNotEmpty) {
      try {
        return await send(
          animeOnsenHeaders(source, userAgent: captureUserAgent()),
        );
      } on DioException {
        // guest retry / honest message below
      }
    }
    if (source.secret.contains('=')) {
      try {
        return await send(animeOnsenHeaders(source, withSession: false));
      } on DioException {
        // fall through to the WebView retry below
      }
    }
    // §881: last try as the site's own XHR from the
    // hidden WebView (live cookies + real browser
    // shape), two passes like Kick §840; the saved
    // Bearer rides as a header when there is one.
    if (url != null) {
      final Map<String, String> sessionHeaders = animeOnsenHeaders(source);
      final Map<String, String> extra = {
        if (sessionHeaders['Authorization'] != null)
          'Authorization': sessionHeaders['Authorization']!,
      };
      for (int pass = 0; pass < 2; pass++) {
        try {
          final String? text = postBody == null
              ? await websiteJsonFetcher
                    ?.call(
                      pageUrl: 'https://www.animeonsen.xyz/',
                      url: url,
                      headers: extra,
                    )
                    .timeout(const Duration(seconds: 25))
              : await websiteJsonPoster
                    ?.call(
                      pageUrl: 'https://www.animeonsen.xyz/',
                      url: url,
                      body: jsonEncode(postBody),
                    )
                    .timeout(const Duration(seconds: 60));
          final Object? data = text == null ? null : _jsonBody(text);
          if (data != null) {
            return Response<Object?>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: data,
            );
          }
        } on Object {
          // Second pass; then the honest message below.
        }
      }
    }
    Logger('AnimeOnsen').info(
      'AnimeOnsen leg leg=dio outcome=refused status={status}',
      {'status': status ?? 0},
    );
    throw StateError(
      'AnimeOnsen respondió $status aun con tu sesión '
      'guardada; no se borró. Reconecta la sesión web '
      'en Editar cuenta y confirma con la palomita, '
      'luego reintenta.',
    );
  }
}

Future<List<StreamingEntry>> _browseAnimeOnsen(
  StreamingSource source, {
  Dio? dio,
  String? path,
  String? query,
}) async {
  final Dio client = dio ?? streamingDio();
  final String? detailId = path == null
      ? null
      : RegExp(
          r'animeonsen\.xyz/details/([A-Za-z0-9_-]+)',
        ).firstMatch(path)?.group(1);
  if (detailId != null) {
    final Response<Object?> response = await _animeOnsenRequest(
      source,
      client,
      (headers) => client.get<Object?>(
        'https://api.animeonsen.xyz/v4/content/$detailId/video/1',
        options: Options(headers: headers),
      ),
      url: 'https://api.animeonsen.xyz/v4/content/$detailId/video/1',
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
    // §747: genre:<name> opens that genre's index,
    // like the defined search URL; plain text searches.
    final String q = query.trim();
    if (q.toLowerCase().startsWith('genre:')) {
      final String slug = q
          .substring(6)
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '');
      return _browseAnimeOnsen(
        source,
        dio: dio,
        path: 'https://www.animeonsen.xyz/genre/$slug',
      );
    }
    final Response<Object?> response = await _animeOnsenRequest(
      source,
      client,
      (headers) => client.post<Object?>(
        'https://search.animeonsen.xyz/indexes/content/search',
        data: {'q': q, 'limit': 40},
        options: Options(headers: headers),
      ),
      url: 'https://search.animeonsen.xyz/indexes/content/search',
      postBody: {'q': q, 'limit': 40},
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    final List<StreamingEntry> entries = parseAnimeOnsenIndex(data, source);
    if (entries.isEmpty) {
      throw StateError(
        'AnimeOnsen found nothing for "$q". Check the '
        'spelling or try another title.',
      );
    }
    return entries;
  }
  // §711: a category folder opens the genre index
  // (HAR animeonsen-open-genre /v4/content/index/genre/<slug>).
  final String? genre = path == null
      ? null
      : RegExp(
          r'animeonsen\.xyz/genre/([A-Za-z0-9_-]+)',
        ).firstMatch(path)?.group(1);
  final Response<Object?> response = await _animeOnsenRequest(
    source,
    client,
    (headers) => client.get<Object?>(
      genre == null
          ? 'https://api.animeonsen.xyz/v4/content/index'
          : 'https://api.animeonsen.xyz/v4/content/index/genre/$genre',
      queryParameters: {'start': 0, 'limit': 60},
      options: Options(headers: headers),
    ),
    url: genre == null
        ? 'https://api.animeonsen.xyz/v4/content/index?start=0&limit=60'
        : 'https://api.animeonsen.xyz/v4/content/index/genre/$genre'
              '?start=0&limit=60',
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

/// §868 AnimeOnsen Home from the HAR (Okami
/// 2026-12-21): `GET /v4/content/index/recent/
/// spotlight` (5 recent, banner 1200x360) plus
/// `GET /v4/content/index?start=<n>&limit=30`
/// (cursor.next proves more pages; the site scrolls
/// start=30,60,90…). Guest shape — no Cookie/
/// Authorization header in the HAR — with the saved
/// session still riding §805 and the §747 guest
/// retry. Spotlight leads page 1, deduped against
/// the index rows behind it.
Future<List<StreamingEntry>> fetchAnimeOnsenHome(
  StreamingSource source, {
  Dio? dio,
  int page = 1,
}) async {
  final Dio client = dio ?? streamingDio();
  Future<List<StreamingEntry>> indexPage(int start) async {
    final Response<Object?> response = await _animeOnsenRequest(
      source,
      client,
      (headers) => client.get<Object?>(
        'https://api.animeonsen.xyz/v4/content/index',
        queryParameters: {'start': start, 'limit': 30},
        options: Options(headers: headers),
      ),
      url:
          'https://api.animeonsen.xyz/v4/content/index'
          '?start=$start&limit=30',
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    return parseAnimeOnsenIndex(data, source);
  }

  if (page > 1) return indexPage((page - 1) * 30);
  final List<StreamingEntry> index = await indexPage(0);
  List<StreamingEntry> spotlight = const [];
  try {
    final Response<Object?> response = await _animeOnsenRequest(
      source,
      client,
      (headers) => client.get<Object?>(
        'https://api.animeonsen.xyz/v4/content/index/'
        'recent/spotlight',
        options: Options(headers: headers),
      ),
      url:
          'https://api.animeonsen.xyz/v4/content/index/'
          'recent/spotlight',
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    spotlight = [
      for (final StreamingEntry e in parseAnimeOnsenIndex(data, source))
        StreamingEntry(
          originId: e.originId,
          title: e.title,
          url: e.url,
          isFolder: true,
          author: e.author,
          thumbnailUrl:
              'https://api.animeonsen.xyz/v4/image/1200x360/'
              '${e.originId}',
          category: 'Spotlight',
          nsfw: e.nsfw,
        ),
    ];
  } on Object {
    // Spotlight is a bonus row; the index is Home.
    spotlight = const [];
  }
  final Set<String> seen = {for (final e in spotlight) e.url};
  final List<StreamingEntry> entries = [
    ...spotlight,
    for (final StreamingEntry e in index)
      if (seen.add(e.url)) e,
  ];
  if (entries.isEmpty) {
    throw StateError(
      'AnimeOnsen answered without catalogue results. '
      'Check the connection and tap Retry.',
    );
  }
  return entries;
}

/// §747: Status is the watch list inside /account
/// (definition 2026-12-19); Profile is that same
/// account page. Signed in, its detail links are the
/// watch list; without a session Status stays the
/// local section (widget) and this is never faked.
Future<List<StreamingEntry>> fetchAnimeOnsenAccount(
  StreamingSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? streamingDio();
  Future<Response<String>> get(bool withSession) => client.get<String>(
    'https://www.animeonsen.xyz/account',
    options: Options(
      responseType: ResponseType.plain,
      headers: {
        ...animeOnsenHeaders(source, withSession: withSession),
        'Accept': 'text/html,application/xhtml+xml',
      },
    ),
  );
  String html;
  try {
    html = (await get(true)).data ?? '';
  } on DioException catch (error) {
    final int? status = error.response?.statusCode;
    if (status != 401 && status != 403) rethrow;
    throw StateError(
      'AnimeOnsen account answered $status; reconnect '
      'the website session in Edit account to see your '
      'watch list. Nothing was cleared.',
    );
  }
  final List<StreamingEntry> entries = parseAnimeOnsenCards(html, source);
  if (entries.isEmpty) {
    throw StateError(
      'AnimeOnsen account page carried no watch-list '
      'entries the app can read yet; a sanitized HAR '
      'of /account is needed. Nothing is faked.',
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
    r'href="((?:https?://[^"/]+)?/anime/[^"#]+)"',
  ).allMatches(html)) {
    final Uri uri = base.resolve(
      (match.group(1) ?? '').replaceAll('&amp;', '&'),
    );
    if (!uri.host.endsWith('anipm.pk')) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'anime') continue;
    // §748: episode cards carry ?ep=<token> (defined
    // route); keep it, it is the playable URL.
    final bool isEpisode =
        (segments.length >= 3 && segments[2].startsWith('episode-')) ||
        uri.queryParameters.containsKey('ep');
    if (segments.length > 2 && !isEpisode) continue;
    final String url = uri.replace(fragment: null).toString();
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
      title = segments.length >= 3
          ? '$title — Episode ${segments[2].substring(8)}'
          : title;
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
            // §893 dedicada AniPM (Okami 2026-12-21
            // 20:04 CST «Vamos con AniPM», tras pausar
            // YouTube): the card carries ?ep=<number>.
            // §894 (HAR anipm-open-episode de Okami):
            // both ep forms exist in the site's API —
            // playback-bootstrap/settlar/<routeId>?ep=
            // <number>&lang=sub|dub and the series
            // bootstrap with ?ep=<episode routeId
            // token> — and the number form is the one
            // the player resolves to the settlar embed
            // directly (aniPmEpisodeParts), instead of
            // loading the SPA page that stayed black
            // through every isolation fix. The
            // constructed /episode-<n> page mounts no
            // player either; it normalizes to ?ep=<n>.
            url:
                'https://anipm.pk/anime/$routeId'
                '?ep=${(item['number'] as num).round()}',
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
    // §806: routeId now ends -<seriesId> (huo-wang-
    // 205907, verified live 2026-12-20); the older
    // -<id>-<random> shape still parses.
    final String? id =
        RegExp(r'-(\d+)-[A-Za-z0-9]+$').firstMatch(routeId)?.group(1) ??
        RegExp(r'-(\d+)$').firstMatch(routeId)?.group(1);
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
  // §748 (Okami 2026-12-19 22:58 CST: Anime and
  // Episodes buttons showed the same grid): Home
  // variants are real — Anime = recent anime
  // (anime?sort=newest), Episodes = recent episodes
  // (/latest, episode cards, definition 2026-12-19).
  // Both used to fall through to the trending rail.
  // §748: Search with the Episodes variant gives
  // episode cards of the matched anime, not the same
  // series grid as Anime (Okami 2026-12-19 23:01 CST;
  // Search itself already filtered and stays).
  if (path == 'episodes' && (query ?? '').trim().isNotEmpty) {
    final List<StreamingEntry> matched = await _browseAniPm(
      source,
      dio: dio,
      query: query,
    );
    final List<StreamingEntry> episodes = [];
    for (final StreamingEntry series in matched.take(3)) {
      try {
        episodes.addAll(await _browseAniPm(source, dio: dio, path: series.url));
      } on Object {
        // One series without episodes must not hide
        // the others' episode cards.
      }
    }
    if (episodes.isEmpty) {
      throw StateError(
        'AniPM answered without episodes for '
        '"${query!.trim()}".',
      );
    }
    return episodes;
  }
  if (path != null && path.contains('/latest')) {
    // §806 (Okami 2026-12-20 11:12 CST: Episodes
    // button loads nothing): /latest is an SPA shell
    // with no episode anchors to scrape. Build the
    // cards from the verified guest API instead:
    // newest catalogue series, each one's latest
    // episode (series routeId token plays embedded).
    try {
      final List<StreamingEntry> series = parseAniPmItems(
        await getJson(
          'https://anipm.pk/api/anime/catalog'
          '?sort=newest&view=rail',
        ),
        source,
      );
      final List<List<StreamingEntry>> perSeries = await Future.wait([
        for (final StreamingEntry entry in series.take(20))
          _browseAniPm(source, dio: dio, path: entry.url)
              .then((episodes) => episodes)
              .catchError((Object _) => <StreamingEntry>[]),
      ]);
      final List<StreamingEntry> episodes = [
        for (final List<StreamingEntry> list in perSeries)
          if (list.isNotEmpty) list.last,
      ];
      if (episodes.isNotEmpty) return episodes;
    } on Object {
      // Fall through to the HTML scrape / honest error.
    }
    final Response<String> response = await client.get<String>(
      'https://anipm.pk/latest',
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'User-Agent': adultSiteUserAgent,
          'Accept': 'text/html,application/xhtml+xml',
          if (source.secret.contains('=')) 'Cookie': source.secret.trim(),
        },
      ),
    );
    final List<StreamingEntry> episodes = parseAniPmCards(
      response.data ?? '',
      source,
    ).where((entry) => !entry.isFolder).toList();
    if (episodes.isEmpty) {
      throw StateError(
        'AniPM /latest answered without episode cards. '
        'Check the connection and tap Retry.',
      );
    }
    return episodes;
  }
  final String terms = (query ?? '').trim();
  // §748: genre/tag category folders and genre:/tag:
  // search filter the catalogue for real (defined
  // anime?genre=<Name> / anime?tag=<Name>); before,
  // the filter was ignored and every category showed
  // the same trending grid.
  final Uri? pathUri = path == null ? null : Uri.tryParse(path);
  final String genreFilter =
      pathUri?.queryParameters['genre'] ??
      (terms.toLowerCase().startsWith('genre:')
          ? terms.substring(6).trim()
          : '');
  final String tagFilter =
      pathUri?.queryParameters['tag'] ??
      (terms.toLowerCase().startsWith('tag:') ? terms.substring(4).trim() : '');
  if (genreFilter.isNotEmpty || tagFilter.isNotEmpty) {
    final List<StreamingEntry> filtered = parseAniPmItems(
      await getJson(
        'https://anipm.pk/api/anime/catalog?view=rail'
        '${genreFilter.isEmpty ? '' : '&genre=${Uri.encodeQueryComponent(genreFilter)}'}'
        '${tagFilter.isEmpty ? '' : '&tag=${Uri.encodeQueryComponent(tagFilter)}'}',
      ),
      source,
    );
    if (filtered.isEmpty) {
      throw StateError(
        'AniPM answered without anime for '
        '"${genreFilter.isNotEmpty ? genreFilter : tagFilter}".',
      );
    }
    return filtered;
  }
  // §748: Hot is sort=score, Home Anime sort=newest —
  // also via the plain mode paths, never both trending.
  final bool newest =
      path != null && (path.contains('sort=newest') || path == 'newStreams');
  final bool score =
      path != null && (path.contains('sort=score') || path == 'popular');
  final List<StreamingEntry> entries = parseAniPmItems(
    await getJson(
      terms.isNotEmpty &&
              !terms.toLowerCase().startsWith('genre:') &&
              !terms.toLowerCase().startsWith('tag:')
          ? 'https://anipm.pk/api/anime/search'
                '?q=${Uri.encodeQueryComponent(terms)}'
          : 'https://anipm.pk/api/anime/catalog'
                '?sort=${newest
                    ? 'newest'
                    : score
                    ? 'score'
                    : 'trending'}'
                '&view=rail',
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
    case StreamingSourceKind.youtube:
      // §855 HAR subscription/subscribe.
      await youTubeSetFollow(source, entry, follow: follow, dio: dio);
    case StreamingSourceKind.tiktok:
      // §856/§857 HAR relation writes.
      await tiktokSetFollow(source, entry, follow: follow, dio: dio);
    case StreamingSourceKind.bilibili:
      // §857 HAR relation/modify.
      await bilibiliSetFollow(source, entry, follow: follow, dio: dio);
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

/// §1003 (HAR hanime-play, Okami 2026-12-25 11:02
/// CST: abrir, play, like, dislike y guardar en
/// playlist): like/dislike/save all POST
/// auth.hanime.tv/api/v11/playlist_hentai_videos
/// {csrf_token, add_playlist_ids,
/// remove_playlist_ids, hentai_video_id,
/// liked_videos_reaction 1|-1} signed with the
/// site's x-signature/x-time/x-csrf-token headers.
/// Dart cannot mint that signature, so the write
/// runs as the site's own control inside the
/// hidden web session standing on the episode
/// page: the bundle's VideoLikeDislikeControls
/// button carries iconify-icon boxicons:like /
/// like-filled (dislike likewise) with label
/// Likes/Dislikes, and its click posts the signed
/// request and updates window.S.session. Toggling
/// the same reaction off posts remove_playlist_ids
/// (bundle-proven), so un-heart is a real account
/// write too, never a local like. The script
/// clicks only when the current reaction (icon
/// filled state) differs from the wanted one,
/// then waits for the playlist_hentai_videos
/// resource / session state to confirm.
String hanimeReactionScript({required bool liked}) =>
    '''
try { window.__fluffyProbeMuted = true; } catch (e) {}
const wantFilled = ${liked ? 'true' : 'false'};
const findBtn = () => {
  const icons = document.querySelectorAll(
    'iconify-icon[icon="boxicons:like"], ' +
    'iconify-icon[icon="boxicons:like-filled"]');
  for (const icon of icons) {
    const btn = icon.closest('button');
    if (btn) return {btn: btn,
      filled: icon.getAttribute('icon') ===
        'boxicons:like-filled'};
  }
  const btns = document.querySelectorAll('button');
  for (const btn of btns) {
    if (/^\\s*Likes\\b/.test(btn.textContent || '')) {
      return {btn: btn, filled: null};
    }
  }
  return null;
};
const before = performance.getEntriesByType('resource')
  .filter((e) => e.name.indexOf(
    'playlist_hentai_videos') !== -1).length;
let hit = null;
for (let i = 0; i < 40 && !hit; i++) {
  hit = findBtn();
  if (!hit) {
    await new Promise((r) => setTimeout(r, 250));
  }
}
if (!hit) { post('error:no-button'); return; }
if (hit.filled === wantFilled) {
  post('ok:already'); return;
}
hit.btn.click();
for (let i = 0; i < 48; i++) {
  await new Promise((r) => setTimeout(r, 250));
  const hits = performance.getEntriesByType('resource')
    .filter((e) => e.name.indexOf(
      'playlist_hentai_videos') !== -1);
  if (hits.length > before) {
    const status = hits[hits.length - 1].responseStatus;
    post(status && status < 400
      ? 'ok:posted' : 'error:http-' + (status || 'seen'));
    return;
  }
  const now = findBtn();
  if (now && now.filled === wantFilled && i > 8) {
    post('ok:state'); return;
  }
}
post('error:unconfirmed');
''';

/// §1003: heart on/off for a Hanime episode,
/// synced with the account through the page
/// script above. Throws honestly when no runner
/// or the site does not confirm; the caller only
/// then keeps the local heart state, so a failed
/// write never paints as liked (§800).
Future<void> hanimeSetReaction(
  StreamingSource source,
  StreamingEntry entry, {
  required bool liked,
}) async {
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner == null) {
    throw StateError(
      'Hanime like needs the website session; '
      'sign in inside FluffyHoofs and try again.',
    );
  }
  String outcome = 'error';
  try {
    final String answer = await runner(
      pageUrl: entry.url,
      script: hanimeReactionScript(liked: liked),
      waitForLoad: true,
      seedCookies: hiddenSeedCookies({'cookie': source.secret}),
    ).timeout(const Duration(seconds: 30));
    outcome = answer.trim();
  } on Object {
    outcome = 'error:runner';
  }
  Logger('HanimeLike').info('HanimeLike leg outcome={outcome} liked={liked}', {
    'outcome': outcome,
    'liked': liked,
  });
  if (!outcome.startsWith('ok:')) {
    throw StateError(
      'Hanime did not confirm the like; reconnect '
      'its website session and try again.',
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
  final Map<String, String> headers = hentaiHavenApiHeaders(
    source,
    referer: 'https://hentaihaven.xxx/library/favorites/',
  );
  final List<StreamingEntry> entries = [];
  final String user = source.username.trim();
  if (user.isNotEmpty) {
    // §808: cms API over Dio is Cloudflare-walled too;
    // adultSiteJsonGet falls back to the WebView XHR.
    final Object? data = await adultSiteJsonGet(
      source,
      'https://cms.hentaihaven.xxx/api/v1/channel/${Uri.encodeComponent(user)}/favorites',
      dio: dio,
      headers: headers,
    );
    entries.addAll(parseHentaiHavenFavourites(data, source));
  }
  final Object? liked = await adultSiteJsonGet(
    source,
    'https://cms.hentaihaven.xxx/api/v1/user/liked-videos',
    dio: dio,
    headers: headers,
  );
  if (liked == null && entries.isEmpty) {
    throw StateError(
      'Hentai Haven favourites need its website session; reconnect and try again.',
    );
  }
  final Set<String> seen = {for (final e in entries) e.url};
  entries.addAll(
    parseHentaiHavenFavourites(liked, source).where((e) => seen.add(e.url)),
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

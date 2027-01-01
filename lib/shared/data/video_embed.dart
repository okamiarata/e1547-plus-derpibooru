import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;

/// §297: embedding origin for in-app iframe players.
/// YouTube requires a real HTTP Referer identifying the
/// embedding client: no referrer answers Error 153, and a
/// page claiming to BE youtube.com answers Error 152-4
/// (Okami's phone, 2026-12-13 — §251's youtube.com base URL
/// caused exactly that). The documented mobile form is
/// `https://<app-id>`, so local embed pages load under the
/// app id origin; the iframe still targets youtube.com.
const String embedPlayerBaseUrl = 'https://net.e1547/';

/// Base URL for a locally-built reader/player page: the app
/// origin when [url] is a YouTube page (its own host as base
/// would trigger Error 152-4), else [fallback] unchanged so
/// article-relative resources keep resolving.
String embedBaseUrlFor(String url, String fallback) {
  final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  const Set<String> youTubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
    'youtu.be',
  };
  return youTubeHosts.contains(host) ? embedPlayerBaseUrl : fallback;
}

/// §833 (Okami 2026-12-20 21:21 CST: a clip found with
/// Twitch search answered «especificad conjunto de
/// argumentos válido»): the parent domain every Twitch
/// embed declares. It must match the host of the page
/// embedding the player ([embedPlayerBaseUrl]), so the
/// player loads inside an iframe under that origin —
/// never as a top-level page with a parent that is not
/// its embedding page.
const String twitchEmbedParent = 'net.e1547';

/// §833: official Twitch embed URL for a live channel,
/// VOD or clip page/embed, null for non-Twitch or
/// non-playable Twitch pages. Live/VOD/collection use
/// player.twitch.tv (a VOD id carries its `v` prefix
/// there); clips use their own clips.twitch.tv/embed
/// player — `player.twitch.tv/?clip=…` is not a valid
/// argument set and Twitch refuses it. Legacy wrong
/// forms already saved/bookmarked are normalized.
String? twitchOfficialEmbedUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'twitch.tv' && !host.endsWith('.twitch.tv')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  String clipEmbed(String slug) =>
      'https://clips.twitch.tv/embed?clip='
      '${Uri.encodeComponent(slug)}'
      '&parent=$twitchEmbedParent&muted=false';
  String playerEmbed(String param, String value) =>
      'https://player.twitch.tv/?$param='
      '${Uri.encodeComponent(value)}'
      '&parent=$twitchEmbedParent&muted=false';
  String videoEmbed(String id) {
    final String bare = id.startsWith('v') ? id.substring(1) : id;
    return playerEmbed('video', 'v$bare');
  }

  if (host == 'clips.twitch.tv') {
    final String slug = segments.isNotEmpty && segments.first == 'embed'
        ? (uri.queryParameters['clip'] ?? '')
        : (segments.isEmpty ? '' : segments.first);
    return slug.isEmpty ? null : clipEmbed(slug);
  }
  if (host == 'player.twitch.tv') {
    final String clip = uri.queryParameters['clip'] ?? '';
    if (clip.isNotEmpty) return clipEmbed(clip);
    final String channel = uri.queryParameters['channel'] ?? '';
    if (channel.isNotEmpty) return playerEmbed('channel', channel);
    final String video = uri.queryParameters['video'] ?? '';
    if (video.isNotEmpty) return videoEmbed(video);
    final String collection = uri.queryParameters['collection'] ?? '';
    if (collection.isNotEmpty) {
      return playerEmbed('collection', collection);
    }
    return null;
  }
  if (segments.length >= 2 && segments.first == 'videos') {
    return videoEmbed(segments[1]);
  }
  if (segments.length >= 3 && segments[1] == 'clip') {
    return clipEmbed(segments[2]);
  }
  if (segments.length == 1 &&
      !const {
        'directory',
        'videos',
        'clips',
        'embed',
        'settings',
        'login',
        'signup',
        'search',
        'following',
        'subscriptions',
      }.contains(segments.first)) {
    return playerEmbed('channel', segments.first);
  }
  return null;
}

/// §1097: official Hanimu embed URL for a /hentai/<slug>
/// page or an /embed/<slug> entry, null otherwise. The
/// site's rule is streams only through its official
/// player, so this is the ONLY playable form: no stream
/// extraction, no DesktopIntegratedKind, no download.
/// controls=0 hides the site's own controls (the app
/// draws its bar below the stage, never over the image,
/// and drives the player through the official
/// postMessage protocol); a start offset (t/start) and
/// muted ride along when the entry carries them.
String? hanimuOfficialEmbedUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'hanimu.tv' && !host.endsWith('.hanimu.tv')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 ||
      !const {'hentai', 'embed'}.contains(segments.first)) {
    return null;
  }
  final String slug = segments[1];
  if (slug.isEmpty) return null;
  final Map<String, String> query = {'controls': '0'};
  final String? start =
      uri.queryParameters['t'] ?? uri.queryParameters['start'];
  if (start != null && start.isNotEmpty) query['t'] = start;
  final String? muted = uri.queryParameters['muted'];
  if (muted != null && muted.isNotEmpty) query['muted'] = muted;
  return Uri(
    scheme: 'https',
    host: 'hanimu.tv',
    pathSegments: ['embed', slug],
    queryParameters: query,
  ).toString();
}

/// §1097: true for any Hanimu playable entry (page or
/// embed form). Never an episode page: no isolation, no
/// extraction legs ever run on this host.
bool isHanimuPlayerUrl(String url) => hanimuOfficialEmbedUrl(url) != null;

/// §902 (Okami 2026-12-21 23:58 CST, desktop video +
/// Linux media controls «TikTok - Make Your Day»):
/// TikTok was the one Streaming video source never
/// recognised as an embed, so its watch page fell to
/// the native bar as a web stream (§683 guard missed
/// it) and mpv resolved the page itself — audio kept
/// sounding on Home with the bar paused/frozen and
/// nothing open. A TikTok video is its official
/// player/v1 embed; a live keeps its live page (no
/// official live embed form), still embed HTML for
/// the viewer/window, never mpv media.
String? tiktokOfficialEmbedUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'tiktok.com' && !host.endsWith('.tiktok.com')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 &&
      segments[0] == 'player' &&
      segments[1] == 'v1' &&
      RegExp(r'^\d+$').hasMatch(segments[2])) {
    return 'https://www.tiktok.com/player/v1/${segments[2]}';
  }
  if (segments.length >= 3 &&
      segments[1] == 'video' &&
      RegExp(r'^\d+$').hasMatch(segments[2])) {
    return 'https://www.tiktok.com/player/v1/${segments[2]}';
  }
  return null;
}

/// §902: TikTok live page (@user/live) — embed HTML
/// like a Kick channel page, never native media.
bool tiktokLivePageUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  if (host != 'tiktok.com' && !host.endsWith('.tiktok.com')) return false;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  return segments.length >= 2 &&
      segments[0].startsWith('@') &&
      segments[1] == 'live';
}

/// §833: official embed endpoints (Twitch player/clips,
/// YouTube/Vimeo/Bilibili/Kick players) are iframe
/// players: loaded top-level they have no embedding
/// page, so Twitch's `parent` cannot match and YouTube
/// answers Error 153. Episode pages stay top-level —
/// their own player, session and isolation live there.
bool embeddedPlayerNeedsIframeWrapper(String url) {
  if (isEpisodePageUrl(url)) return false;
  final Uri? uri = Uri.tryParse(embeddedPlayerUrlFor(url));
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  if (const {
    'player.twitch.tv',
    'clips.twitch.tv',
    'player.kick.com',
    'player.bilibili.com',
    'player.vimeo.com',
  }.contains(host)) {
    return true;
  }
  // §1097: the Hanimu official embed lives in the
  // wrapper iframe too — the wrapper page is the
  // postMessage bridge (origin-checked) and the app
  // controls sit outside the video rectangle.
  if (hanimuOfficialEmbedUrl(url) != null) return true;
  // §902: TikTok player/v1 is an official iframe
  // embed like the player.* endpoints above.
  if ((host == 'tiktok.com' || host.endsWith('.tiktok.com')) &&
      uri.path.startsWith('/player/v1/')) {
    return true;
  }
  return uri.path.contains('/embed');
}

/// §833: local page hosting an official embed in an
/// iframe, loaded under [embedPlayerBaseUrl] so the
/// embedding origin matches Twitch's `parent` (and
/// YouTube gets a real referrer, §251/§297).
/// §834 (Okami 2026-12-20 22:22 CST: «los videos tienen
/// 2 botones para poner pantalla completa, el de la app
/// y el de el reproductor y cada uno da un resultado
/// diferente»): the iframe grants no fullscreen
/// permission, so the player's own fullscreen button
/// hides/disables itself and the app's fullscreen (the
/// centered, contained stage with the playback bar) is
/// the only one. The player's HTML fullscreen stuck
/// the video to the top in portrait and to the left in
/// landscape, outside the app chrome.
String embeddedIframePlayerHtml(String embedUrl) {
  final String src = embedUrl
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;');
  return '<!doctype html><html><head><meta name="viewport" '
      'content="width=device-width, initial-scale=1">'
      '<style>html,body{margin:0;padding:0;background:#000;'
      'height:100%}iframe{border:0;width:100%;height:100%}'
      '</style></head><body>'
      '<iframe src="$src" '
      'allow="autoplay; encrypted-media; picture-in-picture"></iframe>'
      '</body></html>';
}

/// §1097: wrapper page for the Hanimu official embed,
/// with the postMessage bridge the site's developer
/// protocol defines. Inbound: only messages from
/// https://hanimu.tv carrying protocol 'hanimu-embed'
/// are accepted; they are forwarded to the mobile
/// JavaScriptChannel 'FluffyHanimuPlayer' when present
/// and queued for the desktop inline stage, which has
/// no channel and drains the queue by evaluateJavaScript
/// (window.__fluffyHanimuDrain). Outbound:
/// window.__fluffyHanimuPost(json) posts a command
/// object to the iframe at the exact hanimu.tv origin.
/// The iframe grants no fullscreen permission (one app
/// fullscreen, §834) and controls=0 in the embed URL
/// means nothing of the site's is drawn over the image.
/// A hello command goes out when the iframe loads so
/// the player answers with its state.
String hanimuEmbeddedIframePlayerHtml(String embedUrl) {
  final String src = embedUrl
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;');
  return '<!doctype html><html><head><meta name="viewport" '
      'content="width=device-width, initial-scale=1">'
      '<style>html,body{margin:0;padding:0;background:#000;'
      'height:100%}iframe{border:0;width:100%;height:100%}'
      '</style></head><body>'
      '<iframe id="fluffy-hanimu-frame" src="$src" '
      'allow="autoplay; encrypted-media; picture-in-picture"></iframe>'
      '<script>'
      '(function(){'
      'var frame=document.getElementById("fluffy-hanimu-frame");'
      'var queue=[];'
      'window.__fluffyHanimuQueue=queue;'
      'window.__fluffyHanimuDrain=function(){'
      'var out=JSON.stringify(queue);queue.length=0;return out;};'
      'window.__fluffyHanimuPost=function(json){'
      'try{var obj=typeof json==="string"?JSON.parse(json):json;'
      'if(frame&&frame.contentWindow){'
      'frame.contentWindow.postMessage(obj,"https://hanimu.tv");}'
      '}catch(e){}};'
      'window.addEventListener("message",function(e){'
      'if(e.origin!=="https://hanimu.tv")return;'
      'var data=e.data;'
      'if(!data||data.protocol!=="hanimu-embed")return;'
      'queue.push(data);if(queue.length>64)queue.shift();'
      'try{if(window.FluffyHanimuPlayer){'
      'window.FluffyHanimuPlayer.postMessage(JSON.stringify(data));}'
      '}catch(err){}'
      '});'
      'frame.addEventListener("load",function(){'
      'window.__fluffyHanimuPost(JSON.stringify({'
      'protocol:"hanimu-embed",version:1,type:"command",'
      'id:"fluffy-hello",method:"hello",args:[]}));'
      '});'
      '})();'
      '</script>'
      '</body></html>';
}

/// §1097: one official-protocol command as JSON, ready
/// for window.__fluffyHanimuPost. Args are positional
/// (seek seconds, setVolume 0..1, setQuality height or
/// 'auto'); no URL or token ever rides in a command.
String hanimuEmbedCommandJson(
  String method, {
  List<Object?> args = const [],
  String? id,
}) => jsonEncode({
  'protocol': 'hanimu-embed',
  'version': 1,
  'type': 'command',
  'id': id ?? 'fluffy-$method',
  'method': method,
  'args': args,
});

/// §1097: playback state an embed player reports (the
/// Hanimu protocol state, trimmed to what the app bar
/// and the below-stage controls consume). Published
/// through [EmbedPlayerControls.stateFor] so a bar can
/// read position/duration without the embed ever
/// becoming native media.
class EmbedPlayerState {
  const EmbedPlayerState({
    this.ready = false,
    this.playing = false,
    this.paused = true,
    this.waiting = false,
    this.ended = false,
    this.muted = false,
    this.volume = 1,
    this.currentTime = 0,
    this.duration = 0,
    this.quality,
    this.autoQuality = true,
    this.qualityHeights = const [],
    this.errorCode,
  });

  final bool ready;
  final bool playing;
  final bool paused;
  final bool waiting;
  final bool ended;
  final bool muted;

  /// 0..1, as the protocol reports it.
  final double volume;
  final double currentTime;
  final double duration;

  /// Selected quality height, null while auto/unknown.
  final int? quality;
  final bool autoQuality;

  /// Heights the player offers (setQuality takes one
  /// of these or 'auto'); empty when unreported.
  final List<int> qualityHeights;

  /// Protocol error code ('not_found' / 'media').
  final String? errorCode;

  EmbedPlayerState copyWith({bool? ready, String? errorCode}) =>
      EmbedPlayerState(
        ready: ready ?? this.ready,
        playing: playing,
        paused: paused,
        waiting: waiting,
        ended: ended,
        muted: muted,
        volume: volume,
        currentTime: currentTime,
        duration: duration,
        quality: quality,
        autoQuality: autoQuality,
        qualityHeights: qualityHeights,
        errorCode: errorCode ?? this.errorCode,
      );
}

/// §1097: one parsed Hanimu protocol message (event or
/// reply). [state] rides on events that carry it;
/// [errorCode] is the protocol code for error events
/// and failed replies, never a URL or token.
class HanimuEmbedMessage {
  const HanimuEmbedMessage({
    required this.type,
    this.event,
    this.state,
    this.errorCode,
    this.ok,
  });

  final String type;
  final String? event;
  final EmbedPlayerState? state;
  final String? errorCode;
  final bool? ok;
}

EmbedPlayerState? _hanimuStateFrom(Object? raw) {
  if (raw is! Map) return null;
  double number(Object? value, double fallback) =>
      value is num ? value.toDouble() : fallback;
  bool flag(Object? value, bool fallback) => value is bool ? value : fallback;
  final List<int> heights = [];
  final Object? qualities = raw['qualities'];
  if (qualities is List) {
    for (final Object? entry in qualities) {
      final Object? height = entry is Map
          ? (entry['height'] ?? entry['quality'] ?? entry['value'])
          : entry;
      final int? parsed = height is num
          ? height.toInt()
          : int.tryParse('$height');
      if (parsed != null && parsed > 0 && !heights.contains(parsed)) {
        heights.add(parsed);
      }
    }
    heights.sort((a, b) => b.compareTo(a));
  }
  final Object? quality = raw['quality'];
  return EmbedPlayerState(
    ready: flag(raw['loaded'], false),
    playing: flag(raw['playing'], false),
    paused: flag(raw['paused'], true),
    waiting: flag(raw['waiting'], false),
    ended: flag(raw['ended'], false),
    muted: flag(raw['muted'], false),
    volume: number(raw['volume'], 1).clamp(0, 1),
    currentTime: number(raw['currentTime'], 0),
    duration: number(raw['duration'], 0),
    quality: quality is num ? quality.toInt() : int.tryParse('$quality'),
    autoQuality: flag(raw['autoQuality'], true),
    qualityHeights: heights,
  );
}

/// §1097: parse one bridge message (JSON string from
/// the JavaScriptChannel / desktop drain, or an already
/// decoded map). Anything not carrying the hanimu-embed
/// protocol is refused — the wrapper already checks
/// origin, this is the Dart-side second lock.
HanimuEmbedMessage? parseHanimuEmbedMessage(Object? raw) {
  Object? decoded = raw;
  if (raw is String) {
    try {
      decoded = jsonDecode(raw);
    } on Object {
      return null;
    }
  }
  if (decoded is! Map) return null;
  if (decoded['protocol'] != 'hanimu-embed') return null;
  final String type = '${decoded['type'] ?? ''}';
  if (type != 'event' && type != 'reply') return null;
  String? errorCode;
  final Object? detail = decoded['detail'];
  if (detail is Map && detail['code'] != null) {
    errorCode = '${detail['code']}';
  }
  final Object? error = decoded['error'];
  if (errorCode == null && error is Map && error['code'] != null) {
    errorCode = '${error['code']}';
  } else if (errorCode == null && error is String && error.isNotEmpty) {
    errorCode = error;
  }
  EmbedPlayerState? state = _hanimuStateFrom(decoded['state']);
  final String? event = decoded['event'] == null ? null : '${decoded['event']}';
  if (state != null &&
      (event == 'ready' || event == 'canplay' || event == 'playing')) {
    state = state.copyWith(ready: true);
  }
  if (state != null && errorCode != null) {
    state = state.copyWith(errorCode: errorCode);
  }
  return HanimuEmbedMessage(
    type: type,
    event: event,
    state: state,
    errorCode: errorCode,
    ok: decoded['ok'] is bool ? decoded['ok'] as bool : null,
  );
}

/// §834: same one-fullscreen rule inside a top-level
/// embedded page (episode page, Picarto popout): hide
/// the player's own fullscreen control and neutralize
/// the fullscreen APIs, so only the app's fullscreen
/// button remains. A cross-origin player iframe cannot
/// be styled from here, so its `allowfullscreen`
/// permission is stripped instead — without it the
/// player cannot enter HTML fullscreen and hides or
/// disables its button. Re-applied on an interval
/// while the site's player mounts late.
const String embeddedPlayerFullscreenLockJs = r"""
(function(){
  if (window.__fluffyFullscreenLock) return;
  window.__fluffyFullscreenLock = true;
  var css =
    'video::-webkit-media-controls-fullscreen-button' +
    '{display:none !important}' +
    '.vjs-fullscreen-control,.jw-icon-fullscreen,' +
    '.mejs-fullscreen-button,.plyr__control[data-plyr="fullscreen"],' +
    'button[class*="fullscreen" i],[role="button"][class*="fullscreen" i],' +
    'a[class*="fullscreen" i],button[aria-label*="fullscreen" i],' +
    'button[aria-label*="full screen" i],' +
    'button[title*="fullscreen" i]{display:none !important}';
  function apply(){
    // §834: a player that still slipped into HTML
    // fullscreen (before the lock landed) is brought
    // straight back — leaving it with the phone back
    // button left a black screen with no way back into
    // the app (Okami capture 2026-12-20 22:25 CST).
    if (document.fullscreenElement && document.exitFullscreen) {
      document.exitFullscreen().catch(function(){});
    }
    if (!document.getElementById('fluffy-fullscreen-lock')) {
      var style = document.createElement('style');
      style.id = 'fluffy-fullscreen-lock';
      style.textContent = css;
      (document.head || document.documentElement).appendChild(style);
    }
    document.querySelectorAll('iframe').forEach(function(frame){
      frame.removeAttribute('allowfullscreen');
      frame.removeAttribute('webkitallowfullscreen');
      frame.removeAttribute('mozallowfullscreen');
      var allow = frame.getAttribute('allow');
      if (allow && allow.indexOf('fullscreen') >= 0) {
        frame.setAttribute('allow',
          allow.replace(/fullscreen[^;]*(;|$)/g, '').trim());
      }
    });
  }
  try {
    var noop = function(){ return Promise.resolve(); };
    Element.prototype.requestFullscreen = noop;
    Element.prototype.webkitRequestFullscreen = noop;
    Element.prototype.mozRequestFullScreen = noop;
    Element.prototype.msRequestFullscreen = noop;
    if (window.HTMLVideoElement) {
      HTMLVideoElement.prototype.webkitEnterFullscreen = function(){};
    }
    Object.defineProperty(document, 'fullscreenEnabled',
      {get: function(){ return false; }});
  } catch (e) {}
  apply();
  var tries = 0;
  var timer = setInterval(function(){
    tries++;
    apply();
    if (tries > 60) clearInterval(timer);
  }, 500);
})();
""";

/// Canonical watch-page URL for an external video embed.
///
/// Embed URLs (`youtube-nocookie.com/embed/<id>`,
/// `player.vimeo.com/video/<id>`) are meant to live inside an
/// iframe on another page. Opening one directly in the browser
/// fails — YouTube answers Error 153 (player configuration)
/// because the embed has no embedding page/referrer (phone
/// evidence 2026-12-09, FurAffinity embedded video). Anything
/// the user opens externally must therefore go to the normal
/// watch page instead. Non-embed URLs pass through unchanged.
String canonicalExternalVideoUrl(String url) {
  final String trimmed = url.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return trimmed;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();

  // §1097: opening externally goes to the Hanimu
  // title page, never the bare controls=0 embed.
  if ((host == 'hanimu.tv' || host.endsWith('.hanimu.tv')) &&
      segments.length >= 2 &&
      segments.first == 'embed') {
    return 'https://hanimu.tv/hentai/${segments[1]}';
  }
  const Set<String> youTubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
  };
  if (youTubeHosts.contains(host) &&
      segments.length >= 2 &&
      const {'embed', 'shorts', 'live', 'v'}.contains(segments[0])) {
    final Map<String, String> query = {'v': segments[1]};
    // Embeds carry the start offset as `start=<seconds>`;
    // watch pages take `t=<seconds>s`.
    final String? start =
        uri.queryParameters['start'] ?? uri.queryParameters['t'];
    if (start != null && start.isNotEmpty) {
      query['t'] = RegExp(r'^\d+$').hasMatch(start) ? '${start}s' : start;
    }
    return Uri.https('www.youtube.com', '/watch', query).toString();
  }

  const Set<String> vimeoHosts = {
    'vimeo.com',
    'www.vimeo.com',
    'player.vimeo.com',
  };
  if (vimeoHosts.contains(host) &&
      segments.length >= 2 &&
      segments[0] == 'video' &&
      int.tryParse(segments[1]) != null) {
    // A private-video hash travels as `?h=` on the player URL
    // and as a path segment on the watch page.
    final String? hash = uri.queryParameters['h'];
    final String path =
        '/${segments[1]}${hash != null && hash.isNotEmpty ? '/$hash' : ''}';
    final Uri watch = Uri.https('vimeo.com', path);
    return uri.fragment.isEmpty
        ? watch.toString()
        : watch.replace(fragment: uri.fragment).toString();
  }

  // §833: a Twitch embed is not a page to open directly
  // (its parent names the embedding app, not the
  // browser); externally it opens the channel, VOD or
  // clip page instead.
  if (host == 'player.twitch.tv' || host == 'clips.twitch.tv') {
    final String clip = host == 'clips.twitch.tv'
        ? (segments.isNotEmpty && segments.first == 'embed'
              ? (uri.queryParameters['clip'] ?? '')
              : (segments.isEmpty ? '' : segments.first))
        : (uri.queryParameters['clip'] ?? '');
    if (clip.isNotEmpty) {
      return 'https://clips.twitch.tv/${Uri.encodeComponent(clip)}';
    }
    final String channel = uri.queryParameters['channel'] ?? '';
    if (channel.isNotEmpty) {
      return 'https://www.twitch.tv/${Uri.encodeComponent(channel)}';
    }
    final String video = uri.queryParameters['video'] ?? '';
    if (video.isNotEmpty) {
      final String bare = video.startsWith('v') ? video.substring(1) : video;
      return 'https://www.twitch.tv/videos/$bare';
    }
  }

  // §791: the official Bilibili player page is an embed;
  // opening externally goes to the watch page.
  if (host == 'player.bilibili.com') {
    final String part =
        uri.queryParameters['p'] ?? uri.queryParameters['page'] ?? '1';
    final String suffix = part != '1' && RegExp(r'^\d+$').hasMatch(part)
        ? '?p=$part'
        : '';
    final String? bvid = uri.queryParameters['bvid'];
    if (bvid != null && bvid.isNotEmpty) {
      return 'https://www.bilibili.com/video/$bvid$suffix';
    }
    final String? aid = uri.queryParameters['aid'];
    if (aid != null && aid.isNotEmpty) {
      return 'https://www.bilibili.com/video/av$aid$suffix';
    }
  }

  return trimmed;
}

/// §685: an episode *page* (Hanime /videos/hentai/<slug>,
/// HentaiLa /ver/<slug>, Hentai Haven /watch/<slug>,
/// AnimeAV1 /ver/<slug> saved accounts, §691 Anikoto
/// /watch/<slug>/ep-<n>, AnimeOnsen watch/details
/// and §692 AniPM /anime/<slug>/episode-<n>)
/// is HTML with its own player —
/// never direct media. Okami tablet: a Hanime episode
/// handed to the native player as a streaming mp4 did
/// not play; the episode page opens embedded in the
/// viewer instead. No API key exists for these sites
/// and none is asked for; guest page / website session
/// only, behind the NSFW gate where the source is NSFW.
/// §859/§860: a Watch2gether room page (Anikoto
/// /watch2gether/<id> and its /create/<slug> entry,
/// AniPM /watch-together/<code>) is HTML with the
/// site's own player, chat and host controls — it
/// opens embedded whole in the viewer, never as
/// direct media and never isolated to just the
/// player (isolation would hide chat/host panel).
bool isWatchRoomUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  bool hostIs(String domain) => host == domain || host.endsWith('.$domain');
  if (hostIs('anikoto.cz') ||
      hostIs('anikototv.bz') ||
      hostIs('anikoto.site')) {
    return segments.length >= 2 && segments[0] == 'watch2gether';
  }
  if (hostIs('anipm.pk')) {
    return segments.length >= 2 && segments[0] == 'watch-together';
  }
  return false;
}

bool isEpisodePageUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  bool hostIs(String domain) => host == domain || host.endsWith('.$domain');
  if (hostIs('hanime.tv')) {
    return segments.length >= 3 &&
        segments[0] == 'videos' &&
        segments[1] == 'hentai';
  }
  if (hostIs('hentaila.com')) {
    // §688 HAR: episode page is /media/<slug>/<episode>
    // (legacy /ver/<slug> kept).
    return segments.length >= 2 &&
        (segments[0] == 'ver' ||
            (segments[0] == 'media' && segments.length >= 3));
  }
  if (hostIs('animeav1.com')) {
    // §691: saved AnimeAV1 accounts/Watch Later only;
    // no AnimeAV1 preset remains.
    return segments.length >= 2 && segments[0] == 'ver';
  }
  if (hostIs('anikoto.cz') ||
      hostIs('anikototv.bz') ||
      hostIs('anikoto.site')) {
    // §691: /watch/<slug>/ep-<n> (and the anime page)
    // keeps its subtitle/dub choice in its own player.
    return segments.length >= 2 && segments[0] == 'watch';
  }
  if (hostIs('anipm.pk')) {
    // §692: /anime/<slug>/episode-<n> (or ?ep=<n>) keeps
    // its sub/dub choice in its own player.
    return segments.length >= 2 &&
        segments[0] == 'anime' &&
        ((segments.length >= 3 && segments[2].startsWith('episode-')) ||
            uri.queryParameters.containsKey('ep'));
  }
  if (hostIs('animeonsen.xyz')) {
    return segments.isEmpty ||
        const {'watch', 'details', 'anime'}.contains(segments[0]);
  }
  // §1068 (Okami 2026-12-26 00:42 CST Android:
  // «Hentaidb ds error en la reproduccion», detail
  // «Video did not play»): /watch, /r34 and /3d pages
  // were neither episode nor embed URLs, so the post
  // file (the page itself) went to mpv as media and
  // could never play. They are episode pages like
  // the §1015 desktop kind; series /s and manga
  // /comics never are.
  if (hostIs('hentaidb.xyz')) {
    return segments.length >= 2 &&
        const {'watch', 'r34', '3d'}.contains(segments[0]);
  }
  if (hostIs('hentaihaven.xxx')) {
    // §878: an R34 video page (/rule34/video/<slug>/)
    // is an episode page with the site's own player,
    // like /watch/<slug>/ — segments[0] is 'rule34',
    // so it never matched and R34 videos could not
    // play embedded (Okami 2026-12-21 17:57 CST).
    return (segments.length >= 2 &&
            const {'watch', 'episode', 'video'}.contains(segments[0])) ||
        (segments.length >= 3 &&
            segments[0] == 'rule34' &&
            segments[1] == 'video');
  }
  return false;
}

/// §700: isolate the player on an episode page (Okami
/// 2026-12-18 20:01 CST: "episodio aparece con página,
/// no solo video"). Moves the largest video/iframe
/// player container to the body root, hides everything
/// else and sizes it to the viewport; retries while the
/// site's player mounts. Null for official embeds
/// (Twitch/YouTube player pages are already only video).
/// §710: ad/popup hosts never isolated as the player
/// and never navigated to (Okami 2026-12-18 23:56 CST:
/// HentaiLa chapter black with a Stripchat popup; the
/// HAR player iframe is yourupload.com while ads ride
/// adtng/tsyndicate).
const Set<String> embeddedAdHosts = {
  // §911 (Okami 2026-12-22 00:49 CST, desktop §901:
  // «R34 en hentaihaven se reproduce asi» — pre-roll
  // ad video small in the corner, title/metadata/
  // About panel all visible, no player stage):
  // Hentai Haven's ad network is havenclick (HAR
  // hentaihaven-home already served: js/cdn/t
  // .havenclick.com + /api/ads), and it was missing
  // here, so its pre-roll <video> counted as the
  // player. Suffix match covers every subdomain.
  'havenclick.com',
  'stripchat.com',
  'tsyndicate.com',
  'adtng.com',
  'exoclick.com',
  'juicyads.com',
  'trafficjunky.net',
  'popads.net',
  'propellerads.com',
  'adsterra.com',
  'clickadu.com',
  'hilltopads.net',
  'doubleclick.net',
  'googlesyndication.com',
};

bool isEmbeddedAdHost(String host) {
  final String h = host.toLowerCase();
  return embeddedAdHosts.any((ad) => h == ad || h.endsWith('.$ad'));
}

/// §710: main-frame navigation inside the embedded
/// player stays on the episode/embed host family (or a
/// known official player host); popups to ad hosts are
/// refused. Subframes load freely except ad hosts, so
/// the site's own player iframe (yourupload etc.) works.
bool embeddedNavigationAllowed({
  required String pageUrl,
  required String requestUrl,
  required bool isMainFrame,
}) {
  final Uri? request = Uri.tryParse(requestUrl.trim());
  if (request == null || request.host.isEmpty) return true;
  final String host = request.host.toLowerCase();
  if (isEmbeddedAdHost(host)) return false;
  if (!isMainFrame) return true;
  final Uri? page = Uri.tryParse(pageUrl.trim());
  final String pageHost = (page?.host ?? '').toLowerCase();
  bool sameFamily(String a, String b) =>
      a == b || a.endsWith('.$b') || b.endsWith('.$a');
  if (pageHost.isNotEmpty && sameFamily(host, pageHost)) return true;
  const Set<String> playerHosts = {
    'youtube.com',
    'youtu.be',
    'youtube-nocookie.com',
    'twitch.tv',
    'kick.com',
    'vimeo.com',
    'dailymotion.com',
    'ok.ru',
    'picarto.tv',
    'yourupload.com',
    // §836: AniPM's player is embed.settlar.io (HAR
    // episode-and-controls); a main-frame hop to it
    // must not be refused as a popup.
    'settlar.io',
    // §898: Anikoto's resolved player embed.
    'megaplay.buzz',
    'vidcache.net',
    'bilibili.com',
    'tiktok.com',
    // §1097: the Hanimu official embed host; the
    // wrapper main frame may reach it and nothing
    // else of the site beyond its own family.
    'hanimu.tv',
  };
  return playerHosts.any((known) => sameFamily(host, known));
}

String? episodePlayerIsolationJs(String url, {bool soloPlayerWindow = false}) {
  if (!isEpisodePageUrl(url)) return null;
  // §882 (Okami 2026-12-21 18:12 CST: «Anipm aun no
  // reproduce», black stage on §877): AniPM's settlar
  // player stayed black through §748/§784/§836/§839
  // isolation fixes. Isolating it hides the site's
  // own play surface around a cross-origin iframe
  // the app cannot nudge, so AniPM keeps its page:
  // ads/popups still die, the player iframe gets
  // autoplay permission and is scrolled into view,
  // and its own play button stays reachable.
  // §923 (Okami 2026-12-22 11:01 CST, §922 desktop,
  // Tougen Anki ep. 1: «Anipm no solo no abre en
  // embeded, si no que abre la ventana completa en
  // ves de solo el reproductor»): that keep-page
  // rule is exactly what the desktop fallback
  // window showed — the whole SPA (nav, episode
  // list, «¿Seguir viendo?» overlay) because the
  // embed resolution had failed and the window
  // launched the episode page. The page demonstrably
  // mounts and plays there now, so the desktop
  // solo-player window isolates it like every
  // sibling (clicking «Continuar» first, below);
  // mobile keeps the §882 page, untouched.
  final Uri? uri = Uri.tryParse(url.trim());
  final String host = (uri?.host ?? '').toLowerCase();
  final bool aniPm = host == 'anipm.pk' || host.endsWith('.anipm.pk');
  if (aniPm && !soloPlayerWindow) {
    return r"""
(function(){
  if (window.__fluffyAniPm) return;
  window.__fluffyAniPm = true;
  window.open = function(){ return null; };
  var tries = 0;
  var timer = setInterval(function(){
    tries++;
    var player = document.querySelector(
      'iframe[src*="settlar"], video, iframe[src*="embed"]');
    if (player) {
      if (player.tagName === 'IFRAME') {
        player.setAttribute('allow',
          'autoplay; encrypted-media; picture-in-picture');
        player.setAttribute('allowfullscreen', '');
      }
      player.scrollIntoView({block: 'center'});
      if (tries > 10) clearInterval(timer);
    } else if (tries > 60) {
      clearInterval(timer);
    }
  }, 500);
})();
""";
  }
  const String generic = r"""
(function(){
  if (window.__fluffyIsolate) return;
  window.__fluffyIsolate = true;
  // §898: a resolved player embed (Anikoto megaplay,
  // AniPM settlar) is already only the player —
  // isolating it hid its own surface and stranded a
  // black window with the server picker floating
  // (Okami 2026-12-21 21:14 CST). Nudge its play
  // surface and kill ads, hide nothing.
  if (/(^|\.)(megaplay\.buzz|settlar\.io)$/.test(location.hostname)) {
    window.open = function(){ return null; };
    var embedTries = 0;
    var embedTimer = setInterval(function(){
      embedTries++;
      var v = document.querySelector('video');
      if (v && !v.paused && v.currentTime > 0) {
        clearInterval(embedTimer);
        return;
      }
      var btn = document.querySelector(
        'button[aria-label="Play video" i], ' +
        '[class*="play-button"], [class*="playButton"], ' +
        '.jw-icon-display, .vjs-big-play-button');
      if (btn) btn.click();
      else if (v) { var p = v.play(); if (p && p.catch) p.catch(function(){}); }
      if (embedTries > 30) clearInterval(embedTimer);
    }, 500);
    return;
  }
  var adHosts = ['havenclick.com','stripchat.com','tsyndicate.com',
    'adtng.com','exoclick.com','juicyads.com','trafficjunky.net',
    'popads.net','propellerads.com','adsterra.com','clickadu.com',
    'hilltopads.net','doubleclick.net','googlesyndication.com'];
  function isAd(el){
    // §911: a pre-roll ad is a <video> whose source
    // often lives in currentSrc/<source>, not the
    // src attribute — check every place it can name
    // its host, poster included.
    var src = '';
    if (el.getAttribute) {
      src = (el.getAttribute('src') || '') + ' ' +
        (el.getAttribute('poster') || '');
    }
    if (el.currentSrc) src += ' ' + el.currentSrc;
    if (el.querySelector) {
      var inner = el.querySelector('source[src]');
      if (inner) src += ' ' + (inner.getAttribute('src') || '');
    }
    return adHosts.some(function(h){ return src.indexOf(h) >= 0; });
  }
  function killAds(){
    document.querySelectorAll('iframe, ins, a[target="_blank"]')
      .forEach(function(el){ if (isAd(el)) el.remove(); });
  }
  // §932 (Okami 2026-12-23 10:33 CST, §926+§928+§929
  // PC Hanime: «se esta poniendo en pantalla
  // completa el cuadrito de advertising y no el
  // video»): Hanime's ad is not an ad-host iframe
  // killAds can name — it is a same-page
  // ADVERTISEMENT / CLOSE AD box, and isolation
  // only knew ads by src host, so the ad box (or
  // the video/iframe inside it) could win the
  // stage, and a role=dialog ad was exempt from
  // hiding as a «visible dialog». An ad is now
  // also what it labels itself: ADVERTISEMENT /
  // CLOSE AD text or ad-named class/id/aria.
  function adLabel(el){
    if (!el) return '';
    var label = '';
    if (el.getAttribute) {
      label = (el.getAttribute('aria-label') || '') + ' ' +
        (el.getAttribute('class') || '') + ' ' +
        (el.getAttribute('id') || '');
    }
    // Short text only: a page/article container
    // mentioning ads in prose is not an ad box.
    var text = (el.textContent || '').trim();
    if (text.length <= 120) label += ' ' + text;
    return label.toLowerCase();
  }
  function isAdBox(el){
    if (!el) return false;
    if (isAd(el)) return true;
    var label = adLabel(el);
    if (/advertisement|close ad|cerrar anuncio/.test(label)) {
      return true;
    }
    return /(^|[-_\s])(ad|ads|advert|advertising|preroll)([-_\s]|$)/
      .test(label);
  }
  function inAdBox(el){
    var node = el;
    for (var i = 0; node && i < 5; i++) {
      if (isAdBox(node)) return true;
      node = node.parentElement;
    }
    return false;
  }
  function closeAds(){
    // The site's own CLOSE AD control first — a
    // hand tap on it is what dismisses the box and
    // lets HTVPlayer mount its poster underneath.
    document.querySelectorAll(
      'button, a, [role="button"]').forEach(function(el){
      var label = ((el.textContent || '') + ' ' +
        (el.getAttribute('aria-label') || '')).trim()
        .toLowerCase();
      if (/^(close ad|cerrar anuncio)\b/.test(label)) {
        try { el.click(); } catch (e) {}
      }
    });
    // Whatever ad box survives the click never
    // paints over the stage — unless it also holds
    // the real poster/player, in which case only
    // its ad-labelled children hide.
    document.querySelectorAll(
      'dialog[open], [role="dialog"], ' +
      '[role="alertdialog"]').forEach(function(el){
      if (!isAdBox(el)) return;
      var holdsPlayer = el.querySelector(
        'button[aria-label="Play video" i], ' +
        'img[alt="Video poster" i]');
      if (!holdsPlayer) el.style.display = 'none';
    });
    killAds();
    hideChat();
  }
  // §952 (Okami 2026-12-24 10:17 CST Android Hanime
  // fallback capture): the site chat avatar bubble
  // floated over the isolated stage — page chrome
  // that mounts late, after the isolation passes
  // already stopped. A fixed chat/support widget
  // holding no video/poster never paints over the
  // player; the watchdog below keeps hiding it.
  function hideChat(){
    document.querySelectorAll(
      '[class*="chat" i], [id*="chat" i], ' +
      '[class*="intercom" i], [id*="intercom" i], ' +
      '[class*="crisp" i], [id*="crisp" i], ' +
      '[class*="drift" i], [class*="support-widget" i]'
    ).forEach(function(el){
      if (el.querySelector('video, iframe')) return;
      if (posterIn(el)) return;
      var pos = '';
      try { pos = getComputedStyle(el).position; } catch (e) {}
      if (pos === 'fixed' || pos === 'absolute') {
        el.style.display = 'none';
      }
    });
  }
  // Popups never open; the player keeps its own controls.
  window.open = function(){ return null; };
  // §909 (Okami 2026-12-22 00:43 CST, desktop §901:
  // «Hanime sigue trabado al abrir video en
  // escritorio», poster fullscreen with its play
  // circle, nothing starting): the §897 poster click
  // was one-shot — a click landing before HTVPlayer
  // hydrated (no handler attached yet) was lost, the
  // __fluffyPosterClicked flag blocked every retry,
  // and the timer counted that click as «started» and
  // stopped after ~5s, stranding the poster forever.
  // The poster is now clicked again (throttled) for
  // as long as it stays visible and nothing plays,
  // and only real playback — never a click — ends
  // the passes early.
  function posterIn(root){
    var btn = root.querySelector(
      'button[aria-label="Play video" i], ' +
      'button[aria-label*="play" i]');
    if (btn) return btn;
    var img = root.querySelector('img[alt="Video poster" i]');
    if (img) return img.closest('button') || img.parentElement;
    // §964 (Okami 2026-12-24 12:06 CST PC Hanime:
    // «no llega ni al anuncio», fallback window =
    // full-bleed poster + play circle, dead): that
    // poster is neither a play-labelled button nor
    // an img[alt="Video poster"] — it is the video
    // element's own poster surface / a poster-class
    // div, so isolation never clicked it and the
    // preroll never even mounted. Hanime only: the
    // poster surface itself is the tap target.
    if (/(^|\.)hanime\.tv$/.test(location.hostname)) {
      // §967 (Okami 2026-12-24 12:33 CST PC, build
      // §950-§964: «Hanime sigue igual», same dead
      // poster window): querySelector returned the
      // first poster-shaped node in document order
      // — a related-video thumbnail or a hidden
      // poster div — and the stage surface was
      // never tapped. The poster is the largest
      // visible candidate, never the first.
      var cands = Array.prototype.slice.call(root.querySelectorAll(
        'video[poster], [class*="poster" i], video'));
      cands = cands.filter(function(el){
        var r = el.getBoundingClientRect();
        return r.width > 200 && r.height > 100 &&
          el.style.display !== 'none';
      });
      cands.sort(function(a, b){
        var ra = a.getBoundingClientRect();
        var rb = b.getBoundingClientRect();
        return rb.width * rb.height - ra.width * ra.height;
      });
      return cands[0] || null;
    }
    return null;
  }
  function posterVisible(btn){
    if (!btn) return false;
    // §967: when the poster surface is the <video>
    // itself, it stops being a poster once a source
    // is attached and frames can move — counting it
    // visible forever kept the passes clicking the
    // playing video (toggling pause) and blocked
    // «started» from ever reading true.
    if (btn.tagName === 'VIDEO' &&
        (btn.currentSrc || btn.src) &&
        (!btn.paused || btn.readyState >= 2)) {
      return false;
    }
    var r = btn.getBoundingClientRect();
    return r.width > 0 && r.height > 0 &&
      btn.style.display !== 'none';
  }
  function anyPlaying(root){
    // §911: a playing pre-roll ad is not playback —
    // counting it ended the isolation passes after
    // ~5s (17s ad still up, real player not yet
    // mounted) and blocked the poster click.
    return Array.prototype.some.call(
      root.querySelectorAll('video'), function(v){
        return !isAd(v) && !inAdBox(v) && !v.paused && v.currentTime > 0;
      });
  }
  function clickPoster(btn){
    var now = Date.now();
    if (window.__fluffyPosterClickAt &&
        now - window.__fluffyPosterClickAt < 1800) return;
    // §981: auto-taps every 1.8 s up to 20 fought
    // the player (and any hand tap) toggling the
    // poster. Six auto-taps, then the isolated
    // stage is left alone for a hand tap.
    if ((window.__fluffyPosterClicks || 0) >= 6) return;
    window.__fluffyPosterClickAt = now;
    window.__fluffyPosterClicks =
      (window.__fluffyPosterClicks || 0) + 1;
    window.__fluffyPosterClicked = true;
    // §917: HTVPlayer's root listens to pointerdown;
    // a bare synthetic click never started it on
    // desktop (§914 poster stuck). Send the full
    // pointer sequence a hand tap sends.
    // §923: HTVPlayer's root reads the pointer
    // position; a coordinate-less synthetic tap
    // left the §922 poster dead even clicked by
    // hand through the isolation box.
    var rect = btn.getBoundingClientRect();
    var opts = {bubbles: true, cancelable: true,
      pointerId: 1, pointerType: 'mouse',
      isPrimary: true,
      clientX: rect.left + rect.width / 2,
      clientY: rect.top + rect.height / 2};
    // §967: a hand tap lands on the topmost element
    // at the center — the play-circle overlay — not
    // on the poster/video under it. Synthetic events
    // dispatched to the surface bubble up, never
    // sideways into that overlay sibling, so its
    // handler never ran and the poster stayed dead
    // (§964 tapped the surface, §967 taps what a
    // hand would hit).
    var target = btn;
    try {
      var hit = document.elementFromPoint(
        opts.clientX, opts.clientY);
      if (hit && hit !== document.body &&
          hit !== document.documentElement) {
        target = hit;
      }
    } catch (e) {}
    try {
      target.dispatchEvent(new PointerEvent('pointerdown', opts));
    } catch (e) {}
    try {
      target.dispatchEvent(new MouseEvent('mousedown', opts));
    } catch (e) {}
    try {
      target.dispatchEvent(new PointerEvent('pointerup', opts));
    } catch (e) {}
    try {
      target.dispatchEvent(new MouseEvent('mouseup', opts));
    } catch (e) {}
    target.click();
  }
  // §921 (Okami 2026-12-22 10:14 CST, §918 desktop
  // PC: «Hanime aparece asi» — uniform grey window,
  // no poster, no player, page title never set):
  // isolation could strand that blank stage. A
  // large early candidate (ad/preview iframe before
  // HTVPlayer mounts) won the box, the real poster
  // sat in a hidden sibling, posterVisible() then
  // read false *because isolation hid it*, and the
  // timer counted «poster clicked and gone» as
  // started and stopped — grey/black forever, with
  // the session dialog's backdrop the only thing
  // left painting. Three guards below: a stage-
  // sized poster outside the box blocks isolation
  // (the page stays visible and clickable), only a
  // *visible* dialog is exempt from hiding (a hidden
  // dialog wrapper's backdrop must not cover the
  // stage), and «started» needs a sourced, ready
  // video — never just a missing poster. If the
  // passes still time out unstarted, the page is
  // restored whole instead of a blank stage.
  function restoreHidden(){
    document.querySelectorAll('[data-fluffy-hidden]').forEach(
      function(el){
        el.style.display = el.getAttribute('data-fluffy-hidden');
        el.removeAttribute('data-fluffy-hidden');
      });
  }
  function unisolate(){
    window.__fluffyUnisolated = true;
    restoreHidden();
    if (window.__fluffyBoxEl) {
      window.__fluffyBoxEl.style.cssText =
        window.__fluffyBoxCss || '';
    }
    if (window.__fluffyPlayerEl) {
      window.__fluffyPlayerEl.style.cssText =
        window.__fluffyPlayerCss || '';
    }
    document.documentElement.style.background = '';
    document.body.style.margin = '';
    document.body.style.padding = '';
    document.body.style.background = '';
    document.body.style.overflow = '';
  }
  function visibleDialogIn(el){
    if (!el.querySelectorAll) return false;
    var dialogs = el.tagName === 'DIALOG'
      ? [el]
      : Array.prototype.slice.call(el.querySelectorAll(
          'dialog[open], [role="dialog"], ' +
          '[role="alertdialog"]'));
    return dialogs.some(function(d){
      // §932: an ADVERTISEMENT dialog is not the
      // session dialog §917 protects — exempting it
      // left the ad box painting fullscreen.
      if (isAdBox(d)) return false;
      var r = d.getBoundingClientRect();
      return r.width > 0 && r.height > 0 &&
        window.getComputedStyle(d).display !== 'none' &&
        window.getComputedStyle(d).visibility !== 'hidden';
    });
  }
  function isolate(){
    if (window.__fluffyUnisolated) return false;
    closeAds();
    var cands = Array.prototype.slice.call(
      document.querySelectorAll('video, iframe'));
    cands = cands.filter(function(el){
      if (inAdBox(el)) return false;
      // §839: a blank/srcdoc iframe is a placeholder,
      // never the player — isolating it hides the real
      // player when it mounts beside it.
      if (el.tagName === 'IFRAME') {
        var src = el.getAttribute('src') || '';
        if (!src || src === 'about:blank') return false;
      }
      var r = el.getBoundingClientRect();
      return r.width > 200 && r.height > 100;
    });
    if (!cands.length) {
      // §909: HTVPlayer can show only its poster
      // before any <video> mounts — the poster click
      // is what mounts it, so it must not wait behind
      // a player candidate that does not exist yet.
      try {
        var earlyPoster = posterIn(document);
        if (posterVisible(earlyPoster) &&
            !anyPlaying(document)) {
          clickPoster(earlyPoster);
        }
      } catch (e) {}
      return false;
    }
    // §911: the largest stage wins. «A real <video>
    // wins» let a small pre-roll/preview video beat
    // the big player iframe (Hentai Haven R34: ad
    // video isolated, page metadata left visible,
    // no stage). A video still wins over an iframe
    // of comparable size — same stage, the video is
    // the player inside its wrapper.
    function candArea(el){
      var r = el.getBoundingClientRect();
      return r.width * r.height;
    }
    cands.sort(function(a,b){ return candArea(b) - candArea(a); });
    var player = cands[0];
    if (player.tagName !== 'VIDEO') {
      var bigVideo = cands.filter(function(el){
        return el.tagName === 'VIDEO' &&
          candArea(el) >= candArea(player) * 0.6;
      })[0];
      if (bigVideo) player = bigVideo;
    }
    var box = player;
    var playerArea = candArea(player) || 1;
    for (var i=0;i<4 && box.parentElement;i++){
      var p = box.parentElement;
      var r = p.getBoundingClientRect();
      if (r.width > window.innerWidth*1.05 ||
          r.height > window.innerHeight*1.4) break;
      // §911: never climb into page chrome — a
      // parent holding the title heading, or dwarfing
      // the player, is the article layout (title,
      // metadata, About panel), and isolating it
      // leaves all of that visible around a corner
      // ad. The player wrapper itself is stage-sized
      // and heading-free, poster overlay included.
      if (r.width * r.height > playerArea * 3) break;
      var heading = p.querySelector('h1, h2');
      if (heading && !box.contains(heading)) break;
      box = p;
      if (box === document.body) break;
    }
    // §921: a stage-sized poster outside the chosen
    // box means the box is not the player (early ad/
    // preview candidate, HTVPlayer not mounted yet).
    // Isolating it hides the real player and strands
    // the grey blank window; keep the page visible,
    // tap the poster, and let a later pass isolate
    // once the player itself is the candidate.
    var docPoster = posterIn(document);
    if (docPoster && !box.contains(docPoster)) {
      var pr = docPoster.getBoundingClientRect();
      if (pr.width > 200 && pr.height > 100) {
        restoreHidden();
        if (posterVisible(docPoster) &&
            !anyPlaying(document)) {
          clickPoster(docPoster);
        }
        return false;
      }
    }
    // §710: never move the box in the DOM — reparenting
    // an iframe reloads it and some players (HentaiLa /
    // yourupload) come back black. Hide everything that
    // is not an ancestor of the box, in place.
    // §839: restore what an earlier pass hid first —
    // AniPM mounts its real player late (settlar
    // session), and a sibling hidden around an early
    // preview/banner candidate trapped that player
    // display:none inside a black stage forever.
    restoreHidden();
    var node = box;
    while (node && node !== document.body){
      var parent = node.parentElement;
      if (!parent) break;
      Array.prototype.forEach.call(parent.children, function(el){
        // §917: never hide a dialog — HTVPlayer's
        // session-refresh modal (handshake refused)
        // was isolated away with the page chrome, so
        // the window showed a dead poster with no
        // reason and no way to refresh the session.
        // §921: only a *visible* dialog is exempt —
        // a hidden dialog wrapper left visible paints
        // its grey backdrop over the whole stage with
        // no modal in it (the §918 grey window).
        var isDialog = visibleDialogIn(el);
        if (el !== node && !isDialog) {
          if (!el.hasAttribute('data-fluffy-hidden')) {
            el.setAttribute('data-fluffy-hidden', el.style.display || '');
          }
          el.style.display = 'none';
        }
      });
      parent.style.margin = '0';
      parent.style.padding = '0';
      parent.style.background = '#000';
      node = parent;
    }
    document.documentElement.style.background = '#000';
    document.body.style.margin = '0';
    document.body.style.padding = '0';
    document.body.style.background = '#000';
    document.body.style.overflow = 'hidden';
    // §790 (Okami 2026-12-20 01:24 CST: fullscreen not
    // centered after rotating): the box is a centering
    // flex stage and the player is contained + auto-
    // margined, so a portrait-sized player can never
    // stick to the top-left with black only on the
    // right/bottom in landscape.
    // §921: remember the untouched styles so a
    // timed-out isolation can restore the page.
    if (window.__fluffyBoxEl !== box) {
      window.__fluffyBoxEl = box;
      window.__fluffyBoxCss = box.style.cssText;
    }
    if (window.__fluffyPlayerEl !== player) {
      window.__fluffyPlayerEl = player;
      window.__fluffyPlayerCss = player.style.cssText;
    }
    box.style.cssText =
      'position:fixed;inset:0;width:100vw;height:100vh;' +
      'max-width:none;max-height:none;background:#000;z-index:99999;' +
      'display:flex;align-items:center;justify-content:center';
    // §798 (Okami 2026-12-20 09:54 CST: landscape
    // crops the video): stretching the player box to
    // 100%x100% made its inner video cover/crop.
    // Contain the whole 16:9 stage instead: largest
    // 16:9 that fits the viewport, centered, and every
    // nested video/iframe contained, never cropped.
    player.style.cssText =
      'width:min(100vw,177.78vh);height:min(100vh,56.25vw);' +
      'aspect-ratio:16/9;max-width:100vw;max-height:100vh;' +
      'margin:auto;border:0;object-fit:contain !important;' +
      'background:#000';
    box.querySelectorAll('video, iframe').forEach(function(el){
      el.style.maxWidth = '100%';
      el.style.maxHeight = '100%';
      el.style.objectFit = 'contain';
      if (el.tagName === 'VIDEO') {
        el.style.width = '100%';
        el.style.height = '100%';
      }
    });
    window.scrollTo(0,0);
    // §897 (Okami 2026-12-21 21:02 CST, desktop
    // Hanime: «se ve el thumbnail del video en
    // pantalla completa pero no se reproduce, aunque
    // el audio del video si suena de fondo»): the
    // HTVPlayer poster is a full-stage button
    // (aria-label "Play video", img alt "Video
    // poster") that only its own click dismisses.
    // The §784 nudge called v.play() first and then
    // clicked the first play-labelled button in DOM
    // order (the video.js control), so the video
    // played *behind* the thumbnail: audio audible,
    // poster fullscreen, no frames visible. Hanime
    // has no honest direct-stream route for the
    // integrated stage either — its player handshake
    // (POST /api/v11/handshake) answers 401 without
    // the site's wasm x-signature — so the episode
    // page in the §852 window must start through
    // its poster, like a hand tap.
    function posterButton(){ return posterIn(box); }
    // Watchdog on every isolate pass: a video that
    // is already playing under a poster overlay
    // (started by any path) never stays hidden
    // behind the thumbnail.
    try {
      var playing = Array.prototype.some.call(
        box.querySelectorAll('video'), function(v){
          return !isAd(v) && !inAdBox(v) && !v.paused && v.currentTime > 0;
        });
      var poster = posterButton();
      // §967: the poster can be the playing <video>
      // itself (§964 surface) — hiding it hid the
      // video, audio behind a black stage.
      if (playing && poster && poster.tagName !== 'VIDEO') {
        poster.style.display = 'none';
      }
    } catch (e) {}
    // §784: nudge playback once isolated — the
    // player's own play surface, never an ad/popup
    // click. §897: a poster button goes first and
    // alone (its click starts the site player and
    // dismisses the thumbnail); v.play() behind a
    // poster is exactly the audio-only stage.
    try {
      var posterBtn = posterButton();
      if (posterVisible(posterBtn) && !playing) {
        // §909: not once — the poster can mount before
        // HTVPlayer hydrates and swallow the first
        // click, and its handshake can need a second
        // tap. Re-click (throttled in clickPoster)
        // while it stays up and nothing plays; the
        // watchdog above hides it the moment a video
        // really plays, so this never toggles a
        // playing video back to pause.
        clickPoster(posterBtn);
        // §909 fallback: several poster clicks and the
        // thumbnail still up, but a sourced <video>
        // sits paused under it — the handshake landed
        // and only the poster never dismissed. Play it;
        // the watchdog hides the poster once frames
        // move, so this is not the §897 audio-behind-
        // thumbnail stage.
        if ((window.__fluffyPosterClicks || 0) >= 3) {
          box.querySelectorAll('video').forEach(function(v){
            if (!isAd(v) && !inAdBox(v) && v.paused && (v.currentSrc || v.src)) {
              v.play().catch(function(){});
            }
          });
        }
      } else if (!posterBtn && !window.__fluffyNudged) {
        window.__fluffyNudged = true;
        box.querySelectorAll('video').forEach(function(v){
          if (!isAd(v) && !inAdBox(v)) v.play().catch(function(){});
        });
        var btn = box.querySelector(
          'button[aria-label*="play" i], [class*="play-button"], [class*="playButton"]');
        if (btn) btn.click();
      }
    } catch (e) {}
    return true;
  }
  var tries = 0;
  var timer = setInterval(function(){
    tries++;
    closeAds();
    var ok = isolate();
    // §897/§909: keep passing while a poster may
    // still mount late or playback has not started.
    // A poster *click* is not «started» (§909: the
    // one-shot click could land pre-hydration and
    // the passes stopped on a stuck poster) — only
    // a video really playing, or the poster gone
    // after being clicked (player mounted, possibly
    // buffering), ends the passes early.
    var posterNow = posterIn(document);
    // §921: a missing poster is not «started» when
    // isolation itself hid it or the player never
    // mounted — require a sourced, ready video.
    var sourcedReady = Array.prototype.some.call(
      document.querySelectorAll('video'), function(v){
        return !isAd(v) && !inAdBox(v) && (v.currentSrc || v.src) &&
          v.readyState >= 1;
      });
    // §923: a cross-origin player iframe (AniPM
    // settlar in the desktop solo-player window,
    // Haven player.php) plays where top-frame
    // anyPlaying/sourcedReady can never see it —
    // without this the §921 timeout unisolated the
    // whole page back after 60 s around a playing
    // player (the §922 full-window capture, delayed).
    var iframePlayer = document.querySelector(
      'iframe[src*="settlar"], iframe[src*="megaplay"], ' +
      'iframe[src*="player.php"]');
    var started = anyPlaying(document) ||
      (ok && !!iframePlayer) ||
      (window.__fluffyPosterClicked &&
        !posterVisible(posterNow) && sourcedReady);
    if ((ok && tries > 10 && started) || tries > 120) {
      clearInterval(timer);
      // §921: never strand a blank isolated stage —
      // hand the whole page back (poster, dialog and
      // chrome reachable) when nothing ever started.
      // §981: a visible poster on an isolated stage
      // is hand-tappable — never hand back the whole
      // page around it (Okami 2026-12-24 16:17 CST
      // full dead poster). Only a blank stage
      // unisolates §921.
      // §990: Hanime's isolated poster stayed
      // dead even to a hand tap (19:16 CST
      // capture) — its preroll/dialog gate sits
      // in the chrome isolation hid, unlike the
      // sisters' embed stages. Hand the real
      // page back for Hanime only, so the ad,
      // session dialog and poster are reachable
      // as in a normal browser; other hosts
      // keep the §981 isolated stage.
      var hanimeDead = /(^|\.)hanime\.tv$/.test(location.hostname) &&
        posterVisible(posterNow);
      if (!started && !anyPlaying(document) &&
          (!(ok && posterVisible(posterNow)) || hanimeDead)) {
        unisolate();
      }
    }
  }, 500);
  // §952: post-ad watchdog. Hanime's preroll plays in
  // one element and the main video mounts/swaps in
  // after the skip — outside the box isolated around
  // the ad-era stage, hidden with the page chrome:
  // audio audible, stage black (Okami 2026-12-24
  // 10:17 CST Android). The passes above stop once
  // playback starts, so a light watchdog keeps
  // watching: a playing non-ad video outside the
  // isolated box re-isolates around it, a playing
  // video never stays visibility/opacity-hidden or
  // behind the poster, and the late chat bubble
  // stays hidden. Unisolated pages are left whole.
  setInterval(function(){
    if (window.__fluffyUnisolated) return;
    try {
      hideChat();
      var box = window.__fluffyBoxEl;
      var playing = Array.prototype.filter.call(
        document.querySelectorAll('video'), function(v){
          return !isAd(v) && !inAdBox(v) && !v.paused &&
            v.currentTime > 0;
        });
      if (!playing.length) return;
      var outside = playing.some(function(v){
        return !box || !box.contains(v);
      });
      if (outside) { isolate(); return; }
      playing.forEach(function(v){
        v.style.visibility = 'visible';
        v.style.opacity = '1';
        // §1043: the main video can sit display:none
        // inside the box while the preroll element
        // paints, and the site never restores it
        // after the skip — audio, black stage. A
        // playing non-ad video and its ancestors up
        // to the box never stay display:none.
        var node = v;
        while (node && node !== box) {
          if (window.getComputedStyle(node).display === 'none') {
            node.style.display = node === v ? 'block' : '';
            if (window.getComputedStyle(node).display === 'none') {
              node.style.display = 'block';
            }
          }
          node = node.parentElement;
        }
      });
      var poster = posterIn(box);
      if (poster && poster.tagName !== 'VIDEO') {
        poster.style.display = 'none';
      }
    } catch (e) {}
  }, 1000);
  // §790: rotation/resize/fullscreen re-isolates so the
  // stage recenters at the new viewport instead of
  // keeping the portrait geometry.
  var resizeTimer = null;
  function recenter(){
    if (resizeTimer) clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function(){ isolate(); }, 120);
  }
  window.addEventListener('resize', recenter);
  window.addEventListener('orientationchange', recenter);
  document.addEventListener('fullscreenchange', recenter);
  isolate();
})();
""";
  if (!aniPm) return generic;
  // §923 desktop solo-player window only (mobile
  // returned the §882 keep-page script above): the
  // episode page pauses behind its «¿Seguir
  // viendo?» resume overlay («Continuar desde
  // 0:25» / «Empezar desde el principio», Okami
  // capture 2026-12-22 11:01 CST) — isolating the
  // player box alone would hide that choice around
  // a paused iframe. Click Continuar (the resume
  // the site itself offers; never Empezar, which
  // would restart a half-watched episode) while
  // the generic isolation below takes the stage,
  // and grant the settlar iframe autoplay like
  // §882 did. Visible window only: the hidden
  // probe never clicks this, so nothing sounds
  // unseen (§902).
  return r"""
(function(){
  if (window.__fluffyAniPmResume) return;
  window.__fluffyAniPmResume = true;
  window.open = function(){ return null; };
  var tries = 0;
  var timer = setInterval(function(){
    tries++;
    var player = document.querySelector(
      'iframe[src*="settlar"], iframe[src*="embed"]');
    if (player) {
      player.setAttribute('allow',
        'autoplay; encrypted-media; picture-in-picture');
      player.setAttribute('allowfullscreen', '');
    }
    var btns = document.querySelectorAll('button, a');
    for (var i = 0; i < btns.length; i++) {
      var text = (btns[i].textContent || '').trim();
      if (/^(continuar|continue)\b/i.test(text)) {
        btns[i].click();
        clearInterval(timer);
        return;
      }
    }
    if (tries > 40) clearInterval(timer);
  }, 500);
})();
""" +
      generic;
}

/// §843 (Okami 2026-12-21 09:07 CST: «Hay muchos
/// videos en bilibili que salen con ese error de
/// reproduccion, lo abri externamente y si se ve bien
/// el video», ejemplo BV1DqH764EoA): the official
/// share embed Bilibili itself hands out is
/// `player.html?isOutside=true&aid=…&bvid=…&cid=…&p=…`.
/// §791 built only `bvid&page=…` — no `isOutside`
/// (the player then expects an in-site embedding
/// page, not the app origin), no `aid`/`cid` (many
/// videos answer the generic «无法正常播放» error
/// page without them, while the watch page plays),
/// and `page=` where the share form carries `p=`.
/// One shared builder for every surface (Streaming
/// detail, Gallery viewer, media viewer, playlist,
/// bookmarks/templates with a saved Bilibili link):
/// watch/player/saved forms all normalize to the
/// official outside embed, keeping part and any
/// aid/cid already present.
String? bilibiliOfficialEmbedUrl(String url, {String? aid, String? cid}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'bilibili.com' && !host.endsWith('.bilibili.com')) {
    return null;
  }
  String digits(String? value) =>
      value != null && RegExp(r'^\d+$').hasMatch(value.trim())
      ? value.trim()
      : '';
  final String bvid =
      RegExp(r'(BV[0-9A-Za-z]+)').firstMatch(url)?.group(1) ?? '';
  String resolvedAid = digits(aid);
  if (resolvedAid.isEmpty) resolvedAid = digits(uri.queryParameters['aid']);
  if (resolvedAid.isEmpty) {
    resolvedAid =
        RegExp(r'/video/av(\d+)').firstMatch(uri.path)?.group(1) ?? '';
  }
  String resolvedCid = digits(cid);
  if (resolvedCid.isEmpty) resolvedCid = digits(uri.queryParameters['cid']);
  if (bvid.isEmpty && resolvedAid.isEmpty) return null;
  String part = digits(uri.queryParameters['p'] ?? uri.queryParameters['page']);
  if (part.isEmpty || part == '0') part = '1';
  final List<String> params = [
    'isOutside=true',
    if (resolvedAid.isNotEmpty) 'aid=$resolvedAid',
    if (bvid.isNotEmpty) 'bvid=$bvid',
    if (resolvedCid.isNotEmpty) 'cid=$resolvedCid',
    'p=$part',
    'high_quality=1',
    'danmaku=0',
    'autoplay=1',
  ];
  return 'https://player.bilibili.com/player.html?${params.join('&')}';
}

/// §843: a Bilibili embed still missing the aid/cid
/// the official share form carries — resolve them
/// from the view API before loading the player.
bool bilibiliEmbedNeedsIds(String url) {
  final String? embed = bilibiliOfficialEmbedUrl(url);
  if (embed == null) return false;
  final Map<String, String> query = Uri.parse(embed).queryParameters;
  return (query['aid'] ?? '').isEmpty || (query['cid'] ?? '').isEmpty;
}

/// §843: view-API route naming a Bilibili video's
/// aid/bvid/cid (and per-part pages[].cid).
String? bilibiliViewApiUrl(String url) {
  final String bvid =
      RegExp(r'(BV[0-9A-Za-z]+)').firstMatch(url)?.group(1) ?? '';
  if (bvid.isNotEmpty) {
    return 'https://api.bilibili.com/x/web-interface/view?bvid=$bvid';
  }
  final String? embed = bilibiliOfficialEmbedUrl(url);
  final String aid = embed == null
      ? ''
      : (Uri.parse(embed).queryParameters['aid'] ?? '');
  return aid.isEmpty
      ? null
      : 'https://api.bilibili.com/x/web-interface/view?aid=$aid';
}

/// §843: official embed from a view-API answer
/// (`{code:0,data:{aid,bvid,cid,pages:[{page,cid}]}}`),
/// picking the cid of the part the card opened.
/// Null when the answer names no aid/cid, so the
/// caller falls back to the isOutside form instead
/// of hanging on a black stage.
String? bilibiliEmbedFromViewData(String url, Object? view) {
  final Object? data = view is Map ? (view['data'] ?? view) : null;
  if (data is! Map) return null;
  String digits(Object? value) {
    final String text = '${value ?? ''}'.trim();
    return RegExp(r'^\d+$').hasMatch(text) ? text : '';
  }

  final String? base = bilibiliOfficialEmbedUrl(url);
  if (base == null) return null;
  final int part =
      int.tryParse(Uri.parse(base).queryParameters['p'] ?? '1') ?? 1;
  String cid = '';
  final Object? pages = data['pages'];
  if (pages is List) {
    for (final Object? page in pages) {
      if (page is Map && '${page['page'] ?? ''}' == '$part') {
        cid = digits(page['cid']);
        break;
      }
    }
  }
  if (cid.isEmpty) cid = digits(data['cid']);
  final String aid = digits(data['aid']);
  if (aid.isEmpty && cid.isEmpty) return null;
  final String bvid = '${data['bvid'] ?? ''}'.trim();
  return bilibiliOfficialEmbedUrl(
    bvid.startsWith('BV')
        ? 'https://www.bilibili.com/video/$bvid?p=$part'
        : url,
    aid: aid.isEmpty ? null : aid,
    cid: cid.isEmpty ? null : cid,
  );
}

/// §894 dedicada AniPM (HAR anipm-open-episode de
/// Okami, 2026-12-21 20:11 CST, tras pedírsele el HAR
/// del episodio): opening an episode is API-driven,
/// guest, no cookies in the capture. The site asks
/// `GET /api/anime/playback-bootstrap/settlar/
/// <routeId>?ep=<number>&lang=sub|dub&core=0`, gets
/// {episode, effectiveLanguage, availability,
/// settlarSelection}, then `GET /api/anime/settlar/
/// session?selection=…&provider=anipm&ep=<number>
/// &channel=dub|subhard&telemetry=1` and frames the
/// returned embedUrl (embed.settlar.io/embed/v1?t=…),
/// whose own session boot loads the HLS. The same
/// capture also shows the series bootstrap form
/// `playback-bootstrap/settlar/<id>?ep=<episode
/// routeId token>`, so §893's «the token never
/// appears as ep» was too strong — both forms exist;
/// the number form is the one the app can build from
/// its cards. Verified live guest from the VM:
/// bootstrap + session answer 200 for sub and dub.
/// Loading the full AniPM SPA page instead is what
/// stayed black through §748/§784/§836/§839/§882, so
/// the player resolves the settlar embed directly
/// (shared helper, every surface: Streaming detail,
/// Gallery/media viewer, playlist, bookmarks) and
/// only falls back to the episode page when the
/// resolution fails. A saved ?ep=<token> link has no
/// number to resolve from, so it keeps loading the
/// site page, which can resolve its own token.
({String routeId, int episode, String lang})? aniPmEpisodeParts(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'anipm.pk' && !host.endsWith('.anipm.pk')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments[0] != 'anime') return null;
  final String routeId = segments[1];
  if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(routeId)) return null;
  String number = (uri.queryParameters['ep'] ?? '').trim();
  if (!RegExp(r'^\d+$').hasMatch(number) &&
      segments.length >= 3 &&
      segments[2].startsWith('episode-')) {
    number = segments[2].substring(8);
  }
  final int? episode = int.tryParse(number);
  if (episode == null || episode <= 0) return null;
  final String lang = (uri.queryParameters['lang'] ?? '').trim().toLowerCase();
  return (
    routeId: routeId,
    episode: episode,
    lang: lang == 'dub' ? 'dub' : 'sub',
  );
}

/// §894: playback-bootstrap route for an AniPM
/// episode card/link, null when the link names no
/// episode number (series page, watch room, token).
String? aniPmPlaybackBootstrapUrl(String url) {
  final parts = aniPmEpisodeParts(url);
  if (parts == null) return null;
  return 'https://anipm.pk/api/anime/playback-bootstrap'
      '/settlar/${parts.routeId}'
      '?ep=${parts.episode}&lang=${parts.lang}&core=0';
}

/// §894: settlar session route from a bootstrap
/// answer: the selection it handed back, the episode
/// number and the channel of the language that is
/// actually available (dub, or subhard for sub —
/// the HAR's own switch to sub). Null when the
/// bootstrap carries no selection.
String? aniPmSettlarSessionUrl(String url, Object? bootstrap) {
  final parts = aniPmEpisodeParts(url);
  if (parts == null || bootstrap is! Map) return null;
  final String selection = '${bootstrap['settlarSelection'] ?? ''}'.trim();
  if (selection.isEmpty) return null;
  final String effective = '${bootstrap['effectiveLanguage'] ?? parts.lang}'
      .trim()
      .toLowerCase();
  final String channel = effective == 'dub' ? 'dub' : 'subhard';
  return Uri.https('anipm.pk', '/api/anime/settlar/session', {
    'selection': selection,
    'provider': 'anipm',
    'ep': '${parts.episode}',
    'channel': channel,
    'telemetry': '1',
  }).toString();
}

/// §894: the settlar embed a session answer hands
/// back, accepted only on its own host/path so a
/// changed answer falls back to the episode page
/// instead of loading somewhere unexpected.
String? aniPmEmbedUrlFromSession(Object? session) {
  if (session is! Map) return null;
  final String embed = '${session['embedUrl'] ?? ''}'.trim();
  final Uri? uri = Uri.tryParse(embed);
  if (uri == null ||
      uri.host.toLowerCase() != 'embed.settlar.io' ||
      !uri.path.startsWith('/embed/')) {
    return null;
  }
  return embed;
}

/// §923 (Okami 2026-12-22 11:01 CST, §922 desktop,
/// Tougen Anki ep. 1 full anipm.pk window: «Anipm
/// no solo no abre en embeded, si no que abre la
/// ventana completa en ves de solo el
/// reproductor»): the §919 hidden fetch leg still
/// named no embed on Okami's desktop — the window
/// launching the episode page proves resolution
/// returned null again — yet that same page mounts
/// its player and plays in the window (resume
/// overlay over a subtitled frame). So the last
/// resolution leg stands the hidden session on the
/// episode page itself (§915–§922 transport) and
/// reads what the page already loaded: the settlar
/// iframe it framed (`embed:<url>`, then the §906
/// embed-session leg names the stream) or, failing
/// that, an https HLS the page requested
/// (`stream:<url>`). It never clicks «Continuar»:
/// that choice belongs to the visible window, and
/// starting playback unseen would break §902
/// silence (the cross-origin iframe is beyond the
/// top-frame mute). Polls ~24 s (§920 250 ms).
const String aniPmEmbedProbeJs = r"""
const findEmbed = () => {
  for (const frame of document.querySelectorAll('iframe[src]')) {
    const src = frame.src || frame.getAttribute('src') || '';
    if (src.indexOf('embed.settlar.io/embed/') !== -1) return src;
  }
  try {
    const names = performance
      .getEntriesByType('resource')
      .map((entry) => entry.name);
    const embed = names.find(
      (name) => name.indexOf('embed.settlar.io/embed/') !== -1);
    if (embed) return embed;
  } catch (e) {}
  return '';
};
const findStream = (deep) => {
  try {
    const names = performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) => name.indexOf('.m3u8') !== -1);
    if (names.length) {
      const master = names.find(
        (name) =>
          name.indexOf('master') !== -1 ||
          name.indexOf('index') !== -1,
      );
      return master || names[0];
    }
  } catch (e) {}
  const video = document.querySelector('video');
  const src = video && (video.currentSrc || video.src);
  return src && src.indexOf('http') === 0 &&
      src.indexOf('.m3u8') !== -1
    ? src : '';
};
for (let i = 0; i < 96; i++) {
  const embed = findEmbed();
  if (embed) {
    post('embed:' + embed);
    return;
  }
  const stream = findStream();
  if (stream) {
    post('stream:' + stream);
    return;
  }
  await new Promise((resolve) => setTimeout(resolve, 250));
}
post('error:none');
""";

/// §923: the settlar embed an AniPM page-probe
/// answer names — its own host/path only, like
/// [aniPmEmbedUrlFromSession].
String? aniPmEmbedFromProbe(String? answer) {
  final String text = (answer ?? '').trim();
  if (!text.startsWith('embed:')) return null;
  final String embed = text.substring('embed:'.length).trim();
  final Uri? uri = Uri.tryParse(embed);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.toLowerCase() != 'embed.settlar.io' ||
      !uri.path.startsWith('/embed/')) {
    return null;
  }
  return embed;
}

/// §923: the stream an AniPM page-probe answer
/// names — https HLS only, never a page/blob URL.
String? aniPmStreamFromProbe(String? answer) {
  final String text = (answer ?? '').trim();
  if (!text.startsWith('stream:')) return null;
  final String stream = text.substring('stream:'.length).trim();
  final Uri? uri = Uri.tryParse(stream);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  return stream.contains('.m3u8') ? stream : null;
}

/// §930 (Okami 2026-12-23 10:14 CST, §926+§928+§929
/// desktop: «Anipm aun se abre por fuera», Player
/// embed.settlar.io window playing solo-player):
/// the window title proves the embed resolved —
/// direct/direct-primed/hidden legs named it — so
/// the death is downstream: the embed-session leg
/// named no stream (direct and hidden), or mpv
/// refused it before the first frame. The visible
/// embed page itself plays there, so the last
/// integrated leg stands the hidden session on the
/// embed page, starts its player muted (§923
/// shared snippet, §902 silence) and reads the HLS
/// it requested. Stream-only probe: never the
/// embed itself, which would loop resolution.
const String aniPmEmbedStreamProbeJs =
    '''
$hiddenProbeMutedPlayJs
const findStream = () => {
  try {
    const names = performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) => name.indexOf('.m3u8') !== -1);
    if (names.length) {
      const master = names.find(
        (name) =>
          name.indexOf('master') !== -1 ||
          name.indexOf('index') !== -1,
      );
      return master || names[0];
    }
  } catch (e) {}
  const video = document.querySelector('video');
  const src = video && (video.currentSrc || video.src);
  return src && src.indexOf('http') === 0 &&
      src.indexOf('.m3u8') !== -1
    ? src : '';
};
for (let i = 0; i < 96; i++) {
  startMuted();
  const stream = findStream();
  if (stream) {
    post('stream:' + stream);
    return;
  }
  await new Promise((resolve) => setTimeout(resolve, 250));
}
post('error:none');
''';

/// §685: the URL the embedded viewer actually loads for
/// an embed/episode page: channel/watch pages become
/// their official embed player, episode pages load as
/// themselves (their own player lives in the page; an
/// iframe wrapper can be refused by the site), anything
/// else passes through unchanged.
/// §852 (Okami 2026-12-21 14:26 CST, desktop Bilibili
/// BV1DjmmzXEaG: «En escritorio no carga el reproductor
/// ni siquiera»): Windows/Linux have no embedded
/// webview_flutter widget, so the embed/episode plays
/// in the native desktop browser window instead
/// (WebView2/WebKitGTK, the §831/feed-reader stack).
/// The window loads the resolved embed top-level —
/// official player endpoints (Bilibili isOutside,
/// YouTube/Kick/Vimeo embed, Twitch player/clips) and
/// episode pages alike; a local iframe-wrapper file
/// would carry a file:// origin, which Twitch's
/// parent check and YouTube's referrer check reject
/// worse than the top-level player page.
String desktopEmbedPlayerLaunchUrl(String url, String resolvedEmbed) =>
    resolvedEmbed.trim().isEmpty ? embeddedPlayerUrlFor(url) : resolvedEmbed;

/// §852: native player-window title from the source host.
String desktopEmbedPlayerTitle(String url) {
  final String host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  return host.isEmpty ? 'FluffyHoofs player' : 'FluffyHoofs • $host';
}

/// §896 (Okami 2026-12-21 20:49 CST, desktop Bilibili
/// on §895: «cuando pauso un video … se abre la
/// pagina dentro y me pide iniciar sesion en vez de
/// solo pausarse»): the §852 fallback window loads an
/// official embed player top-level, and that player's
/// click surface navigates the whole window to the
/// watch/channel page — guest, so a login modal over
/// the page instead of a pause. An official embed
/// launch therefore stays on its own player host in
/// the player window (the same click-through exists
/// on the YouTube/Twitch/Kick/Vimeo/Dailymotion/
/// Picarto/Settlar embeds); episode pages and watch
/// rooms keep the §710 family rule, their own player
/// navigation included.
bool desktopEmbedNavigationAllowed({
  required String pageUrl,
  required String launchUrl,
  required String requestUrl,
}) {
  final Uri? launch = Uri.tryParse(launchUrl.trim());
  final Uri? request = Uri.tryParse(requestUrl.trim());
  if (launch == null || request == null || request.host.isEmpty) {
    return embeddedNavigationAllowed(
      pageUrl: pageUrl,
      requestUrl: requestUrl,
      isMainFrame: true,
    );
  }
  final String launchHost = launch.host.toLowerCase();
  // §972: the desktop wrapper page is served from
  // loopback so the iframe embed gets a real
  // embedding referrer (top-level embed = Error
  // 153). Navigation may reach the wrapper itself
  // and the embed host it frames, nothing else.
  if (launchHost == '127.0.0.1' || launchHost == 'localhost') {
    final String requestHost = request.host.toLowerCase();
    if (requestHost == launchHost) return true;
    if (isEmbeddedAdHost(requestHost)) return false;
    return requestHost.contains('youtube') ||
        requestHost.contains('twitch.tv') ||
        requestHost.contains('vimeo.com') ||
        requestHost.contains('kick.com') ||
        requestHost.contains('bilibili.com') ||
        requestHost.contains('dailymotion.com') ||
        requestHost.contains('tiktok.com') ||
        // §1097: Hanimu wrapper (inline stage /
        // §852 window) frames hanimu.tv only.
        requestHost == 'hanimu.tv' ||
        requestHost.endsWith('.hanimu.tv');
  }
  final List<String> segments = launch.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final bool officialEmbed =
      launchHost == 'player.bilibili.com' ||
      launchHost == 'player.twitch.tv' ||
      launchHost == 'player.kick.com' ||
      launchHost == 'player.vimeo.com' ||
      launchHost == 'embed.settlar.io' ||
      // §898: the resolved Anikoto megaplay embed is
      // already only the player; its click surface
      // must not navigate the window away from it.
      launchHost == 'megaplay.buzz' ||
      (launchHost == 'clips.twitch.tv' &&
          segments.isNotEmpty &&
          segments.first == 'embed') ||
      ((launchHost == 'www.youtube.com' ||
              launchHost == 'www.youtube-nocookie.com' ||
              launchHost == 'youtube-nocookie.com') &&
          segments.isNotEmpty &&
          segments.first == 'embed') ||
      ((launchHost == 'www.dailymotion.com' ||
              launchHost == 'dailymotion.com') &&
          segments.isNotEmpty &&
          segments.first == 'embed') ||
      ((launchHost == 'picarto.tv' || launchHost == 'www.picarto.tv') &&
          segments.isNotEmpty &&
          const {'streampopout', 'videopopout'}.contains(segments.first)) ||
      // §1097: a top-level Hanimu embed stays on its
      // /embed path; its click surface must not take
      // the window to the /hentai page.
      ((launchHost == 'hanimu.tv' || launchHost.endsWith('.hanimu.tv')) &&
          segments.isNotEmpty &&
          segments.first == 'embed') ||
      // §902: TikTok player/v1 click-through must not
      // navigate the window to the watch page either.
      ((launchHost == 'tiktok.com' || launchHost.endsWith('.tiktok.com')) &&
          segments.length >= 2 &&
          segments[0] == 'player' &&
          segments[1] == 'v1');
  if (!officialEmbed) {
    return embeddedNavigationAllowed(
      pageUrl: pageUrl,
      requestUrl: requestUrl,
      isMainFrame: true,
    );
  }
  if (isEmbeddedAdHost(request.host)) return false;
  if (request.host.toLowerCase() != launchHost) return false;
  // Same-host embeds (YouTube/Dailymotion /embed/,
  // Picarto popouts) must also stay on the embed
  // path: /embed/<id> -> /watch is the same
  // click-through on the same host.
  if (segments.isNotEmpty &&
      const {
        'embed',
        'streampopout',
        'videopopout',
        // §902: same-host player/v1 stays on player/.
        'player',
      }.contains(segments.first)) {
    final List<String> requestSegments = request.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    return requestSegments.isNotEmpty &&
        requestSegments.first == segments.first;
  }
  return true;
}

String embeddedPlayerUrlFor(String url) {
  final String trimmed = url.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return trimmed;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'youtu.be' && segments.isNotEmpty) {
    return 'https://www.youtube.com/embed/${segments.first}';
  }
  if (host.contains('youtube.com') &&
      segments.isNotEmpty &&
      segments.first == 'watch' &&
      (uri.queryParameters['v'] ?? '').isNotEmpty) {
    return 'https://www.youtube.com/embed/${uri.queryParameters['v']}';
  }
  // §972: Shorts/live pages embed the same way, so
  // they take the solo player instead of the whole
  // watch page in the desktop window.
  if (host.contains('youtube.com') &&
      segments.length >= 2 &&
      const {'shorts', 'live', 'v'}.contains(segments.first)) {
    return 'https://www.youtube.com/embed/${segments[1]}';
  }
  // §833: live, VOD and clip each get their official
  // embed form (clips on clips.twitch.tv/embed, VOD ids
  // with the v prefix); a channel subpage that is not a
  // clip/VOD is not a live embed.
  final String? twitchEmbed = twitchOfficialEmbedUrl(trimmed);
  if (twitchEmbed != null) return twitchEmbed;
  // §1097: Hanimu page/embed -> official embed with
  // controls=0 (the only playable form, §1097 rule).
  final String? hanimuEmbed = hanimuOfficialEmbedUrl(trimmed);
  if (hanimuEmbed != null) return hanimuEmbed;
  // §902: TikTok watch page -> official player/v1.
  final String? tiktokEmbed = tiktokOfficialEmbedUrl(trimmed);
  if (tiktokEmbed != null) return tiktokEmbed;
  // §893: a saved AniPM legacy /episode-<n> link
  // mounts no player; the episode route is the anime
  // page with ?ep=<number> (Watch2gether HARs:
  // playback-bootstrap ?ep=<number>&lang=sub|dub).
  if ((host == 'anipm.pk' || host.endsWith('.anipm.pk')) &&
      segments.length >= 3 &&
      segments[0] == 'anime' &&
      segments[2].startsWith('episode-')) {
    final String number = segments[2].substring(8);
    if (RegExp(r'^\d+$').hasMatch(number)) {
      return 'https://anipm.pk/anime/${segments[1]}?ep=$number';
    }
  }
  if ((host == 'kick.com' || host.endsWith('.kick.com')) &&
      host != 'player.kick.com' &&
      segments.isNotEmpty &&
      !const {
        'categories',
        'following',
        'settings',
        'login',
        'signup',
        'search',
        'browse',
        // §956: kick.com/clips/<id> is a clip page, never
        // a channel named clips (Okami 2026-12-24: Kick
        // Clips showed an inactive channel «clips»).
        'clips',
        'videos',
      }.contains(segments.first)) {
    return 'https://player.kick.com/'
        '${Uri.encodeComponent(segments.first)}';
  }
  if (host.contains('picarto.tv') && segments.isNotEmpty) {
    // §899 (Okami 2026-12-21 21:23 CST: «Los streams
    // de picarto se reproducen en escritorio, pero los
    // videos no»): a recording /<channel>/videos/<id>
    // was rewritten to the channel's live streampopout,
    // so the video never played — offline it showed
    // nothing, live it showed the stream instead. A
    // recording opens its own videopopout player.
    final picartoVideo = picartoVideoParts(trimmed);
    if (picartoVideo != null) {
      return 'https://picarto.tv/videopopout/'
          '${Uri.encodeComponent(picartoVideo.id)}';
    }
    if (segments.first != 'streampopout' &&
        !const {
          'explore',
          'videopopout',
          'settings',
          'login',
        }.contains(segments.first)) {
      return 'https://picarto.tv/streampopout/'
          '${Uri.encodeComponent(segments.first)}/public';
    }
  }
  // §791 (Okami 2026-12-20 09:46 CST: Bilibili videos
  // do not play): a watch page is HTML, never media for
  // mpv. Load the official player embed for BV/av ids,
  // keeping the part (?p=) the card opened.
  if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
    // §843: official outside share form (isOutside +
    // aid/bvid/cid + p), also normalizing a saved
    // §791 player URL that lacks it.
    final String? embed = bilibiliOfficialEmbedUrl(trimmed);
    if (embed != null) return embed;
  }
  if ((host == 'vimeo.com' || host == 'www.vimeo.com') &&
      segments.isNotEmpty &&
      int.tryParse(segments.first) != null) {
    return 'https://player.vimeo.com/video/${segments.first}';
  }
  return trimmed;
}

/// §683: an official embed/page player URL (Twitch
/// player.twitch.tv or channel page, Kick player/channel,
/// YouTube/Vimeo watch/embed, Picarto streampopout) is
/// HTML for the embedded viewer — never direct media for
/// the native playback bar. Okami tablet: a Twitch live
/// handed to the native player as a streaming URL did
/// not play; it belongs in the viewer's embed WebView.
bool isEmbedPlayerUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  // Direct media stays native even on an episode host
  // (CDN mp4/HLS), and episode pages are embed pages.
  final String path = uri.path.toLowerCase();
  if (const {
    '.mp4',
    '.webm',
    '.mov',
    '.m4v',
    '.mkv',
    '.m3u8',
    '.mp3',
    '.ogg',
    '.opus',
    '.wav',
    '.flac',
    '.m4a',
  }.any(path.endsWith)) {
    return false;
  }
  if (isEpisodePageUrl(url)) return true;
  if (isWatchRoomUrl(url)) return true;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'player.twitch.tv' || host == 'player.kick.com') return true;
  // §833: clip/VOD pages and the clips player are embed
  // HTML too, never native media.
  if (host == 'clips.twitch.tv') return segments.isNotEmpty;
  if (host == 'twitch.tv' || host.endsWith('.twitch.tv')) {
    return twitchOfficialEmbedUrl(url) != null;
  }
  if (host == 'kick.com' || host.endsWith('.kick.com')) {
    return segments.isNotEmpty &&
        !const {
          'categories',
          'following',
          'settings',
          'login',
          'signup',
          'search',
          'browse',
        }.contains(segments.first);
  }
  if (host.contains('picarto.tv')) {
    return segments.isNotEmpty &&
        !const {'explore', 'settings', 'login'}.contains(segments.first);
  }
  if (const {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
    'youtu.be',
    'vimeo.com',
    'www.vimeo.com',
    'player.vimeo.com',
  }.contains(host)) {
    return true;
  }
  // §1097: Hanimu page/embed is official-player HTML,
  // never native media (no extraction, ever).
  if (host == 'hanimu.tv' || host.endsWith('.hanimu.tv')) {
    return hanimuOfficialEmbedUrl(url) != null;
  }
  // §902: TikTok video/player/live pages are embed
  // HTML; without this the watch page was handed to
  // mpv as a web stream and sounded with nothing open
  // (Okami 2026-12-21 23:58 CST). Home/profile/search
  // pages are not players and stay non-embed.
  if (host == 'tiktok.com' || host.endsWith('.tiktok.com')) {
    return tiktokOfficialEmbedUrl(url) != null || tiktokLivePageUrl(url);
  }
  // §791: Bilibili watch/player pages are embed HTML;
  // without this they fell to the native player and
  // sat at 00:00/00:00 in error (Okami 2026-12-20).
  if (host == 'player.bilibili.com') return true;
  if ((host == 'bilibili.com' || host.endsWith('.bilibili.com')) &&
      segments.isNotEmpty &&
      segments.first == 'video') {
    return true;
  }
  return uri.path.contains('/embed');
}

/// §698: play/pause/mute handle for one mounted embedded
/// player (detail/fullscreen WebView). The playback bar
/// session drives the embed through this instead of a
/// native player: an embed is HTML (§683/§685), so mpv
/// must never receive it, but Okami still expects the
/// bar below the stream (Twitch detail, 2026-12-18).
/// §1097: seek/volume ride along as optional named
/// parameters — only players with a real protocol
/// (Hanimu postMessage) answer them; every existing
/// caller passing play/muted is unchanged.
typedef EmbedPlayerControl = Future<void> Function({
  bool? play,
  bool? muted,
  double? seekToSeconds,
  double? volume,
});

/// §698: registry of mounted embedded players, keyed by
/// playback-session scope + embed URL so split panels
/// keep their own stream. Several surfaces can mount the
/// same embed at once (detail under fullscreen): the
/// newest registration is the audible one — registering
/// pauses the previous surface instead of double audio,
/// and unregistering the top hands control back to the
/// surface underneath.
class EmbedPlayerControls {
  EmbedPlayerControls._();

  static final Map<String, List<EmbedPlayerControl>> _byKey = {};
  static final List<void Function()> _listeners = [];

  /// §1097: last reported state per mounted embed
  /// (Hanimu protocol events), readable by the bar /
  /// below-stage controls without rewriting either.
  static final Map<String, ValueNotifier<EmbedPlayerState?>> _stateByKey = {};

  static String _key(Object? scope, String url) =>
      '${identityHashCode(scope)}|$url';

  static void addListener(void Function() listener) => _listeners.add(listener);

  static void removeListener(void Function() listener) =>
      _listeners.remove(listener);

  static void _notify() {
    for (final void Function() listener in List.of(_listeners)) {
      listener();
    }
  }

  static void register({
    Object? scope,
    required String url,
    required EmbedPlayerControl control,
  }) {
    final List<EmbedPlayerControl> stack = _byKey.putIfAbsent(
      _key(scope, url),
      () => [],
    );
    for (final EmbedPlayerControl previous in stack) {
      if (!identical(previous, control)) {
        // Detail under fullscreen (or a duplicate detail
        // from the bar title): only the top surface sounds.
        previous(play: false);
      }
    }
    stack.removeWhere((entry) => identical(entry, control));
    stack.add(control);
    _notify();
  }

  /// Removes [control]; returns the control now on top
  /// when the removed one was the audible surface, so the
  /// caller can resume the surface underneath.
  static EmbedPlayerControl? unregister({
    Object? scope,
    required String url,
    required EmbedPlayerControl control,
  }) {
    final String key = _key(scope, url);
    final List<EmbedPlayerControl>? stack = _byKey[key];
    if (stack == null) return null;
    final bool wasTop = stack.isNotEmpty && identical(stack.last, control);
    stack.removeWhere((entry) => identical(entry, control));
    if (stack.isEmpty) _byKey.remove(key);
    _notify();
    return wasTop && stack.isNotEmpty ? stack.last : null;
  }

  static EmbedPlayerControl? controlFor({Object? scope, required String url}) {
    final List<EmbedPlayerControl>? exact = _byKey[_key(scope, url)];
    if (exact != null && exact.isNotEmpty) return exact.last;
    // A surface mounted outside the panel scope (primary
    // window) still answers the bar for the same embed.
    for (final MapEntry<String, List<EmbedPlayerControl>> entry
        in _byKey.entries) {
      if (entry.key.endsWith('|$url') && entry.value.isNotEmpty) {
        return entry.value.last;
      }
    }
    return null;
  }

  static bool hasControl({Object? scope, required String url}) =>
      controlFor(scope: scope, url: url) != null;

  /// §1097: state notifier for one embed URL (same
  /// scope fallback as [controlFor]); created empty so
  /// a bar can listen before the player reports.
  static ValueNotifier<EmbedPlayerState?> stateFor({
    Object? scope,
    required String url,
  }) {
    final String key = _key(scope, url);
    final ValueNotifier<EmbedPlayerState?>? exact = _stateByKey[key];
    if (exact != null) return exact;
    for (final MapEntry<String, ValueNotifier<EmbedPlayerState?>> entry
        in _stateByKey.entries) {
      if (entry.key.endsWith('|$url')) return entry.value;
    }
    return _stateByKey.putIfAbsent(
      key,
      () => ValueNotifier<EmbedPlayerState?>(null),
    );
  }

  /// §1097: the mounted surface publishes each
  /// protocol state here; listeners (bar, controls
  /// below the stage) repaint from the one truth.
  static void publishState({
    Object? scope,
    required String url,
    required EmbedPlayerState state,
  }) {
    stateFor(scope: scope, url: url).value = state;
  }

  static void clearForTest() {
    _byKey.clear();
    _stateByKey.clear();
    _notify();
  }
}

/// §988: the video id a YouTube watch/shorts/live/embed/
/// youtu.be/music URL names, null for anything else
/// (channel, playlist, search — folders, not playback).
String? youTubePlaybackVideoId(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  bool valid(String? id) =>
      id != null && RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(id);
  if (host == 'youtu.be') {
    return segments.isNotEmpty && valid(segments.first) ? segments.first : null;
  }
  if (host != 'youtube.com' &&
      !host.endsWith('.youtube.com') &&
      host != 'youtube-nocookie.com' &&
      !host.endsWith('.youtube-nocookie.com')) {
    return null;
  }
  if (segments.isNotEmpty && segments.first == 'watch') {
    final String? id = uri.queryParameters['v'];
    return valid(id) ? id : null;
  }
  if (segments.length >= 2 &&
      const {'shorts', 'live', 'v', 'embed'}.contains(segments.first)) {
    return valid(segments[1]) ? segments[1] : null;
  }
  return null;
}

const String youTubeIosUserAgent =
    'com.google.ios.youtube/20.10.4 (iPhone16,2; U; '
    'CPU iOS 18_3_2 like Mac OS X;)';

/// §988: Innertube player request in the iOS client
/// shape (guest-verified live 2026-12-24: direct
/// adaptive urls + HLS when offered, where the WEB
/// client answers UNPLAYABLE/ciphered) or the Android
/// VR shape (muxed format fallback). No session, no
/// API key invented.
Map<String, Object?> youTubePlayerRequestBody(
  String videoId, {
  bool androidVr = false,
}) => {
  'context': {
    'client': androidVr
        ? {
            'clientName': 'ANDROID_VR',
            'clientVersion': '1.65.10',
            'deviceMake': 'Oculus',
            'deviceModel': 'Quest 3',
            'osName': 'Android',
            'osVersion': '12L',
            'androidSdkVersion': 32,
            'hl': 'es-419',
            'gl': 'MX',
          }
        : {
            'clientName': 'IOS',
            'clientVersion': '20.10.4',
            'deviceMake': 'Apple',
            'deviceModel': 'iPhone16,2',
            'osName': 'iPhone',
            'osVersion': '18.3.2.22D82',
            'hl': 'es-419',
            'gl': 'MX',
          },
  },
  'videoId': videoId,
};

/// §988: the integrated stream an Innertube player
/// answer names: HLS manifest first (live and some
/// VOD), else the best avc1 video at or under 1080p
/// paired with the best mp4a audio (the app player
/// loads it as external audio, in place), else a
/// muxed format. Ciphered-only or UNPLAYABLE answers
/// name nothing — the §972 window stays the fallback.
/// Captions ride as a vtt subtitle when offered
/// (Spanish first, then English).
({String stream, String? audio, String? subtitle, String outcome})?
youTubeStreamFromPlayerData(Object? data) {
  if (data is! Map) return null;
  final Object? status = data['playabilityStatus'];
  if (status is Map && status['status'] != 'OK') return null;
  final Object? streaming = data['streamingData'];
  if (streaming is! Map) return null;
  String? subtitle;
  final Object? captions = data['captions'];
  final Object? renderer = captions is Map
      ? captions['playerCaptionsTracklistRenderer']
      : null;
  final Object? tracks = renderer is Map ? renderer['captionTracks'] : null;
  if (tracks is List) {
    Map? pick;
    for (final String prefix in const ['es', 'en']) {
      for (final Object? track in tracks) {
        if (track is Map &&
            '${track['languageCode'] ?? ''}'.startsWith(prefix)) {
          pick = track;
          break;
        }
      }
      if (pick != null) break;
    }
    pick ??= tracks.whereType<Map>().firstOrNull;
    final String base = '${pick?['baseUrl'] ?? ''}'.trim();
    if (base.startsWith('https://')) {
      subtitle = base.contains('fmt=') ? base : '$base&fmt=vtt';
    }
  }
  final String hls = '${streaming['hlsManifestUrl'] ?? ''}'.trim();
  if (hls.startsWith('https://')) {
    return (stream: hls, audio: null, subtitle: subtitle, outcome: 'hls');
  }
  List<Map> formats(Object? raw) => raw is List
      ? raw.whereType<Map>().where((f) {
          final String url = '${f['url'] ?? ''}'.trim();
          return url.startsWith('https://');
        }).toList()
      : const [];
  int height(Map f) => f['height'] is num ? (f['height'] as num).toInt() : 0;
  int bitrate(Map f) => f['bitrate'] is num ? (f['bitrate'] as num).toInt() : 0;
  final List<Map> adaptive = formats(streaming['adaptiveFormats']);
  final List<Map> videos =
      adaptive
          .where(
            (f) =>
                '${f['mimeType'] ?? ''}'.contains('video/mp4') &&
                '${f['mimeType'] ?? ''}'.contains('avc1') &&
                height(f) > 0 &&
                height(f) <= 1080,
          )
          .toList()
        ..sort((a, b) => height(b).compareTo(height(a)));
  final List<Map> audios =
      adaptive
          .where((f) => '${f['mimeType'] ?? ''}'.contains('audio/mp4'))
          .toList()
        ..sort((a, b) => bitrate(b).compareTo(bitrate(a)));
  if (videos.isNotEmpty && audios.isNotEmpty) {
    return (
      stream: '${videos.first['url']}',
      audio: '${audios.first['url']}',
      subtitle: subtitle,
      outcome: 'adaptive',
    );
  }
  final List<Map> muxed = formats(streaming['formats'])
    ..sort((a, b) => height(b).compareTo(height(a)));
  if (muxed.isNotEmpty) {
    return (
      stream: '${muxed.first['url']}',
      audio: null,
      subtitle: subtitle,
      outcome: 'muxed',
    );
  }
  return null;
}

/// §1247 (Okami 2026-12-30 16:50 CST PC Streaming
/// YouTube: «En youtube se quedo asi el video y no se
/// reproduce», black stage 00:00/00:00): a minted
/// googlevideo URL is not proof it serves — the iOS
/// leg's adaptive pair can be refused by the CDN
/// (403) while Innertube still answers OK, and §988
/// handed that dead pair to mpv, which buffered a
/// black stage and never tried the Android VR leg.
/// The Bilibili §916 rule, shared: an explicit HTTP
/// refusal on the one-byte range probe (exact mpv
/// header shape) is refused; 200/206 serves; a probe
/// that could not run is inconclusive, never a
/// refusal, so a network hiccup keeps the stream.
bool integratedStreamProbeRefused(int? status) =>
    status != null && status != 200 && status != 206;

/// §895 (Okami 2026-12-21 20:20-20:21 CST, desktop
/// Bilibili capture: «si reproduce el video pero en
/// una ventana a parte y no embeded» / «el chiste es
/// que este integrado en la app» / «No solo
/// bilibili»): Windows/Linux have no embedded
/// webview_flutter widget (§852 separate window), and
/// a bundled CEF/Chromium texture would still not
/// play these sources — the official CEF distribution
/// carries no proprietary H.264/AAC decoders, which
/// Bilibili/Twitch/Kick/Hanime streams are. The
/// integrated desktop stage therefore resolves the
/// source's own direct stream (the same guest routes
/// its web player uses) and plays it inside the app
/// stage with the native media_kit/mpv player, which
/// does decode H.264/AAC/HLS. One shared resolver
/// for every embed surface; a source whose stream
/// cannot be resolved honestly (YouTube/TikTok
/// ciphered formats, watch rooms, a failed route)
/// keeps the §852 separate window as fallback —
/// never a black stage, never a faked stream.
enum DesktopIntegratedKind {
  youtube,
  bilibili,
  kick,
  picarto,
  anipm,
  anikoto,
  hanime,
  hentaiHaven,
  hentaiDb,
  twitch,
  vimeo,
  dailymotion,
  episodeHtml,
}

/// §963 (Okami 2026-12-24 12:02 CST PC Anikoto:
/// integrated stage black 00:00/00:00, log stream
/// resolved in 7.9 s): the megaplay HLS lives on an
/// off-domain CDN, so the host-shaped headers §919
/// only sent for megaplay.buzz never rode the
/// manifest/segment requests and mpv buffered a
/// refused stream forever. The integrated player
/// sends the site player's shape for the kind,
/// whatever CDN host the stream names.
Map<String, String> integratedStreamHeaders(DesktopIntegratedKind? kind) {
  // §988: googlevideo answers the iOS-client shape the
  // player leg resolved with (range-verified live).
  if (kind == DesktopIntegratedKind.youtube) {
    return const {'User-Agent': youTubeIosUserAgent};
  }
  // §1003 HAR: manifest on hanime.tv, AES key on
  // ct.htv-services.com and segments on
  // *.htv-shadowkeeper.com all rode Referer/
  // Origin hanime.tv + desktop agent; mpv sends
  // these headers on every leg of the playlist.
  if (kind == DesktopIntegratedKind.hanime) {
    return const {
      'Referer': 'https://hanime.tv/',
      'Origin': 'https://hanime.tv',
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
    };
  }
  // §1015 HAR: the direct mp4 rode Referer/Origin
  // hentaidb.xyz + desktop agent.
  if (kind == DesktopIntegratedKind.hentaiDb) {
    return const {
      'Referer': 'https://hentaidb.xyz/',
      'Origin': 'https://hentaidb.xyz',
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
    };
  }
  // §1248: Picarto live HLS is only ever hotlinked
  // from picarto.tv pages; the integrated player
  // sends that Referer/Origin + desktop agent, like
  // the site player. Session untouched: no cookie
  // or token ever rides the edge request.
  if (kind == DesktopIntegratedKind.picarto) {
    return const {
      'Referer': 'https://picarto.tv/',
      'Origin': 'https://picarto.tv',
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
    };
  }
  if (kind != DesktopIntegratedKind.anikoto) return const {};
  return const {
    'Referer': 'https://megaplay.buzz/',
    'Origin': 'https://megaplay.buzz',
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0 Safari/537.36',
  };
}

/// §963: an integrated stream that produced no
/// frame, duration or position is stalled, however
/// long mpv claims buffering — the load watchdog's
/// buffering extensions (§785, DAV files) left the
/// Anikoto stage black for minutes with no error
/// for the §946 grace path to act on.
bool integratedFirstFrameStalled({
  required bool rendered,
  required Duration position,
  required Duration duration,
  // §1043 (Okami 2026-12-25 20:41 CST Android
  // Hanime: «sigue sin mostrar imagen despues de
  // saltar anuncio», black stage, bar playing):
  // audio advancing with duration/position proved
  // playback to every watchdog, so a black-with-
  // audio stage never fell back. When a surface is
  // attached and its first-frame signal is still
  // live, no frame by the stall deadline is
  // stalled however far the audio advanced; the
  // software-decode retry (§631) already had its
  // chance inside that window. Bar-only playback
  // (no surface, signal spent) keeps §648.
  bool surfaceAttached = false,
}) =>
    !rendered &&
    (surfaceAttached ||
        (position <= Duration.zero && duration <= Duration.zero));

/// §895: which integrated route an embed/episode URL
/// takes on desktop, null when only the §852 window
/// can play it (YouTube, TikTok, Odysee, watch rooms).
DesktopIntegratedKind? desktopIntegratedKind(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  bool hostIs(String domain) => host == domain || host.endsWith('.$domain');
  if (isWatchRoomUrl(url)) return null;
  // §988 (Okami 2026-12-24 19:14 CST PC: «Youtube sigue
  // reproduciendose por fuera», §972 loopback wrapper
  // window playing): YouTube joins the integrated stage.
  // The Innertube player leg (iOS client shape, guest)
  // names direct formats — HLS when offered, else an
  // avc1 video + mp4a audio pair the app player muxes
  // in place — verified live guest 2026-12-24. Failure
  // keeps the §972 wrapper window, never black.
  if (youTubePlaybackVideoId(url) != null) {
    return DesktopIntegratedKind.youtube;
  }
  if (hostIs('bilibili.com')) {
    return bilibiliOfficialEmbedUrl(url) == null
        ? null
        : DesktopIntegratedKind.bilibili;
  }
  if (hostIs('kick.com')) return DesktopIntegratedKind.kick;
  if (hostIs('picarto.tv')) return DesktopIntegratedKind.picarto;
  if (hostIs('anipm.pk')) {
    return aniPmEpisodeParts(url) == null ? null : DesktopIntegratedKind.anipm;
  }
  if (hostIs('twitch.tv')) {
    return twitchPlaybackParts(url) == null
        ? null
        : DesktopIntegratedKind.twitch;
  }
  if (hostIs('vimeo.com')) return DesktopIntegratedKind.vimeo;
  if (hostIs('dailymotion.com') || host == 'dai.ly') {
    return DesktopIntegratedKind.dailymotion;
  }
  // §915 (Okami 2026-12-22 01:59 CST, §914 desktop:
  // «Anikoto tambien» — megaplay window playing, not
  // embedded): getSources still answers `enc` only
  // (verified live guest 2026-12-22, Beastars ep. 1
  // sub: tracks/intro/outro/enc, no sources), so no
  // Dart leg names a stream. The megaplay page's own
  // player decrypts and loads its HLS in the browser
  // exactly as in the §852 window; standing the
  // hidden web session on the resolved embed and
  // reading the playlist the player itself requested
  // (anikotoStreamProbeJs) gives the integrated stage
  // that same stream, §902-silenced. Failure falls
  // back to the §852 solo-player window (§898).
  if (anikotoEpisodeParts(url) != null) {
    return DesktopIntegratedKind.anikoto;
  }
  // §917 (Okami 2026-12-22 02:03 CST, §914 desktop:
  // «Hanime no esta embeded y sigue sin dejar
  // reproducir en escritorio», HTVPlayer poster
  // fullscreen in the §852 window): the episode page
  // names no stream (its sources ride the signed
  // handshake x-token, verified in the site bundle
  // 2026-12-22), so the episodeHtml leg always fell
  // back to the window — and there the poster never
  // started playback even re-clicked (§909). Same
  // §915 transport as Anikoto: the hidden web
  // session stands on the episode page, its own
  // player does the handshake, the probe taps the
  // poster and reads the playlist the player itself
  // requested (hanimeStreamProbeJs), §902-silenced.
  // Failure falls back to the §852 window.
  if (hostIs('hanime.tv') && isEpisodePageUrl(url)) {
    return DesktopIntegratedKind.hanime;
  }
  // §918 (Okami 2026-12-22 02:07 CST, §914 desktop:
  // «Hentai haven ya reproduce bien todo, solo falta
  // que este embeded» — R34 window playing behind its
  // ad modal): §911 fixed the window, but the
  // episodeHtml leg only reads the stream the page
  // HTML names, and Haven's player (iframe player.php
  // + obfuscated token, §897) names none, so every
  // episode/R34 still fell to the §852 window. Same
  // §915/§917 transport: the hidden web session
  // stands on the episode page, its own player mints
  // the stream, the probe dismisses the ad modal,
  // taps play/Reanudar and reads the playlist the
  // player itself requested (hentaiHavenStreamProbeJs),
  // §902-silenced; a cross-origin player iframe is
  // named back so Dart can stand the session on it.
  // Failure falls back to the §852 window.
  if (hostIs('hentaihaven.xxx') && isEpisodePageUrl(url)) {
    return DesktopIntegratedKind.hentaiHaven;
  }
  // §1015 (Okami 2026-12-25 14:21 CST: «Recuerda
  // intentar integrar el reproductor de hentaidb en
  // pc como lo hiciste en las demas fuentes de
  // streaming»): §1009 HAR proves a direct mp4 on
  // /watch/<id> episodes, /r34/<id> videos and
  // /3d/<id> animations, guest only. Those pages
  // join the integrated stage like the references;
  // series /s/<id> and manga /comics never do.
  // Failure keeps the §852 window, never black.
  if (hostIs('hentaidb.xyz')) {
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length >= 2 &&
        (segments.first == 'watch' ||
            segments.first == 'r34' ||
            segments.first == '3d')) {
      return DesktopIntegratedKind.hentaiDb;
    }
    return null;
  }
  if (isEpisodePageUrl(url)) return DesktopIntegratedKind.episodeHtml;
  return null;
}

/// §929 (Okami 2026-12-23 09:49 CST: «A twitch,
/// picarto y hentaila si dejalos como estan ya que
/// esos si se lograron integrar correctamente, de
/// hecho si eso que hiciste en esas fuentes en
/// escritorio se puede replicar en android mejor»):
/// the three desktop-confirmed integrated sources
/// also take the native integrated stage on mobile
/// (resolved stream + app player + VideoBar) instead
/// of the WebView site player. Desktop is untouched.
/// AniPM/Anikoto/Hanime/Haven keep their Android
/// WebView player — only these three move. A failed
/// resolution falls back to that same WebView.
bool mobileNativeIntegratedUrl(String url) {
  final DesktopIntegratedKind? kind = desktopIntegratedKind(url);
  // §951 (Okami 2026-12-24 10:02 CST Android, flechita
  // Anikoto: «en horizontal no aparece nada», vertical
  // video pequeño con controles originales CC/cámara/
  // gear duplicados): Anikoto joins the mobile native
  // stage — its desktop integrated route already
  // resolves the stream (direct getSources, hidden
  // probe fallback §923/§945) and the hidden web
  // session runs on Android (§808/§950), so the
  // expanded page gets the app player and controls
  // instead of the MegaPlay WebView. AniPM/Hanime/
  // Haven keep the Android WebView until their own
  // verdict; a failed Anikoto resolution still falls
  // back to that WebView, never black.
  // §952 (Okami 2026-12-24 10:17 CST Android Hanime:
  // «ya no se queda atorado en el thumbnail, sale el
  // anuncio, pero despues del anuncio se queda en
  // negro pero si se oye el audio», expanded with no
  // blur and the site chat avatar over the stage):
  // Hanime joins the mobile native stage the same
  // way — its desktop integrated route already
  // resolves the stream through the hidden session
  // probe (§917/§932/§948: poster tap, CLOSE AD,
  // preroll skip, playlist the player itself
  // requested), the hidden WebView mounts in
  // Streaming on Android (§808), and the app player
  // paints the single general blur §951 with no ad,
  // poster or chat avatar. A failed resolution still
  // falls back to the isolated WebView, whose
  // watchdog now re-isolates a main video that
  // mounts outside the ad-era box and hides the
  // chat bubble. AniPM/Haven keep the WebView until
  // their own verdict.
  // §954 (Okami 2026-12-24 10:21 CST Android:
  // «Tambien bilibili y anikoto muestran reproductor
  // nativo en vez de el de la app como le hiciste en
  // pc» — Anikoto's §951 native stage is still
  // uncompiled, the installed §937–§949 build shows
  // the MegaPlay player; Bilibili was never admitted
  // to the mobile native stage at all): Bilibili
  // joins the same way. Its desktop integrated route
  // is pure Dart (view API + playurl muxed mp4 +
  // buvid guest cookie + mirror probe §895/§896/
  // §916, no hidden session, no desktop gate), so
  // Android resolves the same stream and the app
  // player paints it with the app controls and the
  // single general blur §951. Desktop Bilibili, the
  // confirmed reference, is untouched; a failed
  // resolution still falls back to the isolated
  // site-player WebView, never black.
  // §956: Kick joins too — live/VOD/clip resolve in
  // pure Dart (channel/video/clip guest routes), so a
  // clip paints in the app player with seek, never
  // the inactive channel page; live keeps §955 bar.
  // §953 (Okami 2026-12-24 10:19 CST Android: «Hentai
  // haven en android tambien se reproduce pero sale
  // descentrado el video», detail with the site player
  // shifted right, original controls/HD, chat avatar
  // and no blur): Haven joins the mobile native stage
  // like Anikoto/Hanime/Bilibili. Its desktop route
  // already resolves the stream through the hidden
  // session probe (§918: ad modal dismissed, play/
  // Reanudar tapped, playlist the player itself
  // requested, cross-origin player iframe named back),
  // PC confirmed integrated 2026-12-24, and the hidden
  // WebView mounts in Streaming on Android (§808).
  // Episode and R34 pages both ride isEpisodePageUrl.
  // The app player paints it centered and contained
  // over the single general blur §951, no site chrome
  // or avatar; a failed resolution still falls back
  // to the isolated WebView, whose centering box and
  // hideChat watchdog keep it recentered without the
  // avatar, never black. AniPM keeps the WebView
  // until its own verdict (§950).
  if (kind == DesktopIntegratedKind.twitch ||
      kind == DesktopIntegratedKind.picarto ||
      kind == DesktopIntegratedKind.anikoto ||
      kind == DesktopIntegratedKind.hanime ||
      kind == DesktopIntegratedKind.hentaiHaven ||
      // §1068: HentaiDB joins the mobile native stage
      // too — its §1015 resolver is guest direct Dart
      // plus hidden-session retry, headers already
      // shaped; failure falls back to the isolated
      // WebView, never native «Video did not play».
      kind == DesktopIntegratedKind.hentaiDb ||
      kind == DesktopIntegratedKind.kick ||
      kind == DesktopIntegratedKind.bilibili) {
    return true;
  }
  if (kind != DesktopIntegratedKind.episodeHtml) return false;
  final String host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  return host == 'hentaila.com' || host.endsWith('.hentaila.com');
}

/// §895: live integrated routes never loop/seek a
/// buffered fragment (same rule as §438 live radio).
bool desktopIntegratedIsLive(String url) {
  switch (desktopIntegratedKind(url)) {
    case DesktopIntegratedKind.youtube:
      final List<String> segments =
          (Uri.tryParse(url.trim())?.pathSegments ?? const <String>[])
              .where((segment) => segment.isNotEmpty)
              .toList();
      return segments.isNotEmpty && segments.first == 'live';
    case DesktopIntegratedKind.kick:
      return kickPlaybackParts(url)?.kind == 'live';
    case DesktopIntegratedKind.picarto:
      // §899: recordings seek/loop like any VOD; only
      // the channel live is live.
      return picartoVideoParts(url) == null;
    case DesktopIntegratedKind.twitch:
      return twitchPlaybackParts(url)?.kind == 'live';
    default:
      return false;
  }
}

/// §895: aid/cid/bvid of the opened part from a
/// view-API answer, for the playurl route below.
({String aid, String cid, String bvid})? bilibiliIdsFromViewData(
  String url,
  Object? view,
) {
  final String? embed = bilibiliEmbedFromViewData(url, view);
  if (embed == null) return null;
  final Map<String, String> query = Uri.parse(embed).queryParameters;
  final String aid = query['aid'] ?? '';
  final String cid = query['cid'] ?? '';
  if (aid.isEmpty || cid.isEmpty) return null;
  return (aid: aid, cid: cid, bvid: query['bvid'] ?? '');
}

/// §895: Bilibili playurl route (fnval=1: one muxed
/// mp4 in durl, the form mpv plays directly; DASH
/// fnval=16 splits audio/video into separate files).
String bilibiliPlayUrlApiUrl({required String aid, required String cid}) =>
    'https://api.bilibili.com/x/player/playurl'
    '?avid=$aid&cid=$cid&qn=80&fnval=1&fnver=0&fourk=1';

/// §916: every mirror candidate of the first durl
/// segment (primary + backup_url, deduped, order
/// kept). The mirrors are different CDN families
/// and one family can refuse or stall for a given
/// viewer while its backup serves (verified live
/// guest 2026-12-22 on BV1DhyAz9EYR: bilivideo.com
/// and akamaized primaries swapped between calls);
/// §895 kept only the primary, so a refused mirror
/// was a black stage even though playurl had named
/// a working backup in the same answer.
List<String> bilibiliStreamsFromPlayData(Object? data) {
  final Object? inner = data is Map ? (data['data'] ?? data) : null;
  if (inner is! Map) return const [];
  final Object? durl = inner['durl'];
  if (durl is! List || durl.isEmpty) return const [];
  final Object? first = durl.first;
  if (first is! Map) return const [];
  final List<String> candidates = [];
  void add(Object? value) {
    final String candidate = '${value ?? ''}'.trim();
    if (candidate.startsWith('http') && !candidates.contains(candidate)) {
      candidates.add(candidate);
    }
  }

  add(first['url']);
  final Object? backups = first['backup_url'];
  if (backups is List) backups.forEach(add);
  return candidates;
}

/// §895: direct mp4 from a playurl answer
/// (`{code:0,data:{durl:[{url,backup_url:[…]}]}}`).
String? bilibiliStreamFromPlayData(Object? data) {
  final List<String> candidates = bilibiliStreamsFromPlayData(data);
  return candidates.isEmpty ? null : candidates.first;
}

/// §896 (Okami 2026-12-21 20:49 CST, desktop Bilibili
/// on §895: «El reproductor sigue abriendose fuera de
/// la app y no embeded dentro»): the integrated route
/// asked the view API bare, and Bilibili answers a
/// cookieless view request HTTP 412 «request was
/// banned» (verified live guest 2026-12-21: bare view
/// 412, the same view with the buvid3/buvid4 guest
/// cookies the site itself sets 200 with aid/cid, and
/// playurl then 200 with the durl mp4). §895 therefore
/// never resolved a stream on desktop and every video
/// fell back to the §852 window. The guest buvid pair
/// comes from the site's own finger/spi route — the
/// same cookies a first visit sets, no account, no
/// session — and rides the view/playurl legs (and the
/// §843 embed id resolution, same bare-412 leg).
const String bilibiliBuvidSpiUrl =
    'https://api.bilibili.com/x/frontend/finger/spi';

/// §896: Cookie header value from a finger/spi answer
/// (`{code:0,data:{b_3,b_4}}`), null when it names no
/// usable pair. Values are shape-checked so a changed
/// answer can never smuggle extra cookies/headers.
String? bilibiliBuvidCookieFromSpi(Object? data) {
  final Object? inner = data is Map ? (data['data'] ?? data) : null;
  if (inner is! Map) return null;
  String clean(Object? value) {
    final String text = '${value ?? ''}'.trim();
    return RegExp(r'^[A-Za-z0-9._=+/-]+$').hasMatch(text) ? text : '';
  }

  final String b3 = clean(inner['b_3']);
  final String b4 = clean(inner['b_4']);
  if (b3.isEmpty) return null;
  return 'buvid3=$b3${b4.isEmpty ? '' : '; buvid4=$b4'}';
}

/// §895: Kick live channel / VOD identity from a
/// channel, player or videos URL.
({String kind, String id})? kickPlaybackParts(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'kick.com' && !host.endsWith('.kick.com')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  if (host == 'player.kick.com') {
    return (kind: 'live', id: segments.first);
  }
  // §956: a clip page is kick.com/<channel>/clips/<id>
  // (legacy saved kick.com/clips/<id> too) — a real
  // clip, never the live channel named clips.
  if (segments.length >= 3 && segments[1] == 'clips') {
    return (kind: 'clip', id: segments[2]);
  }
  if (segments.length >= 2 && segments.first == 'clips') {
    return (kind: 'clip', id: segments[1]);
  }
  if (const {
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
  if (segments.length >= 3 && segments[1] == 'videos') {
    return (kind: 'vod', id: segments[2]);
  }
  return (kind: 'live', id: segments.first);
}

/// §895: Kick guest API route for a live channel
/// (playback_url HLS) or a VOD (source mp4/HLS).
String? kickApiUrl(String url) {
  final parts = kickPlaybackParts(url);
  if (parts == null) return null;
  return switch (parts.kind) {
    'vod' => 'https://kick.com/api/v1/video/${Uri.encodeComponent(parts.id)}',
    // §956: public clip route; its answer carries the
    // HLS playlist in clip_url/video_url.
    'clip' => 'https://kick.com/api/v2/clips/${Uri.encodeComponent(parts.id)}',
    _ => 'https://kick.com/api/v2/channels/${Uri.encodeComponent(parts.id)}',
  };
}

/// §895: direct stream from a Kick channel/VOD
/// answer. An offline channel (no livestream) is
/// null, never a stale playback_url.
String? kickStreamFromData(String url, Object? data) {
  if (data is! Map) return null;
  final parts = kickPlaybackParts(url);
  if (parts == null) return null;
  if (parts.kind == 'vod') {
    final String stream = '${data['source'] ?? ''}'.trim();
    return stream.startsWith('http') ? stream : null;
  }
  if (parts.kind == 'clip') {
    // §956: clip_url/video_url is the clip HLS playlist,
    // nested under clip/data in some answers.
    for (final Object? node in [data, data['clip'], data['data']]) {
      if (node is! Map) continue;
      for (final String key in ['clip_url', 'video_url']) {
        final String stream = '${node[key] ?? ''}'.trim();
        if (stream.startsWith('http')) return stream;
      }
    }
    return null;
  }
  if (data['livestream'] == null) return null;
  final String stream = '${data['playback_url'] ?? ''}'.trim();
  return stream.startsWith('http') ? stream : null;
}

/// §895: Picarto channel-detail route (same guest
/// route §677 resolves in Streaming; shared here so
/// the desktop stage resolves it too).
String? picartoChannelDetailApiUrl(String url) {
  // §899: a recording is not the channel live.
  if (picartoVideoParts(url) != null) return null;
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.toLowerCase().contains('picarto.tv')) {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  String channel = segments.first;
  if (channel == 'streampopout' && segments.length > 1) {
    channel = segments[1];
  }
  if (const {'explore', 'videopopout', 'settings', 'login'}.contains(channel)) {
    return null;
  }
  return 'https://ptvintern.picarto.tv/api/channel/detail/'
      '${Uri.encodeComponent(channel)}';
}

/// §1248 (Okami 2026-12-30 16:51 CST PC Streaming:
/// «Y ahora picarto me da error al reproducir un
/// stream», detail LIVE, bar «Stream could not
/// play», source edge…/golive%2Brickgriffin/
/// index.m3u8): the site player requests the
/// stream_name with its `+` literal
/// (golive+<channel>, the same raw form streamlink
/// formats), but Uri.encodeComponent turned it into
/// %2B. Amendment (Okami 2026-12-30 16:53 CST:
/// «reproduje otro streaming y ese si se reprodijo»,
/// that live playing at 00:03 with the same %2B
/// source form): the failure is intermittent per
/// stream/edge, not total, and %2B alone is not
/// the proven cause. The literal plus stays as
/// the site player's own form (hardening, both
/// legs), never claimed as the whole fix.
/// Encode the segment, then restore the literal
/// plus; every other reserved character stays
/// encoded. Shared by the Streaming resolver and
/// the desktop integrated resolver so neither leg
/// drifts back.
String picartoHlsStreamNamePath(String streamName) =>
    Uri.encodeComponent(streamName.trim()).replaceAll('%2B', '+');

/// §895: live HLS from a Picarto channel-detail
/// answer (load balancer host + stream_name, §677);
/// private/offline channels are null.
String? picartoStreamFromDetailData(Object? data) {
  if (data is! Map) return null;
  final Object? channel = data['channel'];
  final Object? multi = data['getMultiStreams'];
  final Object? balancer = data['getLoadBalancerUrl'];
  if (channel is! Map || multi is! Map || balancer is! Map) return null;
  if (channel['private'] == true || channel['private'] == 1) return null;
  final Object? streams = multi['streams'];
  if (streams is! List) return null;
  String streamName = '';
  for (final Object? row in streams) {
    if (row is Map && row['channelId'] == channel['id']) {
      streamName = '${row['stream_name'] ?? ''}'.trim();
      break;
    }
  }
  final String host =
      Uri.tryParse('${balancer['url'] ?? ''}'.trim())?.host ?? '';
  if (streamName.isEmpty || host.isEmpty) return null;
  return 'https://$host/stream/hls/'
      '${picartoHlsStreamNamePath(streamName)}/index.m3u8';
}

/// §899: Picarto recording parts from
/// /<channel>/videos/<id> or /videopopout/<id>
/// (channel unknown in the popout form).
({String channel, String id})? picartoVideoParts(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.toLowerCase().contains('picarto.tv')) {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 && segments.first == 'videopopout') {
    return (channel: '', id: segments[1]);
  }
  if (segments.length >= 3 && segments[1] == 'videos') {
    return (channel: segments.first, id: segments[2]);
  }
  return null;
}

/// §899: official-API channel-videos route (guest,
/// verified live): rows carry `file`, the recording's
/// HLS playlist on the recording CDN.
String? picartoChannelVideosApiUrl(String url) {
  final parts = picartoVideoParts(url);
  if (parts == null || parts.channel.isEmpty) return null;
  return 'https://api.picarto.tv/api/v1/channel/name/'
      '${Uri.encodeComponent(parts.channel)}/videos';
}

/// §899: recording HLS from a channel-videos answer,
/// matched by the opened video id — never another
/// recording of the same channel.
String? picartoVideoStreamFromData(String url, Object? data) {
  final parts = picartoVideoParts(url);
  if (parts == null) return null;
  final Object? rows = data is Map
      ? (data['videos'] ?? data['data'] ?? data['results'])
      : data;
  if (rows is! List) return null;
  for (final Object? row in rows) {
    if (row is Map && '${row['id'] ?? ''}' == parts.id) {
      final String file = '${row['file'] ?? ''}'.trim();
      return file.startsWith('http') ? file : null;
    }
  }
  return null;
}

/// §895: settlar embed-session route from a resolved
/// embed URL (HAR anipm-open-episode: the embed page
/// boots with GET /api/embed/session?t=…, whose
/// answer carries the HLS `source` + subtitles).
String? aniPmEmbedSessionApiUrl(String embedUrl) {
  final Uri? uri = Uri.tryParse(embedUrl.trim());
  if (uri == null || uri.host.toLowerCase() != 'embed.settlar.io') {
    return null;
  }
  final String token = (uri.queryParameters['t'] ?? '').trim();
  if (token.isEmpty) return null;
  return Uri.https('embed.settlar.io', '/api/embed/session', {
    't': token,
  }).toString();
}

/// §895: HLS source + default subtitle from a
/// settlar embed-session answer.
({String stream, String? subtitle})? aniPmStreamFromEmbedSession(Object? data) {
  if (data is! Map) return null;
  final String stream = '${data['source'] ?? ''}'.trim();
  if (!stream.startsWith('http')) return null;
  String? subtitle;
  final Object? subtitles = data['subtitles'];
  if (subtitles is List) {
    for (final Object? row in subtitles) {
      if (row is Map && row['default'] == true) {
        final String candidate = '${row['url'] ?? ''}'.trim();
        if (candidate.startsWith('http')) subtitle = candidate;
        break;
      }
    }
    if (subtitle == null && subtitles.isNotEmpty) {
      final Object? first = subtitles.first;
      if (first is Map) {
        final String candidate = '${first['url'] ?? ''}'.trim();
        if (candidate.startsWith('http')) subtitle = candidate;
      }
    }
  }
  return (stream: stream, subtitle: subtitle);
}

/// §898 (Okami 2026-12-21 21:14 CST, desktop §895:
/// «Anikoto tambien tiene problemas en su reproductor
/// de escritorio» — black stage in the app, then the
/// whole watch page in the §852 window, then a black
/// window with the server picker floating): the
/// episode page names no stream; its player is a
/// megaplay.buzz embed reached only through the
/// site's own guest AJAX chain (verified live guest
/// 2026-12-21 on the captured episode):
/// watch page (#watch-main data-id/data-ep-name) →
/// ajax/episode/list/<animeId> (data-ids per episode)
/// → ajax/server/list?servers=<data-ids> (data-link-id
/// per server) → ajax/server?get=<data-link-id>
/// ({result:{url: megaplay embed}}). The embed's own
/// getSources answer carries its sources encrypted
/// (`enc`, key in obfuscated player JS), so there is
/// no honest direct HLS for the integrated stage —
/// like Hanime §897. Resolving the embed itself and
/// opening only it (the AniPM/settlar §894 pattern)
/// is the fix: player only, no watch page, no server
/// panel for the isolation to strand on black.
({String host, String episode, String type})? anikotoEpisodeParts(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  bool hostIs(String domain) => host == domain || host.endsWith('.$domain');
  if (!hostIs('anikoto.cz') &&
      !hostIs('anikototv.bz') &&
      !hostIs('anikoto.site')) {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 3 || segments[0] != 'watch') return null;
  final RegExpMatch? ep = RegExp(
    r'^ep-(\d+(?:\.\d+)?)$',
  ).firstMatch(segments[2]);
  if (ep == null) return null;
  final String type = (uri.queryParameters['type'] ?? '').toLowerCase();
  return (
    host: host,
    episode: ep.group(1)!,
    type: type == 'dub' ? 'dub' : 'sub',
  );
}

/// §898: anime id + episode name the watch page
/// itself carries (#watch-main data-id/data-ep-name).
({String animeId, String episode})? anikotoWatchMainFromHtml(String html) {
  final RegExpMatch? main = RegExp(r'id="watch-main"[^>]*>').firstMatch(html);
  if (main == null) return null;
  final String tag = main.group(0)!;
  final String animeId =
      RegExp(r'data-id="(\d+)"').firstMatch(tag)?.group(1) ?? '';
  final String episode =
      RegExp(r'data-ep-name="([^"]*)"').firstMatch(tag)?.group(1) ?? '';
  if (animeId.isEmpty) return null;
  return (animeId: animeId, episode: episode);
}

/// §898: ajax/episode/list route for an anime id.
String anikotoEpisodeListApiUrl(String host, String animeId) =>
    Uri.https(host, '/ajax/episode/list/$animeId').toString();

/// §898: the opaque data-ids of one episode from the
/// episode-list answer ({status, result: html}).
String? anikotoEpisodeIdsFromListData(Object? data, String episode) {
  if (data is! Map || data['status'] != 200) return null;
  final String html = '${data['result'] ?? ''}';
  for (final RegExpMatch anchor in RegExp(r'<a\b[^>]*>').allMatches(html)) {
    final String tag = anchor.group(0)!;
    final String num =
        RegExp(r'data-num="([^"]*)"').firstMatch(tag)?.group(1) ?? '';
    final String slug =
        RegExp(r'data-slug="([^"]*)"').firstMatch(tag)?.group(1) ?? '';
    if (num != episode && slug != episode) continue;
    final String ids =
        RegExp(r'data-ids="([^"]+)"').firstMatch(tag)?.group(1) ?? '';
    return ids.isEmpty ? null : ids;
  }
  return null;
}

/// §898: ajax/server/list route for an episode's
/// data-ids.
String anikotoServerListApiUrl(String host, String ids) =>
    Uri.https(host, '/ajax/server/list', {'servers': ids}).toString();

/// §898: data-link-id of the server the site itself
/// defaults to (Vidstream-1, the selected server in
/// Okami's capture) in the wanted sub/dub type, from
/// the server-list answer ({status, result: html}).
/// Falls back to the first server of that type, then
/// any type — never a server of the wrong type while
/// the wanted type exists.
String? anikotoServerLinkIdFromListData(Object? data, String type) {
  if (data is! Map || data['status'] != 200) return null;
  final String html = '${data['result'] ?? ''}';
  final List<({String type, String linkId, String name})> servers = [];
  String currentType = '';
  for (final RegExpMatch match in RegExp(
    r'data-type="([^"]*)"|<li\b[^>]*data-link-id="([^"]+)"[^>]*>([^<]*)</li>',
  ).allMatches(html)) {
    if (match.group(1) != null) {
      currentType = match.group(1)!.toLowerCase();
    } else {
      servers.add((
        type: currentType,
        linkId: match.group(2)!,
        name: match.group(3)!.trim(),
      ));
    }
  }
  if (servers.isEmpty) return null;
  final List<({String type, String linkId, String name})> wanted = servers
      .where((server) => server.type == type)
      .toList();
  final List<({String type, String linkId, String name})> pool = wanted.isEmpty
      ? servers
      : wanted;
  for (final server in pool) {
    if (server.name.toLowerCase() == 'vidstream-1') return server.linkId;
  }
  return pool.first.linkId;
}

/// §898: ajax/server route for a server data-link-id.
String anikotoServerApiUrl(String host, String linkId) =>
    Uri.https(host, '/ajax/server', {'get': linkId}).toString();

/// §898: the megaplay embed URL from an ajax/server
/// answer ({status, result:{url}}). Only an https
/// player URL on a non-ad host is accepted.
String? anikotoEmbedUrlFromServerData(Object? data) {
  if (data is! Map || data['status'] != 200) return null;
  final Object? result = data['result'];
  if (result is! Map) return null;
  final String embed = '${result['url'] ?? ''}'.trim();
  final Uri? uri = Uri.tryParse(embed);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  if (isEmbeddedAdHost(uri.host)) return null;
  return embed;
}

/// §900 (Okami 2026-12-21 21:42 CST, AniPM episode
/// playing on §899: «Ya carga anipm, ahora solo falta
/// agregar a anikoto y anipm botones para elegir si se
/// reproducira la version subtitulada o doblada, y el
/// lenguaje de los subtitulos»): the sub/dub version
/// and the subtitle language are episode choices the
/// app owns, shared by every surface showing the
/// episode (detail, fullscreen, playlist, bookmarks,
/// desktop window/integrated stage). AniPM carries the
/// version as ?lang=sub|dub (§894 bootstrap) and
/// Anikoto as ?type=sub|dub (§898 server list), so the
/// choice is a URL rewrite, never a second player.
bool episodeLangChoiceSupported(String url) =>
    aniPmEpisodeParts(url) != null || anikotoEpisodeParts(url) != null;

/// §900: stable identity of an AniPM/Anikoto episode
/// across its sub/dub URLs, so a choice made in the
/// detail is the choice fullscreen/playlist open with.
String? episodeLangChoiceKey(String url) {
  final aniPm = aniPmEpisodeParts(url);
  if (aniPm != null) return 'anipm:${aniPm.routeId}:${aniPm.episode}';
  final anikoto = anikotoEpisodeParts(url);
  if (anikoto != null) {
    final Uri? uri = Uri.tryParse(url.trim());
    final List<String> segments = (uri?.pathSegments ?? const <String>[])
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length >= 3) {
      return 'anikoto:${anikoto.host}:${segments[1]}:${anikoto.episode}';
    }
  }
  return null;
}

/// §900: the version an episode link itself names
/// ('sub' unless it says dub), null off AniPM/Anikoto.
String? episodeLangOf(String url) {
  final aniPm = aniPmEpisodeParts(url);
  if (aniPm != null) return aniPm.lang;
  return anikotoEpisodeParts(url)?.type;
}

/// §900: the same episode in the wanted version.
/// Other query parameters ride along; a link that is
/// not an AniPM/Anikoto episode passes through.
String episodeUrlWithLang(String url, String lang) {
  final String wanted = lang == 'dub' ? 'dub' : 'sub';
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return url;
  if (aniPmEpisodeParts(url) != null) {
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'lang': wanted})
        .toString();
  }
  if (anikotoEpisodeParts(url) != null) {
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'type': wanted})
        .toString();
  }
  return url;
}

/// §900: which versions an AniPM episode really has,
/// from its playback-bootstrap answer (HAR
/// anipm-open-episode: availability {sub, dub} +
/// effectiveLanguage, the version that will actually
/// play when the wanted one is missing). Null when
/// the answer carries no availability — the buttons
/// then stay enabled and effectiveLanguage decides.
({bool sub, bool dub, String effective})? aniPmAvailabilityFromBootstrap(
  Object? data,
) {
  if (data is! Map) return null;
  final Object? availability = data['availability'];
  if (availability is! Map) return null;
  final String effective = '${data['effectiveLanguage'] ?? ''}'
      .trim()
      .toLowerCase();
  return (
    sub: availability['sub'] == true,
    dub: availability['dub'] == true,
    effective: effective == 'dub' ? 'dub' : 'sub',
  );
}

/// §900: which versions an Anikoto episode really has,
/// from its server-list answer — the data-type groups
/// present. Verified live guest 2026-12-21: an episode
/// whose anchor claims data-dub="1" can still list
/// only SUB servers, so the server list, never the
/// anchor flags, is the availability truth.
Set<String> anikotoServerTypesFromListData(Object? data) {
  if (data is! Map || data['status'] != 200) return const {};
  final String html = '${data['result'] ?? ''}';
  return {
    for (final RegExpMatch match in RegExp(
      r'data-type="(sub|dub)"',
    ).allMatches(html))
      match.group(1)!,
  };
}

/// §900: one selectable subtitle track of an episode.
typedef EpisodeSubtitleTrack = ({String label, String url, bool isDefault});

/// §900: subtitle tracks of an AniPM episode from its
/// settlar embed-session answer (HAR: subtitles[]
/// {url, label, srclang, default, pick}; a subhard
/// episode answers an empty list — its subtitles are
/// burned in and there is no language to choose).
List<EpisodeSubtitleTrack> aniPmSubtitleTracksFromEmbedSession(Object? data) {
  if (data is! Map) return const [];
  final Object? subtitles = data['subtitles'];
  if (subtitles is! List) return const [];
  return [
    for (final Object? row in subtitles)
      if (row is Map && '${row['url'] ?? ''}'.trim().startsWith('http'))
        (
          label: () {
            final String label = '${row['label'] ?? ''}'.trim();
            if (label.isNotEmpty) return label;
            final String lang = '${row['srclang'] ?? ''}'.trim();
            return lang.isEmpty ? 'Subtitles' : lang;
          }(),
          url: '${row['url']}'.trim(),
          isDefault: row['default'] == true,
        ),
  ];
}

/// §923: hidden-probe muted playback, shared by
/// the Anikoto and Hanime probes. §902 silence
/// neutralised play() and pauses on an interval,
/// so a hidden player that gates its manifest on
/// actually starting never names a stream (Anikoto
/// §922 MegaPlay window, Hanime §922 poster window
/// «sigue sin dejar reproducir»). Restore the
/// native play for the probe and keep every media
/// element muted at volume 0: the manifest loads,
/// nothing sounds, and once the probe posts, the
/// silence interval pauses the page again.
const String hiddenProbeMutedPlayJs = r"""
try {
  if (Object.prototype.hasOwnProperty.call(
      HTMLMediaElement.prototype, 'play')) {
    delete HTMLMediaElement.prototype.play;
  }
} catch (e) {}
// §945 (Okami 2026-12-24 04:01 CST, PC §934–§936:
// «Anipm ya sale bien e integrado, pero anikoto
// sigue reproduciendo por fuera en pc», MegaPlay
// window playing 0:01/23:45): AniPM's settlar
// player starts in the hidden session, megaplay
// may not — a player that gates its manifest on
// page visibility never starts in a hidden
// window, so no .m3u8 is ever requested for the
// probe to read, while the same embed plays at
// once in the visible §852 window. Present the
// hidden page as visible for the probe (shared
// by Anikoto/Hanime/Haven/AniPM probes) and widen
// the resource-timing buffer so a manifest
// requested before the probe ran is not evicted
// by trackers before it is read.
try {
  Object.defineProperty(document, 'hidden',
    {get: () => false, configurable: true});
  Object.defineProperty(document, 'visibilityState',
    {get: () => 'visible', configurable: true});
  document.dispatchEvent(new Event('visibilitychange'));
} catch (e) {}
try { performance.setResourceTimingBufferSize(1000); } catch (e) {}
const startMuted = () => {
  document.querySelectorAll('video').forEach((v) => {
    try {
      v.muted = true;
      v.volume = 0;
      if (v.paused) {
        const p = v.play();
        if (p && p.catch) p.catch(() => {});
      }
    } catch (e) {}
  });
};
""";

/// §915: script run inside the hidden web session
/// standing on the resolved megaplay embed; polls
/// for the HLS playlist the player itself requested
/// (performance resources), its JW playlist file, or
/// a direct http(s) video src — whichever names a
/// stream first — and posts `stream:<url>`, else
/// `error:none` after ~24 s (§920: 250 ms polls). The page is §902
/// silenced; manifest loading does not need sound.
/// §919 (Okami 2026-12-22 09:52 CST, §918 desktop:
/// «Anikoto tampoco esta embeded», MegaPlay window
/// playing): this probe never tapped play, unlike
/// its §917/§918 siblings. Megaplay's player is
/// hls.js-based (e1-player, verified live guest
/// 2026-12-22: getSources → decrypt → /master.m3u8,
/// no window.jwplayer, video src is blob:), and
/// with §902 silence neutralizing play() and
/// pausing on an interval, nothing made the hidden
/// player mint/request the manifest — performance
/// resources stayed empty and every episode fell
/// back to the window. The probe now taps the play
/// surface throttled (pointer sequence, §917) while
/// polling; the tap starts getSources/decrypt/
/// manifest loading even though playback itself
/// stays silenced.
/// §923 (Okami 2026-12-22 11:04 CST, §922 desktop,
/// MegaPlay window playing: «anikoto tampoco esta
/// embeded, usa de referencia lo que hiciste con
/// hentaila, picarto y twitch que si salen
/// embeded»): those three resolve deterministically
/// — HentaiLa's page names its HLS, Picarto's API
/// and Twitch's token route hand Dart the stream —
/// none depends on a hidden player actually
/// starting under §902 silence. Anikoto now follows
/// that shape first: a Dart getSources leg (plain
/// sources when the answer carries them), then
/// this probe's in-page getSources, page-state/DOM
/// scan for the decrypted source, and only then
/// muted playback (native play restored, volume
/// 0) so the manifest is requested without sound.
const String anikotoStreamProbeJs =
    """
// §923 deterministic in-page leg first (the
// HentaiLa/Picarto/Twitch reference shape Okami
// named 2026-12-22 11:04 CST): ask the player's
// own getSources route from inside its page; a
// plain sources answer names the stream with no
// playback at all. An `enc` answer falls through
// to the polling below.
let probeFlags = 'nodataid';
try {
  const holder = document.querySelector('#megaplay-player');
  const dataId = holder && holder.getAttribute('data-id');
  if (dataId) {
    probeFlags = 'dataid';
    for (const route of ['getSourcesNew', 'getSources']) {
      try {
        // §931: bound each route — an unbounded
        // fetch ate the whole probe budget before
        // the polling below ever ran. Promise.race
        // over AbortController: older WebKitGTK
        // shapes stay parseable.
        const answer = await Promise.race([
          fetch(
            '/videojs/stream/' + route + '?id=' +
              encodeURIComponent(dataId),
            {credentials: 'include',
             headers: {'X-Requested-With': 'XMLHttpRequest'}}),
          new Promise((resolve) =>
            setTimeout(() => resolve(null), 4000)),
        ]);
        if (!answer) { probeFlags += '-timeout'; continue; }
        if (!answer.ok) {
          probeFlags += '-http' + answer.status;
          continue;
        }
        const data = await answer.json();
        if (data && data.enc) probeFlags += '-enc';
        const rows = Array.isArray(data.sources)
          ? data.sources
          : (data.sources ? [data.sources] : []);
        for (const row of rows) {
          const file = typeof row === 'string'
            ? row
            : (row && (row.file || row.url || row.src || ''));
          if (file && file.indexOf('http') === 0 &&
              (file.indexOf('.m3u8') !== -1 ||
               file.indexOf('.mp4') !== -1)) {
            post('stream-api:' + file);
            return;
          }
        }
        // §931: no break on an `enc`-only answer —
        // the plain route may still name sources.
      } catch (e) {}
    }
  }
} catch (e) {}
const tapPlay = () => {
  let btn = null;
  try {
    btn = document.querySelector(
    'button[aria-label*="Play" i], .jw-icon-display, ' +
    '.vjs-big-play-button, [class*="big-play"], ' +
    '[class*="play-button"], [class*="playButton"], ' +
    '[class*="e1-play"]');
  } catch (e) { btn = null; }
  const surface = btn ||
    document.querySelector('#megaplay-player, video');
  if (!surface) return;
  const r = surface.getBoundingClientRect();
  if (!r.width || !r.height) return;
  const opts = {bubbles: true, cancelable: true, pointerId: 1,
    pointerType: 'mouse', isPrimary: true,
    clientX: r.left + r.width / 2,
    clientY: r.top + r.height / 2};
  try { surface.dispatchEvent(new PointerEvent('pointerdown', opts)); } catch (e) {}
  try { surface.dispatchEvent(new MouseEvent('mousedown', opts)); } catch (e) {}
  try { surface.dispatchEvent(new PointerEvent('pointerup', opts)); } catch (e) {}
  try { surface.dispatchEvent(new MouseEvent('mouseup', opts)); } catch (e) {}
  try { surface.click(); } catch (e) {}
};
$hiddenProbeMutedPlayJs
const m3u8In = (text) => {
  if (!text) return '';
  const match = String(text).match(
    /https?:\\/\\/[^\\s"'<>\\\\]+\\.m3u8[^\\s"'<>\\\\]*/);
  if (!match) return '';
  const name = match[0];
  return name.indexOf('preroll') === -1 ? name : '';
};
// §966 (Okami 2026-12-24 12:30-12:31 CST PC,
// build §950-§964: «Anioto aun se reproduce por
// fuera», log outcome=ReferenceError Can't find
// variable: deep, fallback-window 8.0 s): §963
// bounded the poll with findStream(i % 8 === 0)
// and the body reads `deep`, but the definition
// never took the parameter — every poll died by
// ReferenceError, no stream ever posted, window.
const findStream = (deep) => {
  try {
    const names = performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) => name.indexOf('.m3u8') !== -1);
    if (names.length) {
      const master = names.find(
        (name) =>
          name.indexOf('master') !== -1 ||
          name.indexOf('index') !== -1,
      );
      return master || names[0];
    }
  } catch (e) {}
  // §923: the decrypted source often sits in page
  // state (config/DOM attributes) before any
  // manifest request — read it like HentaiLa's
  // page-named stream instead of waiting on play.
  if (!deep) {
    const video0 = document.querySelector('video');
    const src0 = video0 && (video0.currentSrc || video0.src);
    return src0 && src0.indexOf('http') === 0 ? src0 : '';
  }
  try {
    const fromDom = m3u8In(document.documentElement.innerHTML);
    if (fromDom) return fromDom;
  } catch (e) {}
  try {
    for (const key of Object.keys(window)) {
      let value;
      try { value = window[key]; } catch (e) { continue; }
      if (typeof value === 'string') {
        const found = m3u8In(value);
        if (found) return found;
      } else if (value && typeof value === 'object') {
        try {
          const text = JSON.stringify(value);
          if (text && text.length < 200000) {
            const found = m3u8In(text);
            if (found) return found;
          }
        } catch (e) {}
      }
    }
  } catch (e) {}
  // §945: the decrypted source can also sit in
  // web storage or on the video element itself
  // (hls.js instance url) while src stays blob:.
  try {
    for (const store of [localStorage, sessionStorage]) {
      for (let i = 0; i < store.length; i++) {
        const found = m3u8In(store.getItem(store.key(i)));
        if (found) return found;
      }
    }
  } catch (e) {}
  try {
    const el = document.querySelector('video');
    if (el) {
      for (const key of Object.keys(el)) {
        let value;
        try { value = el[key]; } catch (e) { continue; }
        const text = typeof value === 'string'
          ? value
          : (value && typeof value === 'object'
              ? (() => { try { return JSON.stringify(value); }
                         catch (e) { return ''; } })()
              : '');
        if (!text || text.length >= 200000) continue;
        const found = m3u8In(text);
        if (found) return found;
      }
    }
  } catch (e) {}
  try {
    if (window.jwplayer) {
      const item = jwplayer().getPlaylistItem();
      const file = item && (item.file || (item.sources && item.sources[0] && item.sources[0].file));
      if (file && file.indexOf('http') === 0) return file;
    }
  } catch (e) {}
  const video = document.querySelector('video');
  const src = video && (video.currentSrc || video.src);
  return src && src.indexOf('http') === 0 ? src : '';
};
// §963: bounded probe — 96 polls (24 s) after two
// 6 s getSources races plus a full DOM/window scan
// per poll overran the 40 s run-script budget
// (log 2026-12-24: failed-timeout 40.1 s, warm
// window), so the answer never posted and the
// retry fell to the window. Cheap checks every
// poll, deep scan every 8th, 56 polls (~14 s).
for (let i = 0; i < 56; i++) {
  const stream = findStream(i % 8 === 0);
  if (stream) {
    post('stream:' + stream);
    return;
  }
  // §919/§923: tap play throttled and keep the
  // muted player started against the silence
  // interval until the manifest is requested.
  if (i % 6 === 0) tapPlay();
  startMuted();
  await new Promise((resolve) => setTimeout(resolve, 250));
}
// §945: name why no stream was found (data-id /
// getSources enc-or-http / video state), never a
// bare none — the exported log then separates a
// player that never started from one whose
// manifest shape the probe does not read.
try {
  const el = document.querySelector('video');
  probeFlags += el
    ? '-video' + el.readyState + (el.paused ? 'p' : 'playing')
    : '-novideo';
} catch (e) {}
post('error:none-' + probeFlags);
""";

/// §915: the stream a megaplay probe answer names —
/// https HLS only, never a page/blob/data URL.
/// §923: `stream-api:` (the in-page getSources leg)
/// parses the same, mp4 included.
String? anikotoStreamFromProbe(String? answer) {
  final String text = (answer ?? '').trim();
  final String? stream = text.startsWith('stream-api:')
      ? text.substring('stream-api:'.length).trim()
      : text.startsWith('stream:')
      ? text.substring('stream:'.length).trim()
      : null;
  if (stream == null) return null;
  final Uri? uri = Uri.tryParse(stream);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  return stream.contains('.m3u8') || stream.contains('.mp4') ? stream : null;
}

/// §923 (Okami 2026-12-22 11:05 CST: «Tambien
/// bilibili sale embeded asi que igual se puede
/// usar de referencia»): Bilibili's deterministic
/// Dart route works because its guest cookies ride
/// every API leg (§896 buvid). The AniPM/Anikoto
/// Dart legs each opened a fresh HttpClient with
/// no cookie jar, so any clearance/session cookie
/// the episode or embed page set was dropped before
/// the API leg that needed it. One shared jar now
/// captures Set-Cookie pairs from embed-leg
/// responses and replays them per host family;
/// values never reach logs.
String? embedCookiePair(String setCookie) {
  final String pair = setCookie.split(';').first.trim();
  final int eq = pair.indexOf('=');
  if (eq <= 0) return null;
  final String name = pair.substring(0, eq).trim();
  final String value = pair.substring(eq + 1).trim();
  if (name.isEmpty || value.isEmpty) return null;
  return '$name=$value';
}

/// §923: Cookie header for [host] from the shared
/// embed jar (host → name → value), exact host and
/// parent-domain cookies included, null when empty.
String? embedCookieHeader(Map<String, Map<String, String>> jar, String host) {
  final String wanted = host.toLowerCase();
  final Map<String, String> merged = {};
  jar.forEach((storedHost, cookies) {
    if (storedHost == wanted || wanted.endsWith('.$storedHost')) {
      merged.addAll(cookies);
    }
  });
  if (merged.isEmpty) return null;
  return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// §923: plain stream a megaplay getSources answer
/// carries when it is not `enc`-only (`sources[]`
/// {file} / {url} / {src}, a bare map, or a string)
/// — the deterministic Dart leg, Picarto/Twitch
/// shaped. Null on the encrypted answer, so the
/// hidden probe remains the fallback.
String? anikotoStreamFromSources(Object? data) {
  if (data is! Map) return null;
  final Object? sources = data['sources'];
  final List<Object?> rows = sources is List
      ? sources
      : sources == null
      ? const []
      : [sources];
  for (final Object? row in rows) {
    final String file = row is Map
        ? '${row['file'] ?? row['url'] ?? row['src'] ?? ''}'.trim()
        : '${row ?? ''}'.trim();
    final Uri? uri = Uri.tryParse(file);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) continue;
    if (file.contains('.m3u8') || file.contains('.mp4')) return file;
  }
  return null;
}

/// §917: script run inside the hidden web session
/// standing on the Hanime episode page; taps the
/// HTVPlayer poster (throttled, pointer sequence —
/// the player root listens to pointerdown) so its
/// own signed handshake mints the sources, skips a
/// preroll when a Skip control shows, and polls for
/// the playlist/media the player itself requested
/// (performance resources) or a direct http(s)
/// video src. Posts `stream:<url>`, else
/// `error:<reason>` after ~30 s — `session-modal`
/// when the player's session-refresh dialog opened
/// (handshake refused), `none` otherwise. The page
/// is §902 silenced; manifest loading needs no
/// sound, and a paused preroll never blocks the
/// manifest the main player already requested.
const String hanimeStreamProbeJs =
    """
const findStream = (deep) => {
  try {
    const names = performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) =>
        // §1003 (HAR hanime-play 2026-12-25): the
        // minted manifest is hanime.tv/hls/<id>/
        // <token> with NO .m3u8 extension, so every
        // earlier probe watched it load and still
        // posted none-…-hs200. Accept the /hls/
        // shape beside .m3u8.
        (name.indexOf('.m3u8') !== -1 ||
          /hanime\\.tv\\/hls\\//.test(name)) &&
        name.indexOf('preroll') === -1);
    if (names.length) {
      // §1043 (Okami 2026-12-25 20:41 CST Android:
      // black after skipping the ad): the preroll's
      // own .m3u8 loads before the handshake mints
      // the episode manifest and its URL need not
      // say «preroll», so names[0] could hand the
      // native stage the ad stream — black once it
      // ends. The HAR-proven episode shape
      // hanime.tv/hls/ always wins; a generic
      // .m3u8 only counts on a deep poll, after the
      // ad was skipped/closed and the episode
      // manifest had its chance to appear.
      const episode = names.find(
        (name) => /hanime\\.tv\\/hls\\//.test(name),
      );
      if (episode) return episode;
      if (deep) {
        const master = names.find(
          (name) =>
            name.indexOf('master') !== -1 ||
            name.indexOf('index') !== -1,
        );
        return master || names[0];
      }
    }
  } catch (e) {}
  // §967 (Okami log 2026-12-24 12:34 CST, build
  // §950-§964: Hanime failed-timeout, fallback
  // 45.0 s, no named outcome): §948 bounded the
  // poll count but every poll still ran the deep
  // scan below — whole-document innerHTML regex
  // plus JSON.stringify over every window key —
  // so the probe burned the 40 s run-script budget
  // before posting. Deep scan every 8th poll
  // (§963 Anikoto shape); cheap checks every poll,
  // outcome posted inside the budget.
  if (!deep) {
    // §1043: the playing <video> during the preroll
    // is the ad — its .mp4/.m3u8 src is not the
    // episode. Only the HAR /hls/ shape counts on a
    // cheap poll; generic srcs wait for a deep poll.
    const v = document.querySelector('video');
    const s = v && (v.currentSrc || v.src);
    return s && s.indexOf('http') === 0 &&
        /hanime\\.tv\\/hls\\//.test(s)
      ? s : '';
  }
  // §923: the handshake-minted source can sit in
  // page state/DOM before any manifest request —
  // read it like HentaiLa's page-named stream.
  // §981: scan around the first .m3u8/.mp4
  // mention only — regexing the whole multi-MB
  // innerHTML nine times burned the budget.
  try {
    const html = document.documentElement.innerHTML;
    for (const ext of ['.m3u8', '.mp4']) {
      const at = html.indexOf(ext);
      if (at === -1) continue;
      const slice = html.slice(
        Math.max(0, at - 600), at + 600);
      const match = slice.match(
        /https?:\\/\\/[^\\s"'<>\\\\]+\\.(?:m3u8|mp4)[^\\s"'<>\\\\]*/);
      if (match && match[0].indexOf('preroll') === -1) {
        return match[0].replace(/&amp;/g, '&');
      }
    }
  } catch (e) {}
  try {
    for (const key of Object.keys(window).slice(0, 300)) {
      let value;
      try { value = window[key]; } catch (e) { continue; }
      if (value && typeof value === 'object') {
        try {
          if (Object.keys(value).length > 40) continue;
        } catch (e) { continue; }
      }
      const text = typeof value === 'string'
        ? value
        : (value && typeof value === 'object'
            ? (() => { try { return JSON.stringify(value); }
                       catch (e) { return ''; } })()
            : '');
      if (!text || text.length >= 200000) continue;
      const match = text.match(
        /https?:\\/\\/[^\\s"'<>\\\\]+\\.(?:m3u8|mp4)[^\\s"'<>\\\\]*/);
      if (match && match[0].indexOf('preroll') === -1) return match[0];
    }
  } catch (e) {}
  // §948: handshake-minted source can sit in web
  // storage (Anikoto §945 shape) before any
  // manifest request is readable.
  try {
    for (const store of [localStorage, sessionStorage]) {
      for (let i = 0; i < store.length; i++) {
        const text = store.getItem(store.key(i)) || '';
        const match = text.match(
          /https?:\\/\\/[^\\s"'<>\\\\]+\\.(?:m3u8|mp4)[^\\s"'<>\\\\]*/);
        if (match && match[0].indexOf('preroll') === -1) {
          return match[0];
        }
      }
    }
  } catch (e) {}
  const video = document.querySelector('video');
  const src = video && (video.currentSrc || video.src);
  return src && src.indexOf('http') === 0 &&
      (src.indexOf('.m3u8') !== -1 || src.indexOf('.mp4') !== -1 ||
        /hanime\\.tv\\/hls\\//.test(src))
    ? src : '';
};
// §990: hold the §902 silence pause off while
// probing (muted, volume 0) so the preroll that
// gates the handshake can finish; see
// hiddenWebSessionSilenceJs.
try { window.__fluffyProbeMuted = true; } catch (e) {}
// §1350: posting ends the probe — hand the page
// back to §902 silence (flag cleared, media
// paused) instead of leaving the hidden episode
// playing muted behind the stage/fallback.
const finish = (value) => {
  try {
    window.__fluffyProbeMuted = false;
    document.querySelectorAll('video').forEach((v) => {
      try { v.pause(); } catch (e) {}
    });
  } catch (e) {}
  post(value);
};
$hiddenProbeMutedPlayJs
let tapCount = 0;
const tapPoster = () => {
  // §948 (Okami 2026-12-24 04:11 CST, PC: «Hanime
  // sigue abriendo por fuera y no me deja
  // reproducir», full guest page, poster circle
  // dead): the probe only tapped the exact
  // aria-label "Play video" button. A poster whose
  // label/shape differs was never tapped, the
  // handshake never minted sources, and the §852
  // window showed the whole page. Tap any play-
  // labelled button, the poster image's button
  // ancestor, or a play-class surface.
  let btn = document.querySelector(
    'button[aria-label="Play video" i], ' +
    'button[aria-label*="play" i], ' +
    '[class*="big-play"], [class*="play-button"], ' +
    '[class*="playButton"]');
  if (!btn) {
    const img = document.querySelector(
      'img[alt="Video poster" i]');
    btn = img && (img.closest('button, [role="button"]') ||
      img.parentElement);
  }
  // §964: same dead poster in the hidden probe —
  // full-bleed poster surface with a play circle,
  // no button/img shape §948 knew. Tap the video
  // poster surface / poster-class div at its
  // center, where the circle paints.
  // §967: largest visible candidate, not the first
  // in document order (related thumbnails/hidden
  // poster divs won §964's querySelector), and the
  // tap lands on the topmost element at the center
  // — the play-circle overlay a hand would hit —
  // never sideways-missing it from the surface.
  if (!btn) {
    const cands = Array.prototype.slice.call(
      document.querySelectorAll(
        'video[poster], [class*="poster" i], video'))
      .filter((el) => {
        const cr = el.getBoundingClientRect();
        return cr.width > 200 && cr.height > 100 &&
          el.style.display !== 'none';
      });
    cands.sort((a, b) => {
      const ra = a.getBoundingClientRect();
      const rb = b.getBoundingClientRect();
      return rb.width * rb.height - ra.width * ra.height;
    });
    btn = cands[0] || null;
  }
  if (!btn) return;
  if (btn.tagName === 'VIDEO' && !btn.paused) return;
  const r = btn.getBoundingClientRect();
  if (!r.width || !r.height || btn.style.display === 'none') return;
  const opts = {bubbles: true, cancelable: true, pointerId: 1,
    pointerType: 'mouse', isPrimary: true,
    clientX: r.left + r.width / 2,
    clientY: r.top + r.height / 2};
  let target = btn;
  try {
    const hit = document.elementFromPoint(
      opts.clientX, opts.clientY);
    if (hit && hit !== document.body &&
        hit !== document.documentElement) target = hit;
  } catch (e) {}
  tapCount++;
  try { target.dispatchEvent(new PointerEvent('pointerdown', opts)); } catch (e) {}
  try { target.dispatchEvent(new MouseEvent('mousedown', opts)); } catch (e) {}
  try { target.dispatchEvent(new PointerEvent('pointerup', opts)); } catch (e) {}
  try { target.dispatchEvent(new MouseEvent('mouseup', opts)); } catch (e) {}
  target.click();
};
const skipPreroll = () => {
  const btns = document.querySelectorAll('button');
  for (const btn of btns) {
    if (/^\s*skip/i.test(btn.textContent || '')) { btn.click(); return; }
  }
};
// §932: Hanime's ADVERTISEMENT / CLOSE AD box sat
// over the player in the fallback window and, as
// a visible dialog, also aborted this probe as a
// fake session-modal below. Close it by its own
// control while polling, like a hand tap.
const closeAd = () => {
  const btns = document.querySelectorAll(
    'button, a, [role="button"]');
  for (const btn of btns) {
    const label = ((btn.textContent || '') + ' ' +
      (btn.getAttribute('aria-label') || '')).trim()
      .toLowerCase();
    if (/^(close ad|cerrar anuncio)\\b/.test(label)) {
      try { btn.click(); } catch (e) {}
    }
  }
};
let lastTap = 0;
// §948: 72 polls (~18 s), not 120 (~30 s): with
// fresh-window warm-up the 30 s poll outlived the
// 40 s leg timeout and died failed-timeout before
// posting its named outcome (Okami log 41.5 s).
// §981 (Okami 2026-12-24 16:17 CST PC, build
// §971-§979: «Hanime aun no deja reproducir»,
// log probe failed-timeout fallback 45.0 s,
// session ready): hard 24 s deadline inside the
// 40 s run-script budget, tap first (poll 0
// deep-scanned before any tap §967), cheap
// checks every poll, deep scan only ~6 s/~16 s,
// named outcome with -taps always posts.
const probeStart = Date.now();
for (let i = 0;
    i < 96 && Date.now() - probeStart < 24000; i++) {
  if (i === 0) {
    lastTap = Date.now();
    closeAd();
    tapPoster();
  }
  const stream = findStream(i === 24 || i === 64);
  if (stream) {
    finish('stream:' + stream);
    return;
  }
  // §921: only a *visible* dialog is the session
  // modal — a hidden role=dialog in the DOM aborted
  // the probe into the grey fallback window.
  const modal = Array.prototype.find.call(
    document.querySelectorAll(
      'dialog[open], [role="dialog"], [role="alertdialog"]'),
    (d) => {
      const r = d.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0 &&
        getComputedStyle(d).display !== 'none' &&
        getComputedStyle(d).visibility !== 'hidden')) {
        return false;
      }
      // §932: only a dialog that names the session
      // is the session modal — an ADVERTISEMENT /
      // CLOSE AD box is an ad to close, never a
      // reason to abort the probe into the window
      // where that same ad then fills the screen.
      const label = ((d.textContent || '') + ' ' +
        (d.getAttribute('aria-label') || '')).toLowerCase();
      if (/advertisement|close ad|cerrar anuncio/.test(label)) {
        return false;
      }
      return /session|sign in|log in|login|refresh|expired|sesión|sesion|cuenta/.test(label);
    });
  if (modal && i > 20) {
    finish('error:session-modal');
    return;
  }
  if (Date.now() - lastTap > 2600 && tapCount < 8) {
    lastTap = Date.now();
    closeAd();
    tapPoster();
    skipPreroll();
  }
  // §923: keep the muted player started against
  // the §902 silence interval until it names its
  // manifest (poster tap alone never did).
  startMuted();
  await new Promise((resolve) => setTimeout(resolve, 250));
}
// §948: name the dead state (poster still up /
// video state / guest sign-in surface) instead of
// bare none, so the exported log separates a
// poster never tapped from a handshake refused.
try {
  const el = document.querySelector('video');
  const poster = document.querySelector(
    'button[aria-label*="play" i], img[alt="Video poster" i], ' +
    'video[poster], [class*="poster" i]');
  const guest = /sign in|create account/i.test(
    document.body ? document.body.innerText.slice(0, 4000) : '');
  // §990: name the handshake leg itself — its
  // resource-timing status separates a refused
  // handshake (401) from a preroll that never
  // let it fire (hsnone) in the exported log.
  let hs = 'none';
  try {
    const hits = performance.getEntriesByType('resource')
      .filter((e) => e.name.indexOf('handshake') !== -1);
    if (hits.length) hs = String(hits[hits.length - 1].responseStatus || 'seen');
  } catch (e) {}
  finish('error:none-' + (poster ? 'poster' : 'noposter') +
    (el ? '-video' + el.readyState + (el.paused ? 'p' : 'playing')
        : '-novideo') + '-taps' + tapCount + '-hs' + hs +
    (guest ? '-guest' : ''));
} catch (e) { finish('error:none'); }
""";

/// §917: the stream a Hanime probe answer names —
/// https HLS/mp4 only, never a page/blob/data URL.
String? hanimeStreamFromProbe(String? answer) {
  final String text = (answer ?? '').trim();
  if (!text.startsWith('stream:')) return null;
  final String stream = text.substring('stream:'.length).trim();
  final Uri? uri = Uri.tryParse(stream);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  // §1003 HAR: extensionless /hls/<id>/<token>
  // manifest on hanime.tv itself.
  final bool hanimeHls =
      (uri.host == 'hanime.tv' || uri.host.endsWith('.hanime.tv')) &&
      uri.path.startsWith('/hls/');
  return stream.contains('.m3u8') || stream.contains('.mp4') || hanimeHls
      ? stream
      : null;
}

/// §918: script run inside the hidden web session
/// standing on a Hentai Haven episode/R34 page (or,
/// second leg, on its player iframe); dismisses the
/// ad modal («Anuncio» + Reanudar, Okami capture
/// 2026-12-22 02:07 CST), taps play surfaces, and
/// polls for the playlist/media the player itself
/// requested (performance resources, top frame and
/// same-origin iframes) or a direct http(s) video
/// src — never an ad host (havenclick §911). Posts
/// `stream:<url>`; after ~10 s with no stream it
/// posts `iframe:<src>` (§920: after ~5 s) for the largest non-ad
/// player iframe so Dart can stand the session on
/// it (cross-origin resources are invisible here);
/// else `error:none` after ~30 s. §902-silenced.
///
/// §922 (Okami 2026-12-22 10:16 CST, §918 desktop,
/// Idol Sister ep. 1 playing in the §852 window:
/// «Hentai haven aun no esta embeded»): the §918
/// probe depended on the hidden player actually
/// requesting its playlist, but §902 silence
/// neutralises play() and pauses every media
/// element on an interval — the havenclick preroll
/// never finishes and the main manifest is never
/// requested, so performance resources stayed empty
/// and every episode fell back outside (the same
/// shape §919 fixed for Anikoto by tapping play;
/// here the ad gate sits in front of play). The
/// site player's own deterministic route needs no
/// playback at all: episode page → iframe
/// `wp-content/plugins/player-logic/player.php?data=…`
/// → `<meta name="x-secure-token" content="sha512-…">`
/// → decode (strip `sha512-`, 3× rot13→base64,
/// JSON `{en, iv, …}`) → POST `player-logic/api.php`
/// `action=zarat_get_data_player_ajax&a={en}&b={iv}`
/// → `{status, data: {sources: [{src: …m3u8}]}}`
/// (player-logic route verified against the site's
/// player shape 2026-12-22; the VM itself is
/// Cloudflare-walled, guest curl 403 «Just a
/// moment», so this leg only proves on Okami's
/// desktop). The probe now runs that route first,
/// same-origin inside the hidden session (the
/// browser's clearance and cookies ride it, token
/// never leaves the page), posts `stream-api:<url>`
/// so the log names the leg, and only falls through
/// to the §918 performance probe when the token
/// route names nothing (R34's player may differ).
/// §924 (Okami 2026-12-22 11:08 CST, §922 desktop,
/// Tsugou no Yoi Sexfriend ep. 1 playing in the
/// §852 window: «Hentai Haven tampoco esta
/// embeded»): the §922 token route named nothing
/// on his desktop — it had only ever been verified
/// against a synthetic token (the VM is
/// Cloudflare-walled), it read the token from the
/// first player.php iframe only, tried one decode
/// order, and its failure detail was discarded, so
/// the log could not say which leg died. Its
/// performance fallback still ran under §902
/// silence without the §923 muted-playback start
/// Anikoto/Hanime got, and it named the largest
/// iframe back at ~5 s even when readable in
/// place. Now: token hunted in own meta, every
/// readable frame and fetched player HTML; both
/// decode orders at every depth; api.php answer
/// scanned recursively for a manifest; token route
/// retried while polling; muted playback restored
/// in the main page and every readable player
/// frame (volume 0, ad modal dismissed) so the
/// manifest is actually requested; DOM/state scan
/// like §923; only a cross-origin player iframe is
/// named for the second leg; and the no-stream
/// outcome carries the token-route detail
/// (none-no-player/no-token/decode/api-*) into
/// the log, so a still-outside desktop finally
/// names the failing leg — the episode HAR §897
/// asked for is only needed if that detail shows
/// the route shape itself changed.
const String hentaiHavenStreamProbeJs =
    """
$hiddenProbeMutedPlayJs
const rot13 = (text) => text.replace(/[a-zA-Z]/g, (c) => {
  const base = c <= 'Z' ? 65 : 97;
  return String.fromCharCode(base + (c.charCodeAt(0) - base + 13) % 26);
});
const b64decode = (text) => {
  let clean = text.replace(/-/g, '+').replace(/_/g, '/')
    .replace(/[^A-Za-z0-9+/=]/g, '');
  while (clean.length % 4) clean += '=';
  const binary = atob(clean);
  try {
    return decodeURIComponent(binary.split('').map((c) =>
      '%' + ('00' + c.charCodeAt(0).toString(16)).slice(-2)).join(''));
  } catch (e) { return binary; }
};
const tokenFromHtml = (html) => {
  const match = html.match(
    /name=["']x-secure-token["'][^>]*content=["']([^"']+)["']/i) ||
    html.match(
      /content=["']([^"']+)["'][^>]*name=["']x-secure-token["']/i) ||
    html.match(/sha512-[A-Za-z0-9+/=_-]+/);
  return match ? (match[1] || match[0]) : '';
};
// §924: §922 tried exactly one decode order
// (3x rot13->base64) verified only on a synthetic
// token; on Okami's desktop the route named
// nothing. Try both orders at every depth: the
// payload is whichever candidate parses as JSON
// carrying en+iv, whichever way the site wrapped it.
const payloadFromToken = (token) => {
  const seed = token.replace(/^sha512-/, '');
  let frontier = [seed];
  const seen = new Set(frontier);
  for (let depth = 0; depth < 8; depth++) {
    const next = [];
    for (const text of frontier) {
      try {
        const payload = JSON.parse(text);
        if (payload && payload.en && payload.iv) return payload;
      } catch (e) {}
      for (const step of [rot13, b64decode]) {
        try {
          const decoded = step(text);
          if (decoded && !seen.has(decoded)) {
            seen.add(decoded);
            next.push(decoded);
          }
        } catch (e) {}
      }
    }
    frontier = next;
    if (!frontier.length) break;
  }
  return null;
};
const adHosts = ['havenclick.com','stripchat.com','tsyndicate.com',
  'adtng.com','exoclick.com','juicyads.com','trafficjunky.net',
  'popads.net','propellerads.com','adsterra.com','clickadu.com',
  'hilltopads.net','doubleclick.net','googlesyndication.com'];
const isAd = (name) => adHosts.some((h) => name.indexOf(h) !== -1);
const streamInText = (text) => {
  if (!text) return '';
  const matches = String(text).match(
    /https?:\\/\\/[^\\s"'<>\\\\]+\\.(?:m3u8|mp4)[^\\s"'<>\\\\]*/g) || [];
  const clean = matches
    .map((name) => name.replace(/&amp;/g, '&'))
    .filter((name) => !isAd(name) &&
      name.indexOf('preroll') === -1);
  return clean.find((name) => name.indexOf('.m3u8') !== -1) ||
    clean[0] || '';
};
const streamInValue = (value, depth) => {
  if (!value || depth > 6) return '';
  if (typeof value === 'string') return streamInText(value);
  if (Array.isArray(value)) {
    for (const row of value) {
      const found = streamInValue(row, depth + 1);
      if (found) return found;
    }
    return '';
  }
  if (typeof value === 'object') {
    // Prefer the player's own source fields, then
    // any nested string naming a manifest.
    for (const key of ['src', 'file', 'url', 'source']) {
      const found = streamInValue(value[key], depth + 1);
      if (found) return found;
    }
    for (const key of Object.keys(value)) {
      const found = streamInValue(value[key], depth + 1);
      if (found) return found;
    }
  }
  return '';
};
// §924: one token-route attempt, naming its own
// failure detail for the log instead of §922's
// bare empty string (no-player / no-token /
// decode / api-status / api-empty).
const playerApiStream = async () => {
  const candidates = [];
  try {
    const own = document.querySelector(
      'meta[name="x-secure-token"]');
    if (own) {
      candidates.push({
        url: location.href,
        token: own.getAttribute('content') || '',
      });
    }
  } catch (e) {}
  const frames = Array.from(
    document.querySelectorAll('iframe[src]'))
    .filter((frame) => frame.src &&
      frame.src.indexOf('http') === 0 && !isAd(frame.src))
    .sort((a, b) =>
      (b.src.indexOf('player') !== -1 ? 1 : 0) -
      (a.src.indexOf('player') !== -1 ? 1 : 0));
  for (const frame of frames) {
    let token = '';
    try {
      const meta = frame.contentDocument &&
        frame.contentDocument.querySelector(
          'meta[name="x-secure-token"]');
      if (meta) token = meta.getAttribute('content') || '';
      if (!token && frame.contentDocument) {
        token = tokenFromHtml(
          frame.contentDocument.documentElement.innerHTML);
      }
    } catch (e) {}
    candidates.push({url: frame.src, token: token});
  }
  if (!candidates.length) {
    try {
      const token = tokenFromHtml(
        document.documentElement.innerHTML);
      if (token) {
        candidates.push({url: location.href, token: token});
      }
    } catch (e) {}
  }
  if (!candidates.length) return {stream: '', detail: 'no-player'};
  let detail = 'no-token';
  for (const candidate of candidates.slice(0, 4)) {
    let token = candidate.token;
    if (!token) {
      try {
        const answer = await fetch(candidate.url,
          {credentials: 'include'});
        if (answer.ok) {
          token = tokenFromHtml(await answer.text());
        }
      } catch (e) {}
    }
    if (!token) continue;
    const payload = payloadFromToken(token);
    if (!payload) { detail = 'decode'; continue; }
    try {
      const apiUrl = new URL('api.php', candidate.url).href;
      const body = new URLSearchParams({
        action: 'zarat_get_data_player_ajax',
        a: payload.en,
        b: payload.iv,
      });
      const answer = await fetch(apiUrl, {
        method: 'POST',
        credentials: 'include',
        headers: {
          'Content-Type':
            'application/x-www-form-urlencoded; charset=UTF-8',
          'X-Requested-With': 'XMLHttpRequest',
        },
        body: body.toString(),
      });
      if (!answer.ok) {
        detail = 'api-status-' + answer.status;
        continue;
      }
      const text = await answer.text();
      let stream = '';
      try {
        stream = streamInValue(JSON.parse(text), 0);
      } catch (e) {}
      if (!stream) stream = streamInText(text);
      if (stream) {
        return {
          stream: new URL(stream, location.href).href,
          detail: 'stream-api',
        };
      }
      detail = 'api-empty';
    } catch (e) {
      detail = 'api-failed';
    }
  }
  return {stream: '', detail: detail};
};
let apiDetail = 'no-player';
try {
  // The player iframe mounts with the page; give
  // the token route a few seconds before polling.
  for (let wait = 0; wait < 32; wait++) {
    const attempt = await playerApiStream();
    apiDetail = attempt.detail;
    if (attempt.stream) {
      post('stream-api:' + attempt.stream);
      return;
    }
    if (apiDetail !== 'no-player' && apiDetail !== 'no-token') break;
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
} catch (e) {}
const fromWindow = (win) => {
  try {
    const names = win.performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) =>
        (name.indexOf('.m3u8') !== -1 ||
          name.indexOf('.mp4') !== -1) && !isAd(name));
    if (names.length) {
      const master = names.find(
        (name) =>
          name.indexOf('.m3u8') !== -1 &&
          (name.indexOf('master') !== -1 ||
            name.indexOf('index') !== -1),
      );
      return master ||
        names.find((name) => name.indexOf('.m3u8') !== -1) ||
        names[0];
    }
  } catch (e) {}
  try {
    const video = win.document.querySelector('video');
    const src = video && (video.currentSrc || video.src);
    if (src && src.indexOf('http') === 0 && !isAd(src) &&
        (src.indexOf('.m3u8') !== -1 ||
          src.indexOf('.mp4') !== -1)) return src;
  } catch (e) {}
  // §924: page state/DOM scan (§923 Anikoto shape):
  // the manifest often sits in the player config
  // before any request names it.
  try {
    return streamInText(win.document.documentElement.innerHTML);
  } catch (e) {}
  return '';
};
const readableFrames = () => {
  const wins = [];
  for (const frame of document.querySelectorAll('iframe')) {
    try {
      if (frame.contentWindow && frame.contentDocument) {
        wins.push(frame.contentWindow);
      }
    } catch (e) {}
  }
  return wins;
};
const findStream = () => {
  const own = fromWindow(window);
  if (own) return own;
  for (const win of readableFrames()) {
    const inner = fromWindow(win);
    if (inner) return inner;
  }
  return '';
};
const playerIframe = () => {
  let best = '';
  let bestArea = 0;
  for (const frame of document.querySelectorAll('iframe[src]')) {
    const src = frame.src || '';
    if (src.indexOf('http') !== 0 || isAd(src)) continue;
    // §924: a readable frame is probed in place;
    // only a cross-origin player is named back for
    // the second leg (§922 named the largest frame
    // even when this probe could read it, abandoning
    // the main leg at ~5 s).
    try {
      if (frame.contentDocument) continue;
    } catch (e) {}
    const r = frame.getBoundingClientRect();
    const area = r.width * r.height;
    if (area > bestArea) { bestArea = area; best = src; }
  }
  return bestArea > 40000 ? best : '';
};
const tap = (el) => {
  if (!el) return;
  const opts = {bubbles: true, cancelable: true, pointerId: 1,
    pointerType: 'mouse', isPrimary: true};
  try { el.dispatchEvent(new PointerEvent('pointerdown', opts)); } catch (e) {}
  try { el.dispatchEvent(new MouseEvent('mousedown', opts)); } catch (e) {}
  try { el.dispatchEvent(new PointerEvent('pointerup', opts)); } catch (e) {}
  try { el.dispatchEvent(new MouseEvent('mouseup', opts)); } catch (e) {}
  try { el.click(); } catch (e) {}
};
const dismissAndPlayIn = (doc) => {
  for (const btn of doc.querySelectorAll('button, a')) {
    const label = (btn.textContent || '').trim();
    // §932 sister sweep: an ADVERTISEMENT box with
    // its own CLOSE AD control (Hanime shape) is
    // dismissed by that control here too, not only
    // Reanudar/Skip — an ad dialog never wins.
    if (/^(reanudar|resume|skip|saltar|omitir|close ad|cerrar anuncio)/i.test(label)) tap(btn);
  }
  const play = doc.querySelector(
    'button[aria-label="Play video" i], .vjs-big-play-button, ' +
    '.jw-icon-display, [class*="play-button"], [class*="playButton"]');
  tap(play);
};
// §924: muted playback inside the player frame
// too (§923 shape): §902 silence neutralised
// play() in every frame it reached and pauses on
// an interval, so the havenclick preroll never
// finished and the manifest was never requested.
// Restore native play per readable frame, keep
// volume 0, dismiss the ad modal and start.
const startMutedEverywhere = () => {
  startMuted();
  dismissAndPlayIn(document);
  for (const win of readableFrames()) {
    try {
      if (Object.prototype.hasOwnProperty.call(
          win.HTMLMediaElement.prototype, 'play')) {
        delete win.HTMLMediaElement.prototype.play;
      }
    } catch (e) {}
    try {
      win.document.querySelectorAll('video').forEach((v) => {
        try {
          v.muted = true;
          v.volume = 0;
          if (v.paused) {
            const p = v.play();
            if (p && p.catch) p.catch(() => {});
          }
        } catch (e) {}
      });
      dismissAndPlayIn(win.document);
    } catch (e) {}
  }
};
let lastTap = 0;
for (let i = 0; i < 120; i++) {
  const stream = findStream();
  if (stream) {
    post('stream:' + stream);
    return;
  }
  if (i === 20) {
    const frame = playerIframe();
    if (frame) {
      post('iframe:' + frame);
      return;
    }
  }
  // §924: the player may mount after the first
  // token-route wait; retry it while polling
  // instead of §922's single 8 s shot.
  if (i > 0 && i % 20 === 0) {
    try {
      const attempt = await playerApiStream();
      apiDetail = attempt.detail;
      if (attempt.stream) {
        post('stream-api:' + attempt.stream);
        return;
      }
    } catch (e) {}
  }
  if (Date.now() - lastTap > 1800) {
    lastTap = Date.now();
    startMutedEverywhere();
  }
  await new Promise((resolve) => setTimeout(resolve, 250));
}
post('error:none-' + apiDetail);
""";

/// §918: the stream a Hentai Haven probe answer
/// names — https HLS/mp4 only, never an ad host,
/// page, blob or data URL.
String? hentaiHavenStreamFromProbe(String? answer) {
  final String text = (answer ?? '').trim();
  // §922: `stream-api:` is the player-logic token
  // route; `stream:` the §918 performance probe.
  final String prefix = text.startsWith('stream-api:')
      ? 'stream-api:'
      : text.startsWith('stream:')
      ? 'stream:'
      : '';
  if (prefix.isEmpty) return null;
  final String stream = text.substring(prefix.length).trim();
  final Uri? uri = Uri.tryParse(stream);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  if (isEmbeddedAdHost(uri.host)) return null;
  return stream.contains('.m3u8') || stream.contains('.mp4') ? stream : null;
}

/// §918: the player iframe a Hentai Haven probe
/// names for the second leg — https, never an ad
/// host, never the episode page itself.
String? hentaiHavenIframeFromProbe(String? answer, String pageUrl) {
  final String text = (answer ?? '').trim();
  if (!text.startsWith('iframe:')) return null;
  final String frame = text.substring('iframe:'.length).trim();
  final Uri? uri = Uri.tryParse(frame);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  if (isEmbeddedAdHost(uri.host)) return null;
  return frame == pageUrl.trim() ? null : frame;
}

/// §900: the megaplay file id an Anikoto embed page
/// carries (#megaplay-player data-id); its player
/// boots from stream/getSources?id=<that id>.
String? anikotoEmbedDataIdFromHtml(String html) {
  final RegExpMatch? player = RegExp(
    r'id="megaplay-player"[^>]*>',
  ).firstMatch(html);
  if (player == null) return null;
  final String id =
      RegExp(r'data-id="(\d+)"').firstMatch(player.group(0)!)?.group(1) ?? '';
  return id.isEmpty ? null : id;
}

/// §900: megaplay getSources route for an embed file
/// id (the player JS rewrites getSources to
/// getSourcesNew; both answer the same shape,
/// verified live guest 2026-12-21).
/// §904 (Okami 2026-12-22 00:23 CST probando §901,
/// Anikoto Beastars ep. 1 Doblado: «No me deja
/// arrastrar la opcion de subtitulos para elegir el
/// idioma», con el chip de la app en «No subtitle
/// tracks» deshabilitado y el menú Captions del
/// player listando Dutch/English/Finnish/French…):
/// getSourcesNew sin el header X-Requested-With que
/// manda el propio player JS responde 403 guest
/// (verificado en vivo 2026-12-22: sin header 403,
/// con header 200 y tracks[] completos en sub y
/// dub), así que la sonda §900 recibía null, lo
/// parseaba a lista vacía y la cacheaba — el chip
/// quedaba deshabilitado para siempre y solo quedaba
/// el menú del player. Las rutas van en orden de
/// intento: primero la que usa el player, después
/// la plana getSources (200 guest sin header,
/// misma forma), y un fallo ya no se cachea como
/// «sin pistas» (ver _probeEpisodeChoices).
List<String> anikotoSourcesApiUrls(String embedUrl, String dataId) {
  final Uri? uri = Uri.tryParse(embedUrl.trim());
  final String host = (uri == null || uri.host.isEmpty)
      ? 'megaplay.buzz'
      : uri.host.toLowerCase();
  return [
    Uri.https(host, '/videojs/stream/getSourcesNew', {'id': dataId}).toString(),
    Uri.https(host, '/videojs/stream/getSources', {'id': dataId}).toString(),
  ];
}

String anikotoSourcesApiUrl(String embedUrl, String dataId) =>
    anikotoSourcesApiUrls(embedUrl, dataId).first;

/// §900: subtitle tracks of an Anikoto episode from
/// its megaplay getSources answer (tracks[]
/// {file, label, kind: captions, default}; the video
/// sources themselves stay encrypted, §898, but the
/// caption list is plain).
List<EpisodeSubtitleTrack> anikotoSubtitleTracksFromSources(Object? data) {
  if (data is! Map) return const [];
  final Object? tracks = data['tracks'];
  if (tracks is! List) return const [];
  return [
    for (final Object? row in tracks)
      if (row is Map &&
          '${row['kind'] ?? 'captions'}'.toLowerCase() != 'thumbnails' &&
          '${row['file'] ?? ''}'.trim().startsWith('http'))
        (
          label: () {
            final String label = '${row['label'] ?? ''}'.trim();
            return label.isEmpty ? 'Subtitles' : label;
          }(),
          url: '${row['file']}'.trim(),
          isDefault: row['default'] == true,
        ),
  ];
}

/// §900: apply a subtitle-language choice inside a
/// WebView player page (settlar embed on mobile,
/// megaplay embed, desktop player window): the
/// wanted track shows, every other hides; a null
/// [label] turns subtitles off. The player mounts its
/// tracks late, so the choice re-applies for a few
/// seconds and stops once the wanted state holds.
String subtitleTrackSelectionJs(String? label) {
  final String wanted = label == null
      ? 'null'
      : "'${label.replaceAll('\\', '\\\\').replaceAll("'", "\\'")}'";
  return '''
(function(){
  var wanted = $wanted;
  var tries = 0;
  var apply = function(){
    tries++;
    var done = false;
    document.querySelectorAll('video').forEach(function(v){
      var tracks = v.textTracks;
      if (!tracks || !tracks.length) return;
      for (var i = 0; i < tracks.length; i++) {
        var t = tracks[i];
        if (t.kind && t.kind !== 'subtitles' && t.kind !== 'captions') {
          continue;
        }
        var match = wanted !== null &&
          (t.label === wanted || t.language === wanted);
        t.mode = match ? 'showing' : 'disabled';
        if (match) done = true;
      }
      if (wanted === null) done = true;
    });
    if (!done && tries < 20) setTimeout(apply, 500);
  };
  apply();
})();
''';
}

/// §907 (Okami 2026-12-22 00:39 CST probando §901:
/// «Los subtitulos de anikoto estan
/// desincronizados»): verified live guest on the
/// captured episode (Beastars ep. 1) — sub and dub
/// serve the *same* caption file (identical eng-2.vtt,
/// last cue ends 1295.87 s, exactly the sub outro
/// start 1296), but the dub timeline is shorter
/// (outro 1280–1360 vs sub 1296–1385), so in Dubbed
/// the captions run late against the audio. Where
/// the dub cut sits is not in any answer the site
/// gives, so no honest constant offset can be
/// derived — the episode player gets a subtitle
/// sync adjustment instead, per episode and version:
/// negative brings subtitles earlier, positive
/// delays them (mpv sub-delay sign). Steps of
/// 0.5 s for fine sync and 5 s for a cut like this
/// one, clamped to ±60 s.
double subtitleOffsetAfter(double current, double delta) {
  final double next = ((current + delta) * 2).round() / 2;
  return next.clamp(-60, 60).toDouble();
}

/// §907: «-16.0 s» / «+0.5 s» / «0 s» for the sync
/// chip; the sign is the direction (earlier/later).
String subtitleOffsetLabel(double seconds) {
  if (seconds == 0) return '0 s';
  final String sign = seconds < 0 ? '-' : '+';
  return '$sign${seconds.abs().toStringAsFixed(1)} s';
}

/// §907: apply a subtitle sync offset inside a
/// WebView player page (megaplay embed, settlar
/// embed, desktop player window): every caption
/// cue shifts by the delta from the offset already
/// applied to its track, so repeated adjustments
/// never compound. A light watcher keeps applying
/// it to tracks that mount or reload late (language
/// switch in the player's own menu loads fresh,
/// unshifted cues).
String subtitleOffsetJs(double seconds) {
  return '''
(function(){
  window.__fluffySubtitleOffset = $seconds;
  var apply = function(){
    var wanted = window.__fluffySubtitleOffset || 0;
    document.querySelectorAll('video').forEach(function(v){
      var tracks = v.textTracks;
      if (!tracks) return;
      for (var i = 0; i < tracks.length; i++) {
        var t = tracks[i];
        if (t.kind && t.kind !== 'subtitles' &&
            t.kind !== 'captions') {
          continue;
        }
        var applied = t.__fluffyOffset || 0;
        var delta = wanted - applied;
        if (!delta || !t.cues || !t.cues.length) continue;
        for (var j = 0; j < t.cues.length; j++) {
          var cue = t.cues[j];
          cue.startTime = Math.max(0, cue.startTime + delta);
          cue.endTime = Math.max(cue.startTime, cue.endTime + delta);
        }
        t.__fluffyOffset = wanted;
      }
    });
  };
  apply();
  if (!window.__fluffySubtitleOffsetTimer) {
    window.__fluffySubtitleOffsetTimer =
      setInterval(apply, 1000);
  }
})();
''';
}

/// §895: Twitch live/VOD/clip identity from a
/// channel, videos, clips or player URL.
({String kind, String id})? twitchPlaybackParts(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'twitch.tv' && !host.endsWith('.twitch.tv')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'clips.twitch.tv') {
    final String slug = segments.isNotEmpty && segments.first == 'embed'
        ? (uri.queryParameters['clip'] ?? '')
        : (segments.isEmpty ? '' : segments.first);
    return slug.isEmpty ? null : (kind: 'clip', id: slug);
  }
  if (host == 'player.twitch.tv') {
    final String clip = uri.queryParameters['clip'] ?? '';
    if (clip.isNotEmpty) return (kind: 'clip', id: clip);
    final String channel = uri.queryParameters['channel'] ?? '';
    if (channel.isNotEmpty) return (kind: 'live', id: channel);
    final String video = uri.queryParameters['video'] ?? '';
    if (video.isNotEmpty) {
      return (kind: 'vod', id: video.replaceFirst(RegExp(r'^v'), ''));
    }
    return null;
  }
  if (segments.length >= 2 && segments.first == 'videos') {
    final String id = segments[1].replaceFirst(RegExp(r'^v'), '');
    return RegExp(r'^\d+$').hasMatch(id) ? (kind: 'vod', id: id) : null;
  }
  if (segments.length >= 3 && segments[1] == 'clip') {
    return (kind: 'clip', id: segments[2]);
  }
  if (segments.isEmpty ||
      const {
        'directory',
        'following',
        'settings',
        'login',
        'signup',
        'search',
        'videos',
        'clips',
      }.contains(segments.first)) {
    return null;
  }
  return (kind: 'live', id: segments.first);
}

/// §895: Twitch guest GraphQL body for a playback
/// access token (live/VOD) or a clip's mp4 qualities
/// — the same public web route the site player uses.
Map<String, Object?>? twitchGqlBody(String url) {
  final parts = twitchPlaybackParts(url);
  if (parts == null) return null;
  final String id = parts.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  if (id.isEmpty) return null;
  if (parts.kind == 'clip') {
    return {
      'query':
          '{ clip(slug: "$id") { videoQualities '
          '{ quality sourceURL } } }',
    };
  }
  // §898 (Okami 2026-12-21 21:18 CST: «Twitch tampoco
  // se reproduce en embeded pero al menos su
  // reproductor en escritorio si es estable»): the
  // GraphQL field was renamed — playbackAccessToken
  // no longer exists on Query (verified live guest
  // 2026-12-21), so every integrated resolution
  // failed and fell back to the §852 window. Live is
  // streamPlaybackAccessToken(channelName:), VOD is
  // videoPlaybackAccessToken(id:).
  final String field = parts.kind == 'vod'
      ? 'videoPlaybackAccessToken(id: "$id"'
      : 'streamPlaybackAccessToken(channelName: "$id"';
  return {
    'query':
        '{ $field, params: '
        '{platform: "web", playerBackend: "mediaplayer", '
        'playerType: "site"}) { value signature } }',
  };
}

/// §895: usher HLS (live/VOD, from the access token)
/// or clip mp4 (highest quality first) from a Twitch
/// GraphQL answer.
String? twitchStreamFromGql(String url, Object? data) {
  final parts = twitchPlaybackParts(url);
  if (parts == null || data is! Map) return null;
  final Object? inner = data['data'];
  if (inner is! Map) return null;
  if (parts.kind == 'clip') {
    final Object? clip = inner['clip'];
    if (clip is! Map) return null;
    final Object? qualities = clip['videoQualities'];
    if (qualities is! List || qualities.isEmpty) return null;
    final Object? first = qualities.first;
    if (first is! Map) return null;
    final String stream = '${first['sourceURL'] ?? ''}'.trim();
    return stream.startsWith('http') ? stream : null;
  }
  final Object? token =
      inner['streamPlaybackAccessToken'] ??
      inner['videoPlaybackAccessToken'] ??
      inner['playbackAccessToken'];
  if (token is! Map) return null;
  final String value = '${token['value'] ?? ''}'.trim();
  final String signature = '${token['signature'] ?? ''}'.trim();
  if (value.isEmpty || signature.isEmpty) return null;
  final String path = parts.kind == 'vod'
      ? 'vod/${parts.id}.m3u8'
      : 'api/channel/hls/${Uri.encodeComponent(parts.id)}.m3u8';
  return 'https://usher.ttvnw.net/$path'
      '?token=${Uri.encodeQueryComponent(value)}'
      '&sig=$signature&allow_source=true'
      '&allow_audio_only=true&fast_bread=true';
}

/// §895: Vimeo player-config route for a video URL.
String? vimeoConfigApiUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'vimeo.com' && !host.endsWith('.vimeo.com')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  String id = '';
  if (segments.isNotEmpty && RegExp(r'^\d+$').hasMatch(segments.first)) {
    id = segments.first;
  } else if (segments.length >= 2 &&
      segments.first == 'video' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    id = segments[1];
  }
  return id.isEmpty ? null : 'https://player.vimeo.com/video/$id/config';
}

/// §895: HLS (or progressive mp4) from a Vimeo
/// player-config answer.
String? vimeoStreamFromConfig(Object? data) {
  if (data is! Map) return null;
  final Object? request = data['request'];
  if (request is! Map) return null;
  final Object? files = request['files'];
  if (files is! Map) return null;
  final Object? hls = files['hls'];
  if (hls is Map) {
    final Object? cdns = hls['cdns'];
    if (cdns is Map) {
      for (final Object? cdn in cdns.values) {
        if (cdn is Map) {
          final String stream = '${cdn['url'] ?? ''}'.trim();
          if (stream.startsWith('http')) return stream;
        }
      }
    }
  }
  final Object? progressive = files['progressive'];
  if (progressive is List && progressive.isNotEmpty) {
    final Object? first = progressive.first;
    if (first is Map) {
      final String stream = '${first['url'] ?? ''}'.trim();
      if (stream.startsWith('http')) return stream;
    }
  }
  return null;
}

/// §895: Dailymotion metadata route for a video URL.
String? dailymotionMetadataApiUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  String id = '';
  if (host == 'dai.ly' && segments.isNotEmpty) {
    id = segments.first;
  } else if ((host == 'dailymotion.com' || host.endsWith('.dailymotion.com')) &&
      segments.length >= 2 &&
      segments.first == 'video') {
    id = segments[1];
  }
  if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(id)) return null;
  return 'https://www.dailymotion.com/player/metadata/video/$id';
}

/// §895: HLS from a Dailymotion metadata answer
/// (`qualities.auto[0].url`).
String? dailymotionStreamFromMetadata(Object? data) {
  if (data is! Map) return null;
  final Object? qualities = data['qualities'];
  if (qualities is! Map) return null;
  final Object? auto = qualities['auto'];
  if (auto is! List || auto.isEmpty) return null;
  final Object? first = auto.first;
  if (first is! Map) return null;
  final String stream = '${first['url'] ?? ''}'.trim();
  return stream.startsWith('http') ? stream : null;
}

/// §895: direct HLS/mp4 an episode page itself names
/// (Hanime/HentaiLa/Hentai Haven/Anikoto/AnimeOnsen
/// pages carry their player source in the HTML).
/// Player-shaped patterns only — a bare .mp4 anywhere
/// in the page is usually an ad/preview, so it is
/// accepted only inside <source>/<video> or a
/// file/src/source assignment. Ad hosts never win.
/// §1015: direct mp4 the HentaiDB page itself names
/// (video/source src or download anchor, HAR form),
/// resolved against the page; ad hosts never win.
String? hentaiDbStreamFromHtml(String html, String pageUrl) {
  final String? absolute = embeddedStreamFromHtml(html);
  if (absolute != null) return absolute;
  final String unescaped = html.replaceAll(r'\/', '/');
  for (final RegExp pattern in [
    RegExp(
      r'''<(?:source|video)[^>]+src=["']([^"']+\.mp4[^"']*)["']''',
      caseSensitive: false,
    ),
    RegExp(
      r'''<a[^>]+href=["']([^"']+\.mp4[^"']*)["']''',
      caseSensitive: false,
    ),
  ]) {
    for (final RegExpMatch match in pattern.allMatches(unescaped)) {
      final Uri? resolved = Uri.tryParse(pageUrl)?.resolve(match.group(1)!);
      if (resolved != null &&
          resolved.host.isNotEmpty &&
          !isEmbeddedAdHost(resolved.host.toLowerCase())) {
        return resolved.toString();
      }
    }
  }
  return null;
}

String? embeddedStreamFromHtml(String html) {
  final String unescaped = html.replaceAll(r'\/', '/');
  String? accept(String? candidate) {
    final String stream = (candidate ?? '').trim();
    if (!stream.startsWith('http')) return null;
    final String host = Uri.tryParse(stream)?.host.toLowerCase() ?? '';
    if (host.isEmpty || isEmbeddedAdHost(host)) return null;
    return stream;
  }

  // §897 (Okami 2026-12-21 21:07 CST, desktop
  // HentaiLa: «se ve en blanco con los botones de el
  // servidor a escoger, solo uno cargo pero carga en
  // una pantalla como de mobil»): the episode page
  // names no stream — its default player is an
  // iframe to cdn.dotanborito.net/play/<32-hex>,
  // whose own player JS builds the HLS as
  // cdn.dotanborito.net/m3u8/<same hash> (verified
  // live guest 2026-12-21: playlist and segments
  // answer 200 with no session and no Referer).
  // Resolving it plays HentaiLa integrated in the
  // app instead of the blank server-picker window.
  final RegExpMatch? dotan = RegExp(
    r'cdn\.dotanborito\.net/play/([a-f0-9]{32})',
    caseSensitive: false,
  ).firstMatch(unescaped);
  if (dotan != null) {
    return 'https://cdn.dotanborito.net/m3u8/${dotan.group(1)}';
  }

  for (final RegExp pattern in [
    RegExp(
      r'''["']?(?:file|source|hls|stream)["']?\s*[:=]\s*["'](https?://[^"']+\.m3u8[^"']*)["']''',
      caseSensitive: false,
    ),
    RegExp(
      r'''<(?:source|video)[^>]+src=["'](https?://[^"']+\.(?:m3u8|mp4)[^"']*)["']''',
      caseSensitive: false,
    ),
    RegExp(
      r'''["']?(?:file|source)["']?\s*[:=]\s*["'](https?://[^"']+\.mp4[^"']*)["']''',
      caseSensitive: false,
    ),
  ]) {
    for (final RegExpMatch match in pattern.allMatches(unescaped)) {
      final String? stream = accept(match.group(1));
      if (stream != null) return stream;
    }
  }
  return null;
}

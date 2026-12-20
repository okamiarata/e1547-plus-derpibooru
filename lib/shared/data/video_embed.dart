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

  // §791: the official Bilibili player page is an embed;
  // opening externally goes to the watch page.
  if (host == 'player.bilibili.com') {
    final String? bvid = uri.queryParameters['bvid'];
    if (bvid != null && bvid.isNotEmpty) {
      return 'https://www.bilibili.com/video/$bvid';
    }
    final String? aid = uri.queryParameters['aid'];
    if (aid != null && aid.isNotEmpty) {
      return 'https://www.bilibili.com/video/av$aid';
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
  if (hostIs('hentaihaven.xxx')) {
    return segments.length >= 2 &&
        const {'watch', 'episode', 'video'}.contains(segments[0]);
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
    'vidcache.net',
    'bilibili.com',
    'tiktok.com',
  };
  return playerHosts.any((known) => sameFamily(host, known));
}

String? episodePlayerIsolationJs(String url) {
  if (!isEpisodePageUrl(url)) return null;
  return r"""
(function(){
  if (window.__fluffyIsolate) return;
  window.__fluffyIsolate = true;
  var adHosts = ['stripchat.com','tsyndicate.com','adtng.com',
    'exoclick.com','juicyads.com','trafficjunky.net','popads.net',
    'propellerads.com','adsterra.com','clickadu.com',
    'hilltopads.net','doubleclick.net','googlesyndication.com'];
  function isAd(el){
    var src = (el.getAttribute && (el.getAttribute('src')||'')) || '';
    return adHosts.some(function(h){ return src.indexOf(h) >= 0; });
  }
  function killAds(){
    document.querySelectorAll('iframe, ins, a[target="_blank"]')
      .forEach(function(el){ if (isAd(el)) el.remove(); });
  }
  // Popups never open; the player keeps its own controls.
  window.open = function(){ return null; };
  function isolate(){
    killAds();
    var cands = Array.prototype.slice.call(
      document.querySelectorAll('video, iframe'));
    cands = cands.filter(function(el){
      if (isAd(el)) return false;
      var r = el.getBoundingClientRect();
      return r.width > 200 && r.height > 100;
    });
    if (!cands.length) return false;
    // A real <video> wins; then the largest player iframe.
    cands.sort(function(a,b){
      var av = a.tagName === 'VIDEO' ? 1 : 0;
      var bv = b.tagName === 'VIDEO' ? 1 : 0;
      if (av !== bv) return bv - av;
      var ra=a.getBoundingClientRect(), rb=b.getBoundingClientRect();
      return rb.width*rb.height - ra.width*ra.height;
    });
    var player = cands[0];
    var box = player;
    for (var i=0;i<4 && box.parentElement;i++){
      var p = box.parentElement;
      var r = p.getBoundingClientRect();
      if (r.width > window.innerWidth*1.05 ||
          r.height > window.innerHeight*1.4) break;
      box = p;
      if (box === document.body) break;
    }
    // §710: never move the box in the DOM — reparenting
    // an iframe reloads it and some players (HentaiLa /
    // yourupload) come back black. Hide everything that
    // is not an ancestor of the box, in place.
    var node = box;
    while (node && node !== document.body){
      var parent = node.parentElement;
      if (!parent) break;
      Array.prototype.forEach.call(parent.children, function(el){
        if (el !== node) el.style.display = 'none';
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
    // §784: nudge playback once isolated — a muted
    // autoplay attempt plus the player's own play
    // button, never an ad/popup click.
    if (window.__fluffyNudged) return true;
    window.__fluffyNudged = true;
    try {
      box.querySelectorAll('video').forEach(function(v){
        v.play().catch(function(){});
      });
      var btn = box.querySelector(
        'button[aria-label*="play" i], [class*="play-button"], [class*="playButton"]');
      if (btn) btn.click();
    } catch (e) {}
    return true;
  }
  var tries = 0;
  var timer = setInterval(function(){
    tries++;
    killAds();
    if ((isolate() && tries > 10) || tries > 120) clearInterval(timer);
  }, 500);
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
}

/// §685: the URL the embedded viewer actually loads for
/// an embed/episode page: channel/watch pages become
/// their official embed player, episode pages load as
/// themselves (their own player lives in the page; an
/// iframe wrapper can be refused by the site), anything
/// else passes through unchanged.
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
  if ((host == 'twitch.tv' || host.endsWith('.twitch.tv')) &&
      host != 'player.twitch.tv' &&
      segments.isNotEmpty &&
      !const {
        'directory',
        'videos',
        'settings',
        'login',
        'signup',
        'search',
      }.contains(segments.first)) {
    return 'https://player.twitch.tv/?channel='
        '${Uri.encodeComponent(segments.first)}'
        '&parent=net.e1547&muted=false';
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
      }.contains(segments.first)) {
    return 'https://player.kick.com/'
        '${Uri.encodeComponent(segments.first)}';
  }
  if (host.contains('picarto.tv') &&
      segments.isNotEmpty &&
      segments.first != 'streampopout' &&
      !const {
        'explore',
        'videopopout',
        'settings',
        'login',
      }.contains(segments.first)) {
    return 'https://picarto.tv/streampopout/'
        '${Uri.encodeComponent(segments.first)}/public';
  }
  // §791 (Okami 2026-12-20 09:46 CST: Bilibili videos
  // do not play): a watch page is HTML, never media for
  // mpv. Load the official player embed for BV/av ids,
  // keeping the part (?p=) the card opened.
  if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
    if (host == 'player.bilibili.com') return trimmed;
    final RegExpMatch? bv = RegExp(r'(BV[0-9A-Za-z]+)').firstMatch(trimmed);
    final RegExpMatch? av = RegExp(r'/video/av(\d+)').firstMatch(uri.path);
    if (bv != null || av != null) {
      final String page = uri.queryParameters['p'] ?? '1';
      final String id = bv != null
          ? 'bvid=${bv.group(1)}'
          : 'aid=${av!.group(1)}';
      return 'https://player.bilibili.com/player.html?$id'
          '&page=$page&high_quality=1&danmaku=0&autoplay=1';
    }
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
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'player.twitch.tv' || host == 'player.kick.com') return true;
  if (host == 'twitch.tv' || host.endsWith('.twitch.tv')) {
    return segments.isNotEmpty &&
        !const {
          'directory',
          'videos',
          'settings',
          'login',
          'signup',
          'search',
        }.contains(segments.first);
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
typedef EmbedPlayerControl = Future<void> Function({bool? play, bool? muted});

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

  static void clearForTest() {
    _byKey.clear();
    _notify();
  }
}

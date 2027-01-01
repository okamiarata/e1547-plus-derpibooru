import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// §1355 (Okami 2027-01-01 02:41 CST, Android build
/// §1344–§1351): a post preview arrived as a
/// `data:image/png;base64,…` placeholder and the image
/// cache handed it to the identity Dio, whose baseUrl
/// glued onto it (`https://furaffinity.netdata:…`,
/// Invalid port, uncaught). Inline data is not a
/// network URL: painters decode it from memory and
/// transports refuse it before touching options.uri.
bool mediaUrlIsInlineData(String? url) {
  final String value = (url ?? '').trim().toLowerCase();
  return value.startsWith('data:') || value.startsWith('blob:');
}

/// Decoded bytes of a base64 `data:image/…` URI, or
/// null for anything else (blob:, non-image, malformed).
Uint8List? mediaDataUriBytes(String? url) {
  final String value = (url ?? '').trim();
  final RegExpMatch? match = RegExp(
    r'^data:image/[^;,]+;base64,(.+)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(value);
  if (match == null) return null;
  try {
    return base64Decode(match.group(1)!.replaceAll(RegExp(r'\s'), ''));
  } on Object {
    return null;
  }
}

/// HTTP headers a media URL needs before its CDN will serve it.
///
/// Fandom's `static.wikia.nocookie.net`, Pixiv's
/// `i.pximg.net`, FurAffinity's `t.`/`d.`/`a.` CDN hosts and
/// Tailspace's `pics.tailspace.com` reject or throttle
/// hotlinks without a Referer. The article
/// URL is the best referer when the caller knows it; otherwise
/// the owning site's origin is enough for the CDN check. Other
/// hosts get no invented headers.
///
/// Session-gated media (YCH.Commishes thumbnails) also needs
/// the website session the list/detail page was read with:
/// the HTML arrives signed in, but a bare image request is
/// answered with the Explicit/Questionable placeholder.
/// Callers register that session per exact host; it is only
/// ever sent back to that host (or its www. variant), never
/// to a sibling subdomain, and never logged.

/// §916 (Okami 2026-12-22 02:02 CST, §914 desktop:
/// «Bilibili ya no reproduce en escritorio», black
/// integrated stage at 00:00/00:00): playurl hands
/// the durl mp4 on whichever mirror family the
/// viewer's IP maps to — bilivideo.com, bilivideo.cn
/// and upos-*.akamaized.net rotate as primary/backup
/// (verified live guest 2026-12-22 on BV1DhyAz9EYR:
/// primary and backup swapped families between
/// calls). §908 only shaped bilivideo.com/hdslb, so
/// a .cn primary went to mpv with the generic mobile
/// agent and no Referer — the exact shape the
/// bilivideo CDN answers 403 (desktop agent +
/// Referer: 206; every other shape: 403). The whole
/// mirror family carries the site-player shape now;
/// a non-upos akamaized host is some other service
/// and is never claimed.
bool isBilibiliMediaHost(String host) {
  final String name = host.trim().toLowerCase();
  return name == 'bilivideo.com' ||
      name.endsWith('.bilivideo.com') ||
      name == 'bilivideo.cn' ||
      name.endsWith('.bilivideo.cn') ||
      name == 'hdslb.com' ||
      name.endsWith('.hdslb.com') ||
      (name.startsWith('upos-') && name.endsWith('.akamaized.net'));
}

/// §922 (Okami 2026-12-22 10:16 CST, §918 desktop:
/// «Hentai haven aun no esta embeded», Idol Sister
/// ep. 1 playing in the §852 window): Haven's
/// sources do not ride hentaihaven.xxx at all —
/// player-logic/api.php answers m3u8 on
/// octopusmanifest.org/{uuid}/playlist.m3u8 (newer)
/// or master-lengs.org/api/v3/hh/{slug}/master.m3u8
/// (older signed), hotlinked only from
/// hentaihaven.xxx pages with Referer + Origin +
/// a Firefox agent (player shape verified
/// 2026-12-22). §918 only shaped hentaihaven.xxx,
/// so even a probe that named the stream handed
/// mpv a bare CDN URL; a refusal before the first
/// frame fell back to the §852 window (§896) —
/// indistinguishable in the capture from the probe
/// never naming a stream. The whole Haven media
/// family carries the site-player shape now.
bool isHentaiHavenMediaHost(String host) {
  final String name = host.trim().toLowerCase();
  return name == 'hentaihaven.xxx' ||
      name.endsWith('.hentaihaven.xxx') ||
      name == 'octopusmanifest.org' ||
      name.endsWith('.octopusmanifest.org') ||
      name == 'master-lengs.org' ||
      name.endsWith('.master-lengs.org');
}

final Map<String, Map<String, String>> _mediaSessionHeaders = {};

/// §289 Komga cover/page media needs the user's API key.
/// Registered per exact server base (scheme+host+port+path
/// prefix): the key is only ever sent back under that
/// base, never to another service on the same host, and
/// never logged.
final Map<String, Map<String, String>> _mediaApiKeyHeaders = {};

/// §530 E-Hentai and ExHentai serve gallery media from the
/// same ehgt.org/hath.network CDNs, so the media URL alone
/// cannot say which side of the archive hotlinked it. The
/// gallery adapter registers the exact gallery page as the
/// referer for each thumb/full-page URL it parses; an
/// ExHentai pool page then carries an exhentai.org Referer
/// instead of the E-Hentai fallback §528 used for both.
/// Referer only: the website session cookie is never
/// registered here and never travels to the CDN.
final Map<String, String> _mediaReferers = {};

void registerMediaReferer(String? url, String? referer) {
  if (url == null || referer == null) return;
  final Uri? media = Uri.tryParse(url.trim());
  final Uri? source = Uri.tryParse(referer.trim());
  if (media == null || source == null) return;
  final String mediaHost = media.host.toLowerCase();
  final String sourceHost = source.host.toLowerCase();
  final bool ehentaiMedia =
      mediaHost == 'ehgt.org' ||
      mediaHost.endsWith('.ehgt.org') ||
      mediaHost == 'hath.network' ||
      mediaHost.endsWith('.hath.network');
  if (!ehentaiMedia ||
      (sourceHost != 'e-hentai.org' && sourceHost != 'exhentai.org')) {
    return;
  }
  if (_mediaReferers.length > 2000 && !_mediaReferers.containsKey(url.trim())) {
    _mediaReferers.remove(_mediaReferers.keys.first);
  }
  _mediaReferers[url.trim()] = referer.trim();
  // §709: a sprite thumb registers with its #ehcrop
  // fragment, but the sheet is also requested bare
  // (pool cover, history, stored covers). Register the
  // bare sheet too, or those surfaces fell back to the
  // E-Hentai origin and an ExHentai sheet answered
  // broken with the wrong side's Referer.
  final String bare = mediaUrlWithoutSpriteCrop(url.trim());
  if (bare != url.trim()) _mediaReferers[bare] = referer.trim();
}

void registerMediaApiKeyHeaders(String base, {String? apiKey}) {
  final Uri? uri = Uri.tryParse(base.trim());
  if (uri == null || uri.host.isEmpty) return;
  String path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final String key = Uri(
    scheme: uri.scheme,
    host: uri.host.toLowerCase(),
    port: uri.hasPort ? uri.port : null,
    path: path,
  ).toString();
  if (apiKey == null || apiKey.isEmpty) {
    _mediaApiKeyHeaders.remove(key);
  } else {
    _mediaApiKeyHeaders[key] = {'X-API-Key': apiKey};
  }
}

Map<String, String>? _mediaApiKeyFor(Uri uri) {
  for (final MapEntry<String, Map<String, String>> entry
      in _mediaApiKeyHeaders.entries) {
    final Uri base = Uri.parse(entry.key);
    if (base.scheme != uri.scheme ||
        base.host != uri.host.toLowerCase() ||
        (base.hasPort ? base.port : null) != (uri.hasPort ? uri.port : null)) {
      continue;
    }
    if (base.path.isEmpty ||
        uri.path == base.path ||
        uri.path.startsWith('${base.path}/')) {
      return entry.value;
    }
  }
  return null;
}

void registerMediaSessionHeaders(
  String host, {
  String? cookie,
  String? userAgent,
}) {
  final String name = host.trim().toLowerCase();
  if (name.isEmpty) return;
  final Map<String, String> headers = {
    if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    if (userAgent != null && userAgent.isNotEmpty) 'User-Agent': userAgent,
  };
  if (headers.isEmpty) {
    _mediaSessionHeaders.remove(name);
  } else {
    _mediaSessionHeaders[name] = headers;
  }
}

/// §701: a WebDAV/Nextcloud file URL carries its Basic
/// credential as URL userinfo (`https://user:pass@host/…`,
/// built by the Streaming file listing). libmpv does not
/// turn userinfo into an Authorization header — the
/// Nextcloud mp4 Okami opened 2026-12-18 answered 401
/// and the detail/bar showed "Video did not play" — so
/// the credential travels as a real Basic header and
/// [resolveMediaUrl] strips the userinfo from the URL
/// the player/image layer actually requests. The header
/// is derived from the URL itself, so it only ever goes
/// back to that URL's own host, and it is never logged.
String? _basicAuthHeaderFor(Uri uri) {
  if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.userInfo.isEmpty) {
    return null;
  }
  final int colon = uri.userInfo.indexOf(':');
  if (colon < 0) return null;
  final String user = Uri.decodeComponent(uri.userInfo.substring(0, colon));
  final String secret = Uri.decodeComponent(uri.userInfo.substring(colon + 1));
  if (user.isEmpty || secret.isEmpty) return null;
  return 'Basic ${base64Encode(utf8.encode('$user:$secret'))}';
}

/// §701: [url] with its http(s) userinfo removed — the
/// credential rides in the Authorization header from
/// [mediaHttpHeaders] instead of the requested URL.
String mediaUrlWithoutUserInfo(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isEmpty) {
    return url;
  }
  return uri.replace(userInfo: '').toString();
}

Map<String, String>? mediaHttpHeaders(String url, {String? referer}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  String? fallback;
  if (host == 'static.wikia.nocookie.net' ||
      host.endsWith('.wikia.nocookie.net')) {
    fallback = 'https://www.fandom.com/';
  } else if (host == 'i.pximg.net' ||
      host.endsWith('.pximg.net') ||
      host == 'embed.pixiv.net') {
    // §344 Pixiv collection covers live on
    // embed.pixiv.net/next/collection/.../thumbnail and,
    // like pximg, answer bare app requests with a broken
    // image; the Pixiv Referer is the served contract.
    fallback = 'https://www.pixiv.net/';
  } else if (host == 't.furaffinity.net' ||
      host == 'd.furaffinity.net' ||
      host == 'a.furaffinity.net') {
    // Grid thumbs (`t.`), full files (`d.`) and avatars (`a.`)
    // are only ever hotlinked from furaffinity.net pages in a
    // browser; bare app requests with no Referer are the ones
    // the CDN answers with 403/429 under a grid burst, which
    // left black tiles until the post was opened (the detail
    // preview is a different `@600` URL that had not failed).
    fallback = 'https://www.furaffinity.net/';
  } else if (host == 'pics.tailspace.com') {
    // Comic pages/post media are only ever hotlinked from
    // tailspace.com pages (feed HAR 2026-12-10: Referer
    // https://tailspace.com/, no Cookie to this host).
    // Bare app requests for a whole 161-page pool/detail
    // came back as warning tiles (phone evidence
    // 2026-12-10, captures 1000115324/1000115325), while
    // the single feed-card image loaded. Referer only:
    // the website session cookie is never sent here.
    fallback = 'https://tailspace.com/';
  } else if (host == 'sofurry.com' ||
      host == 'www.sofurry.com' ||
      host == 'sofurryfiles.com' ||
      host.endsWith('.sofurryfiles.com')) {
    // §404 SoFurry music/video files live on sofurryfiles.com
    // and are only ever hotlinked from sofurry.com pages; a
    // bare player request (libmpv, no Referer) stalls in
    // loading forever on the phone (imported Pokemon song,
    // 2026-12-15) while the same file plays in the browser.
    fallback = 'https://sofurry.com/';
  } else if (host == 'ych.commishes.com' || host == 'www.ych.commishes.com') {
    fallback = 'https://ych.commishes.com/';
  } else if (isInkbunnyMediaHost(host)) {
    // §526 Inkbunny Home tiles black like e621: thumbnails
    // and private_files are only hotlinked from inkbunny.net
    // pages; bare grid-burst requests fail while the site
    // serves them. Referer + browser UA below (the sid for
    // private_files still rides in the query, resolveMediaUrl).
    // §704: media now serves from *.ib.metapix.net, which
    // answers bare requests 403 and the same URL 200 with
    // Referer + browser UA (verified live 2026-12-18);
    // only inkbunny.net was covered, so every Inkbunny
    // image broke (Okami 2026-12-18 21:21 CST).
    fallback = 'https://inkbunny.net/';
  } else if (RegExp(r'^static\d+\.(e621|e926)\.net$').hasMatch(host)) {
    // §1153 enmienda (Okami 2026-12-29 12:48 CST: «En el
    // e1547 original no falla», captura PC e926 Home con
    // portadas): upstream pide esta media pelada, sin
    // Referer ni agente navegador, y pinta. El §526 agregó
    // Referer + UA navegador sobre la pila TLS de la app
    // — la forma que Cloudflare puntúa como bot (§694) —
    // y desde ahí la familia cuelga en el fork. Se restaura
    // el camino upstream: sin headers inventados.
    fallback = null;
  } else if (host == 'ehgt.org' ||
      host.endsWith('.ehgt.org') ||
      host == 'hath.network' ||
      host.endsWith('.hath.network')) {
    // §528 E-Hentai pool page blank at random, fine on
    // reopen: gallery thumbs (ehgt.org) and full pages
    // (hath.network) are only hotlinked from e-hentai.org /
    // exhentai.org pages; bare app requests in a pool-reader
    // burst intermittently fail while the same URL serves
    // on reopen. Referer + browser UA below, like §526.
    // §530: the same blank page happened in ExHentai pools,
    // whose media must carry the exhentai.org gallery page
    // that served it (registered by the adapter), not the
    // E-Hentai origin. Unregistered media keeps the
    // E-Hentai fallback.
    fallback =
        _mediaReferers[url.trim()] ??
        _mediaReferers[mediaUrlWithoutSpriteCrop(url.trim())] ??
        'https://e-hentai.org/';
  } else if (host == 'img.itch.zone' || host.endsWith('.itch.zone')) {
    // §529 itch.io Home grey tiles under a 429: covers on
    // img.itch.zone are only hotlinked from itch.io pages;
    // bare grid-burst requests are the ones rate-limited.
    // Referer + browser UA below, like §526/§528.
    fallback = 'https://itch.io/';
  } else if (host == 'downloads.fanbox.cc' || host.endsWith('.fanbox.cc')) {
    // §539 FANBOX post images (downloads.fanbox.cc) are
    // only hotlinked from fanbox.cc pages; bare export
    // downloads failed and images vanished from the PDF.
    fallback = 'https://www.fanbox.cc/';
  } else if (host == 'cdn.hentaila.com' || host.endsWith('.hentaila.com')) {
    // §710 HentaiLa covers (cdn.hentaila.com/covers/
    // <id>.jpg, HAR 200 with Referer hentaila.com/) came
    // back blank bare in the app grid (Okami 2026-12-18
    // 23:57 CST: sin portadas). Referer + browser UA.
    fallback = 'https://hentaila.com/';
  } else if (host == 'ngfiles.com' ||
      host.endsWith('.ngfiles.com') ||
      host == 'ungrounded.net' ||
      host.endsWith('.ungrounded.net')) {
    // §816 (Okami 2026-12-20 14:33 CST): every Newgrounds
    // Home thumb was a warning tile. art/picon/img.ngfiles
    // media is only hotlinked from newgrounds.com pages;
    // bare grid-burst app requests fail like §526/§710.
    // Referer + browser UA below.
    fallback = 'https://www.newgrounds.com/';
  } else if (host == 'img.toonkotsu.com' || host.endsWith('.toonkotsu.com')) {
    // §823: ToonKotsu covers/pages on img.toonkotsu.com
    // came back empty in the Home grid; they are only
    // hotlinked from toonkotsu.com pages. Referer only,
    // no browser UA (a browser agent over the app TLS
    // stack trips its Cloudflare, §694).
    fallback = 'https://toonkotsu.com/';
  } else if (isBilibiliMediaHost(host)) {
    // §895/§916: Bilibili's direct mp4 (playurl durl,
    // any mirror family) and covers are hotlinked
    // from bilibili.com pages; the integrated desktop
    // player sends that Referer, like the site
    // player does.
    fallback = 'https://www.bilibili.com/';
  } else if (host == 'embed.settlar.io') {
    // §895: AniPM settlar embed documents are served
    // to the embed page itself.
    fallback = 'https://embed.settlar.io/';
  } else if (host == 'hanime-cdn.com' ||
      host.endsWith('.hanime-cdn.com') ||
      host == 'hanime.tv' ||
      host.endsWith('.hanime.tv') ||
      // §1003 HAR hanime-play: AES key host and
      // segment host family of the /hls/ manifest.
      host == 'ct.htv-services.com' ||
      host.endsWith('.htv-services.com') ||
      host.endsWith('.htv-shadowkeeper.com')) {
    // §917: Hanime media (poster/storyboard and the
    // HLS the integrated stage resolves through the
    // player's own handshake) is only hotlinked from
    // hanime.tv pages; the native player sends that
    // Referer + desktop agent, like the site player.
    fallback = 'https://hanime.tv/';
  } else if (host == 'megaplay.buzz' || host.endsWith('.megaplay.buzz')) {
    // §919: Anikoto's integrated HLS is minted by the
    // megaplay player (§915 probe); media on its own
    // host family is only hotlinked from megaplay
    // pages, so the native player sends that Referer
    // + desktop agent below, like the site player.
    // An off-domain CDN host gets no invented
    // headers; a refusal before the first frame
    // falls back to the §852 window (§896).
    fallback = 'https://megaplay.buzz/';
  } else if (isHentaiHavenMediaHost(host)) {
    // §918/§922: Haven media (covers on the site
    // host, HLS on octopusmanifest/master-lengs) is
    // only hotlinked from hentaihaven.xxx pages; the
    // native player sends that Referer + Origin +
    // Firefox agent below, like the site player.
    fallback = 'https://hentaihaven.xxx/';
  } else if (host == 'vercomicsporno.com' ||
      host.endsWith('.vercomicsporno.com') ||
      host == 'vermangasporno.com' ||
      host.endsWith('.vermangasporno.com')) {
    // §1036 (Okami 2026-12-25 20:23 CST): VerComicsPorno
    // Home titles loaded, every cover stayed a hexagon.
    // §1007 reads the listing HTML with a browser agent
    // over dart:io because the app agent got Cloudflare
    // 403; the pp-card covers on the same host family
    // were then requested bare (default image agent, no
    // Referer) and walled the same way. Referer + browser
    // UA below, like §710; each sister keeps its own
    // origin, session cookie never rides to media.
    fallback = host.endsWith('vermangasporno.com')
        ? 'https://vermangasporno.com/'
        : 'https://vercomicsporno.com/';
  } else if (host == 'hentaidb.xyz' || host.endsWith('.hentaidb.xyz')) {
    // §1106 (Okami 2026-12-27 02:29 CST): HentaiDB
    // Manga Home titles/artists loaded, every cover
    // stayed a hexagon/warning tile. §1044 reads the
    // listing with a browser agent + own Referer
    // because Cloudflare walls the app agent on this
    // host; the covers/pages/posters on the same host
    // (/cm/<key>/…, /i/320/cm/…) were then requested
    // bare and walled the same way — the VerComicsPorno
    // §1036 failure. Referer + browser UA below, both
    // faces; guest only, no cookie ever rides here.
    fallback = 'https://hentaidb.xyz/';
  } else if (host == 'nyiff.net' || host.endsWith('.nyiff.net')) {
    // §1211 (Okami 2026-12-30 13:28 CST): Nyiff Manga
    // Home titles/authors loaded, every cover a warning
    // tile. §1188 reads the guest listing HTML with a
    // browser agent over dart:io; the covers/pages on
    // the same host (/content/<id>/t/<n>.webp thumbs,
    // /content/<id>/<n>.webp pages) were then requested
    // bare and walled the same way — the HentaiDB §1106
    // / VerComicsPorno §1036 failure. Referer only
    // since §1238 (Okami 2026-12-30 16:27 CST, grid
    // warnings otra vez con §1211 en la build): the
    // browser UA §1211 added over the app TLS stack
    // is the bot shape Cloudflare scores (§694/§1153
    // e926, §1233 Kurosearch); ToonKotsu §823 keeps
    // Referer-only for the same wall. Guest-only, no
    // cookie ever rides here.
    fallback = 'https://nyiff.net/';
  } else if (host == 'lionwebsite.xyz' || host.endsWith('.lionwebsite.xyz')) {
    // §1280: LionWebsite covers/pages live on
    // images.lionwebsite.xyz, hotlinked from
    // h.lionwebsite.xyz pages (HAR). Referer only,
    // guest-only, no cookie ever rides here.
    fallback = 'https://h.lionwebsite.xyz/';
  } else if (host == 'yiff-party.com' || host.endsWith('.yiff-party.com')) {
    // §1280: Yiff Party media lives on
    // cdn.yiff-party.com, hotlinked from
    // yiff-party.com pages (HAR). Referer only,
    // guest-only, no cookie ever rides here.
    fallback = 'https://yiff-party.com/';
  } else if (host == 'rule34.xxx' || host.endsWith('.rule34.xxx')) {
    // §1148 (Okami 2026-12-28 12:32 CST): Kurosearch PC
    // Home posts/authors loaded, every cover a warning
    // triangle. Preview/sample/file media on the
    // rule34.xxx CDN family (wimg/us/…) is only ever
    // hotlinked from kurosearch.com pages; bare grid
    // requests are walled like §526/§1106. Referer
    // only since §1233 (Okami 2026-12-30 16:13 CST,
    // sesión confirmada, grid warnings otra vez): the
    // browser UA §1148 added over the app TLS stack is
    // the bot shape Cloudflare scores (§694/§1153
    // e926); ToonKotsu §823 keeps Referer-only for the
    // same wall. The API pair never rides here.
    fallback = 'https://kurosearch.com/';
  } else if (host == 'picarto.tv' || host.endsWith('.picarto.tv')) {
    // §1248 (Okami 2026-12-30 16:51 CST PC Streaming
    // Picarto live «Stream could not play»): live HLS
    // on edge*.picarto.tv (and recording-*.picarto.tv
    // VOD playlists) is only ever hotlinked from
    // picarto.tv pages; the direct playlist player
    // sent it bare with a generic mobile agent.
    // Referer + platform agent below (never the
    // generic mobile agent VideoPlayer adds on PC),
    // and the saved session cookie/token
    // never rides to the edge (Picarto session is
    // the reference, untouched).
    fallback = 'https://picarto.tv/';
  } else if (host == 'preview.redd.it' ||
      host == 'i.redd.it' ||
      host == 'external-preview.redd.it' ||
      host.endsWith('.redditmedia.com')) {
    // Reddit media CDNs stall or 403 bare app requests in a
    // grid burst (black tiles waiting forever on device).
    fallback = 'https://www.reddit.com/';
  }
  final Map<String, String>? session =
      _mediaSessionHeaders[host] ??
      _mediaSessionHeaders[host.replaceFirst(RegExp(r'^www\.'), '')];
  final Map<String, String>? apiKey = _mediaApiKeyFor(uri);
  final String? basicAuth = _basicAuthHeaderFor(uri);
  if (fallback == null &&
      host != 'media.settlar.io' &&
      session == null &&
      apiKey == null &&
      basicAuth == null) {
    return null;
  }
  final String? value = referer != null && referer.trim().isNotEmpty
      ? referer.trim()
      : fallback;
  return {
    if (value != null) 'Referer': value,
    // §906 (Okami 2026-12-22 00:35 CST, §901 desktop:
    // «Se sigue reproduciendo por fuera y no embeded»):
    // settlar media is fetched by the embed page as a
    // CORS request carrying its Origin and NO Referer
    // (HAR anipm-open-episode, media legs); the native
    // player sends that exact shape — Origin, desktop
    // agent, no-cache — instead of the invented
    // Referer + mobile agent §895/§896 sent.
    // §908 (Okami 2026-12-22 00:41 CST, §901 desktop:
    // «Bilibili ya no reproduce en escritorio», black
    // stage with play button): the bilivideo CDN
    // answers the durl mp4 403 to the generic mobile
    // agent VideoPlayer.load adds and 206 to a desktop
    // agent (verified live guest 2026-12-22 on
    // BV1GzhF6vE4F: bare 403, Referer+mobile 403,
    // Referer+desktop 206) — the site player is a
    // desktop browser, so its media legs carry that
    // agent. Same host-specific-agent-wins rule §906.
    if (isBilibiliMediaHost(host) ||
        host == 'hanime-cdn.com' ||
        host.endsWith('.hanime-cdn.com') ||
        host == 'hanime.tv' ||
        host.endsWith('.hanime.tv') ||
        host.endsWith('.htv-services.com') ||
        host.endsWith('.htv-shadowkeeper.com') ||
        host == 'megaplay.buzz' ||
        host.endsWith('.megaplay.buzz'))
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
    if (isHentaiHavenMediaHost(host)) ...{
      'Origin': 'https://hentaihaven.xxx',
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64; rv:131.0) '
          'Gecko/20100101 Firefox/131.0',
    },
    if (host == 'media.settlar.io') ...{
      'Origin': 'https://embed.settlar.io',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache',
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
    },
    ...?session,
    ...?apiKey,
    if (basicAuth != null) 'Authorization': basicAuth,
    if (fallback == 'https://www.reddit.com/' ||
        fallback == 'https://inkbunny.net/' ||
        fallback == 'https://itch.io/' ||
        fallback == 'https://hentaila.com/' ||
        fallback == 'https://www.newgrounds.com/' ||
        fallback == 'https://vercomicsporno.com/' ||
        fallback == 'https://vermangasporno.com/' ||
        fallback == 'https://hentaidb.xyz/' ||
        fallback == 'https://www.fanbox.cc/' ||
        (fallback?.startsWith('https://e-hentai.org/') ?? false) ||
        fallback == 'https://picarto.tv/' ||
        (fallback?.startsWith('https://exhentai.org/') ?? false))
      'User-Agent': browserUserAgentForPlatform,
  };
}

/// The Referer value for [url], or null when none is required.
String? mediaRefererForUrl(String url, {String? referer}) =>
    mediaHttpHeaders(url, referer: referer)?['Referer'];

/// §256 Inkbunny `private_files` media needs the API
/// session id as `?sid=` at load time. The sid lives only
/// in memory here: posts/cache/share/download keep the
/// bare URL, and the image cache key stays the bare URL.
///
/// §503 (Okami, 2026-12-15: Inkbunny images fail): several
/// sessions can exist at once (search, pools, account check,
/// a guest link fetch). A guest sid registered last used to
/// replace the signed-in sid, and an expired sid was retried
/// forever — private images then failed while the API calls
/// themselves worked. Signed-in sids now win over guest
/// ones, and the image layer can ask for one fresh login
/// (see [refreshInkbunnyMediaSid]) instead of retrying a
/// dead sid.
String? _inkbunnyMediaSid;
bool _inkbunnyMediaSidSignedIn = false;
Future<String?> Function()? _inkbunnyMediaSidRefresher;
bool _inkbunnyRefresherSignedIn = false;
Future<bool>? _inkbunnyRefreshInFlight;
int _inkbunnyMediaSidGeneration = 0;

void registerInkbunnyMediaSid(
  String? sid, {
  bool signedIn = false,
  Future<String?> Function()? refresher,
}) {
  if ((sid == null || sid.isEmpty) && refresher == null) {
    if (_inkbunnyMediaSid != null) _inkbunnyMediaSidGeneration++;
    _inkbunnyMediaSid = null;
    _inkbunnyMediaSidSignedIn = false;
    _inkbunnyMediaSidRefresher = null;
    _inkbunnyRefresherSignedIn = false;
  } else if (sid != null &&
      sid.isNotEmpty &&
      (signedIn || !_inkbunnyMediaSidSignedIn)) {
    // §526: registering only a refresher (sid null) must not
    // wipe a live signed-in sid — Home tiles then loaded
    // private_files with no sid and stayed black.
    if (_inkbunnyMediaSid != sid) _inkbunnyMediaSidGeneration++;
    _inkbunnyMediaSid = sid;
    _inkbunnyMediaSidSignedIn = signedIn;
  }
  if (refresher != null && (signedIn || !_inkbunnyRefresherSignedIn)) {
    _inkbunnyMediaSidRefresher = refresher;
    _inkbunnyRefresherSignedIn = signedIn;
  }
}

/// §704: Inkbunny media hosts — the site itself plus the
/// metapix CDN shards (`nl1.ib.metapix.net` today).
bool isInkbunnyMediaHost(String host) {
  final String name = host.trim().toLowerCase();
  return name == 'inkbunny.net' ||
      name == 'www.inkbunny.net' ||
      name == 'metapix.net' ||
      name.endsWith('.metapix.net');
}

/// Whether [url] is Inkbunny media that needs a sid.
/// §672: Search All tiles stayed hexagon (Okami
/// 2026-12-17) — custom thumbnails under /thumbnails/
/// (and /files/ screens) are session-gated like
/// /private_files/, but only private_files got the sid,
/// the sid-generation cache key and the force-refresh
/// retry, so thumb tiles hung/failed forever while titles
/// loaded. Every Inkbunny media path rides the same sid
/// machinery; adding sid to a public file is harmless.
bool isInkbunnyPrivateMediaUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  return isInkbunnyMediaHost(host) &&
      (uri.path.contains('/private_files/') ||
          uri.path.contains('/thumbnails/') ||
          uri.path.contains('/files/'));
}

/// Whether [url] needs a sid and none is registered yet
/// (e.g. a bookmark restored after an app restart, before
/// any Inkbunny API call logged in).
bool inkbunnyMediaSidMissing(String url) =>
    isInkbunnyPrivateMediaUrl(url) &&
    (_inkbunnyMediaSid == null || _inkbunnyMediaSid!.isEmpty);

/// One fresh Inkbunny login for media, deduplicated across
/// every tile that asks at once. [force] re-logs in even
/// when a sid is registered (it may be the expired one the
/// image just failed with). Returns whether a sid is now
/// registered. Never throws: a failed login just leaves the
/// image layer to its normal retry/fallback.
Future<bool> refreshInkbunnyMediaSid({bool force = false}) {
  if (!force && _inkbunnyMediaSid != null) {
    return Future<bool>.value(true);
  }
  final Future<String?> Function()? refresher = _inkbunnyMediaSidRefresher;
  if (refresher == null) return Future<bool>.value(false);
  return _inkbunnyRefreshInFlight ??= () async {
    try {
      final String? sid = await refresher();
      if (sid != null && sid.isNotEmpty) {
        registerInkbunnyMediaSid(sid, signedIn: _inkbunnyRefresherSignedIn);
      }
    } on Object {
      // Keep whatever sid exists; the caller retries/falls back.
    }
    return _inkbunnyMediaSid != null && _inkbunnyMediaSid!.isNotEmpty;
  }().whenComplete(() => _inkbunnyRefreshInFlight = null);
}

/// §659 cache key for media: Inkbunny private_files gets
/// the in-memory sid generation (never the sid itself).
/// A tile that first loaded without/with a dead sid cached
/// its failure under the bare URL; after a fresh login the
/// same bare key replayed that failure forever (hexagon
/// tiles on desktop guest). A new generation is a new
/// cache entry, and nothing secret is persisted.
String mediaCacheKeyForUrl(String url) {
  // §701: a WebDAV credential in the URL userinfo is not
  // part of the media identity and never persists in a
  // cache key.
  url = mediaUrlWithoutUserInfo(url);
  if (!isInkbunnyPrivateMediaUrl(url)) return url;
  // §680: a sid baked into a cached post URL is not part
  // of the image identity; the generation is.
  final Uri? uri = Uri.tryParse(url.trim());
  String bare = url;
  if (uri != null && uri.queryParameters.containsKey('sid')) {
    final Map<String, String> query = {...uri.queryParameters}..remove('sid');
    // Uri.replace(queryParameters: null) keeps the old
    // query in Dart, so rebuild the URI sid-free.
    bare = Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: query.isEmpty ? null : query,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    ).toString();
  }
  return '$bare#inkbunny-sid-gen$_inkbunnyMediaSidGeneration';
}

/// Adds the in-memory Inkbunny sid to a `private_files`
/// URL on inkbunny.net only; every other URL is unchanged
/// and an existing sid is never duplicated.
String resolveMediaUrl(String url) {
  // §1248: a Picarto live HLS resolved/bookmarked by
  // an older build carries golive%2B<channel>; the
  // site player requests the
  // literal golive+<channel>. Normalize only that
  // live segment — a recording file name legitimately
  // carries govod%2bgolive+… and stays byte-exact.
  final Uri? picartoUri = Uri.tryParse(url.trim());
  if (picartoUri != null &&
      (picartoUri.host.toLowerCase() == 'picarto.tv' ||
          picartoUri.host.toLowerCase().endsWith('.picarto.tv')) &&
      (picartoUri.path.contains('/stream/hls/golive%2B') ||
          picartoUri.path.contains('/stream/hls/golive%2b'))) {
    url = url
        .replaceFirst('/stream/hls/golive%2B', '/stream/hls/golive+')
        .replaceFirst('/stream/hls/golive%2b', '/stream/hls/golive+');
  }
  // §701: http(s) userinfo (WebDAV/Nextcloud Basic auth)
  // leaves the requested URL; mediaHttpHeaders(original)
  // carries it as an Authorization header instead.
  url = mediaUrlWithoutUserInfo(url);
  final String? sid = _inkbunnyMediaSid;
  if (sid == null) return url;
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return url;
  final String host = uri.host.toLowerCase();
  if (!isInkbunnyMediaHost(host)) return url;
  if (!isInkbunnyPrivateMediaUrl(url)) return url;
  // §680: replace a baked-in (possibly expired) sid with
  // the current in-memory one; never keep the old.
  return uri
      .replace(queryParameters: {...uri.queryParameters, 'sid': sid})
      .toString();
}

/// §554 E-Hentai sprite thumb: the gallery serves one
/// thumbnail sheet per HTML page and each page is a CSS
/// background crop of it. The adapter carries the crop
/// rect in the URL fragment (`#ehcrop=x-y-w-h`); the
/// network URL and cache key are the bare sheet (one
/// download shared by every page), and the image layer
/// paints only this rect.
({int x, int y, int w, int h})? mediaSpriteCrop(String? url) {
  if (url == null) return null;
  final RegExpMatch? match = RegExp(
    r'#ehcrop=(\d+)-(\d+)-(\d+)-(\d+)$',
  ).firstMatch(url.trim());
  if (match == null) return null;
  return (
    x: int.parse(match.group(1)!),
    y: int.parse(match.group(2)!),
    w: int.parse(match.group(3)!),
    h: int.parse(match.group(4)!),
  );
}

/// [url] without the §554 sprite-crop fragment: the real
/// network/cache identity of the shared sheet.
String mediaUrlWithoutSpriteCrop(String url) => mediaSpriteCrop(url) == null
    ? url
    : url.substring(0, url.lastIndexOf('#ehcrop='));

/// §658: a browser UA that matches the running platform.
/// The Flatpak grid sent an Android Mobile UA from Linux
/// desktop; CDNs that score UA/Referer consistency can
/// throttle that mismatch while the same URL serves in a
/// desktop browser.
String get browserUserAgentForPlatform => switch (Platform.operatingSystem) {
  'android' =>
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
  'ios' =>
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) '
        'Version/17.0 Mobile/15E148 Safari/604.1',
  'windows' =>
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0 Safari/537.36',
  'macos' =>
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0 Safari/537.36',
  _ =>
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0 Safari/537.36',
};

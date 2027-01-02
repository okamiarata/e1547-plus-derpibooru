const Set<String> faviconHosts = {
  'e621.net',
  'linktr.ee',
  'carrd.co',
  'artfight.net',
  'artstation.com',
  'archiveofourown.org',
  'aryion.com',
  'derpibooru.org',
  'deviantart.com',
  'furaffinity.net',
  'furrynetwork.com',
  'furrystation.com',
  'hentai-foundry.com',
  'hiccears.com',
  'imgbb.com',
  'imgur.com',
  'inkbunny.net',
  'itaku.ee',
  'pillowfort.social',
  'pixiv.net',
  'pornhub.com',
  'redgifs.com',
  'skeb.jp',
  'sofurry.com',
  'toyhou.se',
  'tumblr.com',
  'tumbex.com',
  'newgrounds.com',
  'pawpalz.us',
  'mangadex.org',
  'toonkotsu.com',
  'vercomicsporno.com',
  'vermangasporno.com',
  'nhentai.net',
  'nyiff.net',
  'lionwebsite.xyz',
  'yiff-party.com',
  'comix.ws',
  'comix.li',
  'comix.st',
  'comix.to',
  'hentaidb.xyz',
  'tmohentai.app',
  'myhentaigallery.com',
  'mymangagallery.com',
  'readcomicsonline.ru',
  'batcave.biz',
  'manga.bilibili.com',
  'hanime.tv',
  'yiff.life',
  'weasyl.com',
  'webtoons.com',
  'aethy.com',
  'bsky.app',
  'bilibili.com',
  'blogspot.com',
  'cohost.org',
  'facebook.com',
  'instagram.com',
  'mastodon.social',
  'nijie.info',
  'pawoo.net',
  'plurk.com',
  'privatter.net',
  'reddit.com',
  'tiktok.com',
  'twitter.com',
  'vk.com',
  'weibo.com',
  'youtube.com',
  'picarto.tv',
  'piczel.tv',
  'twitch.tv',
  'artconomy.com',
  'boosty.to',
  'buymeacoffee.com',
  'commishes.com',
  'gumroad.com',
  'etsy.com',
  'fanbox.cc',
  'booth.pm',
  'fiverr.com',
  'itch.io',
  'ko-fi.com',
  'patreon.com',
  'redbubble.com',
  'subscribestar.adult',
  'amazonaws.com',
  'catbox.moe',
  'drive.google.com',
  'dropbox.com',
  'mega.nz',
  'onedrive.live.com',
  'agn.ph',
  '4chan.org',
  'chakatsden.com',
  'danbooru.donmai.us',
  'desuarchive.org',
  'e-hentai.org',
  'fluffy-community.com',
  'furbooru.org',
  'blep.art',
  'yerf.metafur.org',
  'gelbooru.com',
  'ponybooru.org',
  'tantabus.ai',
  'snootbooru.com',
  'rule34.paheal.net',
  'rule34.xxx',
  'u18chan.com',
  'img.booru.org',
  'catarchive.booru.org',
  'trashdump.booru.org',
  'zoo.booru.org',
  'the-collection.booru.org',
  'curiouscat.me',
  'discord.com',
  'fandom.com',
  'f-list.net',
  'knowyourmeme.com',
  'neocities.org',
  'steamcommunity.com',
  't.me',
  'trello.com',
  'web.archive.org',
  'wordpress.com',
  'wikimedia.org',
  'anthro.art',
  'sheezy.art',
  'wilddream.net',
  'db.fursuit.me',
  // Agreed Custom Hosts (compatibility only, not presets):
  // their real favicons ship bundled so the source selector,
  // list and Manage accounts never show the generic globe.
  'tailspace.com',
  'furpic.net',
  'artistalley.org',
  'furych.com',
  'ych.art',
  'commissions.gg',
  'vgen.co',
  'furforge.com',
  'furtrack.com',
  // Built-in wikis (Okami, 2026-12-12 §163): a linked wiki
  // shows its real icon, never the generic globe. WikiFur
  // and Fanlore could not be bundled; SiteFavicon loads
  // their favicon from the site instead (§296).
  'wikipedia.org',
  'equestripedia.org',
  'urbandictionary.com',
  'getfursu.it',
};

const Map<String, String> faviconAliases = {
  'archiveofourown.com': 'archiveofourown.org',
  'co.llection.pics': 'the-collection.booru.org',
  'curiouscat.live': 'curiouscat.me',
  'derpiboo.ru': 'derpibooru.org',
  'discord.gg': 'discord.com',
  'e926.net': 'e621.net',
  'exhentai.org': 'e-hentai.org',
  'fav.me': 'deviantart.com',
  'hath.network': 'e-hentai.org',
  'pillowfort.io': 'pillowfort.social',
  'pixiv.me': 'pixiv.net',
  'subscribestar.com': 'subscribestar.adult',
  'vk.me': 'vk.com',
  'wikia.com': 'fandom.com',
  'x.com': 'twitter.com',
  'youtu.be': 'youtube.com',
  'baraag.net': 'mastodon.social',
  'cloudfront.net': 'amazonaws.com',
  'mastodon.art': 'mastodon.social',
  'pawb.fun': 'mastodon.social',
  'meow.social': 'mastodon.social',
  'sta.sh': 'deviantart.com',
  '4cdn.org': '4chan.org',
  'bsky.network': 'bsky.app',
  'bsky.social': 'bsky.app',
  'cdn.donmai.us': 'danbooru.donmai.us',
  'cohostcdn.org': 'cohost.org',
  'discordapp.com': 'discord.com',
  'desu-usergeneratedcontent.xyz': 'desuarchive.org',
  'derpicdn.net': 'derpibooru.org',
  'deviantart.net': 'deviantart.com',
  'dropboxusercontent.com': 'dropbox.com',
  'facdn.net': 'furaffinity.net',
  'fbcdn.net': 'facebook.com',
  'furrycdn.org': 'furbooru.org',
  'ibb.co': 'imgbb.com',
  'ib.metapix.net': 'inkbunny.net',
  'i.kym-cdn.com': 'knowyourmeme.com',
  'media.tumblr.com': 'tumblr.com',
  'ngfiles.com': 'newgrounds.com',
  'patreonusercontent.com': 'patreon.com',
  'pximg.net': 'pixiv.net',
  'redd.it': 'reddit.com',
  'sinaimg.cn': 'weibo.com',
  'sofurryfiles.com': 'sofurry.com',
  'pics.tailspace.com': 'tailspace.com',
  'static.wikia.nocookie.net': 'fandom.com',
  'twimg.com': 'twitter.com',
  'ungrounded.net': 'newgrounds.com',
  'userapi.com': 'vk.com',
  'weibo.cn': 'weibo.com',
  'wixmp.com': 'deviantart.com',
  'us-east.host.bsky.network': 'bsky.app',
  'us-west.host.bsky.network': 'bsky.app',
};

String? getFaviconHost(String url) {
  final String? host = Uri.tryParse(url)?.host;
  if (host == null || host.isEmpty) return null;
  final String name = host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  if (faviconHosts.contains(name)) return name;
  if (faviconAliases[name] case final alias?) return alias;
  final int dot = name.indexOf('.');
  if (dot < 0 || dot == name.lastIndexOf('.')) return null;
  final String parent = name.substring(dot + 1);
  if (faviconHosts.contains(parent)) return parent;
  return faviconAliases[parent];
}

/// §940: known non-booru sources. They have no e621-shaped
/// `/posts.json`, `/users/<name>.json` or
/// `/posts/<id>/similar/artist.json`; falling through to
/// those routes answered 404/405 and marked healthy
/// sources (Pawchive, Newgrounds, MangaDex §939)
/// unavailable. Unknown/custom hosts keep the booru
/// routes: a self-hosted Danbooru answers them.
const Set<String> knownNonBooruDomains = {
  'furaffinity.net',
  'deviantart.com',
  'yerf.metafur.org',
  'vcl.yerf.org',
  'iwiftp.yerf.org',
  'bsky.app',
  'pixiv.net',
  'fanbox.cc',
  'booth.pm',
  'anthro.art',
  'inkbunny.net',
  'rule34.xxx',
  'weasyl.com',
  'itaku.ee',
  'wilddream.net',
  'sofurry.com',
  'f-list.net',
  'itch.io',
  'sheezy.art',
  'tumblr.com',
  'newgrounds.com',
  'pawpalz.us',
  'pawpalzsocial.com',
  'mangadex.org',
  'hanime.tv',
  'hanimu.tv',
  'picarto.tv',
  'pawchive.pw',
  'toonkotsu.com',
  'vercomicsporno.com',
  'vermangasporno.com',
  'nhentai.net',
  'nyiff.net',
  'lionwebsite.xyz',
  'yiff-party.com',
  'comix.ws',
  'comix.li',
  'comix.st',
  'comix.to',
  'hentaidb.xyz',
  'tmohentai.app',
  'myhentaigallery.com',
  'mymangagallery.com',
  'readcomicsonline.ru',
  'batcave.biz',
  'manga.bilibili.com',
  'e-hentai.org',
  'exhentai.org',
  'reddit.com',
  'twitter.com',
  'x.com',
  'tailspace.com',
  'furpic.net',
  'db.fursuit.me',
  'derpibooru.org',
  'tantabus.ai',
  'furbooru.org',
};

bool isKnownNonBooruHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return knownNonBooruDomains.any(
    (domain) => name == domain || name.endsWith('.$domain'),
  );
}

/// §646 Tumblr base source host (blog subdomains count).
bool isTumblrHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  return name == 'tumblr.com' || name.endsWith('.tumblr.com');
}

/// §1029: the saved Tumblr website session only
/// travels to tumblr.com and blog subdomains, never
/// the media CDN or linked hosts. §1315: api.tumblr.com
/// is the official OAuth API (§1287/§1304) — Bearer
/// only there, the website cookie stays home.
bool tumblrSessionCookieAllowed(String host) {
  final String name = host.toLowerCase();
  return name == 'tumblr.com' ||
      (name.endsWith('.tumblr.com') &&
          name != 'api.tumblr.com' &&
          name != 'media.tumblr.com' &&
          !name.endsWith('.media.tumblr.com'));
}

/// §1315 (Okami 2026-12-31 15:25 CST PC log: OAuth
/// dashboard 401 attempt=0 and attempt=1 after
/// refresh): the §1029 interceptor stripped
/// Authorization from every Tumblr request, so the
/// §1304 Bearer never reached api.tumblr.com — both
/// attempts 401'd, then the website Dio leg 401'd
/// and the hidden leg timed out seeded=23. The
/// explicit OAuth Bearer is allowed on the official
/// API host alone, nowhere else.
bool tumblrOAuthBearerAllowed(String host) =>
    host.toLowerCase() == 'api.tumblr.com';

/// §681 Tumblr guest is one public blog: normalize the
/// typed blog username (`@name`, `name.tumblr.com`, or a
/// blog URL) to the bare blog name, or null when it is
/// not a blog name at all.
String? normalizeTumblrBlogUsername(String input) {
  String name = input.trim().toLowerCase();
  if (name.isEmpty) return null;
  name = name.replaceFirst('@', '');
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty && name.contains('.')) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.endsWith('.tumblr.com')) {
    name = name.substring(0, name.length - '.tumblr.com'.length);
  }
  if (name == 'www' || !RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(name)) {
    return null;
  }
  return name;
}

/// §646 Newgrounds host (Submit prepared; Gallery
/// Movies/Video preset planned).
bool isNewgroundsHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'newgrounds.com' || name.endsWith('.newgrounds.com');
}

/// §1357: internal marker — PawPalz API leg is
/// token-only (HAR shape, no Cookie); the Dio
/// interceptor strips marker + base jar per request.
const String pawpalzTokenOnlyHeader = 'X-Fluffy-Pawpalz-Token-Only';

/// §647 PawPalz host (18+ furry social; manual website
/// session, no public API/RSS found).
bool isPawpalzHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'pawpalz.us' ||
      name.endsWith('.pawpalz.us') ||
      name == 'pawpalzsocial.com' ||
      name.endsWith('.pawpalzsocial.com');
}

/// §689 Pawchive host (Kemono-based creator archive:
/// guest API reads, optional website session for
/// favorites, no API key; NSFW-classified).
bool isPawchiveHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'pawchive.pw' || name.endsWith('.pawchive.pw');
}

/// §870: a saved Pawchive website session — a real
/// (non-transport) cookie in the identity headers, the
/// same proof the §767 capture gate uses. Guest reads
/// carry no cookie; consent/cf cookies alone never
/// count as sign-in.
bool hasPawchiveSession(Map<String, String>? headers) {
  if (headers == null) return false;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'cookie') continue;
    for (final String part in entry.value.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim().toLowerCase();
      final String value = part.substring(eq + 1).trim();
      if (value.isEmpty || value == 'guest') continue;
      if (name.startsWith('cf_') ||
          name.startsWith('__cf') ||
          name.startsWith('_ga') ||
          name.startsWith('_gid') ||
          name.contains('csrf') ||
          name.contains('xsrf') ||
          name.contains('consent') ||
          name.contains('cookie') ||
          name.contains('locale') ||
          name.contains('theme') ||
          name.contains('language')) {
        continue;
      }
      return true;
    }
  }
  return false;
}

/// §694 ToonKotsu host (manga reader, Gallery
/// alternative to MangaDex: guest reads, optional
/// website session, no API key).
bool isToonkotsuHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'toonkotsu.com' || name.endsWith('.toonkotsu.com');
}

/// §993 VerComicsPorno host (adult comics in Spanish,
/// Manga/Series only: guest HTML reads, optional
/// website session for Cloudflare, no API key).
bool isVerComicsPornoHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'vercomicsporno.com' || name.endsWith('.vercomicsporno.com');
}

/// §998 Manga sources proposed/added 2026-12-24. Host
/// recognition lives here before each dedicated client
/// so the hard sexual-minor block already applies on
/// every surface (grid, detail, pools, bookmarks,
/// downloads) with no unlock.
bool _isDomainFamily(String input, List<String> domains) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return domains.any((d) => name == d || name.endsWith('.$d'));
}

bool isNhentaiHost(String input) => _isDomainFamily(input, ['nhentai.net']);

/// §1188 Nyiff host (furry NSFW comic reader,
/// Manga/Series only, guest-only: no sign-in, no
/// API key, Bookmarks not likes).
bool isNyiffHost(String input) => _isDomainFamily(input, ['nyiff.net']);

/// §1280 LionWebsite host (furry NSFW comics,
/// Manga/Series only, guest-only: no sign-in or
/// favourite proven by HAR, Bookmarks not likes).
bool isLionWebsiteHost(String input) =>
    _isDomainFamily(input, ['lionwebsite.xyz']);

/// §1280 Yiff Party host (furry NSFW image board,
/// Gallery only, guest-only: no sign-in, no API
/// key, Bookmarks not likes).
bool isYiffPartyHost(String input) =>
    _isDomainFamily(input, ['yiff-party.com']);

/// §1049: the saved nhentai website session only
/// travels to nhentai.net/www, never the t/i media
/// CDNs or linked hosts.
bool nhentaiSessionCookieAllowed(String host) {
  final String name = host.trim().toLowerCase();
  return name == 'nhentai.net' || name == 'www.nhentai.net';
}

bool isComixHost(String input) =>
    _isDomainFamily(input, ['comix.ws', 'comix.li', 'comix.st', 'comix.to']);
bool isHentaiDbHost(String input) => _isDomainFamily(input, ['hentaidb.xyz']);

/// §1097 Hanimu host (hanimu.tv, not hanime.tv):
/// adult manga face in Manga/Series, video face in
/// Streaming, shared account, guest reads plus
/// optional website session. No faviconHosts entry:
/// no real PNG bundled yet, so the generic globe /
/// site favicon path stands (noted, not invented).
bool isHanimuHost(String input) => _isDomainFamily(input, ['hanimu.tv']);

/// §1097: the saved Hanimu website session only
/// travels to hanimu.tv/www, never the m.hanimu.tv
/// media CDN or linked hosts.
bool hanimuSessionCookieAllowed(String host) {
  final String name = host.trim().toLowerCase();
  return name == 'hanimu.tv' || name == 'www.hanimu.tv';
}

bool isTmoHentaiHost(String input) => _isDomainFamily(input, ['tmohentai.app']);
bool isMyHentaiGalleryHost(String input) =>
    _isDomainFamily(input, ['myhentaigallery.com']);
bool isMyMangaGalleryHost(String input) =>
    _isDomainFamily(input, ['mymangagallery.com']);

/// §1008 both galleries share one engine/client.
bool isMyGalleryHost(String input) =>
    isMyHentaiGalleryHost(input) || isMyMangaGalleryHost(input);
bool isReadComicsOnlineHost(String input) =>
    _isDomainFamily(input, ['readcomicsonline.ru']);
bool isBatCaveHost(String input) => _isDomainFamily(input, ['batcave.biz']);
bool isBilibiliMangaHost(String input) =>
    _isDomainFamily(input, ['manga.bilibili.com']);

/// §1007 VerMangaPorno host (adult manga/doujinshi in
/// Spanish, Manga/Series only, guest HTML reads).
bool isVerMangaPornoHost(String input) =>
    _isDomainFamily(input, ['vermangasporno.com']);

/// Adult-only manga archives: a minor signal alone is
/// enough, whatever rating a parser assigns.
bool isAdultMangaArchiveHost(String input) =>
    isVerComicsPornoHost(input) ||
    isVerMangaPornoHost(input) ||
    isNhentaiHost(input) ||
    isNyiffHost(input) ||
    isLionWebsiteHost(input) ||
    isHentaiDbHost(input) ||
    isHanimuHost(input) ||
    isTmoHentaiHost(input) ||
    isMyGalleryHost(input);

/// Mixed-rating manga/comic sources: minor signal plus
/// sexual context (rating q/e or sexual tag) blocks;
/// safe works stay.
bool isMixedMangaHost(String input) =>
    isComixHost(input) ||
    isReadComicsOnlineHost(input) ||
    isBatCaveHost(input) ||
    isBilibiliMangaHost(input);

/// §1121: display name of the selected Manga source,
/// so shared Manga pages (Status, Updates) name the
/// source in hand, never MangaDex by default outside
/// MangaDex (Okami 2026-12-28: Hanimu Manga showed
/// MangaDex copy). Unknown hosts fall back to their
/// bare host name, never another source's name.
String mangaSourceDisplayName(String input) {
  if (_isDomainFamily(input, ['mangadex.org'])) return 'MangaDex';
  if (isToonkotsuHost(input)) return 'ToonKotsu';
  if (isHanimuHost(input)) return 'Hanimu';
  if (isHentaiDbHost(input)) return 'HentaiDB';
  if (isNhentaiHost(input)) return 'nhentai';
  if (isNyiffHost(input)) return 'Nyiff';
  if (isLionWebsiteHost(input)) return 'LionWebsite';
  if (isComixHost(input)) return 'Comix';
  if (isTmoHentaiHost(input)) return 'TMOHentai';
  if (isMyHentaiGalleryHost(input)) return 'MyHentaiGallery';
  if (isMyMangaGalleryHost(input)) return 'MyMangaGallery';
  if (isBatCaveHost(input)) return 'BatCave';
  if (isVerComicsPornoHost(input)) return 'VerComicsPorno';
  if (isVerMangaPornoHost(input)) return 'VerMangaPorno';
  if (_isDomainFamily(input, ['e-hentai.org'])) return 'E-Hentai';
  if (_isDomainFamily(input, ['exhentai.org'])) return 'ExHentai';
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  name = name.split('/').first;
  if (name.startsWith('www.')) name = name.substring(4);
  return name.isEmpty ? 'this source' : name;
}

/// §1121: Manga sources without a verified account
/// Library/Status route keep reading status local on
/// this device, complete with the same categories,
/// never faking account sync (Okami 2026-12-20).
/// MangaDex syncs its Library and ToonKotsu keeps its
/// own local Library, so neither is listed here.
bool isLocalMangaStatusHost(String input) =>
    isAdultMangaArchiveHost(input) ||
    isMixedMangaHost(input) ||
    _isDomainFamily(input, ['e-hentai.org', 'exhentai.org']);

/// §669 Hanime host (NSFW Gallery images + Streaming).
bool isHanimeHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'hanime.tv' || name.endsWith('.hanime.tv');
}

/// §678 Yerf VCL host (vcl.yerf.org img-booru, read-only
/// API, guest + optional own API key). Distinct from the
/// Yerf Historical Archive (yerf.metafur.org, isYerfHost
/// in yerf.dart): different site, different adapter.
/// §679 IWIFTP host (iwiftp.yerf.org copyparty file
/// archive, guest read-only test source for WebDAV-style
/// browsing in Gallery/Multimedia/Fiction).
bool isIwiftpHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  return name == 'iwiftp.yerf.org';
}

/// §680 Yerf VCL login (Okami 2026-12-18): the site has
/// accounts; signing in happens on the site itself
/// (`/login`, embedded in the app), and the app credential
/// is the user's own API key created under Account, API
/// Keys. The API is read-only and never reads the site
/// login cookie, so no website session is stored.
const String yerfVclLoginUrl = 'https://vcl.yerf.org/login';
const String yerfVclApiKeysUrl = 'https://vcl.yerf.org/account/api-keys';

/// Identity header carrying the user's own optional VCL
/// API key (never sent anywhere but vcl.yerf.org, and
/// only as the Bearer header the API documents).
const String yerfVclApiKeyHeader = 'x-fluffyhoof-yerf-vcl-api-key';

String? yerfVclApiKey(Map<String, String>? headers) {
  final String? key = headers?[yerfVclApiKeyHeader]?.trim();
  return key == null || key.isEmpty ? null : key;
}

bool isYerfVclHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  return name == 'vcl.yerf.org';
}

/// §703 (Okami 2026-12-18 20:51 CST): Pawchive popup ads
/// (AliExpress) hijacked the embedded sign-in page. A
/// website-session capture may only navigate on the
/// source's own host family (subdomains included, e.g.
/// auth.mangadex.org, accounts.pixiv.net) plus known
/// identity-provider round-trips; ad/popup hosts and any
/// other unrelated host are refused, so a popup can never
/// replace the sign-in page. Main-frame only: page
/// resources are not navigations.
bool captureHostNavigationAllowed(String targetHost, Uri uri) {
  if (uri.scheme == 'about' || uri.scheme == 'data' || uri.scheme == 'blob') {
    return true;
  }
  if (uri.scheme != 'https' && uri.scheme != 'http') return false;
  String bare(String host) {
    String name = host.trim().toLowerCase();
    final Uri? parsed = Uri.tryParse(name);
    if (parsed != null && parsed.host.isNotEmpty) name = parsed.host;
    if (name.startsWith('www.')) name = name.substring(4);
    return name;
  }

  final String target = bare(targetHost);
  final String host = bare(uri.host);
  if (host.isEmpty) return false;
  if (host == target || host.endsWith('.$target')) return true;
  // §703 alias families: the capture target host is not
  // always the page host (Rule34 identity -> Kurosearch
  // Account, E-Hentai -> ExHentai detour, FANBOX/BOOTH
  // -> Pixiv accounts, Yerf -> VCL). Blocking those
  // would break the sign-in the guard protects; ad hosts
  // (anthro.art popups on Rule34, AliExpress on Pawchive)
  // stay refused.
  const Map<String, List<String>> aliasFamilies = {
    'rule34.xxx': ['kurosearch.com'],
    'kurosearch.com': ['rule34.xxx'],
    'e-hentai.org': ['exhentai.org'],
    'exhentai.org': ['e-hentai.org'],
    // §1138: Pixiv-family shortcuts (Android capture)
    // navigate between the three own sign-in pages;
    // PC shows the same options, so the family is
    // mutual. Ad/popup hosts stay refused.
    'pixiv.net': ['fanbox.cc', 'booth.pm'],
    'fanbox.cc': ['pixiv.net', 'booth.pm'],
    'booth.pm': ['pixiv.net', 'fanbox.cc'],
    'yerf.org': ['vcl.yerf.org'],
    'vcl.yerf.org': ['yerf.org'],
    // §753: YouTube sign-in starts on Google and
    // continues to m.youtube.com.
    'accounts.google.com': ['youtube.com'],
    // §900 (Okami 2026-12-21 21:43 CST: «Y el sign in
    // de anipm sigue en negro», probando §899): AniPM's
    // SPA redirects on load to its auth bridge
    // (/api/auth/bridge/start), which 302s to the
    // sister domain ani.pm (verified live guest:
    // bridge/start -> ani.pm/api/auth/bridge/issue,
    // and its bundle names ani.nz/ani.vg as the other
    // sister origins). None was an alias family, so
    // the guard refused that main-frame hop and the
    // capture sat on the black shell forever — the
    // §896 blank recovery could never fix a refused
    // navigation. The bridge family is AniPM's own.
    'anipm.pk': ['ani.pm', 'ani.nz', 'ani.vg'],
    'ani.pm': ['anipm.pk', 'ani.nz', 'ani.vg'],
    'ani.nz': ['anipm.pk', 'ani.pm', 'ani.vg'],
    'ani.vg': ['anipm.pk', 'ani.pm', 'ani.nz'],
    // §1183 (Okami 2026-12-30 09:31 CST: «en ych.art
    // elegi la opcion de iniciar sesión con e621 pero
    // se queda en blanco», PC): YCH.art offers e621 as
    // a sign-in provider (its /login page shows the
    // provider row under «OR», verified live guest).
    // e621.net was in no auth list, so the guard
    // refused that main-frame OAuth hop and the
    // capture sat on the blank redirect shell with
    // Confirm opaque — the §900 shape. Scoped to
    // ych.art only: e621 is not a general popup
    // destination for other captures, and ad hosts
    // stay refused.
    'ych.art': ['e621.net'],
    // §1445 (Okami 2027-01-02 02:00 CST Android:
    // Pony.fm Login stuck on the yellow loading
    // line): its Login is a Poniverse OAuth hop
    // (HAR ponyfm-login: poniverse.net/oauth/
    // authorize -> pony.fm/auth/oauth -> /).
    // poniverse.net was in no auth list, so the
    // guard refused that main-frame hop and the
    // capture sat on the home shell. Scoped to
    // pony.fm only; ad hosts stay refused.
    'pony.fm': ['poniverse.net'],
  };
  for (final String alias in aliasFamilies[target] ?? const <String>[]) {
    if (host == alias || host.endsWith('.$alias')) return true;
  }
  // Identity-provider / challenge round-trips a sign-in
  // legitimately leaves the source host for.
  const List<String> authHosts = [
    'accounts.google.com',
    // §845 (Okami 2026-12-21 12:15 CST, ToonKotsu
    // Google sign-in on desktop stuck blank on
    // «Redirigiendo»): Google's sign-in chain sets its
    // cookies across domains (accounts.youtube.com
    // SetSID, country accounts.google.* hosts) before
    // returning to the source. Android's navigation
    // delegate never sees server redirects, so mobile
    // passed; WebKitGTK decides every redirect, so the
    // guard ignored the SetSID hop and the redirect
    // page sat blank forever.
    'accounts.youtube.com',
    'appleid.apple.com',
    'facebook.com',
    'discord.com',
    'github.com',
    'login.microsoftonline.com',
    'login.microsoft.com',
    'login.live.com',
    'api.twitter.com',
    'twitter.com',
    'x.com',
    'steamcommunity.com',
    'twitch.tv',
    'patreon.com',
    'challenges.cloudflare.com',
    'firebaseapp.com',
    // §745: Supabase Auth (HentaiLa Google sign-in
    // round-trips through <project>.supabase.co).
    'supabase.co',
    'auth0.com',
    'okta.com',
    'keycloak.org',
  ];
  if ((host == 'google.com' || host.endsWith('.google.com')) &&
      (uri.path.contains('/oauth') || uri.path.contains('/accounts/'))) {
    return true;
  }
  // §845: country Google account hosts
  // (accounts.google.com.mx, accounts.google.co.jp…)
  // are the same sign-in chain, never ad hosts.
  if (RegExp(r'^accounts\.google\.[a-z]{2,3}(\.[a-z]{2})?$').hasMatch(host)) {
    return true;
  }
  return authHosts.any((auth) => host == auth || host.endsWith('.$auth'));
}

/// §1137: adblock for website-session captures
/// (Okami 2026-12-28 11:33 CST: Pawchive opened an
/// AliExpress popup and Confirm lit before sign-in).
/// Navigation policy already refuses alien main-frame
/// hops (§703/§1109), but popunders run in-page:
/// this script, re-injected on each readiness poll,
/// neutralizes window.open / alien link clicks and
/// removes alien ad iframes. Same-host, identity
/// provider and captcha hosts stay working, so login
/// and bot checks are untouched.
String captureAdblockScript(String targetHost) {
  String bare = targetHost.trim().toLowerCase();
  final Uri? parsed = Uri.tryParse(bare);
  if (parsed != null && parsed.host.isNotEmpty) bare = parsed.host;
  if (bare.startsWith('www.')) bare = bare.substring(4);
  return "(() => {"
      "if (window.__fluffyAdblock) return 'on';"
      "window.__fluffyAdblock = true;"
      "const target = '$bare';"
      "const allowed = [target, 'accounts.google.com',"
      "'accounts.youtube.com', 'appleid.apple.com',"
      "'facebook.com', 'discord.com', 'github.com',"
      "'login.microsoftonline.com', 'login.microsoft.com',"
      "'login.live.com', 'twitter.com', 'x.com',"
      "'steamcommunity.com', 'twitch.tv', 'patreon.com',"
      "'challenges.cloudflare.com', 'hcaptcha.com',"
      "'recaptcha.net', 'google.com', 'gstatic.com',"
      "'firebaseapp.com', 'supabase.co', 'auth0.com',"
      "'okta.com', 'keycloak.org', 'kurosearch.com',"
      "'rule34.xxx', 'exhentai.org', 'e-hentai.org',"
      "'pixiv.net', 'ani.pm', 'ani.nz', 'ani.vg',"
      "'anipm.pk', 'yerf.org'"
      // §1183: e621 only for the ych.art capture that
      // offers it as sign-in provider; every other
      // capture keeps refusing it as an alien click.
      "${bare == 'ych.art' ? ", 'e621.net'" : ''}"
      "${bare == 'pony.fm' ? ", 'poniverse.net'" : ''}];"
      "const ok = (raw) => { try {"
      "const u = new URL(raw, location.href);"
      "if (u.protocol !== 'http:' && u.protocol !== 'https:')"
      " return true;"
      "const h = u.hostname.replace(/^www\\./, '');"
      "return allowed.some(a => h === a || h.endsWith('.' + a));"
      "} catch (e) { return true; } };"
      "const nativeOpen = window.open;"
      "window.open = function(url, ...rest) {"
      // §1245 (Okami 2026-12-30 16:46 CST PC nhentai
      // sign-in: «no funciona bien el adblock, se
      // abrieron varias veces paginas al intentar
      // iniciar sesión»): the classic popunder opens
      // about:blank (or no URL) first — ok() waved
      // non-http through — then navigates that
      // handle to the ad. An embedded capture never
      // needs a blank popup: OAuth popups carry
      // their real provider URL. Block blank/data/
      // blob opens outright.
      "if (!url || /^(about:|data:|blob:)/i.test(String(url)))"
      " return null;"
      "if (!ok(url)) return null;"
      // §1183: an OAuth provider opened as a popup has
      // no window to land in inside the embedded
      // desktop capture — the click dies and the page
      // stays blank. e621 for ych.art navigates the
      // same frame instead, so the round-trip returns
      // to ych.art where Confirm can light.
      "${bare == 'ych.art' ? "try { const u = new URL(url, location.href); if (u.hostname.replace(/^www\\./, '') === 'e621.net') { location.href = u.href; return window; } } catch (e) {}" : ''}"
      "${bare == 'pony.fm' ? "try { const u = new URL(url, location.href); if (u.hostname.replace(/^www\\./, '') === 'poniverse.net') { location.href = u.href; return window; } } catch (e) {}" : ''}"
      "return nativeOpen.call(window, url, ...rest); };"
      "document.addEventListener('click', (e) => {"
      "const a = e.target && e.target.closest"
      " ? e.target.closest('a[href]') : null;"
      "if (a && a.href && !ok(a.href)) {"
      "e.preventDefault(); e.stopPropagation(); }"
      "}, true);"
      // §1245: popunders also ride a form submit
      // (target=_blank to an alien action), which
      // the anchor click guard never saw.
      "document.addEventListener('submit', (e) => {"
      "const f = e.target;"
      "const action = f && f.action ? f.action : '';"
      "if (action && !ok(action)) {"
      "e.preventDefault(); e.stopPropagation(); }"
      "}, true);"
      // §1333 (Okami 2026-12-31 19:25 CST, PC build
      // §1310–§1321: «su adblocker no funciona bien»,
      // nhentai capture with banner ads + live-cam
      // widget over Popular Now): sweep only removed
      // alien iframes present at insertion. Banner ads
      // are alien <a><img> pairs, and widgets insert
      // the iframe first and set src after — the
      // childList-only observer never saw that src.
      // Sweep alien iframes, alien images and alien
      // anchors wrapping media / opening a new tab,
      // and watch src/href attribute changes too.
      // Same-host and auth/captcha hosts stay (ok()).
      // §1353 (Okami 2027-01-01 02:32 CST, Android
      // build §1344–§1351: «tanto los anuncios como
      // los comics no muestran las imagenes» in the
      // MyMangaGallery sign-in WebView): the §1333
      // standalone alien-img sweep also ate legit
      // covers served from a sister CDN
      // (img/cdn.myhentaicomics.com, HAR-proven for
      // both MyGallery sisters) and every ad image,
      // leaving black boxes. A banner ad is an alien
      // anchor wrapping media, already swept below;
      // a standalone image proves no popunder, so
      // images stay and only alien iframes and alien
      // media anchors go.
      "const sweep = () => {"
      "document.querySelectorAll('iframe[src]').forEach(f => {"
      "if (!ok(f.src)) f.remove(); });"
      "document.querySelectorAll('a[href]').forEach(a => {"
      "if (!ok(a.href) && (a.target === '_blank' ||"
      " a.querySelector('img,iframe,video'))) a.remove(); }); };"
      "sweep();"
      "new MutationObserver(sweep).observe("
      "document.documentElement, {childList: true, subtree: true,"
      " attributes: true, attributeFilter: ['src', 'href']});"
      "return 'on'; })()";
}

/// §1184 + §1199: scroll unlock for website-session
/// captures (Okami 2026-12-30 09:55 CST, commissions.gg
/// PC: «No me deja scrollear mas abajo para ver que hay
/// debajo de donde dice OR»; still cut in build
/// §1162–§1189, reported 12:41 CST). The embedded
/// sign-in viewport is shorter than a full browser
/// window (instructions + Confirm bar share the page),
/// and fixed-height login designs (`h-screen` +
/// `overflow: hidden`) clip whatever falls below that
/// height — the social buttons under «Or».
/// §1184 returned early when the page itself scrolled
/// a little, but an inner full-height container can
/// still clip the form while the root scrolls, and a
/// flex column can report scrollHeight == clientHeight
/// while descendants render below its bottom edge.
/// §1199 never returns early: html/body and any large
/// clipped container whose content (scrollHeight or a
/// descendant's rect) extends past its bottom get
/// `overflow-y: auto`; a viewport-height container
/// also gets `height: auto` so it grows to its content
/// and the page scrolls to the clipped controls.
/// Small truncations, carousels and captcha widgets
/// are never touched (size floor), and nothing here
/// proves or saves a session.
const String captureScrollUnlockScript =
    "(() => { try {"
    "const root = document.scrollingElement ||"
    " document.documentElement;"
    "const vh = window.innerHeight || root.clientHeight;"
    "const clipped = (el) => { const oy ="
    " getComputedStyle(el).overflowY;"
    " return oy === 'hidden' || oy === 'clip'; };"
    "let unlocked = 0;"
    "const unlock = (el) => {"
    " el.style.setProperty('overflow-y', 'auto', 'important');"
    " el.style.setProperty('max-height', 'none', 'important');"
    " if (el.clientHeight >= vh * 0.9)"
    "  el.style.setProperty('height', 'auto', 'important');"
    " unlocked++; };"
    "for (const el of [document.documentElement, document.body]) {"
    " if (!el) continue;"
    " if (clipped(el)) unlock(el);"
    " if (getComputedStyle(el).position === 'fixed')"
    "  el.style.setProperty('position', 'static', 'important');"
    "}"
    "document.querySelectorAll('body *').forEach((el) => {"
    " if (el.clientHeight < 200 || el.clientWidth < 200) return;"
    " if (!clipped(el)) return;"
    " let past = el.scrollHeight > el.clientHeight + 8;"
    " if (!past) { const bottom ="
    "  el.getBoundingClientRect().bottom;"
    "  for (const kid of el.querySelectorAll('*')) {"
    "   if (kid.getBoundingClientRect().bottom > bottom + 8)"
    "    { past = true; break; } } }"
    " if (past || el.clientHeight >= vh - 4) unlock(el);"
    "});"
    "if (!unlocked && root.scrollHeight > vh + 4)"
    " return 'page-scrolls';"
    "return 'unlocked:' + unlocked;"
    "} catch (e) { return 'error'; } })()";

/// §1166 amendment (Okami 2026-12-29 23:04 CST, Inkbunny PC
/// «Invalid request. Did you login/logout after loading the
/// previous page?»): capture harvests both the apex and its
/// www twin, but seeding the stored session into BOTH twins
/// plants duplicate session-cookie names in the jar. Next to
/// the domain cookie the site itself sets, the browser can
/// send two `sess` values and the server may judge the form
/// token against the other one — the login POST then dies as
/// Invalid request even though nothing was typed wrong.
/// Seed only the twin the sign-in page itself lives on;
/// distinct family hosts (Pixiv accounts/FANBOX/BOOTH, old
/// Reddit) keep their own seed.
List<String> captureSeedDomains({
  required String signInUrl,
  required Iterable<String> captureUrls,
}) {
  final String signInHost = Uri.tryParse(signInUrl)?.host.toLowerCase() ?? '';
  final String signInBare = signInHost.startsWith('www.')
      ? signInHost.substring(4)
      : signInHost;
  final List<String> domains = [];
  for (final String url in captureUrls) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty || domains.contains(host)) continue;
    final String bare = host.startsWith('www.') ? host.substring(4) : host;
    // www/apex twin of the sign-in host: only the sign-in
    // twin itself is seeded, never both.
    if (bare == signInBare && host != signInHost) continue;
    domains.add(host);
  }
  if (domains.isEmpty && signInHost.isNotEmpty) domains.add(signInHost);
  return domains;
}

/// §845: whether [uri] is an external identity-provider
/// page a capture legitimately round-trips through
/// (Google/Apple/Supabase/Firebase/…), as opposed to the
/// source's own page. Desktop captures use it to mark
/// the round-trip (the return proof) and to never probe
/// the provider's page for session markers/storage.
bool captureExternalAuthHost(String targetHost, Uri uri) {
  final String host = uri.host.toLowerCase();
  if (host.isEmpty) return false;
  // The source's own page is never external, even when
  // the source itself is an identity provider for other
  // captures (Twitch, Facebook, Discord…).
  String target = targetHost.trim().toLowerCase();
  final Uri? parsed = Uri.tryParse(target);
  if (parsed != null && parsed.host.isNotEmpty) target = parsed.host;
  if (target.startsWith('www.')) target = target.substring(4);
  final String bareHost = host.startsWith('www.') ? host.substring(4) : host;
  if (bareHost == target || bareHost.endsWith('.$target')) return false;
  // §1183: e621 is YCH.art's sign-in provider; its
  // page is an external round-trip (mark it, never
  // probe it for YCH.art session markers), scoped to
  // that capture only.
  if (target == 'ych.art' &&
      (bareHost == 'e621.net' || bareHost.endsWith('.e621.net'))) {
    return true;
  }
  // §1445: Poniverse is Pony.fm's sign-in provider
  // (HAR ponyfm-login); its authorize page is an
  // external round-trip, scoped to pony.fm only.
  if (target == 'pony.fm' &&
      (bareHost == 'poniverse.net' ||
          bareHost.endsWith('.poniverse.net'))) {
    return true;
  }
  if (host == 'accounts.google.com' ||
      host == 'accounts.youtube.com' ||
      RegExp(r'^accounts\.google\.[a-z]{2,3}(\.[a-z]{2})?$').hasMatch(host)) {
    return true;
  }
  const List<String> authHosts = [
    'appleid.apple.com',
    'facebook.com',
    'discord.com',
    'github.com',
    'login.microsoftonline.com',
    'login.microsoft.com',
    'login.live.com',
    'api.twitter.com',
    'twitter.com',
    'x.com',
    'steamcommunity.com',
    'twitch.tv',
    'patreon.com',
    'firebaseapp.com',
    'supabase.co',
    'auth0.com',
    'okta.com',
    'keycloak.org',
  ];
  if ((host == 'google.com' || host.endsWith('.google.com')) &&
      (uri.path.contains('/oauth') || uri.path.contains('/accounts/'))) {
    return true;
  }
  return authHosts.any((auth) => host == auth || host.endsWith('.$auth'));
}

/// Pixiv (pixiv.net) support.
///
/// Pixiv has no official public API for third-party readers. The
/// adapter uses the website's own ajax endpoints
/// (`/ajax/search/artworks/<word>`, `/ajax/illust/<id>`,
/// `/ajax/illust/<id>/pages`, `/ajax/user/<id>`, bookmarks) — the
/// same JSON the site itself loads. Guest reads cover public
/// (all-ages) works; R18/R18G and bookmarks need a signed-in
/// website session, captured from an in-app WebView where the user
/// signs in for real (the FurAffinity pattern). The session is the
/// `PHPSESSID` cookie, stored in the identity's headers map as a
/// `Cookie` header.
///
/// Deliberately NOT used: the unofficial app-API OAuth flow with
/// the official Android app's embedded client credentials. Those
/// credentials are leaked, ToS-grey and revocable; this adapter
/// never ships or sends them.
///
/// Cloudflare challenges datacenter IPs on pixiv.net, so the ajax
/// path can only be proven on a phone. Image files live on
/// `i.pximg.net`, which requires `Referer: https://www.pixiv.net/`
/// (see `mediaHttpHeaders`).
library;

import 'dart:async';

import 'dart:convert';

const String pixivBaseUrl = 'https://www.pixiv.net';

/// Mobile browser agent for Pixiv's mobile-only pages.
/// `popular.php?mode=r18` (the exclusive R-18 popular section,
/// Okami 2026-12-10) exists only in the phone browser, not on
/// desktop, so the Hot R-18 / Pixiv R-18 ranking read presents
/// as mobile instead of depending on the desktop page. Any HAR
/// of that section must likewise be captured on a phone.
const String pixivMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

/// Host of the Pixiv R-18 only source (Okami 2026-12-10):
/// Pixiv's general and R-18 homes/categories differ enough to
/// be two sources. The variant rides in the host path so the
/// existing general identity is untouched (no migration) and
/// both identities can share one website session; every
/// Pixiv read still goes to [pixivBaseUrl].
const String pixivR18Host = '$pixivBaseUrl/r18';

/// Pixiv's sign-in page. It lives on the accounts subdomain on
/// every platform; `www.pixiv.net/login` is a 404.
const String pixivLoginUrl = 'https://accounts.pixiv.net/login';

/// Cookie names that carry a Pixiv website session.
const Set<String> pixivSessionCookieNames = {'PHPSESSID'};

/// The Pixiv family (Okami 2026-12-11): Pixiv, FANBOX,
/// pixivision and BOOTH all sign in with the Pixiv account,
/// so they share ONE saved session — but each service
/// still needs its own sign-in visit with that account
/// (Okami 2026-12-11) before its cookie exists. Each service still mints its own session
/// cookie on its own domain after that sign-in
/// (`PHPSESSID` on pixiv.net, `FANBOXSESSID` on fanbox.cc,
/// the plaza session on booth.pm; pixivision reads public
/// RSS/articles and needs no cookie), so the family jar is
/// stored together on the Pixiv identity but a cookie only
/// ever travels to its own host — see
/// [pixivFamilyCookieHeader].
const Set<String> fanboxSessionCookieNames = {'FANBOXSESSID'};
const Set<String> boothSessionCookieNames = {
  '_plaza_session_nktz7u',
  '_booth_session',
};

/// §1303 (Okami, 2026-12-31 13:11 CST, PC build
/// §1286–§1299: BOOTH like/Favorites HTTP 401 and the
/// sign-in window opened guest despite a saved session):
/// BOOTH's plaza cookie name carries a deployment suffix
/// (`_plaza_session_<suffix>`), so an exact-name allowlist
/// silently drops the signed cookie whenever that suffix
/// differs from the one first captured — Dio then sends
/// no BOOTH session at all (401), the hidden seed is
/// empty, and capture reopens guest while the banner
/// still claims a saved session from the Pixiv cookie.
/// Match the plaza prefix, never a guessed full name.
bool isBoothSessionCookieName(String name) =>
    name == '_booth_session' || name.startsWith('_plaza_session');

/// Whether [name] is the session cookie [host]'s own
/// service may carry (BOOTH plaza by prefix, §1303).
bool isPixivFamilySessionCookieNameForHost(String host, String name) {
  final String bare = _bareHostName(host);
  if (bare == 'booth.pm' || bare.endsWith('.booth.pm')) {
    return isBoothSessionCookieName(name) || name == boothAdultCookieName;
  }
  return pixivFamilySessionCookieNamesForHost(host).contains(name);
}

/// Whether [name] is any Pixiv-family session cookie.
bool isPixivFamilySessionCookieName(String name) =>
    pixivFamilySessionCookieNames.contains(name) ||
    isBoothSessionCookieName(name);

/// §1329 (Okami, 2026-12-31 19:13 CST, PC build
/// §1310–§1321: Pixiv likes work, BOOTH like/Favorites
/// still 401): §1303 swept the header/seed to the plaza
/// prefix, but exact-name family sets still decided jar
/// hygiene elsewhere — the Pixiv rotation persist dropped
/// a plaza cookie whose suffix differed from the first
/// captured one, and a BOOTH reconnect left the old
/// guest plaza variant beside the signed one because
/// replace-by-exact-name never matched it, so both
/// travelled and BOOTH judged the guest. Which family
/// service [name] belongs to, plaza by prefix.
String? pixivFamilySessionServiceOf(String name) {
  if (isBoothSessionCookieName(name)) return 'booth';
  if (fanboxSessionCookieNames.contains(name)) return 'fanbox';
  if (pixivSessionCookieNames.contains(name)) return 'pixiv';
  return null;
}

/// §1330 (Okami, 2026-12-31 19:17 CST, PC build
/// §1310–§1321: «Tambien me da error al querer guardar
/// sesión en fanbox» — Confirm answered "session is
/// incomplete"): the desktop saver's own-session proof
/// judged by the IDENTITY host, but a FANBOX capture
/// runs on the Pixiv identity (Edit account's own
/// FANBOX link, reconnectFanboxSession), so readiness
/// proved FANBOX (FANBOXSESSID + signed page) while
/// the saver demanded a signed Pixiv PHPSESSID the
/// FANBOX harvest need not carry — jar written,
/// verdict false, page kept open. Judge the service
/// being captured, never the identity host (§137
/// own-service rule); sisters BOOTH-on-Pixiv and
/// Pixiv-on-FANBOX/BOOTH share the defect.
bool pixivFamilySaveVerdict({
  required String service,
  required Map<String, String> cookies,
}) => switch (service) {
  'fanbox' => (cookies['FANBOXSESSID'] ?? '').isNotEmpty,
  'booth' => cookies.entries.any(
    (entry) => entry.value.isNotEmpty && isBoothSessionCookieName(entry.key),
  ),
  _ => isSignedPixivSessionCookieValue(cookies['PHPSESSID']),
};

/// §1329: a capture carrying a session cookie of a
/// service replaces the stored one of that service,
/// whatever the plaza suffix — the old variant must not
/// survive beside the fresh signed cookie.
bool pixivFamilyCaptureReplacesStoredCookie(
  String storedName,
  Iterable<String> capturedNames,
) {
  final String? service = pixivFamilySessionServiceOf(storedName);
  return service != null &&
      capturedNames.any((name) => pixivFamilySessionServiceOf(name) == service);
}

/// BOOTH's age-confirmation cookie (`adult=t`): without it
/// an `adult=include` listing answers the age-confirmation
/// page (a dozen recommended safe cards, then nothing —
/// phone 2026-12-11 night: home incomplete, safe instead
/// of All) even signed in. It is a display preference the
/// browser sets when the user confirms, not a session: it
/// never proves sign-in (capture readiness stays on the
/// plaza session above), travels only to booth.pm hosts,
/// and is harvested from the BOOTH origin when the user
/// confirmed there. When the jar has none and a request
/// itself asks for adult content (`adult=include/only`,
/// which only happens with the app NSFW switch on or an
/// explicit rating:e), the request carries `adult=t`
/// ephemerally — the local NSFW policy, never written to
/// the BOOTH account.
const String boothAdultCookieName = 'adult';

/// Every session cookie name in the family jar.
const Set<String> pixivFamilySessionCookieNames = {
  ...pixivSessionCookieNames,
  ...fanboxSessionCookieNames,
  ...boothSessionCookieNames,
};

/// Session cookie names of ONE family service ('pixiv',
/// 'fanbox', 'booth'). A capture replaces only its own
/// service's stored session: replacing the whole family
/// set wiped a sibling's saved cookie whenever that
/// capture's harvest did not carry it (phone 2026-12-12:
/// FANBOX Follows read no FANBOXSESSID at all after
/// reconnecting, the exact cookie-null error).
Set<String> pixivFamilyServiceSessionCookieNames(String service) =>
    switch (service) {
      'fanbox' => fanboxSessionCookieNames,
      'booth' => boothSessionCookieNames,
      _ => pixivSessionCookieNames,
    };

/// Origins the Pixiv capture harvests family cookies from,
/// in order (the www Pixiv origin stays last: its cookies
/// win name clashes, see scopeCaptureHarvest).
const List<String> pixivFamilyCaptureUrls = [
  'https://accounts.pixiv.net',
  'https://www.fanbox.cc',
  // §1303: the signed plaza cookie may be host-only on
  // accounts.booth.pm (Favorites/wish list live there);
  // harvesting only booth.pm missed it, so Confirm saved
  // a jar with no BOOTH session and like/Favorites 401'd.
  'https://accounts.booth.pm',
  'https://booth.pm',
  'https://www.pixivision.net',
  'https://www.pixiv.net',
];

/// §1314 (Okami, 2026-12-31 15:19 CST, PC build
/// §1300–§1309: «booth sigue sin mostrar mi sesión
/// guardada», sign-in window guest with Sign In nav):
/// capture seeding planted the plaza cookie once per
/// family domain (`booth.pm` AND `accounts.booth.pm`)
/// next to the guest plaza cookie the persistent
/// desktop jar already held on the parent domain.
/// Three same-name cookies then travelled together and
/// BOOTH judged the guest one. Seed each family
/// session cookie ONCE, on its parent domain: it
/// covers every subdomain and replaces the guest mint
/// of the same name/domain/path in the jar. Same for
/// Pixiv/FANBOX sisters (PHPSESSID on accounts+www).
List<({String name, String value, String domain})> pixivFamilySeedCookies(
  Map<String, String> stored,
) {
  // §1329: a jar saved before the replace-by-service fix
  // can hold two plaza suffix variants (guest + signed);
  // seed only the last-saved one, never both.
  String? lastPlaza;
  for (final MapEntry<String, String> e in stored.entries) {
    if (e.value.isNotEmpty && e.key.startsWith('_plaza_session')) {
      lastPlaza = e.key;
    }
  }
  return [
    for (final MapEntry<String, String> e in stored.entries)
      if (e.value.isNotEmpty &&
          (!e.key.startsWith('_plaza_session') || e.key == lastPlaza))
        if (isBoothSessionCookieName(e.key) || e.key == boothAdultCookieName)
          (name: e.key, value: e.value, domain: '.booth.pm')
        else if (fanboxSessionCookieNames.contains(e.key))
          (name: e.key, value: e.value, domain: '.fanbox.cc')
        else if (pixivSessionCookieNames.contains(e.key))
          (name: e.key, value: e.value, domain: '.pixiv.net'),
  ];
}

String _bareHostName(String host) {
  String name = _normalizedHostName(host);
  return name;
}

/// Whether [host] is a Pixiv-family service.
bool isPixivFamilyHost(String host) {
  final String name = _bareHostName(host);
  return name == 'pixiv.net' ||
      name.endsWith('.pixiv.net') ||
      name == 'fanbox.cc' ||
      name.endsWith('.fanbox.cc') ||
      name == 'pixivision.net' ||
      name.endsWith('.pixivision.net') ||
      name == 'booth.pm' ||
      name.endsWith('.booth.pm');
}

/// Whether [host] is FANBOX (its own sign-in, same Pixiv
/// account; the username field applies like BOOTH, §109).
bool isFanboxHost(String host) {
  final String name = _bareHostName(host);
  return name == 'fanbox.cc' || name.endsWith('.fanbox.cc');
}

/// Session cookie names that may travel to [host]: only the
/// service's own. pixivision gets none (public reads; no
/// session cookie name is verified for it, so none is
/// invented or leaked there).
Set<String> pixivFamilySessionCookieNamesForHost(String host) {
  final String name = _bareHostName(host);
  if (name == 'pixiv.net' || name.endsWith('.pixiv.net')) {
    return pixivSessionCookieNames;
  }
  if (name == 'fanbox.cc' || name.endsWith('.fanbox.cc')) {
    return fanboxSessionCookieNames;
  }
  if (name == 'booth.pm' || name.endsWith('.booth.pm')) {
    return {...boothSessionCookieNames, boothAdultCookieName};
  }
  return const {};
}

/// The `Cookie` header value the family jar may send to
/// [host], or null when it holds nothing for that host.
/// To pixiv.net only the session and the Cloudflare
/// transport cookies travel: the family jar also carries
/// whatever FANBOX/BOOTH/accounts set during their own
/// sign-ins, and replaying those foreign cookies to
/// pixiv.net is a challenged fingerprint (phone
/// 2026-12-11: drawer said Pixiv did not answer while
/// Gallery ajax and likes worked through the retry
/// ladder). Other hosts get only their own session.
String? pixivFamilyCookieHeader(
  Map<String, String>? headers,
  String host, {
  bool boothAdultConfirmed = false,
}) {
  final Map<String, String> jar = _parseCookieHeader(
    _storedCookieHeader(headers),
  );
  final Set<String> allowed = pixivFamilySessionCookieNamesForHost(host);
  final bool pixiv = allowed == pixivSessionCookieNames;
  final bool booth = allowed.contains(boothAdultCookieName);
  // §1329: two plaza suffix variants in one jar (guest
  // saved before the signed reconnect) both travelled
  // and BOOTH judged the guest; send only the
  // last-saved variant, like the seed.
  String? lastPlaza;
  for (final MapEntry<String, String> entry in jar.entries) {
    if (entry.value.isNotEmpty && entry.key.startsWith('_plaza_session')) {
      lastPlaza = entry.key;
    }
  }
  final List<String> pairs = [
    for (final MapEntry<String, String> entry in jar.entries)
      if ((isPixivFamilySessionCookieNameForHost(host, entry.key) ||
              (pixiv && pixivTransportCookieNames.contains(entry.key))) &&
          (!entry.key.startsWith('_plaza_session') || entry.key == lastPlaza))
        '${entry.key}=${entry.value}',
    // The request itself asks for adult content and the
    // jar never harvested the confirmation: carry it
    // ephemerally (see boothAdultCookieName).
    if (booth && boothAdultConfirmed && !jar.containsKey(boothAdultCookieName))
      '$boothAdultCookieName=t',
  ];
  return pairs.isEmpty ? null : pairs.join('; ');
}

/// Whether the family jar holds a session for [host]. The
/// BOOTH age-confirmation cookie alone is not a session.
bool hasPixivFamilySession(Map<String, String>? headers, String host) {
  final Map<String, String> jar = _parseCookieHeader(
    _storedCookieHeader(headers),
  );
  return jar.entries.any(
    (entry) =>
        entry.value.isNotEmpty &&
        entry.key != boothAdultCookieName &&
        isPixivFamilySessionCookieNameForHost(host, entry.key),
  );
}

/// Per-service sign-in state of a Pixiv-family capture in
/// progress, from the cookies the WebView currently holds.
/// Same account, separate sign-ins (Okami 2026-12-11):
/// signing in on Pixiv alone mints no FANBOX/BOOTH cookie —
/// each service must be opened and signed in on itself with
/// that same Pixiv account before saving, or its home stays
/// locked (phone capture 1000115687). Pixiv counts only its
/// signed shape; FANBOX/BOOTH count their own cookie.
({bool pixiv, bool fanbox, bool booth}) pixivFamilyCaptureStatus(
  Map<String, String> cookies, {
  String? service,
  String? pageHtml,
  String? pageUrl,
}) {
  bool pixiv = isSignedPixivSessionCookieValue(cookies['PHPSESSID']);
  bool fanbox = (cookies['FANBOXSESSID'] ?? '').isNotEmpty;
  bool booth = cookies.entries.any(
    (entry) => entry.value.isNotEmpty && isBoothSessionCookieName(entry.key),
  );
  // The service being captured on its OWN page: its chip uses
  // exactly the proof that lights the save check, so it can
  // never say "signed in" while the check stays opaque (phone
  // 2026-12-12: FANBOX chip signed in, check pale — a guest
  // FANBOXSESSID counted for the chip but not for readiness).
  final String host = Uri.tryParse(pageUrl ?? '')?.host.toLowerCase() ?? '';
  final bool onOwnPage = switch (service) {
    'fanbox' => host == 'fanbox.cc' || host.endsWith('.fanbox.cc'),
    'booth' => host == 'booth.pm' || host.endsWith('.booth.pm'),
    'pixiv' => host == 'pixiv.net' || host.endsWith('.pixiv.net'),
    _ => false,
  };
  if (service != null && pageHtml != null && onOwnPage) {
    final bool ready = pixivFamilyServiceCaptureReady(
      service: service,
      cookies: cookies,
      pageHtml: pageHtml,
      pageUrl: pageUrl,
    );
    switch (service) {
      case 'pixiv':
        pixiv = ready;
      case 'fanbox':
        fanbox = ready;
      case 'booth':
        booth = ready;
    }
  }
  return (pixiv: pixiv, fanbox: fanbox, booth: booth);
}

/// Whether a FANBOX page says the user is signed in. The
/// marker lives in a `<meta>` JSON payload (HAR fanbox_home:
/// `urlContext.user.isLoggedIn`), so the WebView's outerHTML
/// serializes its quotes as `&quot;` — a plain
/// `"isLoggedIn":true` contains-check never matched the real
/// page and the save check stayed opaque on the signed-in
/// home (phone 2026-12-12).
bool fanboxPageSignedIn(String pageHtml) => RegExp(
  r'(?:&quot;|\\"|")isloggedin(?:&quot;|\\"|")\s*:\s*true',
).hasMatch(pageHtml.toLowerCase());

/// §1259 (Okami 2026-12-30 19:33 CST, PC): BOOTH mints a
/// guest plaza session on landing, exactly like FANBOX.
/// Cookie presence alone lit Confirm on a home whose nav
/// still said "Sign In", saved that guest jar, and the
/// wish POST answered 422 while every reopening asked to
/// sign in again — the session never persisted because it
/// was never a signed session. The page itself must prove
/// sign-in: an account-only href (wish list / library /
/// following / sign out, routes verified in the BOOTH
/// HARs) and no guest sign-in link in the nav.
bool boothPageSignedIn(String pageHtml) {
  final String lower = pageHtml.toLowerCase();
  // §1268: only the VISIBLE nav label vetoes. A sign_in
  // href alone also rides signed pages (footer/switch
  // account payload), and vetoing on it kept Confirm dark
  // after a real Android sign-in, so the signed jar was
  // never saved and likes/Favorites ran on the guest
  // plaza jar §1259 diagnosed. Guest home still shows
  // the visible "Sign In" label (PC capture §1259).
  final bool guest = RegExp(r'(^|[\s>])sign in([\s<]|$)').hasMatch(lower);
  if (guest) return false;
  return lower.contains('accounts.booth.pm/wish_lists') ||
      lower.contains('accounts.booth.pm/library') ||
      lower.contains('accounts.booth.pm/following') ||
      lower.contains('/sign_out') ||
      lower.contains('sign out') ||
      lower.contains('log out');
}

/// Small in-page probe for a Pixiv-family capture page:
/// returns only the readiness markers (FANBOX isLoggedIn,
/// Pixiv self id / signed-in markers, login-form vetoes)
/// plus visible text and link hrefs. The full outerHTML of
/// these SPA homes is heavy enough to fail the JS bridge,
/// and its fallback (innerText + hrefs) loses the script /
/// meta markers readiness needs.
const String pixivFamilyCaptureProbeScript = '''
(function() {
  var parts = [];
  var html = document.documentElement ? document.documentElement.innerHTML : '';
  if (/"isLoggedIn"\s*:\s*true/.test(html) ||
      /&quot;isLoggedIn&quot;\s*:\s*true/.test(html)) {
    parts.push('"isLoggedIn":true');
  }
  var self = html.match(/"self"\s*:\s*\{[^}]*"(?:pixivId|id)"\s*:\s*"?(\d+)/);
  if (self) parts.push('"self":{"pixivId":"' + self[1] + '"}');
  if (document.querySelector('input[type="password"]')) {
    parts.push('<input type="password">');
  }
  // §1259 BOOTH: account-only / guest nav hrefs survive
  // the innerText slice below.
  Array.from(document.querySelectorAll('a')).forEach(function(a) {
    var h = a.href || '';
    if (/accounts\\.booth\\.pm\\/(wish_lists|library|following|sign_in)/.test(h) ||
        /\\/(sign_out|users\\/sign_in)/.test(h)) parts.push(h);
  });
  if (document.getElementById('login-form')) parts.push('login-form');
  if (document.getElementById('signup-form')) parts.push('signup-form');
  var text = document.body ? document.body.innerText.slice(0, 6000) : '';
  var hrefs = Array.from(document.querySelectorAll('a'))
      .map(function(a) { return a.href; }).join(' ');
  return parts.join(' ') + ' ' + text + ' ' + hrefs;
})()
''';

/// FANBOX's own home: where its sign-in (with the same Pixiv
/// account) happens during the family capture.
const String fanboxHomeUrl = 'https://www.fanbox.cc/';

/// BOOTH's own home, same idea as [fanboxHomeUrl].
const String boothHomeUrl = 'https://booth.pm/en/';

const String pixivChallengeHelp =
    'Pixiv answered with a bot check instead of content. '
    'Public guest browsing is not login-forced, but Pixiv can '
    'challenge this device/network; sign in on the website '
    '(Edit account → Website session) so the app carries '
    'your session, then try again.';

/// §660: Referer of the page that issues a Pixiv ajax read
/// (HAR pixiv-discovery.har, desktop Linux): Discovery ajax
/// is issued from /discovery (novels from
/// /novel/discovery), search from /tags/<word>, ranking
/// from /ranking.php. A bare home Referer plus an Android
/// UA from Linux desktop is a fingerprint Pixiv challenged
/// for the Anonymous identity while the same public
/// Discovery answered 200 in the desktop browser.
String pixivAjaxReferer(String path) {
  if (path.startsWith('/ajax/discovery/novels')) {
    return '$pixivBaseUrl/novel/discovery?mode=all';
  }
  if (path.startsWith('/ajax/discovery/')) {
    return '$pixivBaseUrl/discovery';
  }
  if (path.startsWith('/ajax/search/')) {
    final String word = path.split('/').last;
    return '$pixivBaseUrl/tags/$word';
  }
  if (path == '/ranking.php' || path.startsWith('/ajax/ranking/')) {
    return '$pixivBaseUrl/ranking.php';
  }
  if (path.startsWith('/ajax/illust/new')) {
    return '$pixivBaseUrl/new_illust.php';
  }
  if (path.startsWith('/ajax/novel/new')) {
    return '$pixivBaseUrl/novel/new.php';
  }
  return '$pixivBaseUrl/';
}

/// Challenge wording when a session IS saved: never tell the
/// user to sign in as if there were none (Okami 2026-12-11,
/// Pixiv feed cards). The saved session may need refreshing
/// because its browser check expired.
const String pixivChallengeWithSessionHelp =
    'Pixiv answered with a bot check even with your saved '
    'session. Refresh the Pixiv website session (Edit '
    'account → Website session) and try again.';

const String pixivSessionHelp =
    'That needs a Pixiv sign-in. Open this account, tap Edit, '
    'then "Website session", and sign in on the website.';

/// White socks tag Okami pointed at on Pixiv (2026-12-12).
/// It is NOT a minor signal by itself and never a hard
/// prohibited entry: safe works keep showing. It is seeded
/// as an editable local Pixiv denylist entry scoped to
/// non-safe ratings (`-rating:s`, same form as e621's
/// `young -rating:s`), so sexual/R-18 works carrying it
/// are hidden by the personal denylist, and a sexual work
/// that also carries a real minor signal is already hard
/// prohibited. Deleting the entry in Settings → Blacklist
/// removes it for good; nothing is written to the Pixiv
/// account.
const String pixivWhiteSocksTag = '白袜';
const String pixivWhiteSocksDenylistEntry = '白袜 -rating:s';

/// Whether [host] (a full URL or bare hostname) is Pixiv.
bool isPixivHost(String host) => _normalizedHostName(host) == 'pixiv.net';

/// Whether [host] is the Pixiv R-18 only source variant.
bool isPixivR18Host(String host) {
  if (!isPixivHost(host)) return false;
  final Uri? uri = Uri.tryParse(host.trim());
  return uri != null && uri.path.replaceAll(RegExp(r'/+$'), '') == '/r18';
}

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

Map<String, String> _parseCookieHeader(String? header) {
  final Map<String, String> result = {};
  if (header == null || header.isEmpty) return result;
  for (final String pair in header.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    if (name.isEmpty) continue;
    result[name] = pair.substring(split + 1).trim();
  }
  return result;
}

/// Union of two family jars, [incoming] winning per cookie
/// name; empty incoming values never erase a stored cookie.
/// A Pixiv-only reconnect harvests no BOOTH/FANBOX cookie,
/// and propagating that jar verbatim wiped the BOOTH plaza
/// session off the BOOTH identity (phone 2026-12-12:
/// Favorites 401 right after §95/§109). Each service's own
/// session survives a sibling's reconnect.
String? mergePixivFamilyCookieHeaders(String? existing, String? incoming) {
  final Map<String, String> jar = _parseCookieHeader(existing);
  for (final MapEntry<String, String> entry in _parseCookieHeader(
    incoming,
  ).entries) {
    if (entry.value.isNotEmpty) jar[entry.key] = entry.value;
  }
  if (jar.isEmpty) return null;
  return jar.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
}

/// Headers for a FANBOX read, merged across every saved
/// Pixiv-family identity (§137): picking ONE identity let
/// a stale/guest FANBOXSESSID on the first row shadow the
/// good one saved on another, and a jar missing the
/// cookie entirely read as "need a sign-in" even after
/// reconnecting. The FANBOX identity's own cookie wins,
/// then Pixiv's, then BOOTH's; the browser agent follows
/// the same priority.
Map<String, String>? mergedFanboxSessionHeaders(
  List<({String host, Map<String, String>? headers})> identities,
) {
  int rank(String host) => isFanboxHost(host) ? 2 : (isPixivHost(host) ? 1 : 0);
  final List<({String host, Map<String, String>? headers})> family = [
    for (final identity in identities)
      if (isPixivHost(identity.host) ||
          _normalizedHostName(identity.host) == 'booth.pm' ||
          isFanboxHost(identity.host))
        identity,
  ]..sort((a, b) => rank(a.host).compareTo(rank(b.host)));
  if (family.isEmpty) return null;
  String? cookie;
  String? userAgent;
  String? webStorage;
  for (final identity in family) {
    cookie = mergePixivFamilyCookieHeaders(
      cookie,
      _storedCookieHeader(identity.headers),
    );
    final String? agent = identity.headers?['X-Philomena-User-Agent'];
    if (agent != null && agent.isNotEmpty) userAgent = agent;
    // §1318 (Okami 2026-12-31 18:02 CST, PC log): hidden
    // FANBOX legs seeded=0 storage=0 on Home/Follows.
    // §1279 seeds FANBOXSESSID + saved storage, but this
    // merge — the only headers the Feeds surfaces pass —
    // dropped the storage header entirely, so storage
    // was 0 by construction. Carry it (same rank order:
    // FANBOX identity wins), literal name like pawpalz
    // (customHostWebStorageSessionHeader, no import cycle).
    for (final MapEntry<String, String> entry
        in (identity.headers ?? const {}).entries) {
      if (entry.key.toLowerCase() == 'x-fluffyhoof-web-storage-session' &&
          entry.value.isNotEmpty) {
        webStorage = entry.value;
      }
    }
  }
  return {
    if (cookie != null) 'Cookie': cookie,
    if (userAgent != null) 'X-Philomena-User-Agent': userAgent,
    if (webStorage != null) 'x-fluffyhoof-web-storage-session': webStorage,
  };
}

/// §1329 log amendment (Okami, 2026-12-31 19:14 CST, PC
/// build §1310–§1321): BOOTH Confirm saved the plaza
/// session (`SessionSave outcome=saved`, plaza name in
/// page) yet seconds later Favorites/like hidden legs
/// seeded=0, Dio answered 401/422, and SessionDetect
/// still said stored=absent. The jar can sit under BOTH
/// `Cookie` (family sync/heal in the identity database)
/// and `cookie` (desktop saver, HttpHeaders.cookieHeader)
/// at once; a first-match reader then returns whichever
/// stale jar was inserted first — the one without the
/// plaza session — and the just-saved session is
/// invisible to every leg. Merge every cookie-cased
/// entry (later non-empty value wins per name) so a
/// duplicated row heals on read, no re-login needed.
String? pixivFamilyStoredCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  String? merged;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') {
      merged = mergePixivFamilyCookieHeaders(merged, entry.value);
    }
  }
  return merged;
}

String? _storedCookieHeader(Map<String, String>? headers) =>
    pixivFamilyStoredCookieHeader(headers);

/// Normalizes a captured `PHPSESSID` value without corrupting it.
///
/// Some WebView cookie jars hand the signed value back with its
/// separator percent-encoded (`4242%5Ftoken`). Decode exactly
/// that one separator so the signed `<userId>_<token>` shape is
/// recognizable and storable. Do not percent-decode the whole
/// value: a token may legitimately contain `%XX` sequences, and
/// decoding them (or decoding a double-encoded value twice)
/// would store a different cookie from the one Pixiv issued.
/// Surrounding quotes a jar may add are not part of the value.
String normalizePixivSessionCookieValue(String value) {
  String normalized = value.trim();
  if (normalized.length >= 2 &&
      normalized.startsWith('"') &&
      normalized.endsWith('"')) {
    normalized = normalized.substring(1, normalized.length - 1).trim();
  }
  final RegExpMatch? encoded = RegExp(
    r'^(\d+)%5f(.+)$',
    caseSensitive: false,
  ).firstMatch(normalized);
  if (encoded != null) {
    return '${encoded.group(1)}_${encoded.group(2)}';
  }
  return normalized;
}

/// Whether [value] is a signed-in `PHPSESSID`
/// (`<userId>_<token>`), after [normalizePixivSessionCookieValue].
bool isSignedPixivSessionCookieValue(String? value) {
  if (value == null) return false;
  return RegExp(r'^\d+_.+').hasMatch(normalizePixivSessionCookieValue(value));
}

/// The stored `PHPSESSID` value, or null.
String? pixivSessionCookie(Map<String, String>? headers) {
  final String? value = _parseCookieHeader(
    _storedCookieHeader(headers),
  )['PHPSESSID'];
  if (value == null || value.isEmpty) return null;
  final String normalized = normalizePixivSessionCookieValue(value);
  return normalized.isEmpty ? null : normalized;
}

/// Whether [headers] carry a signed-in Pixiv website session:
/// a `PHPSESSID` in the signed `<userId>_<token>` shape. Pixiv
/// mints a guest `PHPSESSID` too; counting it showed a guest
/// capture as connected and sent R18/bookmark reads out with a
/// session that proves nothing.
bool hasPixivSession(Map<String, String>? headers) =>
    isSignedPixivSessionCookieValue(pixivSessionCookie(headers));

/// Cloudflare transport cookies a Pixiv capture may carry. They
/// are bound to the exact host that minted them (and to the
/// browser agent/IP that solved the check): a `cf_clearance`
/// minted on accounts.pixiv.net presented to www.pixiv.net is
/// not a clearance at all, and Cloudflare answers the replay
/// with a fresh bot check — while a guest request carrying no
/// clearance passes (phone evidence 2026-12-08: guest loads,
/// signed-in fails immediately after "Website session saved";
/// Pixiv's www had issued no clearance of its own, so the saved
/// one could only have come from the accounts harvest).
const Set<String> pixivTransportCookieNames = {'cf_clearance', '__cf_bm'};

/// Browser agent for Pixiv reads with no captured WebView
/// agent: the app agent with browser-shaped headers is a
/// contradiction Cloudflare answers with a bot check (the
/// WildDream/BOOTH lesson, phone 2026-12-11).
const String pixivBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

/// Only the signed `PHPSESSID` from [header], or null. The
/// family jar also carries every non-session cookie the
/// capture harvested (accounts/FANBOX/BOOTH origins), and
/// all of them travel to pixiv.net today; a stale one can
/// be the challenged fingerprint even after the Cloudflare
/// transport strip (Pixiv feed Mine/Following bot check,
/// phone 2026-12-11). Last signed retry before giving up;
/// the stored jar is never rewritten from this alone.
String? pixivSessionOnlyCookieHeader(String? header) {
  final String? session = _parseCookieHeader(header)['PHPSESSID'];
  if (!isSignedPixivSessionCookieValue(session)) return null;
  return 'PHPSESSID=$session';
}

/// §1278 (Okami 2026-12-31 10:00 CST, PC build
/// §1266–§1275: «Y los likes aun no funcionan en
/// pixiv, igual hay que checar por que dejaron de
/// funcionar desde hace varias builds», bot check
/// toast): seed map for the hidden Pixiv write leg.
/// §1139/§1161/§1206 seeded the whole family jar —
/// including a `cf_clearance` minted on
/// accounts.pixiv.net, which the transport notes
/// above prove Cloudflare answers with a fresh bot
/// check on www, plus FANBOX/BOOTH cookies www
/// never issued. Dio reads already retry
/// session-only for exactly this; the hidden leg
/// never did, so it stood on the interstitial and
/// the Dio bot-check error resurfaced. Seed only
/// the signed session (normalized); the top-level
/// navigation mints its own www clearance.
Map<String, String> pixivHiddenSeedCookies(Map<String, String>? headers) {
  final String? session = pixivSessionCookie(headers);
  if (!isSignedPixivSessionCookieValue(session)) return const {};
  return {'PHPSESSID': session!};
}

/// §1300 (Okami 2026-12-31 13:00 CST, PC build
/// §1286–§1299: «pixiv sigue dando error al dar
/// like», bot check toast): §1278 session-only
/// seed alone still stands on the interstitial
/// when the headless window cannot mint a fresh
/// www clearance (Tumblr §1286 lesson, swept
/// nhentai §1298/TMOHentai §1299, Pixiv never
/// got the retry). Attempts: session-only first;
/// only on failure, session + stored transport
/// cookies — never the whole family jar, whose
/// FANBOX/BOOTH cookies www never issued stay
/// out (§1278). Guest seeds nothing.
List<Map<String, String>> pixivHiddenSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> sessionOnly = pixivHiddenSeedCookies(headers);
  if (sessionOnly.isEmpty) return const [{}];
  final Map<String, String> jar = _parseCookieHeader(
    _storedCookieHeader(headers),
  );
  final Map<String, String> withTransport = {
    ...sessionOnly,
    for (final String name in pixivTransportCookieNames)
      if ((jar[name] ?? '').isNotEmpty) name: jar[name]!,
  };
  return [
    sessionOnly,
    if (withTransport.length != sessionOnly.length) withTransport,
  ];
}

/// §1279 (Okami 2026-12-31 10:08 CST, PC build
/// §1266–§1275: Pixiv/BOOTH failing, FANBOX New/
/// Follows also Reconnect while Recommended guest
/// loads): seed map for the hidden FANBOX legs.
/// The signed reads ran the hidden fetcher/reader
/// with NO seed at all — on PC that window is born
/// guest (§1161), so New/Follows fell to Reconnect
/// whenever the Dio cookie was missing/rejected,
/// while guest Recommended/search kept loading.
/// Writes seeded the whole family jar (§1278 twin:
/// accounts clearance + Pixiv/BOOTH cookies FANBOX
/// never issued). Seed only FANBOXSESSID; the
/// top-level navigation mints its own clearance.
/// Guest/missing seeds nothing, never invented.
Map<String, String> fanboxHiddenSeedCookies(Map<String, String>? headers) {
  final String? session = _parseCookieHeader(
    _storedCookieHeader(headers),
  )['FANBOXSESSID'];
  if (session == null || session.isEmpty) return const {};
  return {'FANBOXSESSID': session};
}

/// [header] without the Cloudflare transport cookies, or null
/// when it carries none (nothing to strip). The session cookie
/// and every other cookie stay exactly as stored.
String? cookieHeaderWithoutPixivTransport(String? header) {
  final Map<String, String> cookies = _parseCookieHeader(header);
  if (!pixivTransportCookieNames.any(cookies.containsKey)) return null;
  cookies.removeWhere(
    (name, value) => pixivTransportCookieNames.contains(name),
  );
  if (cookies.isEmpty) return '';
  return cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// Merges the `Set-Cookie` values of a Pixiv response into the
/// stored `Cookie` header, keeping only the session and
/// transport cookies. Returns the new header, or null when
/// nothing refreshable changed.
///
/// Only refreshes a session the app already holds: without a
/// signed-in `PHPSESSID` stored, an incoming one is a guest
/// mint, not a rotation. A rotated `PHPSESSID` must stay the
/// same user's signed value — a guest mint or another user's
/// session never overwrites the stored one.
String? refreshPixivSessionCookies(
  String? currentCookieHeader,
  List<String>? setCookieValues,
) {
  if (setCookieValues == null || setCookieValues.isEmpty) return null;
  final Map<String, String> cookies = _parseCookieHeader(currentCookieHeader);
  final String? currentSession = cookies['PHPSESSID'];
  if (!isSignedPixivSessionCookieValue(currentSession)) return null;
  final String currentUserId = normalizePixivSessionCookieValue(
    currentSession!,
  ).split('_').first;
  bool changed = false;
  for (final String raw in setCookieValues) {
    final int split = raw.indexOf('=');
    if (split <= 0) continue;
    final String name = raw.substring(0, split).trim();
    if (name != 'PHPSESSID' && !pixivTransportCookieNames.contains(name)) {
      continue;
    }
    final String rest = raw.substring(split + 1);
    final int end = rest.indexOf(';');
    String value = (end < 0 ? rest : rest.substring(0, end)).trim();
    if (value.isEmpty) continue;
    if (name == 'PHPSESSID') {
      value = normalizePixivSessionCookieValue(value);
      if (!isSignedPixivSessionCookieValue(value) ||
          value.split('_').first != currentUserId) {
        continue;
      }
    }
    if (cookies[name] != value) {
      cookies[name] = value;
      changed = true;
    }
  }
  if (!changed) return null;
  return cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// The numeric Pixiv user id embedded in a signed-in
/// `PHPSESSID` (`<userId>_<token>`), or null for a guest/foreign
/// value. Bookmarks need the id; the identity username is the
/// fallback the caller may use.
int? pixivUserIdFromSession(Map<String, String>? headers) {
  final String? value = pixivSessionCookie(headers);
  if (value == null) return null;
  final int split = value.indexOf('_');
  if (split <= 0) return null;
  return int.tryParse(value.substring(0, split));
}

/// Whether captured cookie names include the session cookie.
/// Presence alone never proves a login (see
/// [pixivCaptureProof]): Pixiv mints a `PHPSESSID` for
/// guests too, and the jar keeps the old session on purpose.
bool pixivCaptureHasSession(Iterable<String> presentCookieNames) =>
    presentCookieNames.contains('PHPSESSID');

/// Extracts the signed-in user's pixivId from a Pixiv page's
/// `#__NEXT_DATA__` payload (`userData.self.pixivId`), or null
/// when the page is a guest/challenge page. This is the login
/// proof: a guest page carries the signup form and no self user.
String? pixivLoggedInUserId(String html) {
  final RegExpMatch? match = RegExp(
    r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  try {
    final Object? decoded = match == null ? null : jsonDecode(match.group(1)!);
    if (decoded is! Map) throw const FormatException('no self user');
    final Object? props = decoded['props'];
    if (props is! Map) throw const FormatException('no self user');
    final Object? pageProps = props['pageProps'];
    if (pageProps is! Map) throw const FormatException('no self user');
    final Object? serialized = pageProps['serverSerializedPreloadedState'];
    final Object? state = serialized is String
        ? jsonDecode(serialized)
        : serialized;
    if (state is! Map) throw const FormatException('no self user');
    final Object? userData = state['userData'];
    if (userData is! Map) throw const FormatException('no self user');
    final Object? self = userData['self'];
    if (self is! Map) throw const FormatException('no self user');
    final Object? pixivId = self['pixivId'];
    if (pixivId is String && pixivId.trim().isNotEmpty) {
      return pixivId.trim();
    }
    if (pixivId is num) return pixivId.toInt().toString();
    final Object? id = self['id'];
    if (id is String && id.trim().isNotEmpty) return id.trim();
    if (id is num) return id.toInt().toString();
  } on FormatException {
    // Fall through to the marker scan below.
  }
  // Phone evidence 2026-12-07: the signed-in mobile home
  // carries no userData.self the strict walk finds, so the
  // check stayed dark. Scan for a self/current-user object
  // naming its id (spacing varies; author pixivIds elsewhere
  // in the page must not count).
  for (final RegExp pattern in [
    RegExp(r'"self"\s*:\s*\{[^}]*"pixivId"\s*:\s*"?(\d+)'),
    RegExp(r'"self"\s*:\s*\{[^}]*"id"\s*:\s*"?(\d+)'),
    RegExp(r'"currentUser"\s*:\s*\{[^}]*"id"\s*:\s*"?(\d+)'),
    RegExp(r'"userData"\s*:\s*\{[^}]*"pixivId"\s*:\s*"?(\d+)'),
  ]) {
    final String? id = pattern.firstMatch(html)?.group(1);
    if (id != null && id.isNotEmpty) return id;
  }
  return null;
}

/// Whether a Pixiv home page proves the stored session is signed
/// in. The page naming the same user is the strongest proof, but
/// the signed-in mobile/SPA home does not always carry a
/// `userData.self` id the strict walk can find (phone evidence
/// 2026-12-08: the capture check lit on "Latest works for you",
/// then availability rejected the saved session for naming no
/// id and asked for sign-in again). Signed-in markers therefore
/// prove it too; a page naming a different user, a login/signup
/// form, or a bot check never does.
bool pixivHomeProvesSession(String html, {int? sessionUserId}) {
  if (isPixivChallengeHtml(html)) return false;
  final String? pageUserId = pixivLoggedInUserId(html);
  if (pageUserId != null) {
    return sessionUserId == null || pageUserId == sessionUserId.toString();
  }
  final String lower = html.toLowerCase();
  // Signed-in markers win over hidden login-form markup the SPA
  // payload can carry while showing the signed-in home.
  if (lower.contains('latest works for you') ||
      lower.contains('/logout') ||
      lower.contains('mypage')) {
    return true;
  }
  return false;
}

/// Whether a capture page proves a fresh Pixiv login: the session
/// cookie is present AND the loaded page names the signed-in user
/// (and is not the signup/login form). Without that proof the
/// WebView stays open — saving on cookie presence alone would
/// store the guest mint or the stale session and close before the
/// user can sign in (the FurAffinity lesson).
bool pixivCaptureProof({
  required Iterable<String> presentCookieNames,
  required String pageHtml,
}) {
  if (!pixivCaptureHasSession(presentCookieNames)) return false;
  if (pageHtml.contains('signup-form')) return false;
  return pixivLoggedInUserId(pageHtml) != null;
}

/// Whether a Pixiv capture is complete enough to enable the manual
/// save check: the page names the signed-in user, the captured
/// `PHPSESSID` is that same user's signed-in value
/// (`<userId>_<token>`, never a guest mint or a stale session for
/// somebody else). The name-only proof above fired before the page's
/// confirmation elements and clearance settled: the capture saved
/// and closed itself, and the stored session then failed with an
/// expired browser check. Nothing saves automatically anymore —
/// this only lights the check button, and the tap re-verifies it.
bool pixivCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
}) {
  final String lower = pageHtml.toLowerCase();
  if (isPixivChallengeHtml(pageHtml)) return false;
  final String? rawSession = cookies['PHPSESSID'];
  if (rawSession == null) return false;
  // The WebView jar may hand the value back with only its
  // separator encoded (`4242%5Ftoken`): normalize that one
  // separator before judging its shape, never the whole token.
  final String session = normalizePixivSessionCookieValue(rawSession);
  final int split = session.indexOf('_');
  if (split <= 0) return false;
  final String sessionUserId = session.substring(0, split);
  if (int.tryParse(sessionUserId) == null) return false;
  // The signed `<userId>_<token>` cookie is itself the login
  // proof: Pixiv only mints that shape for a signed-in user,
  // while guests get an opaque mint. Requiring page markers on
  // top kept the check dark on signed-in pages whose language
  // or SPA shape carried none of them (phone evidence
  // 2026-12-07/08: guest works, sign-in never lights). The page
  // still vetoes: a login/signup form, a bot check, or a page
  // naming a DIFFERENT user keeps the check dark. Saving stays
  // manual — this only lights the button.
  // Signed-in home markers win over form vetoes: the SPA
  // home can carry hidden login-form markup in its payload
  // while showing Latest works for you (phone 2026-12-08).
  final bool signedInMarker =
      lower.contains('latest works for you') ||
      lower.contains('/logout') ||
      lower.contains('mypage');
  if (signedInMarker) return true;
  if (lower.contains('signup-form') ||
      lower.contains('login-form') ||
      lower.contains('type="password"') ||
      lower.contains("type='password'")) {
    return false;
  }
  final String? userId = pixivLoggedInUserId(pageHtml);
  if (userId != null) return userId == sessionUserId;
  return true;
}

/// Whether one Pixiv-family service's OWN capture is ready:
/// same Pixiv account, distinct session per service (Okami
/// 2026-12-11: FANBOX/BOOTH get their own website-session
/// link, not Pixiv's). Pixiv keeps its signed-cookie proof;
/// FANBOX/BOOTH need their own session cookie on their own
/// page, with no login/password form or bot check in front.
/// A Pixiv PHPSESSID alone never proves FANBOX/BOOTH.
bool pixivFamilyServiceCaptureReady({
  required String service,
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
}) {
  if (service == 'pixiv') {
    return pixivCaptureSessionReady(cookies: cookies, pageHtml: pageHtml);
  }
  final String host = Uri.tryParse(pageUrl ?? '')?.host.toLowerCase() ?? '';
  final String lower = pageHtml.toLowerCase();
  if (isPixivChallengeHtml(pageHtml) ||
      lower.contains('signup-form') ||
      lower.contains('login-form') ||
      lower.contains('type="password"') ||
      lower.contains("type='password'")) {
    return false;
  }
  return switch (service) {
    // A guest FANBOXSESSID is minted on landing, before any
    // sign-in: cookie presence alone lit the check, saved a
    // guest session, and Follows kept asking to sign in
    // after reconnecting (phone 2026-12-12). The page's own
    // metadata must say signed in (HAR fanbox_home:
    // urlContext.user.isLoggedIn true, context.user.userId).
    'fanbox' =>
      (cookies['FANBOXSESSID'] ?? '').isNotEmpty &&
          (host == 'fanbox.cc' || host.endsWith('.fanbox.cc')) &&
          fanboxPageSignedIn(pageHtml),
    // §1259: guest plaza cookie + "Sign In" nav never
    // lights Confirm; the page must prove sign-in.
    'booth' =>
      cookies.entries.any(
            (entry) =>
                entry.value.isNotEmpty && isBoothSessionCookieName(entry.key),
          ) &&
          (host == 'booth.pm' || host.endsWith('.booth.pm')) &&
          boothPageSignedIn(pageHtml),
    _ => false,
  };
}

/// The CSRF token a Pixiv page carries, needed as
/// `x-csrf-token` for bookmark writes. §937 (Okami
/// 2026-12-23, Android, after Reconnect): the strict
/// `__NEXT_DATA__` -> `api.token` walk was the only shape
/// read, so a signed-in page carrying the token in any
/// other embedding (escaped JSON, `csrfToken`, meta)
/// read as "session expired" and the like could never
/// proceed. Read every embedding the site uses; the
/// caller still proves the page names this session.
String? pixivCsrfToken(String html) {
  final RegExpMatch? match = RegExp(
    r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  try {
    final Object? decoded = match == null ? null : jsonDecode(match.group(1)!);
    final String? nested = _pixivTokenIn(decoded, 0);
    if (nested != null) return nested;
  } on FormatException {
    // Fall through to the marker scan below.
  }
  for (final RegExp pattern in [
    RegExp(r'"api"\s*:\s*\{[^}]*"token"\s*:\s*"([^"]+)"'),
    RegExp(r'\\"api\\"\s*:\s*\{[^}]*\\"token\\"\s*:\s*\\"([^"\\]+)'),
    RegExp(r'"csrfToken"\s*:\s*"([^"]+)"'),
    RegExp(r'\\"csrfToken\\"\s*:\s*\\"([^"\\]+)'),
    RegExp(
      r'<meta[^>]*name="csrf-token"[^>]*content="([^"]+)"',
      caseSensitive: false,
    ),
    RegExp(
      r'<meta[^>]*content="([^"]+)"[^>]*name="csrf-token"',
      caseSensitive: false,
    ),
  ]) {
    final String? token = pattern.firstMatch(html)?.group(1)?.trim();
    if (token != null && token.isNotEmpty) return token;
  }
  return null;
}

String? _pixivTokenIn(Object? node, int depth) {
  if (depth > 8) return null;
  if (node is String) {
    final String trimmed = node.trim();
    if (trimmed.startsWith('{')) {
      try {
        return _pixivTokenIn(jsonDecode(trimmed), depth + 1);
      } on FormatException {
        return null;
      }
    }
    return null;
  }
  if (node is Map) {
    final Object? api = node['api'];
    if (api is Map) {
      final Object? token = api['token'];
      if (token is String && token.trim().isNotEmpty) return token.trim();
    }
    final Object? csrf = node['csrfToken'];
    if (csrf is String && csrf.trim().isNotEmpty) return csrf.trim();
    for (final Object? value in node.values) {
      final String? found = _pixivTokenIn(value, depth + 1);
      if (found != null) return found;
    }
  }
  if (node is List) {
    for (final Object? value in node) {
      final String? found = _pixivTokenIn(value, depth + 1);
      if (found != null) return found;
    }
  }
  return null;
}

/// §937: why a Pixiv page did or did not yield a usable
/// CSRF token, as a safe log/banner label. Distinguishes
/// a bot check, a guest page, another user's page and a
/// signed-in page whose token shape was not found, so a
/// failed like names its cause instead of always reading
/// "session expired" after a Reconnect.
String pixivCsrfPageOutcome(String html, {int? sessionUserId}) {
  if (isPixivChallengeHtml(html)) return 'challenge-page';
  final String? pageUser = pixivLoggedInUserId(html);
  if (pageUser != null &&
      sessionUserId != null &&
      pageUser != '$sessionUserId') {
    return 'user-mismatch';
  }
  if (pixivCsrfToken(html) != null) return 'ok';
  if (pixivHomeProvesSession(html, sessionUserId: sessionUserId)) {
    return 'signed-in-no-token';
  }
  return 'guest-page';
}

/// A readable Pixiv failure.
class PixivException implements Exception {
  const PixivException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Pixiv answered a Cloudflare/bot challenge instead of JSON.
///
/// [kind] is a safe diagnostic label (`bot-check`,
/// `challenge-page`, `http-403`) for the banner and the log: it
/// carries the HTTP status and block type only, never cookie
/// names or values, so a screenshot/log Okami sends back says
/// what Pixiv actually answered.
class PixivChallengeException extends PixivException {
  const PixivChallengeException([
    super.message = pixivChallengeHelp,
    this.kind = 'bot-check',
    int? statusCode,
  ]) : super(statusCode: statusCode ?? 403);

  final String kind;

  /// `HTTP 403 · bot-check` style label, safe to show/log.
  String get diagnostic => 'HTTP ${statusCode ?? 403} · $kind';
}

/// The stored session no longer proves a login. Guest browsing
/// still works; R18/bookmarks need sign-in again.
class PixivSessionExpiredException extends PixivException {
  const PixivSessionExpiredException([
    super.message =
        'Your Pixiv session expired. Sign in again on the '
        'website to restore R18 and bookmarks; guest browsing '
        'still works.',
  ]);
}

/// Whether an HTML body is a Cloudflare challenge page.
bool isPixivChallengeHtml(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('challenge-platform') ||
      lower.contains('cf-chl') ||
      lower.contains('attention required');
}

/// Rating name (`s`/`q`/`e`) for a Pixiv `xRestrict` value:
/// 0 all-ages, 1 R18, 2 R18G. Pixiv has no questionable tier, so
/// R18 and R18G both map to explicit.
String pixivRatingName(Object? xRestrict) {
  final int value = xRestrict is num
      ? xRestrict.toInt()
      : int.tryParse(xRestrict?.toString() ?? '') ?? 0;
  return value <= 0 ? 's' : 'e';
}

/// Canonical artwork URL.
String pixivArtworkUrl(int illustId) => '$pixivBaseUrl/artworks/$illustId';

/// Canonical user URL.
String pixivUserUrl(int userId) => '$pixivBaseUrl/users/$userId';

/// Canonical novel (story) URL.
String pixivNovelUrl(int novelId) => '$pixivBaseUrl/novel/show.php?id=$novelId';

/// Canonical collection URL. Collection ids exceed int64
/// (e.g. 67319403105675199155), so they stay strings.
String pixivCollectionUrl(String collectionId) =>
    '$pixivBaseUrl/collections/$collectionId';

/// A parsed Pixiv link: an artwork or a user.
class PixivLink {
  const PixivLink({required this.kind, required this.id, this.collectionId});

  /// `artwork`, `user`, `novel`, `collection` or
  /// `collections-index`.
  final String kind;
  final int id;

  /// Collection id as text (too large for int64); only for
  /// kind `collection`, where [id] is 0.
  final String? collectionId;

  String get url => switch (kind) {
    'user' => pixivUserUrl(id),
    'bookmarks' => '${pixivUserUrl(id)}/bookmarks/artworks',
    'novel-bookmarks' => '${pixivUserUrl(id)}/bookmarks/novels',
    'novel' => pixivNovelUrl(id),
    'collection' => pixivCollectionUrl(collectionId ?? ''),
    'collections-index' => '$pixivBaseUrl/collections',
    'popular-r18' => '$pixivBaseUrl/popular.php?mode=r18',
    'newest-by-users' => '$pixivBaseUrl/new_illust.php',
    'newest-followed' => '$pixivBaseUrl/following',
    'user-artworks' => '${pixivUserUrl(id)}/artworks',
    'user-illustrations' => '${pixivUserUrl(id)}/illustrations',
    'user-manga' => '${pixivUserUrl(id)}/manga',
    'user-novels' => '${pixivUserUrl(id)}/novels',
    _ => pixivArtworkUrl(id),
  };
}

/// Parses a Pixiv artwork/user/novel link (with or without `/en/`
/// locale prefix, query or fragment), or null.
PixivLink? parsePixivLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (!isPixivHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  // Drop a locale prefix (/en/artworks/..., /ja/users/...,
  // /en/collections): at least the locale plus one segment.
  if (segments.length >= 2 &&
      RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first)) {
    segments.removeAt(0);
  }
  // Novels: /novel/show.php?id=<id> (canonical) and the
  // /novel/<id> short form. Series links are not a single
  // readable post, so they do not parse here.
  if (segments.isNotEmpty && segments.first == 'novel') {
    final int? novelId = segments.length >= 2 && segments[1] == 'show.php'
        ? int.tryParse(uri.queryParameters['id'] ?? '')
        : segments.length == 2
        ? int.tryParse(segments[1])
        : null;
    if (novelId == null || novelId <= 0) return null;
    return PixivLink(kind: 'novel', id: novelId);
  }
  // Exclusive NSFW popular section: /popular.php?mode=r18
  // (Okami, 2026-12-10). That page exists only in the phone
  // browser, not on desktop; it resolves in-app to the R-18
  // ranking (read as mobile, see [pixivMobileUserAgent]),
  // the Pixiv R-18 source's Hot, which stays hidden while
  // NSFW is off. The general Hot combines both rankings
  // instead of linking here (Okami 2026-12-11).
  if (segments.length == 1 &&
      segments.first == 'popular.php' &&
      uri.queryParameters['mode'] == 'r18') {
    return const PixivLink(kind: 'popular-r18', id: 0);
  }
  // "Newest by users" (/new_illust.php, HAR 2026-12-10):
  // everyone's newest works — not followed users (that is
  // the separate /following section) and not new accounts.
  if (segments.length == 1 && segments.first == 'new_illust.php') {
    return const PixivLink(kind: 'newest-by-users', id: 0);
  }
  // "Newest followed" (/following, Okami 2026-12-10): new
  // works from followed users — a separate section, not
  // Home (Discovery).
  if (segments.length == 1 && segments.first == 'following') {
    return const PixivLink(kind: 'newest-followed', id: 0);
  }
  // Collections: /collections/<id> — a synthetic pool of
  // works (Okami, 2026-12-10). The id overflows int64.
  if (segments.length >= 2 && segments.first == 'collections') {
    if (!RegExp(r'^\d+$').hasMatch(segments[1])) return null;
    return PixivLink(kind: 'collection', id: 0, collectionId: segments[1]);
  }
  // Collections index: /collections ("All collections", the
  // reference Okami passed 2026-12-11) and /collection (the
  // Collection Feature landing page) — both open the Pools
  // page, which is the Collections index. Neither carries an id.
  if (segments.length == 1 &&
      (segments.first == 'collections' || segments.first == 'collection')) {
    return const PixivLink(kind: 'collections-index', id: 0);
  }
  if (segments.length < 2) return null;
  final int? id = int.tryParse(segments[1]);
  if (id == null || id <= 0) return null;
  // Profile bookmarks: /users/<id>/bookmarks/artworks (and
  // /novels) — that user's bookmarked works, read through
  // the bookmarks ajax with the identity's session.
  if (segments.first == 'users' &&
      segments.length >= 3 &&
      segments[2] == 'bookmarks') {
    return PixivLink(
      kind: segments.length >= 4 && segments[3] == 'novels'
          ? 'novel-bookmarks'
          : 'bookmarks',
      id: id,
    );
  }
  // Profile "Show more" (Okami 2026-12-10, HAR
  // pixiv-user-show-more.har): the profile preview is not
  // the full gallery; Show more goes to the gallery split
  // by section (/users/<id>/artworks, /illustrations,
  // /manga, /novels). In-app that is the author search,
  // with the section as the work-type chip.
  if (segments.first == 'users' && segments.length >= 3) {
    return switch (segments[2]) {
      'artworks' => PixivLink(kind: 'user-artworks', id: id),
      'illustrations' => PixivLink(kind: 'user-illustrations', id: id),
      'manga' => PixivLink(kind: 'user-manga', id: id),
      'novels' => PixivLink(kind: 'user-novels', id: id),
      _ => PixivLink(kind: 'user', id: id),
    };
  }
  return switch (segments.first) {
    'artworks' => PixivLink(kind: 'artwork', id: id),
    'users' => PixivLink(kind: 'user', id: id),
    _ => null,
  };
}

/// Multi-page works: page 0 is the illust itself (its real id);
/// page N>0 gets a synthetic child id so the one-Post-one-image
/// model and the relationships strip can address each page.
/// Illust ids are far below 10^12, so `id * 1000 + page` cannot
/// collide with a real illust id for any plausible page count
/// (< 1000 pages).
int pixivPagePostId(int illustId, int page) =>
    page <= 0 ? illustId : illustId * 1000 + page;

/// Decodes a synthetic page id back to (illustId, page), or null
/// when [postId] is a plain illust id. A plain id is only
/// treated as a page id when it is implausibly large for an
/// illust (> 10^11) — real ids stay well under that.
({int illustId, int page})? pixivDecodePagePostId(int postId) {
  if (postId <= 100000000000) return null;
  final int page = postId % 1000;
  if (page <= 0) return null;
  return (illustId: postId ~/ 1000, page: page);
}

/// Novel ids share the numeric space with illust ids, so a
/// novel Post carries a synthetic id far above both real ids
/// and multi-page child ids (illust * 1000 + page stays below
/// 10^12 for any plausible illust id).
const int pixivNovelPostIdOffset = 900000000000;

int pixivNovelPostId(int novelId) => pixivNovelPostIdOffset + novelId;

/// Decodes a synthetic novel post id, or null for artwork ids.
int? pixivDecodeNovelPostId(int postId) =>
    postId > pixivNovelPostIdOffset ? postId - pixivNovelPostIdOffset : null;

/// What a Pixiv search query asks for.
enum PixivQueryKind {
  home,
  newestFollowed,
  newestByUsers,
  legacyR18,
  ranking,
  search,
  author,
  bookmarks,
  artwork,
  pages,
  novels,
}

class PixivSearchQuery {
  const PixivSearchQuery({
    required this.kind,
    this.word = '',
    this.mode = 'all',
    this.order = 'date_d',
    this.userId,
    this.illustId,
    this.novelBookmarks = false,
    this.workType = 'all',
    this.r18Ranking = false,
    this.r18Section,
    this.bookmarkTag,
    this.bookmarkPrivate = false,
    this.newestByUsers = false,
    this.newestFollowed = false,
    this.ranking = false,
  });

  final PixivQueryKind kind;

  /// Search word(s) for [PixivQueryKind.search].
  final String word;

  /// Pixiv search mode: `all`, `safe` or `r18`.
  final String mode;

  /// Pixiv order: `date_d`, `date` or `popular_d`.
  final String order;

  final int? userId;
  final int? illustId;

  /// Novels kind only: [userId] is a bookmarks owner
  /// (`fav:<id> type:reading`), not an author.
  final bool novelBookmarks;

  /// Pixiv work category: `all`, `illust` (Illustrations),
  /// `manga` or `ugoira`. The mobile R-18 page (Okami
  /// 2026-12-10, iPhone SE view) shows Illustrations / Manga /
  /// Ugoira / Novels; they map to the existing Gallery chips
  /// Image / Image / Video / Reading — no new Gallery
  /// category. Word search sends it as the advanced-search
  /// `type`, the empty query as ranking `content`, and author /
  /// bookmark lists keep only the matching `illustType`.
  final String workType;

  /// Ugoira only (the Gallery Video chip, `type:video`).
  bool get ugoira => workType == 'ugoira';

  /// Mobile R-18 tab (`pixiv:r18-new`, `pixiv:r18-following`,
  /// `pixiv:r18-rankings`): `new`, `following` or `rankings`.
  /// Popular is the Pixiv R-18 source's Hot, not its Home
  /// (that is Discovery with mode=r18). Rankings reads the
  /// existing daily R-18 ranking contract; New/Following have
  /// no verified contract yet and need a mobile HAR.
  final String? r18Section;

  /// Ranking kind only: the exclusive NSFW popular section
  /// (`popular.php?mode=r18`, Okami 2026-12-10), a phone-
  /// browser-only page read as the daily R-18 ranking with a
  /// mobile agent. Only while NSFW is on and signed in. The
  /// general Hot does not use this alone: with NSFW on it
  /// combines `daily` and `daily_r18` (Okami 2026-12-11).
  final bool r18Ranking;

  /// Bookmarks kind only: a favourite (bookmark) tag filter
  /// (`favtag:<tag>`), sent as the bookmarks ajax `tag`
  /// parameter. [bookmarkPrivate] reads the private list
  /// (`rest=hide`) instead of the public one.
  final String? bookmarkTag;
  final bool bookmarkPrivate;

  /// "Newest by users" (`pixiv:newest-by-users`, the
  /// /new_illust.php section, HAR 2026-12-10): everyone's
  /// newest works via /ajax/illust/new (type illust|manga,
  /// r18 flag, lastId cursor) or /ajax/novel/new for
  /// novels. Distinct from newest *followed*
  /// (`pixiv:newest-followed`, /following), which reads
  /// /ajax/follow_latest/illust|novel — newest from users
  /// the account follows (Okami 2026-12-10).
  final bool newestByUsers;

  /// "Newest followed" (`pixiv:newest-followed`, the
  /// /following section): newest works from followed users
  /// only, via /ajax/follow_latest/illust (artworks) or
  /// /ajax/follow_latest/novel (novels). A separate section
  /// from Home, which is Discovery (Okami 2026-12-10).
  /// Followed has the site's three modes (Okami 2026-12-11):
  /// /following (combined, ajax `mode=all`), /following?mode=safe
  /// (only safe) and /following?mode=r18 (only NSFW) — the
  /// ajax takes the same `mode`, which already flows from the
  /// query: NSFW off appends `rating:s` (safe), NSFW on leaves
  /// `all` (combined), the R-18 source forces `r18`. Only
  /// `mode=all` is HAR-verified on the ajax
  /// (pixiv-newest-followed.har); `safe`/`r18` there are by
  /// analogy with the page params, to confirm on the phone.
  final bool newestFollowed;

  /// Novels kind only: Hot (`order:rank` + `type:reading`)
  /// reads the novels ranking (`/ajax/ranking/novel`,
  /// HAR pixiv-rankings-novel.har 2026-12-10) instead of
  /// Discovery novels — Hot uses the ranking of the chip's
  /// format (Okami 2026-12-11): image, video (ugoira) and
  /// writing (novels) each have their own ranking.
  final bool ranking;
}

/// Query token for a Pixiv favourite tag in Favorites:
/// `favtag:<percent-encoded tag>` (public) or
/// `favtagp:<percent-encoded tag>` (private). Encoding keeps
/// tags with spaces/colons one token.
String pixivFavouriteTagToken(String tag, {bool private = false}) =>
    '${private ? 'favtagp' : 'favtag'}:${Uri.encodeComponent(tag)}';

/// Translates an e621-style tag query to a Pixiv request.
///
/// - Empty: Home is Discovery (`/ajax/discovery/artworks`,
///   HAR pixiv-discovery.har 2026-12-10) for signed-in and
///   guest alike — not the followed-users feed and not the
///   index-base street mix (`POST /ajax/street/v2/main`,
///   which does not show NSFW). In the R-18 source,
///   Discovery reads `mode=r18`. `order:rank` alone: Hot —
///   the daily ranking, combined with the daily R-18
///   ranking when NSFW is on (Okami 2026-12-11; Pixiv
///   keeps one ranking per mode, so they are interleaved,
///   never a single mixed ranking). HAR pixiv-home.har
///   2026-12-10.
/// - `user:<id>` / `uploader:<id>`: that author's works. Pixiv
///   authors are numeric; a non-numeric name falls back to a
///   word search for the name.
/// - `fav:<id>`: that user's public bookmarks.
/// - `fav:<id> favtag:<tag>`: bookmarks under one favourite
///   tag (`favtagp:` for a private tag).
/// - `id:<n>`: the single artwork.
/// - `parent:<id>`: the artwork's pages (children), reading
///   order.
/// - `rating:s` → safe mode; `rating:q`/`rating:e` → r18 mode
///   (Pixiv has no questionable tier); `-rating:e` → safe.
/// - `order:score`/`order:favcount` → popular; `order:id` →
///   oldest first.
/// - `type:reading` (the Gallery Reading chip): novels —
///   word search, author novels with `user:<id>`, discovery
///   when empty. Other `type:` values stay artwork search.
/// - `type:video` / `type:ugoira` (the Gallery Video chip):
///   ugoira only — Pixiv hides this behind advanced search
///   (Okami, 2026-12-10). `type:image`/`type:illust` is
///   Illustrations and `type:manga` is Manga, the other
///   mobile R-18 categories, both under the Image chip.
/// - `pixiv:r18-new` / `pixiv:r18-following` /
///   `pixiv:r18-rankings`: the mobile R-18 tabs beside
///   Popular (the R-18 home).
/// - `pixiv:newest-by-users`: everyone's newest works
///   (/new_illust.php); `pixiv:newest-followed`: newest
///   from followed users (/following, /ajax/follow_latest)
///   — a separate section, not Home.
/// - Other terms join as search words (underscores become
///   spaces, `-term` stays an exclusion, `~` OR is dropped,
///   unknown metatags are dropped).
PixivSearchQuery pixivSearchQuery(String tags, {bool r18Only = false}) {
  String mode = 'all';
  String order = 'date_d';
  final List<String> words = [];
  int? authorId;
  int? favId;
  int? artworkId;
  int? parentId;
  bool novels = false;
  String workType = 'all';
  String? r18Section;
  bool r18Ranking = false;
  bool orderRank = false;
  String? bookmarkTag;
  bool bookmarkPrivate = false;
  bool newestByUsers = false;
  bool newestFollowed = false;

  for (final String raw in tags.split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw;
    bool negated = false;
    if (token.startsWith('-')) {
      negated = true;
      token = token.substring(1);
    } else if (token.startsWith('~')) {
      token = token.substring(1);
    }
    if (token.isEmpty) continue;
    final int colon = token.indexOf(':');
    if (colon > 0) {
      final String name = token.substring(0, colon);
      final String value = token.substring(colon + 1);
      switch (name) {
        case 'rating':
          if (negated) {
            if (value == 'e' || value == 'q') mode = 'safe';
          } else if (value == 's') {
            mode = 'safe';
          } else if (value == 'q' || value == 'e') {
            mode = 'r18';
          }
        case 'order':
          switch (value) {
            case 'rank':
              // Hot: daily ranking. With words it stays a
              // word search, as before.
              orderRank = true;
            case 'score' || 'favcount' || 'score_desc':
              order = 'popular_d';
            case 'id' || 'id_asc':
              order = 'date';
            case 'id_desc':
              order = 'date_d';
          }
        case 'user' || 'uploader' || 'artist':
          authorId = int.tryParse(value);
          if (authorId == null && value.isNotEmpty) {
            words.add(value.replaceAll('_', ' '));
          }
        case 'type':
          if (!negated &&
              (value == 'reading' ||
                  value == 'novel' ||
                  value == 'novels' ||
                  value == 'writing')) {
            novels = true;
          }
          if (!negated && (value == 'video' || value == 'ugoira')) {
            workType = 'ugoira';
          }
          if (!negated &&
              (value == 'image' ||
                  value == 'illust' ||
                  value == 'illustration' ||
                  value == 'illustrations')) {
            workType = 'illust';
          }
          if (!negated && value == 'manga') workType = 'manga';
        case 'pixiv':
          if (!negated && value == 'popular-r18') r18Ranking = true;
          if (!negated && value == 'r18-new') r18Section = 'new';
          if (!negated && value == 'r18-following') {
            r18Section = 'following';
          }
          if (!negated && value == 'r18-rankings') {
            r18Section = 'rankings';
            r18Ranking = true;
          }
          if (!negated && value == 'newest-by-users') {
            newestByUsers = true;
          }
          if (!negated && value == 'newest-followed') {
            newestFollowed = true;
          }
        case 'fav':
          favId = int.tryParse(value);
        case 'favtag' || 'favtagp':
          if (!negated && value.isNotEmpty) {
            bookmarkTag = Uri.decodeComponent(value);
            bookmarkPrivate = name == 'favtagp';
          }
        case 'id':
          artworkId = int.tryParse(value.split(',').first);
        case 'parent':
          parentId = int.tryParse(value);
        default:
          // Unknown metatag: dropped rather than searched raw.
          break;
      }
      continue;
    }
    words.add('${negated ? '-' : ''}${token.replaceAll('_', ' ')}');
  }

  if (parentId != null) {
    return PixivSearchQuery(kind: PixivQueryKind.pages, illustId: parentId);
  }
  if (artworkId != null && words.isEmpty) {
    return PixivSearchQuery(kind: PixivQueryKind.artwork, illustId: artworkId);
  }
  if (novels) {
    return PixivSearchQuery(
      kind: PixivQueryKind.novels,
      word: words.join(' '),
      mode: r18Only ? 'r18' : mode,
      order: order,
      userId: authorId ?? favId,
      novelBookmarks: authorId == null && favId != null,
      r18Section: r18Section,
      newestByUsers: newestByUsers,
      newestFollowed: newestFollowed,
      ranking: orderRank,
    );
  }
  if (authorId != null && words.isEmpty) {
    return PixivSearchQuery(
      kind: PixivQueryKind.author,
      userId: authorId,
      workType: workType,
    );
  }
  if (favId != null && words.isEmpty) {
    return PixivSearchQuery(
      kind: PixivQueryKind.bookmarks,
      userId: favId,
      workType: workType,
      bookmarkTag: bookmarkTag,
      bookmarkPrivate: bookmarkPrivate,
    );
  }
  if (words.isEmpty) {
    if (newestByUsers) {
      return PixivSearchQuery(
        kind: PixivQueryKind.newestByUsers,
        mode: r18Only ? 'r18' : mode,
        workType: workType,
        newestByUsers: true,
      );
    }
    if (newestFollowed) {
      return PixivSearchQuery(
        kind: PixivQueryKind.newestFollowed,
        mode: r18Only ? 'r18' : mode,
        workType: workType,
        newestFollowed: true,
      );
    }
    if (r18Section == 'new' || r18Section == 'following') {
      return PixivSearchQuery(
        kind: PixivQueryKind.legacyR18,
        mode: 'r18',
        workType: workType,
        r18Section: r18Section,
      );
    }
    if (orderRank || r18Ranking) {
      return PixivSearchQuery(
        kind: PixivQueryKind.ranking,
        workType: workType,
        r18Ranking: r18Ranking || r18Only,
        r18Section: r18Section,
      );
    }
    // Home is Discovery (Okami 2026-12-10), for signed-in
    // and guest alike; the R-18 source reads it with
    // mode=r18. Following lives in its own section above.
    return PixivSearchQuery(
      kind: PixivQueryKind.home,
      mode: r18Only ? 'r18' : mode,
      workType: workType,
    );
  }
  return PixivSearchQuery(
    kind: PixivQueryKind.search,
    word: words.join(' '),
    mode: r18Only ? 'r18' : mode,
    order: order,
    workType: workType,
    r18Section: r18Section,
  );
}

/// Serializes Pixiv-family feed reads (Pixiv stacc variants +
/// FANBOX): Feeds loads every subscription at once, and four
/// stacc variants plus FANBOX hitting the family hosts in
/// parallel with the same session answered with a bot check
/// on every card (phone 2026-12-11), while Gallery's single
/// reads pass. One family read at a time; other feeds still
/// load in parallel and paint progressively.
Future<void> _pixivFamilyTail = Future<void>.value();

/// §151: every gated read has a deadline. A hung WebView
/// fallback (FANBOX Follows, §137) used to block the queue
/// forever, so search and Recommended — which worked before
/// — spun endlessly behind it. On timeout the caller gets
/// an honest error and the queue moves on; the underlying
/// read may still finish in the background, harmlessly.
Future<T> pixivFamilyGate<T>(
  Future<T> Function() run, {
  Duration timeout = const Duration(seconds: 45),
}) {
  final Future<T> result = _pixivFamilyTail.then((_) => run()).timeout(timeout);
  _pixivFamilyTail = result.then<void>((_) {}, onError: (_) {});
  return result;
}

/// §1139: hidden-session bookmark answer. Only an explicit
/// `error:false` ajax envelope confirms the heart synced;
/// a challenge page or transport envelope never does.
/// §1288 (Okami 2026-12-31 11:42 CST, PC build
/// §1276–§1285: «pixiv sigue sin registrar los
/// likes»): the ajax envelope from a Dio answer,
/// whether Dio decoded it or left it a JSON string.
/// The Dio leg treated any 200 that was not a
/// challenge page as success — a string envelope
/// with `error:true`, or a login HTML page, filled
/// the heart without Pixiv registering anything,
/// and the hidden retry never ran. Null when the
/// answer carries no envelope at all.
Map<dynamic, dynamic>? pixivAjaxEnvelope(Object? data) {
  if (data is Map) return data;
  if (data is String) {
    try {
      final Object? decoded = jsonDecode(data);
      if (decoded is Map) return decoded;
    } on Object {
      return null;
    }
  }
  return null;
}

/// §1288: a bookmark write only counts when Pixiv
/// confirms `error:false`; an add must also name
/// the new bookmark id. Anything else throws in
/// the caller so the hidden seeded leg retries.
bool pixivBookmarkWriteConfirmed(Object? data, {required bool bookmark}) {
  final Map<dynamic, dynamic>? envelope = pixivAjaxEnvelope(data);
  if (envelope == null || envelope['error'] != false) return false;
  if (!bookmark) return true;
  final Object? body = envelope['body'];
  if (body is! Map) return false;
  final int id = int.tryParse(body['last_bookmark_id']?.toString() ?? '') ?? 0;
  return id > 0;
}

bool pixivBookmarkAjaxOk(String raw) {
  try {
    final Object? decoded = jsonDecode(raw);
    return decoded is Map && decoded['error'] == false;
  } on Object {
    return false;
  }
}

int? pixivBookmarkIdFromAjax(String raw) {
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map && decoded['body'] is Map) {
      final int id =
          int.tryParse(
            (decoded['body'] as Map)['last_bookmark_id']?.toString() ?? '',
          ) ??
          0;
      return id > 0 ? id : null;
    }
  } on Object {
    return null;
  }
  return null;
}

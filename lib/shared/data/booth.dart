/// BOOTH (booth.pm, pixiv's shop) as a Gallery source
/// (Okami 2026-12-11: BOOTH fits Gallery, not Feeds; FANBOX
/// creators sell their Shop items through it).
///
/// BOOTH has no official public API and no RSS. Surfaces
/// verified by Okami's 25 HAR (2026-12-11, incl. a music
/// item): listing `/en/items?page=N&sort=new`, keyword
/// search `/en/search/<keyword>?sort=new`, browse
/// categories `/en/browse/<Comics|Illustration|Novels &
/// Books|Goods|Music>`, `tags[]=` filters, a creator shop
/// `<shop>.booth.pm/` (items as `data-item` JSON), item
/// detail `/en/items/<id>.json` (music carries `sound`
/// preview mp3 + tracks), wish list
/// `accounts.booth.pm/wish_list_name_items.json`, wish add
/// `POST /items/<id>/wish_list` with the page CSRF token,
/// followed shops `accounts.booth.pm/following`, library
/// `accounts.booth.pm/library` and recently viewed
/// `/history.json`. Adult switch: safe omits it, mixed is
/// `adult=include`, adult-only is `adult=only`; the app
/// NSFW switch decides locally and is never written to
/// the account. BOOTH signs in with the Pixiv account
/// (Okami 2026-12-11), so it shares the saved Pixiv
/// session — captured in the same flow, its own plaza
/// session cookie only ever sent to booth.pm — and never
/// asks for a separate login; no BOOTH account action
/// (cart, wishlist, purchase) is ever automated.
/// Reading listings the user opens is low-load personal use;
/// BOOTH's guidelines bar crawler collection that infringes
/// rights, damages the service or loads it extremely. No
/// purchase, cart, wishlist or download is automated: buying
/// stays manual on BOOTH (physical goods usually ship
/// Japan-only, so a proxy may be needed from Mexico).
/// Prices are shown in yen as served, never converted.
library;

bool isBoothHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'booth.pm' || name.endsWith('.booth.pm');
}

const String boothBaseUrl = 'https://booth.pm';

/// Browser agent for BOOTH reads when no captured WebView
/// agent is stored: the app agent got an empty listing on
/// Okami's phone even after signing in on BOOTH itself
/// (2026-12-11, "served no items" with the session saved),
/// while the browser HAR shape serves cards. A captured
/// agent still wins — a session is bound to the agent it
/// was minted under (the WildDream lesson, §57).
const String boothBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

String boothItemUrl(int id) => '$boothBaseUrl/en/items/$id';

/// Shop pages carry the locale too: without it BOOTH
/// redirects to /ja (phone 2026-12-11 night, a post/shop
/// opened in Japanese instead of /en).
String boothShopUrl(String shop) =>
    'https://${shop.trim().toLowerCase()}.booth.pm/en';

String boothShopItemsUrl(String shop, {int page = 1}) =>
    '${boothShopUrl(shop)}/items?page=$page';

/// A parsed BOOTH link: an item, a creator shop, or a search.
typedef BoothLink = ({String kind, int? itemId, String? shop, String? query});

BoothLink? parseBoothLink(String link) {
  String text = link.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  final Uri? uri = Uri.tryParse(text);
  if (uri == null || !isBoothHost(uri.host)) return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final int itemsAt = segments.indexOf('items');
  if (itemsAt >= 0 && itemsAt + 1 < segments.length) {
    final int? id = int.tryParse(segments[itemsAt + 1]);
    if (id != null && id > 0) {
      return (kind: 'item', itemId: id, shop: null, query: null);
    }
  }
  final int searchAt = segments.indexOf('search');
  if (searchAt >= 0 && searchAt + 1 < segments.length) {
    return (
      kind: 'search',
      itemId: null,
      shop: null,
      query: segments.sublist(searchAt + 1).map(Uri.decodeComponent).join('/'),
    );
  }
  if (host.endsWith('.booth.pm')) {
    final String sub = host.substring(0, host.length - '.booth.pm'.length);
    if (sub.isNotEmpty && sub != 'www' && !sub.contains('.')) {
      return (kind: 'shop', itemId: null, shop: sub, query: null);
    }
  }
  return null;
}

/// A BOOTH URL as served (shop API, a creator's link)
/// rewritten to the English locale: item and shop links
/// without a locale, or with /ja, open in Japanese
/// (phone 2026-12-11 night). Non-BOOTH URLs pass through.
String boothEnglishUrl(String url) {
  final BoothLink? parsed = parseBoothLink(url);
  if (parsed?.kind == 'item' && parsed!.itemId != null) {
    return boothItemUrl(parsed.itemId!);
  }
  if (parsed?.kind == 'shop' && parsed!.shop != null) {
    return boothShopUrl(parsed.shop!);
  }
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || !isBoothHost(uri.host)) return url;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  const Set<String> locales = {'ja', 'en', 'ko', 'zh-cn', 'zh-tw'};
  if (segments.isNotEmpty && locales.contains(segments.first)) {
    segments[0] = 'en';
  } else {
    segments.insert(0, 'en');
  }
  return uri.replace(pathSegments: segments).toString();
}

/// Whether [shop] is a usable BOOTH shop subdomain.
bool isBoothShopName(String shop) =>
    RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(shop.trim().toLowerCase());

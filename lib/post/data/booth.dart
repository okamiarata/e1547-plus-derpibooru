/// BOOTH Gallery parsing: listing cards (`li.item-card` on
/// the market listing, `li.item` on a shop page) and the item
/// detail page, read as guest HTML. See shared booth.dart
/// for the source contract. The card parser is the one first
/// written for the short-lived BOOTH feed (2026-12-11),
/// moved here when Okami placed BOOTH in Gallery instead;
/// there is no second BOOTH parser.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('Booth');

/// §1175: BOOTH's own seed for hidden legs — only the
/// plaza/BOOTH session (+ adult confirmation) from the
/// family jar, never Pixiv/FANBOX cookies (§1138).
Map<String, String> boothSeedCookies(Map<String, String>? headers) =>
    hiddenSeedCookies({
      'cookie': ?pixivFamilyCookieHeader(headers, 'accounts.booth.pm'),
    });

class BoothException implements Exception {
  const BoothException(this.message, {this.statusCode});
  final String message;

  /// §1145: HTTP status when BOOTH answered one, so the
  /// caller can tell a walled saved session (401/403 —
  /// retry in the live embedded session, then guest for
  /// public listings) from a missing page. Never a
  /// cookie or token.
  final int? statusCode;
  @override
  String toString() => message;
}

enum BoothQueryKind {
  home,
  search,
  shop,
  item,
  category,
  favorites,
  following,
  library,
  history,
}

/// Every browse category served in HAR booth-categories
/// (2026-12-11), canonical spelling for `category:`.
const List<String> boothCategories = [
  'Arts',
  'Paintings, artworks (other)',
  'Art',
  'Primo Art',
  'Sculptures, objects',
  'Materials (Other)',
  'Software',
  'Background Images',
  'Graphics',
  'Books (Other)',
  'Stickers',
  'Manga',
  'Acrylic Keychains',
  '3D Props',
  'Illustration & CG collections',
  'Illustrations',
  'Light Novels',
  'Goods (Other)',
  'Acrylic Figure',
  'T-Shirts',
  'Illustration (Other)',
  'Wallpapers',
  'Music (General)',
  '3D Environments / World',
  '3D Accessories',
  '3D Textures',
  'Keychains & Charms & Straps',
  'Can Badge',
  'Computer Games',
  'Tabletop RPG',
  'Tech Books',
  'Plushies',
  '3D Tools & Systems',
  'Photos',
  'Figures',
  'Postcards',
  'Cards (Other)',
  '3D Clothing',
  'Dolls',
  '3D Models (Other)',
  'Icons',
  'Stationery',
  'Background Music',
  'Calendars',
  '3D Characters',
  'Posters',
  'VRoid',
  'Sound Effects',
  'Tabletop Games',
  'Tote bags',
  'Glasses & Tumblers & Mugs',
  'Music (Other)',
  'Picture Books',
  'Quiz',
  'Animation',
  'Earrings',
  'Accessories (Other)',
  'Voices',
  'Parkas',
  'Photobooks',
  '3D Motion & Animation',
  'Tapestries',
  'Acrylic Block',
  'clear_file_folder',
  'Towels',
  'Murder Mystery Games',
  'Fonts',
  'Travel',
  'Vocaloid',
  'iPhone Cases',
  'Pouch',
  'Game Music',
  'sweatshirt',
  'Essays',
  'Body-pillow Covers',
  'Cosplay Photos',
  'Game-related Items',
  'Cushions & Covers',
  'Cosplay (Other)',
  'Hardware & Gadget',
  'Puzzle',
  'Necklaces',
  '3D Hair',
  'Fashion (Other)',
  'Coasters',
  'Bracelets',
  'Audio Goods (Other)',
  'Criticism',
  'Graphics (3D)',
  '4-panel Comics',
  'Hair Accessories',
  'Poetry & Haiku & Tanka',
  'Mousepad',
  'Hats &  Caps',
  'Playmats',
  'Eyeglass cleaning cloths',
  'Live-action works',
  'Masking Tape',
  'Bags',
  'Commuter pass',
  'Magnets',
  'Cooking & Gourmet',
  'Mirrors',
  'Blankets',
  'Logos',
  'Tutorials',
  'Crafts',
  'sacoche',
  'Acrylic Badge',
  'Pin Badge',
  'History',
  'ASMR',
  'Drama CDs',
  'Card Sleeves',
  'Badges',
  'Brooches',
  'Clocks',
  '3D Shoes',
  'Mobile Batteries',
  'Ring Grip',
  'Card cases',
  'Smartphone Stand',
  'Pendants',
  'Smartphone Cases',
  'Pillow Cover',
  'Pen Case',
  '3DCG',
  'Cosplay Outfits',
  'Woodcuts',
  'Cosplay Accessories',
  'Pencil Board',
  'Cosplay CDs',
  'Stamping Mat',
  'Seal Case',
  'Tights',
  'Cosplay Videos',
  'Folding screen',
  'Laminated Cards',
];

String boothCanonicalCategory(String name) {
  final String key = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  for (final String category in boothCategories) {
    if (category.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim() ==
        key) {
      return category;
    }
  }
  return name;
}

class BoothSearchQuery {
  const BoothSearchQuery({
    required this.kind,
    this.keyword = '',
    this.shop,
    this.itemId,
    this.rating,
    this.popular = false,
    this.sort = 'new',
    this.category,
    this.tags = const [],
  });
  final BoothQueryKind kind;
  final String keyword;
  final String? shop;
  final int? itemId;
  final String? rating;
  final bool popular;
  final String sort;
  final String? category;
  final List<String> tags;
}

/// Gallery query translation: empty is the newest listing,
/// `order:rank` the popularity listing (Hot), plain words a
/// keyword search, `user:`/`artist:`/`shop:` that creator's
/// shop, `id:` one item, `rating:s|e` a local filter.
BoothSearchQuery boothSearchQuery(String tags) {
  String? shop;
  int? itemId;
  String? rating;
  bool popular = false;
  String sort = 'new';
  String? category;
  bool favorites = false;
  bool following = false;
  bool library = false;
  bool history = false;
  final List<String> boothTags = [];
  final List<String> words = [];
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('artist:') ||
        lower.startsWith('shop:') ||
        lower.startsWith('uploader:')) {
      final String name = token
          .substring(token.indexOf(':') + 1)
          .replaceFirst('@', '')
          .replaceAll('.booth.pm', '')
          .trim()
          .toLowerCase();
      if (isBoothShopName(name)) shop = name;
    } else if (lower.startsWith('id:')) {
      itemId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('order:') || lower.startsWith('sort:')) {
      // Display filters (HAR booth-display-filters):
      // Popularity / New / Sort by Loves / Price high-low.
      sort = switch (lower.substring(lower.indexOf(':') + 1)) {
        'rank' || 'score' || 'popularity' || 'popular' => 'popularity',
        'loves' || 'wish_lists' || 'wishlists' || 'favcount' => 'wish_lists',
        'price_desc' || 'price_high' || '-price' => 'price_desc',
        'price_asc' || 'price_low' || 'price' => 'price_asc',
        _ => 'new',
      };
      popular = sort == 'popularity';
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (lower.startsWith('fav:')) {
      // Favorites = the signed-in wish list (HAR
      // booth-my-likes: wish_list_name_items.json). Only
      // your own list exists; the name is ignored.
      favorites = true;
    } else if (lower == 'following:' || lower == 'following:me') {
      following = true;
    } else if (lower == 'library:' || lower == 'library:me') {
      library = true;
    } else if (lower == 'history:' || lower == 'history:me') {
      history = true;
    } else if (lower.startsWith('category:')) {
      category = boothCanonicalCategory(
        token.substring(token.indexOf(':') + 1).replaceAll('_', ' ').trim(),
      );
    } else if (lower.startsWith('type:')) {
      // Existing Gallery chips onto BOOTH browse categories
      // (HAR: Comics/Illustration/Novels & Books/Goods;
      // Music parent of Music (General)). No new category.
      category = switch (lower.substring(5)) {
        'image' => 'Illustration',
        // No bare browse/Music in the HAR category nav;
        // Music (General) is the served category.
        'music' => 'Music (General)',
        'reading' => 'Novels & Books',
        'video' => 'Animation',
        'web' => 'Software',
        'comics' || 'manga' => 'Comics',
        'goods' => 'Goods',
        _ => category,
      };
    } else if (lower.startsWith('tag:')) {
      final String tag = token.substring(4).replaceAll('_', ' ').trim();
      if (tag.isNotEmpty) boothTags.add(tag);
    } else if (!lower.contains(':')) {
      words.add(token);
    }
  }
  if (favorites) {
    return BoothSearchQuery(kind: BoothQueryKind.favorites, rating: rating);
  }
  if (following) {
    return BoothSearchQuery(kind: BoothQueryKind.following, rating: rating);
  }
  if (library) {
    return BoothSearchQuery(kind: BoothQueryKind.library, rating: rating);
  }
  if (history) {
    return BoothSearchQuery(kind: BoothQueryKind.history, rating: rating);
  }
  if (itemId != null && itemId > 0) {
    return BoothSearchQuery(
      kind: BoothQueryKind.item,
      itemId: itemId,
      rating: rating,
    );
  }
  if (shop != null) {
    return BoothSearchQuery(
      kind: BoothQueryKind.shop,
      shop: shop,
      keyword: words.join(' '),
      rating: rating,
      tags: boothTags,
    );
  }
  if (category != null && category.isNotEmpty) {
    return BoothSearchQuery(
      kind: BoothQueryKind.category,
      keyword: words.join(' '),
      rating: rating,
      popular: popular,
      sort: sort,
      category: category,
      tags: boothTags,
    );
  }
  if (words.isEmpty) {
    return BoothSearchQuery(
      kind: BoothQueryKind.home,
      rating: rating,
      popular: popular,
      sort: sort,
      tags: boothTags,
    );
  }
  return BoothSearchQuery(
    kind: BoothQueryKind.search,
    keyword: words.join(' '),
    rating: rating,
    popular: popular,
    tags: boothTags,
  );
}

String boothListingUrl(BoothSearchQuery query, {required int page}) {
  // HAR adult switch: safe omits it, mixed is
  // adult=include, adult-only is adult=only. The app NSFW
  // switch arrives as rating:s (danbooruSafeOnlyTags-style
  // local policy / explicit token), never written to the
  // BOOTH account.
  final String adult = switch (query.rating) {
    's' => '',
    'e' => '&adult=only',
    _ => '&adult=include',
  };
  final String tags = query.tags
      .map((tag) => '&tags%5B%5D=${Uri.encodeComponent(tag)}')
      .join();
  final String sort = query.sort;
  return switch (query.kind) {
    BoothQueryKind.shop => boothShopItemsUrl(query.shop!, page: page),
    BoothQueryKind.category =>
      '$boothBaseUrl/en/browse/${Uri.encodeComponent(query.category!)}'
          '?page=$page&sort=$sort$adult$tags',
    BoothQueryKind.search =>
      '$boothBaseUrl/en/search/${Uri.encodeComponent(query.keyword)}'
          '?page=$page&sort=$sort$adult$tags',
    BoothQueryKind.favorites =>
      'https://accounts.booth.pm/wish_list_name_items.json?page=$page',
    // §337 HAR: new items from followed shops live on the
    // dashboard, paginated; /following is the shop list.
    BoothQueryKind.following =>
      'https://accounts.booth.pm/dashboard?page=$page',
    BoothQueryKind.library => 'https://accounts.booth.pm/library',
    BoothQueryKind.history => '$boothBaseUrl/history.json',
    _ => '$boothBaseUrl/en/items?page=$page&sort=$sort$adult$tags',
  };
}

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return 'jpg';
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : 'jpg';
}

Post _boothPost({
  required int id,
  required String title,
  required String? cover,
  required String price,
  required String shop,
  required String shopName,
  required bool adult,
  String extra = '',
  String? file,
  String? category,
  List<String> itemTags = const [],
  int favCount = 0,
  bool isFavorited = false,
  DateTime? createdAt,
  int? itemId,
  Relationships? relationships,
}) {
  final int boothId = itemId ?? id;
  final String description = [
    title,
    if (price.isNotEmpty) 'Price: $price',
    if (shopName.isNotEmpty) 'Shop: $shopName',
    if (shop.isNotEmpty) 'Shop: ${boothShopUrl(shop)}',
    if (category != null && category.isNotEmpty) 'Category: $category',
    if (extra.isNotEmpty) extra,
    'Buy on BOOTH (manual checkout${adult ? ', adult item' : ''}): ${boothItemUrl(boothId)}',
  ].join('\n');
  return Post(
    id: id,
    file: file ?? cover,
    sample: cover,
    preview: cover,
    width: 1000,
    height: 1000,
    ext: _extensionOf(file ?? cover),
    size: 0,
    variants: null,
    tags: {
      'general': [
        if (adult) 'adult',
        'booth_item',
        if (category != null && category.isNotEmpty)
          category.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_'),
        ...itemTags.map(
          (tag) => tag.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
        ),
      ],
      if (shop.isNotEmpty) 'artist': [shop],
    },
    uploaderId: 0,
    uploaderName: shop.isEmpty ? null : shop,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: adult ? Rating.e : Rating.s,
    favCount: favCount,
    isFavorited: isFavorited,
    commentCount: 0,
    description: description,
    sources: [boothItemUrl(boothId), if (shop.isNotEmpty) boothShopUrl(shop)],
    pools: const [],
    relationships:
        relationships ??
        const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
  );
}

/// One item object as served in shop `data-item` JSON, the
/// wish-list/history JSON lists and related-items payloads
/// (HAR 2026-12-11): id, name, price, is_adult, category,
/// shop {name,url,thumbnail_url}, thumbnail_image_urls,
/// music. Returns null for a malformed entry.
Post? boothPostFromItemJson(Object? raw, {bool favorited = false}) {
  if (raw is! Map) return null;
  final Map<dynamic, dynamic> item = raw;
  final int? id = (item['id'] as num?)?.toInt();
  if (id == null || id <= 0) return null;
  final Map<dynamic, dynamic> shopMap = item['shop'] is Map
      ? item['shop'] as Map
      : const {};
  String shop = '';
  final BoothLink? shopLink = parseBoothLink(shopMap['url']?.toString() ?? '');
  if (shopLink?.kind == 'shop') shop = shopLink!.shop!;
  final List<dynamic> thumbs = item['thumbnail_image_urls'] is List
      ? item['thumbnail_image_urls'] as List
      : const [];
  final String? cover = thumbs.isEmpty ? null : thumbs.first.toString();
  final Map<dynamic, dynamic> categoryMap = item['category'] is Map
      ? item['category'] as Map
      : const {};
  final Object? categoryName = categoryMap['name'];
  final String category = categoryName is Map
      ? (categoryName['en']?.toString() ?? '')
      : (categoryName?.toString() ?? '');
  final bool adult = item['is_adult'] == true;
  final bool music = item['music'] != null;
  return _boothPost(
    id: id,
    title: item['name']?.toString() ?? 'BOOTH item $id',
    cover: cover,
    price: item['price']?.toString() ?? '',
    shop: shop,
    shopName: shopMap['name']?.toString() ?? '',
    adult: adult,
    category: category,
    extra: music ? 'Music item: open it for the audio preview.' : '',
    isFavorited: favorited,
  );
}

/// Item list JSON: wish list (`{items:[...],pagination}`),
/// history (bare list) and related items share the item
/// object above.
List<Post> boothPostsFromItemListJson(Object? raw, {bool favorited = false}) {
  final List<dynamic> items = switch (raw) {
    final List<dynamic> list => list,
    final Map<dynamic, dynamic> map when map['items'] is List =>
      map['items'] as List,
    _ => const [],
  };
  final Set<int> seen = {};
  return [
    for (final Object? item in items)
      if (boothPostFromItemJson(item, favorited: favorited) case final Post post
          when seen.add(post.id))
        post,
  ];
}

/// Parses one BOOTH listing page into grid posts in served
/// order. Market/search/category cards are `li.item-card`
/// with the cover as a background/`data-original` anchor
/// (the only `<img>` is the shop avatar — never the cover,
/// HAR 2026-12-11) and a `badge adult` mark; shop pages
/// serve `li.js-mount-point-shop-item-card` with the whole
/// item as `data-item` JSON. [shop] is the shop being
/// listed, when known.
List<Post> boothPostsFromHtml(String html, {String? shop}) {
  final Document document = parse(html);
  final String pageShopName =
      document.querySelector('.shop-name-label')?.text.trim() ??
      document.querySelector('div.shop-name > span')?.text.trim() ??
      '';
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element card in document.querySelectorAll(
    'li.js-mount-point-shop-item-card[data-item]',
  )) {
    try {
      final Post? post = boothPostFromItemJson(
        jsonDecode(card.attributes['data-item'] ?? ''),
      );
      if (post != null && seen.add(post.id)) posts.add(post);
    } on Object {
      continue;
    }
  }
  for (final Element card in document.querySelectorAll('.item-card, li.item')) {
    final Element? anchor = card.querySelector('a[href*="/items/"]');
    final String href = anchor?.attributes['href']?.trim() ?? '';
    final int? id =
        int.tryParse(card.attributes['data-product-id'] ?? '') ??
        int.tryParse(
          Uri.tryParse(
                href,
              )?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ??
              '',
        );
    if (id == null || id <= 0 || !seen.add(id)) continue;
    final Element? thumb = card.querySelector(
      '.item-card__thumbnail-image, a[data-original]',
    );
    String? cover =
        thumb?.attributes['data-original'] ??
        RegExp(
          r'url\(([^)]+)\)',
        ).firstMatch(thumb?.attributes['style'] ?? '')?.group(1);
    if (cover == null || cover.isEmpty) {
      // Legacy card shape only: an img that is not the shop
      // avatar.
      for (final Element image in card.querySelectorAll('img')) {
        final String classes = image.classes.join(' ');
        if (classes.contains('user-avatar') || classes.contains('shop')) {
          continue;
        }
        cover = image.attributes['src'] ?? image.attributes['data-src'];
        if (cover != null && cover.isNotEmpty) break;
      }
    }
    if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
    String title =
        card.querySelector('.item-card__title a')?.text.trim() ??
        card.querySelector('.item-name')?.text.trim() ??
        card.attributes['data-product-name']?.trim() ??
        '';
    final String price =
        card
            .querySelector('.price')
            ?.text
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ') ??
        '';
    String cardShop = card.attributes['data-product-brand']?.trim() ?? '';
    if (cardShop.isEmpty) {
      for (final Element link in card.querySelectorAll('a[href]')) {
        final BoothLink? parsed = parseBoothLink(link.attributes['href'] ?? '');
        if (parsed?.kind == 'shop') {
          cardShop = parsed!.shop!;
          break;
        }
      }
    }
    if (cardShop.isEmpty) cardShop = shop ?? '';
    final String shopName =
        card.querySelector('.item-card__shop-name')?.text.trim() ??
        pageShopName;
    final String category =
        card.querySelector('.item-card__category-anchor')?.text.trim() ?? '';
    final bool adult = card.querySelector('.badge.adult, div.adult') != null;
    posts.add(
      _boothPost(
        id: id,
        title: title.isEmpty ? 'BOOTH item $id' : title,
        cover: (cover == null || cover.isEmpty) ? null : cover,
        price: price,
        shop: cardShop.toLowerCase(),
        shopName: shopName,
        adult: adult,
        category: category,
      ),
    );
  }
  return posts;
}

/// Synthetic post id for image [page] (1-based beyond the
/// cover) of a multi-image BOOTH item: negative, so it can
/// never collide with a real item id. The item's images
/// are its pool (Okami, 2026-12-11 night, item 8483779),
/// like a multi-image Pixiv work.
int boothItemImagePostId(int itemId, int page) =>
    page <= 0 ? itemId : -(itemId * 1000 + page);

({int itemId, int page})? boothDecodeItemImagePostId(int postId) {
  if (postId >= 0) return null;
  final int raw = -postId;
  final int page = raw % 1000;
  if (page <= 0) return null;
  return (itemId: raw ~/ 1000, page: page);
}

/// Item detail from `/en/items/<id>.json` (HAR open-post +
/// music-post): name, price, shop subdomain, is_adult,
/// published_at, description, tags, category, images,
/// wish count/state and, for music, `sound` preview mp3 +
/// track list. The audio file is the post file (cover as
/// preview) so the shared audio viewer plays it.
Post boothPostFromDetailJson(
  Object? raw, {
  required int id,
  Post? listPost,
  int page = 0,
}) {
  final Map<dynamic, dynamic> item = raw is Map ? raw : const {};
  final Map<dynamic, dynamic> shopMap = item['shop'] is Map
      ? item['shop'] as Map
      : const {};
  final String shop =
      shopMap['subdomain']?.toString() ?? listPost?.uploaderName ?? '';
  final List<dynamic> images = item['images'] is List
      ? item['images'] as List
      : const [];
  final List<String> imageUrls = [
    for (final Object? image in images)
      if (image is Map && image['original'] != null)
        image['original'].toString(),
  ];
  final int pageIndex = page.clamp(
    0,
    imageUrls.isEmpty ? 0 : imageUrls.length - 1,
  );
  final String? cover = imageUrls.isEmpty ? null : imageUrls[pageIndex];
  final Map<dynamic, dynamic> sound = item['sound'] is Map
      ? item['sound'] as Map
      : const {};
  final String? audio =
      sound['full_url']?.toString() ?? sound['short_url']?.toString();
  final List<String> trackLines = [];
  if (item['tracks'] is List) {
    for (final Object? disc in item['tracks'] as List) {
      if (disc is List) {
        for (final Object? track in disc) {
          if (track is Map) {
            trackLines.add(
              '${track['track_number']}. ${track['title']}'
              '${track['artist'] != null ? ' — ${track['artist']}' : ''}',
            );
          }
        }
      }
    }
  }
  final Map<dynamic, dynamic> categoryMap = item['category'] is Map
      ? item['category'] as Map
      : const {};
  final List<String> tags = [
    if (item['tags'] is List)
      for (final Object? tag in item['tags'] as List)
        if (tag is Map && tag['name'] != null) tag['name'].toString(),
  ];
  final String description = (item['description']?.toString() ?? '')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .trim();
  final bool multiImage = imageUrls.length > 1;
  return _boothPost(
    id: boothItemImagePostId(id, pageIndex),
    itemId: id,
    title: item['name']?.toString() ?? 'BOOTH item $id',
    cover: cover ?? listPost?.preview,
    // Only the cover post carries the music preview; an
    // image page is that image.
    file: pageIndex == 0 && audio != null && audio.isNotEmpty ? audio : cover,
    relationships: multiImage
        ? Relationships(
            parentId: pageIndex > 0 ? id : null,
            hasChildren: pageIndex + 1 < imageUrls.length,
            hasActiveChildren: pageIndex + 1 < imageUrls.length ? true : null,
            // The root lists every image (pool count and
            // Children); an image page chains to the next
            // so the shared pool reader walks them in order.
            children: pageIndex == 0
                ? [
                    for (int i = 1; i < imageUrls.length; i++)
                      boothItemImagePostId(id, i),
                  ]
                : pageIndex + 1 < imageUrls.length
                ? [boothItemImagePostId(id, pageIndex + 1)]
                : const [],
          )
        : null,
    price: item['price']?.toString() ?? '',
    shop: shop,
    shopName: shopMap['name']?.toString() ?? '',
    adult: item['is_adult'] == true || listPost?.rating == Rating.e,
    category: categoryMap['name']?.toString(),
    itemTags: tags,
    favCount: (item['wish_lists_count'] as num?)?.toInt() ?? 0,
    isFavorited: item['wished'] == true,
    createdAt: DateTime.tryParse(item['published_at']?.toString() ?? ''),
    extra: [
      if (description.isNotEmpty) description,
      if (trackLines.isNotEmpty) 'Tracks:\n${trackLines.join('\n')}',
      if (item['shipping_info'] != null) 'Shipping: ${item['shipping_info']}',
      if (item['is_sold_out'] == true) 'Sold out.',
    ].join('\n\n'),
  );
}

/// One BOOTH item detail page as a post, merged onto the
/// listed card when there is one (its shop/price survive).
/// Fallback when the detail JSON does not answer.
Post boothPostFromDetailHtml(String html, {required int id, Post? listPost}) {
  final Document document = parse(html);
  String meta(String property) =>
      document
          .querySelector('meta[property="$property"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  String title = meta('og:title');
  if (title.isEmpty) {
    title = document.querySelector('h1')?.text.trim() ?? '';
  }
  if (title.isEmpty) title = document.querySelector('title')?.text.trim() ?? '';
  String? cover = meta('og:image');
  if (cover.isEmpty) cover = listPost?.preview;
  if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
  final String price =
      RegExp(r'[\d,]+\s?JPY').firstMatch(document.body?.text ?? '')?.group(0) ??
      '';
  String shop = listPost?.uploaderName ?? '';
  if (shop.isEmpty) {
    for (final Element link in document.querySelectorAll('a[href]')) {
      final BoothLink? parsed = parseBoothLink(link.attributes['href'] ?? '');
      if (parsed?.kind == 'shop') {
        shop = parsed!.shop!;
        break;
      }
    }
  }
  final bool adult =
      document.querySelector('.badge.adult') != null ||
      listPost?.rating == Rating.e;
  final Post post = _boothPost(
    id: id,
    title: title.isEmpty ? 'BOOTH item $id' : title,
    cover: (cover == null || cover.isEmpty) ? listPost?.preview : cover,
    price: price,
    shop: shop,
    shopName: '',
    adult: adult,
    extra: meta('og:description'),
  );
  if (listPost != null && price.isEmpty) {
    return post.copyWith(description: listPost.description);
  }
  return post;
}

/// Shops followed by the signed-in account
/// (`accounts.booth.pm/following`, HAR my-follows): shop
/// links with their newest item links. Returned as posts
/// of those items so Following is a grid; the shop itself
/// stays selectable on each post.
List<Post> boothPostsFromFollowingHtml(String html) {
  final Document document = parse(html);
  final Set<int> seen = {};
  final List<Post> posts = [];
  String currentShop = '';
  String currentName = '';
  for (final Element link in document.querySelectorAll('a[href]')) {
    final String href = link.attributes['href'] ?? '';
    final BoothLink? parsed = parseBoothLink(href);
    if (parsed?.kind == 'shop') {
      currentShop = parsed!.shop!;
      final String text = link.text.trim();
      if (text.isNotEmpty) currentName = text;
      continue;
    }
    if (parsed?.kind == 'item' && parsed!.itemId != null) {
      if (!seen.add(parsed.itemId!)) continue;
      final Element? image = link.querySelector('img');
      String? cover = image?.attributes['src'] ?? image?.attributes['data-src'];
      if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
      posts.add(
        _boothPost(
          id: parsed.itemId!,
          title: image?.attributes['alt']?.trim().isNotEmpty == true
              ? image!.attributes['alt']!.trim()
              : 'BOOTH item ${parsed.itemId}',
          cover: cover,
          price: '',
          shop: currentShop,
          shopName: currentName,
          adult: false,
        ),
      );
    }
  }
  return posts;
}

/// §337 one followed BOOTH shop.
class BoothFollow {
  const BoothFollow({required this.shop, this.name, this.avatarUrl});

  final String shop;
  final String? name;
  final String? avatarUrl;
}

/// Followed shops from `accounts.booth.pm/following`
/// (§337 HAR): only `following-shop-card` rows — the
/// recommended-shops block above them is not followed.
List<BoothFollow> boothFollowsFromHtml(String html) {
  final Document document = parse(html);
  final List<BoothFollow> follows = [];
  final Set<String> seen = {};
  for (final Element card in document.querySelectorAll(
    '.following-shop-card',
  )) {
    String? shop;
    String? name;
    for (final Element link in card.querySelectorAll('a[href]')) {
      final BoothLink? parsed = parseBoothLink(link.attributes['href'] ?? '');
      if (parsed?.kind != 'shop' || parsed?.shop == null) continue;
      shop ??= parsed!.shop;
      final String text = link.text.trim();
      if (name == null && text.isNotEmpty) name = text;
    }
    if (shop == null || !seen.add(shop.toLowerCase())) continue;
    String? avatar;
    for (final Element el in card.querySelectorAll('[style]')) {
      final RegExpMatch? match = RegExp(
        r'background-image:\s*url\(([^)]+)\)',
      ).firstMatch(el.attributes['style'] ?? '');
      if (match != null) {
        avatar = match.group(1)!.replaceAll('"', '').trim();
        break;
      }
    }
    follows.add(BoothFollow(shop: shop, name: name, avatarUrl: avatar));
  }
  return follows;
}

/// Library (`accounts.booth.pm/library`, HAR my-library):
/// bought/gift/free-download items. The captured library
/// was empty ("You have no downloadable items yet") and
/// served no item list JSON, so only item links present in
/// the HTML are read; empty stays honestly empty.
List<Post> boothPostsFromLibraryHtml(String html) =>
    boothPostsFromFollowingHtml(html);

/// The shop as a user, from its shop page (name label,
/// avatar, items).
User? boothUserFromShopHtml(String html, {required String shop}) {
  final Document document = parse(html);
  final String name =
      document.querySelector('.shop-name-label')?.text.trim() ??
      document.querySelector('div.shop-name > span')?.text.trim() ??
      '';
  final bool hasItems =
      document.querySelector(
        'li.js-mount-point-shop-item-card, li.item-card, li.item',
      ) !=
      null;
  if (name.isEmpty && !hasItems) return null;
  String? avatar = document
      .querySelector('img.user-avatar, img.shop-avatar, .shop-icon img')
      ?.attributes['src']
      ?.trim();
  if (avatar != null && avatar.startsWith('//')) avatar = 'https:$avatar';
  return User(
    id: 0,
    name: shop,
    avatarId: null,
    avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
    about: UserAbout(
      bio: [if (name.isNotEmpty) name, boothShopUrl(shop)].join('\n'),
      comission: null,
    ),
    stats: const UserStats(
      createdAt: null,
      levelString: 'BOOTH shop',
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// Shop profile with the §95 WebView fallback, and the
/// signed-in user's own profile even without a shop: the
/// BOOTH username (§109) is the Pixiv account name, which
/// may have no shop/items, and opening it answered
/// "Failed to load user" (phone 2026-12-12). [own] returns
/// a readable own-account profile instead of an error.
Future<User?> boothShopUser(
  Dio dio, {
  required String shop,
  bool own = false,
  CancelToken? cancelToken,
  Duration budget = boothSignedInBudget,
  Map<String, String> seedCookies = const {},
}) async {
  // One total deadline shared by Dio and the WebView
  // fallback (§132): the profile skeleton sat loading on
  // the phone when each phase waited out its own timeout
  // in the hidden-WebView queue.
  final Stopwatch clock = Stopwatch()..start();
  Duration remaining() {
    final Duration left = budget - clock.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  bool timedOut = false;
  try {
    final Duration dioPhase = remaining() ~/ 2;
    final String html = await boothHtmlGet(
      dio,
      boothShopItemsUrl(shop),
      cancelToken: cancelToken,
      timeout: dioPhase,
    ).timeout(dioPhase);
    final User? user = boothUserFromShopHtml(html, shop: shop);
    if (user != null) return user;
  } on TimeoutException {
    timedOut = true;
  } on Object {
    // Fall through to the WebView / own profile below.
  }
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader != null && remaining() > Duration.zero) {
    try {
      final String html = await reader(
        host: '$shop.booth.pm',
        url: boothShopItemsUrl(shop),
        seedCookies: seedCookies,
      ).timeout(remaining());
      final User? user = boothUserFromShopHtml(html, shop: shop);
      if (user != null) return user;
    } on TimeoutException {
      timedOut = true;
    } on Object {
      // Honest error / own profile below.
    }
  }
  if (!own) {
    if (timedOut || remaining() == Duration.zero) {
      throw _boothTimeoutException('profile');
    }
    return null;
  }
  return User(
    id: 0,
    name: shop,
    avatarId: null,
    about: UserAbout(
      bio: 'BOOTH account\n${boothShopUrl(shop)}',
      comission: null,
    ),
    stats: const UserStats(
      createdAt: null,
      levelString: 'BOOTH account',
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

bool isBoothPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0 && post.width == 0;

/// Whether [html] is BOOTH's adult age-confirmation gate
/// instead of a listing: served with HTTP 200 when
/// `adult=include/only` is read without the confirmation
/// cookie (`adult=t`, see boothAdultCookieName) —
/// including with a saved session. The gate page carries
/// recommended safe cards, so item cards do not clear it:
/// serving those dozen cards as the listing was the
/// phone 2026-12-11 night home (incomplete, safe instead
/// of All, then "No more posts" when page 2 deduped).
/// Named so the caller can fall back to the safe listing
/// instead of reporting an empty shop.
bool isBoothAgeGateHtml(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('id="age-confirmation"') ||
      lower.contains("id='age-confirmation'") ||
      lower.contains('age confirmation') ||
      lower.contains('are you over 18') ||
      lower.contains('over 18 years');
}

/// HTML GET for BOOTH pages, with readable errors. The
/// request carries the browser navigation shape of Okami's
/// HAR (Accept, sec-fetch-*, same-origin Referer): the bare
/// app-agent shape answered an empty listing on the phone
/// even signed in (2026-12-11). [guest] sends no cookie at
/// all — the explicit empty Cookie plus the transport-retry
/// flag keep the family interceptor from re-scoping the
/// stored jar back in — for the public-listing fallback
/// when the saved session itself is what BOOTH walls.
Future<String> boothHtmlGet(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  bool guest = false,
  String? referer,
  String? csrfToken,
  Duration? timeout,
}) async {
  final Uri? uri = Uri.tryParse(url);
  final bool json = uri?.path.endsWith('.json') ?? false;
  final bool accounts = uri?.host == 'accounts.booth.pm';
  final Response response;
  try {
    response = await dio.get(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        headers: {
          'Accept-Language': 'en-US,en;q=0.9',
          'Accept': json
              ? 'application/json'
              : 'text/html,application/xhtml+xml,application/xml;'
                    'q=0.9,image/avif,image/webp,*/*;q=0.8',
          if (json) 'Content-Type': 'application/json',
          // HAR shape: a navigation to accounts.booth.pm
          // comes from booth.pm (same-site); its XHRs refer
          // to the accounts page itself (same-origin).
          'Referer': referer ?? '$boothBaseUrl/',
          'sec-fetch-dest': json ? 'empty' : 'document',
          'sec-fetch-mode': json ? 'cors' : 'navigate',
          'sec-fetch-site': accounts && !json ? 'same-site' : 'same-origin',
          if (!json) 'sec-fetch-user': '?1',
          if (!json) 'Upgrade-Insecure-Requests': '1',
          if (csrfToken != null) 'X-CSRF-Token': csrfToken,
          if (guest) 'Cookie': '',
        },
        extra: {if (guest) 'pixivTransportRetry': true},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    throw BoothException(
      'Could not reach BOOTH'
      '${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
    );
  }
  if (response.statusCode == 401 || response.statusCode == 403) {
    // §1145 (Okami, 2026-12-28 12:22 CST, PC): Home died
    // on this 403 with a saved BOOTH session — the guest
    // fallback below only ran on an empty listing, never
    // on the throw, and the live embedded session was
    // never tried outside Favorites/profile. Name the
    // status and that the saved session stays; the
    // caller retries hidden/guest before surfacing this.
    _logger.info(
      'BoothFeed leg=dio outcome=error '
      'status=${response.statusCode} host=${uri?.host} '
      'guest=$guest',
    );
    throw BoothException(
      'BOOTH needs your sign-in for this (HTTP '
      '${response.statusCode}). Your saved BOOTH website '
      'session was not deleted; reconnect it (its own '
      'link in Edit account), then try again.',
      statusCode: response.statusCode,
    );
  }
  if (response.statusCode != 200) {
    throw BoothException(
      'BOOTH served no page for $url '
      '(HTTP ${response.statusCode}). The shop or item may '
      'not exist.',
      statusCode: response.statusCode,
    );
  }
  return response.data?.toString() ?? '';
}

/// JSON GET for BOOTH item/wish/history payloads, with the
/// shared Pixiv-family session cookie filtered to booth.pm
/// hosts by the Dio interceptor. Readable errors; a login
/// redirect/HTML answer is named as a session problem.
Future<Object?> boothJsonGet(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  String? referer,
  String? csrfToken,
  Duration? timeout,
}) async {
  final String body = await boothHtmlGet(
    dio,
    url,
    cancelToken: cancelToken,
    referer: referer,
    csrfToken: csrfToken,
    timeout: timeout,
  );
  try {
    return jsonDecode(body);
  } on Object {
    throw const BoothException(
      'BOOTH did not answer with data. If this needs your '
      'account, connect the BOOTH website session (its own '
      'link in Edit account), then try again.',
    );
  }
}

/// §1145: read [url] inside the live embedded web
/// session (live cookies, real browser agent) after the
/// saved-session Dio leg answered 401/403 — the same
/// fallback Favorites/profile already had, now for
/// Home/search/shop and the account pages. BOOTH's own
/// session only, scoped to the URL's booth.pm host,
/// never mixed with Pixiv/FANBOX (§1138). Returns the
/// document, or null when there is no reader or the leg
/// failed; the caller decides usability by parsing, so
/// a login/challenge page proves nothing. Nothing
/// auto-saves; Confirm stays opaque until a real
/// session and saving is still Okami's tap.
Future<String?> boothHiddenDocument(
  String url, {
  int? status,
  Duration timeout = const Duration(seconds: 30),
  Map<String, String> seedCookies = const {},
  Map<String, String> seedWebStorage = const {},
}) async {
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  final String? host = Uri.tryParse(url)?.host;
  if (reader == null || host == null || !host.endsWith('booth.pm')) {
    _logger.info(
      'BoothFeed leg=hidden outcome=no-reader '
      'status=$status host=$host',
    );
    return null;
  }
  try {
    final String document = await reader(
      host: host,
      url: url,
      seedCookies: seedCookies,
      seedWebStorage: seedWebStorage,
    ).timeout(timeout);
    _logger.info(
      'BoothFeed leg=hidden outcome=ok '
      'status=$status host=$host seeded=${seedCookies.length} '
      'storage=${seedWebStorage.length}',
    );
    return document;
  } on Object catch (error) {
    _logger.info(
      'BoothFeed leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'status=$status host=$host seeded=${seedCookies.length} '
      'storage=${seedWebStorage.length}',
    );
    return null;
  }
}

/// Total budget for a signed-in BOOTH read (Favorites,
/// profile): Dio phase + WebView fallback share one
/// deadline, so the grid/profile skeleton always resolves
/// to items or an honest error (§132, phone 2026-12-12:
/// Favorites and profile sat loading after §124 mounted
/// the WebView fallback — two Dio reads plus two queued
/// WebView reads, each with its own long timeout and no
/// total bound, looked infinite).
const Duration boothSignedInBudget = Duration(seconds: 40);

BoothException _boothTimeoutException(String what) => BoothException(
  'BOOTH $what took too long to answer. Check your '
  'connection, or reconnect the BOOTH website session '
  '(its own link in Edit account), then try again.',
);

/// The signed-in wish list (Favorites): the JSON is an XHR
/// from the wish_lists page carrying that page's CSRF
/// token (HAR booth-my-likes); asking for it bare answered
/// HTTP 401 on the phone (2026-12-11 night). Read the page
/// first, then the JSON in the HAR shape — all inside one
/// total [budget] shared with the WebView fallback.
Future<List<Post>> boothWishListPosts(
  Dio dio, {
  required int page,
  CancelToken? cancelToken,
  Duration budget = boothSignedInBudget,
  Map<String, String> seedCookies = const {},
  Map<String, String> seedWebStorage = const {},
}) async {
  const String wishListsUrl = 'https://accounts.booth.pm/wish_lists';
  final Stopwatch clock = Stopwatch()..start();
  Duration remaining() {
    final Duration left = budget - clock.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  BoothException? dioError;
  try {
    // Dio gets at most half the budget; the WebView
    // fallback keeps the rest instead of starting after
    // two full receive timeouts.
    final Duration dioPhase = remaining() ~/ 2;
    final String html = await boothHtmlGet(
      dio,
      wishListsUrl,
      cancelToken: cancelToken,
      timeout: dioPhase,
    ).timeout(dioPhase);
    final Duration jsonPhase = remaining() ~/ 2;
    final Object? json = await boothJsonGet(
      dio,
      'https://accounts.booth.pm/wish_list_name_items.json?page=$page',
      cancelToken: cancelToken,
      referer: wishListsUrl,
      csrfToken: boothCsrfToken(html),
      timeout: jsonPhase,
    ).timeout(jsonPhase);
    final List<Post> posts = boothPostsFromItemListJson(json, favorited: true);
    if (posts.isNotEmpty) return posts;
    // §1277: an empty JSON on a page that itself proves
    // sign-in (§1259/§1268 markers) is a legitimate empty
    // wish list; empty without that proof is the guest
    // plaza jar answering, never proof (PC 2026-12-31:
    // "wish list is empty" while favorites exist).
    if (boothPageSignedIn(html)) return const [];
    // §1175 (Okami, 2026-12-29 23:48 CST, PC): Favorites
    // said the wish list was empty with the BOOTH session
    // saved. An empty Dio answer is not proof: a guest/
    // walled JSON reads empty too, and the hidden leg
    // never received the §1161 seed, so on PC it was born
    // guest. Fall through to the seeded hidden leg; only
    // its empty answer is a legitimate empty wish list.
    _logger.info(
      'BoothFeed leg=dio outcome=empty-favorites '
      'page=$page seeded=${seedCookies.length}',
    );
  } on BoothException catch (e) {
    dioError = e;
  } on TimeoutException {
    dioError = _boothTimeoutException('Favorites');
  }
  if (cancelToken?.isCancelled ?? false) {
    throw dioError ?? const BoothException('BOOTH Favorites was cancelled.');
  }
  // Dio 401 even with the saved session (phone
  // 2026-12-12, after the §72 CSRF shape): read the wish
  // list in the hidden WebView, whose cookie store holds
  // the captured BOOTH session, parsing the real JSON
  // document. One read only (§132): the JSON document
  // itself proves the session — a login page parses to
  // no JSON — so the CSRF page pre-read only doubled the
  // queued WebView wait. Nothing auto-saves.
  final List<Post>? posts = await _boothWishListWebView(
    page,
    timeout: remaining(),
    seedCookies: seedCookies,
    seedWebStorage: seedWebStorage,
  );
  if (posts != null) return posts;
  if (remaining() == Duration.zero) {
    throw _boothTimeoutException('Favorites');
  }
  if (dioError != null) throw dioError;
  // Dio empty and hidden unusable: honest empty only
  // when no BOOTH session is saved to prove otherwise.
  if (seedCookies.isEmpty && seedWebStorage.isEmpty) return const [];
  throw const BoothException(
    'BOOTH did not return your wish list with the saved '
    'BOOTH website session; it was not deleted. '
    'Reconnect it (its own link in Edit account), then '
    'try again.',
  );
}

/// §1268: wish-list XHR script — stands on the
/// wish_lists page (HAR booth-my-likes shape: that page's
/// CSRF + XHR JSON), instead of navigating straight to
/// the JSON document, which Android answered with a
/// sign-in redirect shell while Favorites sat skeleton.
/// §1277 (Okami, 2026-12-31 09:58 CST, PC): the guest
/// early-exit also skipped the direct JSON document leg
/// that carried the reference build 49009385220
/// (§132–§136, profile/Favorites loading on Android),
/// and an empty XHR from a guest plaza jar was accepted
/// as a legitimate empty wish list. The script now
/// always fetches and reports the page's own sign-in
/// proof (account hrefs, no visible Sign In label —
/// boothPageSignedIn in-page); only empty+signed is
/// legitimate, everything else falls to the document leg.
String boothWishListHiddenScript(int page) =>
    '(async()=>{try{'
    'var m=document.querySelector("meta[name=csrf-token]");'
    "var csrf=m?m.getAttribute('content'):'';"
    "var text=document.body?document.body.innerText:'';"
    "var hrefs=Array.from(document.querySelectorAll('a'))"
    ".map(function(a){return a.href;}).join(' ');"
    "var guest=/(^|\\s)sign in(\\s|\$)/i.test(text);"
    'var signed=!guest&&(/accounts\\.booth\\.pm\\/'
    '(wish_lists|library|following)/.test(hrefs)||'
    "/\\/sign_out/.test(hrefs)||/sign out|log out/i.test(text));"
    "var r=await fetch('/wish_list_name_items.json?page=$page',"
    "{credentials:'include',headers:{'Accept':'application/json',"
    "'X-Requested-With':'XMLHttpRequest','X-CSRF-Token':csrf}});"
    'var t=await r.text();var j=null;'
    'try{j=JSON.parse(t);}catch(e){}'
    "post(JSON.stringify({outcome:(r.ok&&j)?'ok':'failed',"
    'status:r.status,signed:signed,json:j}));'
    "}catch(e){post(JSON.stringify({outcome:'error'}));}})();";

Future<List<Post>?> _boothWishListWebView(
  int page, {
  required Duration timeout,
  Map<String, String> seedCookies = const {},
  Map<String, String> seedWebStorage = const {},
}) async {
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner != null && timeout > Duration.zero) {
    try {
      final String envelope = await runner(
        pageUrl: 'https://accounts.booth.pm/wish_lists',
        script: boothWishListHiddenScript(page),
        waitForLoad: true,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      ).timeout(timeout);
      final Object? decoded = jsonDecode(envelope);
      if (decoded is Map) {
        final List<Post> scriptPosts = decoded['outcome'] == 'ok'
            ? boothPostsFromItemListJson(decoded['json'], favorited: true)
            : const [];
        _logger.info(
          'BoothFeed leg=hidden outcome=${decoded['outcome']} '
          'status=${decoded['status']} signed=${decoded['signed']} '
          'posts=${scriptPosts.length} favorites=true page=$page '
          'seeded=${seedCookies.length} '
          'storage=${seedWebStorage.length}',
        );
        if (scriptPosts.isNotEmpty) return scriptPosts;
        // §1277: empty is legitimate only with the page's
        // own sign-in proof; guest/failed/empty-unproven
        // falls through to the direct JSON document leg
        // of the reference build, never returns early.
        if (decoded['outcome'] == 'ok' && decoded['signed'] == true) {
          return const [];
        }
      }
    } on Object catch (error) {
      _logger.info(
        'BoothFeed leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(error)} '
        'favorites=true page=$page seeded=${seedCookies.length} '
        'storage=${seedWebStorage.length}',
      );
    }
  }
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null || timeout <= Duration.zero) return null;
  try {
    final String document = await reader(
      host: 'accounts.booth.pm',
      url: 'https://accounts.booth.pm/wish_list_name_items.json?page=$page',
      seedCookies: seedCookies,
      seedWebStorage: seedWebStorage,
    ).timeout(timeout);
    final Object? json = boothJsonFromDocument(document);
    final List<Post> documentPosts = json == null
        ? const []
        : boothPostsFromItemListJson(json, favorited: true);
    _logger.info(
      'BoothFeed leg=hidden outcome=${json == null ? 'unusable' : 'ok'} '
      'posts=${documentPosts.length} '
      'favorites=true page=$page seeded=${seedCookies.length} '
      'storage=${seedWebStorage.length}',
    );
    if (documentPosts.isNotEmpty) return documentPosts;
    // §1277: the bare JSON document carries no sign-in
    // proof, so its empty answer is unproven (guest jar
    // reads empty too) — null lets the caller name the
    // reconnect instead of a false empty wish list.
    return null;
  } on Object catch (error) {
    _logger.info(
      'BoothFeed leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'favorites=true page=$page seeded=${seedCookies.length} '
      'storage=${seedWebStorage.length}',
    );
    return null;
  }
}

/// JSON rendered as a browser document, or null.
Object? boothJsonFromDocument(String document) {
  String text = document
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .trim();
  int start = text.indexOf('{');
  final int bracket = text.indexOf('[');
  if (bracket >= 0 && (start < 0 || bracket < start)) start = bracket;
  final int end = text.lastIndexOf('}') > text.lastIndexOf(']')
      ? text.lastIndexOf('}')
      : text.lastIndexOf(']');
  if (start < 0 || end <= start) return null;
  text = text.substring(start, end + 1);
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// CSRF token from a BOOTH page meta (never logged).
String? boothCsrfToken(String html) =>
    RegExp(
      r'<meta[^>]*name="csrf-token"[^>]*content="([^"]+)"',
    ).firstMatch(html)?.group(1) ??
    RegExp(
      r'<meta[^>]*content="([^"]+)"[^>]*name="csrf-token"',
    ).firstMatch(html)?.group(1);

/// Add to the BOOTH wish list — the heart (HAR open-post:
/// POST /items/<id>/wish_list with x-csrf-token from the
/// item page, answering {wish_lists_count, wished}). Only
/// the add direction is captured; removal is not guessed.
Future<({int count, bool wished})> boothAddToWishList(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
}) async {
  final String html = await boothHtmlGet(
    dio,
    boothItemUrl(id),
    cancelToken: cancelToken,
  );
  final String? csrf = boothCsrfToken(html);
  if (csrf == null) {
    throw const BoothException(
      'BOOTH wish list needs sign-in. Connect the BOOTH '
      'website session (its own link in Edit account), '
      'then try again.',
    );
  }
  try {
    final Response response = await dio.post(
      '$boothBaseUrl/items/$id/wish_list',
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          // §1259: Rails UJS XHR shape of the site's own
          // wish button; the bare JSON POST answered 422
          // (authenticity/session) on PC.
          'Accept': 'application/json, text/javascript, */*; q=0.01',
          'X-CSRF-Token': csrf,
          'X-Requested-With': 'XMLHttpRequest',
          'Origin': boothBaseUrl,
          'Referer': boothItemUrl(id),
          'sec-fetch-dest': 'empty',
          'sec-fetch-mode': 'cors',
          'sec-fetch-site': 'same-origin',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if (response.statusCode != 200) {
      _logger.info(
        'BoothLike leg=dio outcome=failed '
        'status=${response.statusCode}',
      );
      throw BoothException(
        'BOOTH wish list did not answer (HTTP '
        '${response.statusCode}). Reconnect the BOOTH '
        'website session (its own link in Edit account).',
        statusCode: response.statusCode,
      );
    }
    final Object? decoded = jsonDecode(response.data?.toString() ?? '');
    if (decoded is Map) {
      return (
        count: (decoded['wish_lists_count'] as num?)?.toInt() ?? 0,
        wished: decoded['wished'] == true,
      );
    }
  } on BoothException {
    rethrow;
  } on Object {
    throw const BoothException(
      'BOOTH wish list did not answer. Reconnect the BOOTH '
      'website session (its own link in Edit account).',
    );
  }
  throw const BoothException('BOOTH wish list did not answer.');
}

/// §1198: hidden wish toggle script — stands on the
/// item page, reads its CSRF meta, POSTs the site's own
/// wish_list route with credentials; wished true only
/// confirms. Token never leaves the page.
String boothWishHiddenScript(int id) =>
    '(async()=>{try{'
    'var m=document.querySelector("meta[name=csrf-token]");'
    "var csrf=m?m.getAttribute('content'):'';"
    // §1329: report the page's own sign-in proof (same
    // markers as the wish-list script §1277) so a 401
    // names guest jar vs signed page rejected, instead
    // of a bare failed toast.
    "var text=document.body?document.body.innerText:'';"
    "var hrefs=Array.from(document.querySelectorAll('a'))"
    ".map(function(a){return a.href;}).join(' ');"
    "var signed=!/\\bsign in\\b/i.test(text)&&"
    '(/accounts\\.booth\\.pm\\/(wish_lists|library|following)/'
    '.test(hrefs)||/\\/sign_out/.test(hrefs)||'
    '/sign out|log out/i.test(text));'
    "if(!csrf){post(JSON.stringify({outcome:'no-csrf',signed:signed}));return;}"
    "if(/\\bsign in\\b/i.test(text))"
    "{post(JSON.stringify({outcome:'guest',signed:false}));return;}"
    "var r=await fetch('/items/$id/wish_list',"
    "{method:'POST',credentials:'include',"
    "headers:{'Accept':'application/json, text/javascript, */*; q=0.01',"
    "'X-Requested-With':'XMLHttpRequest','X-CSRF-Token':csrf}});"
    'var t=await r.text();var j=null;'
    'try{j=JSON.parse(t);}catch(e){}'
    "post(JSON.stringify({outcome:(r.ok&&j&&j.wished===true)?'ok':'failed',"
    'status:r.status,signed:signed,count:(j&&j.wish_lists_count)||0,'
    'wished:!!(j&&j.wished)}));'
    "}catch(e){post(JSON.stringify({outcome:'error'}));}})();";

({String outcome, int count, bool wished, int? status, bool signed})
boothWishHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      return (
        outcome: '${decoded['outcome'] ?? 'failed'}',
        count: (decoded['count'] as num?)?.toInt() ?? 0,
        wished: decoded['wished'] == true,
        status: (decoded['status'] as num?)?.toInt(),
        signed: decoded['signed'] == true,
      );
    }
  } on Object {
    // fall through
  }
  return (
    outcome: 'failed',
    count: 0,
    wished: false,
    status: null,
    signed: false,
  );
}

/// One BOOTH item by its link, for the shared publication
/// resolver: a BOOTH link inside a FANBOX post (or anywhere
/// inline) opens the Gallery detail, and Browse there is
/// how the user reaches BOOTH in the browser if they like
/// the item (Okami 2026-12-11).
Future<Post?> fetchBoothPostByLink(Dio dio, String link) async {
  final BoothLink? parsed = parseBoothLink(link);
  if (parsed == null || parsed.kind != 'item' || parsed.itemId == null) {
    return null;
  }
  try {
    final Object? json = await boothJsonGet(
      dio,
      '$boothBaseUrl/en/items/${parsed.itemId}.json',
    );
    return boothPostFromDetailJson(json, id: parsed.itemId!);
  } on Object {
    final String html = await boothHtmlGet(dio, boothItemUrl(parsed.itemId!));
    return boothPostFromDetailHtml(html, id: parsed.itemId!);
  }
}

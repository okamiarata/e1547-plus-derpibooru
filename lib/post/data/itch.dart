/// itch.io Gallery parsing (§440): `.game_cell` listing
/// cards and the project detail page (Product JSON-LD,
/// screenshots, description), read as guest HTML. See
/// shared itch.dart for the source contract.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

Future<String> itchHtmlGet(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    return response.data?.toString() ?? '';
  } on DioException catch (e) {
    if (e.type == DioExceptionType.cancel) rethrow;
    throw ItchException(
      'itch.io did not answer (${e.response?.statusCode ?? e.type.name}). '
      'Check your connection and try again.',
    );
  }
}

String _tagSlug(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path ?? '';
  final int dot = path.lastIndexOf('.');
  return dot < 0 ? 'jpg' : path.substring(dot + 1).toLowerCase();
}

Post _itchPost({
  required int id,
  required String title,
  required String url,
  required String creator,
  String creatorName = '',
  String? cover,
  String price = '',
  String genre = '',
  String blurb = '',
  String extra = '',
  List<String> itemTags = const [],
  bool adult = false,
  DateTime? createdAt,
  Relationships? relationships,
  String? file,
}) {
  final String description = [
    title,
    if (blurb.isNotEmpty) blurb,
    if (price.isNotEmpty) 'Price: $price',
    if (creatorName.isNotEmpty) 'Creator: $creatorName',
    if (creator.isNotEmpty) 'Creator: ${itchCreatorUrl(creator)}',
    if (genre.isNotEmpty) 'Genre: $genre',
    if (extra.isNotEmpty) extra,
    'Get it on itch.io (manual checkout${adult ? ', adult project' : ''}): $url',
  ].join('\n');
  return Post(
    id: id,
    file: file ?? cover,
    sample: cover,
    preview: cover,
    width: 0,
    height: 0,
    ext: _extensionOf(file ?? cover),
    size: 0,
    variants: null,
    tags: {
      'general': [
        if (adult) 'adult',
        'itch_project',
        if (genre.isNotEmpty) _tagSlug(genre),
        ...itemTags.map(_tagSlug).where((tag) => tag.isNotEmpty),
      ],
      if (creator.isNotEmpty) 'artist': [creator],
    },
    uploaderId: 0,
    uploaderName: creator.isEmpty ? null : creator,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: adult ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description,
    sources: [url, if (creator.isNotEmpty) itchCreatorUrl(creator)],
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

/// Listing cards from any itch.io browse/search/creator
/// page, in served order, deduped by game id.
List<Post> itchPostsFromHtml(String html, {String? creator}) {
  final Document document = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element card in document.querySelectorAll(
    '.game_cell[data-game_id]',
  )) {
    final int? id = int.tryParse(card.attributes['data-game_id'] ?? '');
    if (id == null || id <= 0 || !seen.add(id)) continue;
    final Element? titleLink = card.querySelector(
      '.title.game_link, a.game_link, .game_title a',
    );
    final String url = titleLink?.attributes['href']?.trim() ?? '';
    if (url.isEmpty) continue;
    final Element? authorLink = card.querySelector('.game_author a');
    final String cardCreator =
        itchCreatorOf(authorLink?.attributes['href'] ?? '') ??
        itchCreatorOf(url) ??
        creator ??
        '';
    final Element? image = card.querySelector('img');
    String? cover =
        image?.attributes['data-lazy_src'] ??
        image?.attributes['src'] ??
        image?.attributes['data-src'];
    if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
    final String price =
        card
            .querySelector('.price_tag .price_value, .price_value')
            ?.text
            .trim() ??
        '';
    final bool adult =
        card.classes.contains('adult') ||
        card.querySelector('.adult_tag, .game_adult') != null;
    posts.add(
      _itchPost(
        id: id,
        title: titleLink?.text.trim().isNotEmpty == true
            ? titleLink!.text.trim()
            : 'itch.io project $id',
        url: url,
        creator: cardCreator,
        creatorName: authorLink?.text.trim() ?? '',
        cover: (cover == null || cover.isEmpty) ? null : cover,
        price: price,
        genre: card.querySelector('.game_genre')?.text.trim() ?? '',
        blurb:
            card.querySelector('.game_text')?.attributes['title']?.trim() ??
            card.querySelector('.game_text')?.text.trim() ??
            '',
        adult: adult,
      ),
    );
  }
  return posts;
}

/// Synthetic post id for screenshot [page] (1-based beyond
/// the cover) of a project, like BOOTH item images: the
/// screenshots are the project's pool children.
int itchScreenshotPostId(int gameId, int page) =>
    page <= 0 ? gameId : -(gameId * 1000 + page);

({int gameId, int page})? itchDecodeScreenshotPostId(int postId) {
  if (postId >= 0) return null;
  final int raw = -postId;
  final int page = raw % 1000;
  if (page <= 0 || page > 100) return null;
  return (gameId: raw ~/ 1000, page: page);
}

/// Project detail page: Product JSON-LD (name, image,
/// offers price, author), screenshots, description, tags
/// and the info table. [url] is the canonical project URL;
/// [listPost] is the card it was opened from, when known.
Post itchPostFromDetailHtml(
  String html, {
  required String url,
  Post? listPost,
  int page = 0,
}) {
  final Document document = parse(html);
  Map<dynamic, dynamic> product = const {};
  for (final Element script in document.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      final Object? decoded = jsonDecode(script.text);
      final List<dynamic> entries = decoded is List ? decoded : [decoded];
      for (final Object? entry in entries) {
        if (entry is Map && entry['@type'] == 'Product') {
          product = entry;
        }
      }
    } on Object {
      continue;
    }
  }
  final int id =
      int.tryParse(
        document.querySelector('[data-game_id]')?.attributes['data-game_id'] ??
            '',
      ) ??
      (listPost != null && listPost.id > 0 ? listPost.id : 0);
  if (id <= 0) {
    throw const ItchException('That itch.io project is unavailable.');
  }
  final String creator = itchCreatorOf(url) ?? listPost?.uploaderName ?? '';
  final Object? author = product['author'];
  final String creatorName = author is Map
      ? (author['name']?.toString() ?? '')
      : '';
  final Object? offers = product['offers'];
  String price = '';
  if (offers is Map && offers['price'] != null) {
    final String currency = offers['priceCurrency']?.toString() ?? '';
    price = '${offers['price']} $currency'.trim();
  }
  if (price.isEmpty) {
    price =
        document
            .querySelector('.buy_row .price, .price_tag .price_value')
            ?.text
            .trim() ??
        '';
  }
  final List<String> screenshots = [];
  for (final Element link in document.querySelectorAll(
    '.screenshot_list a[href], a.screenshot_link[href]',
  )) {
    final String href = link.attributes['href']?.trim() ?? '';
    if (href.isNotEmpty && !screenshots.contains(href)) {
      screenshots.add(href);
    }
  }
  String? cover = product['image']?.toString();
  if (cover == null || cover.isEmpty) {
    cover = document
        .querySelector('meta[property="og:image"]')
        ?.attributes['content'];
  }
  if (cover == null || cover.isEmpty) cover = listPost?.preview;
  final List<String> images = [
    if (cover != null && cover.isNotEmpty) cover,
    ...screenshots.where((shot) => shot != cover),
  ];
  final List<String> itemTags = [
    for (final Element tag in document.querySelectorAll(
      'a[href*="/games/tag-"], .game_info_panel_widget a[href*="tag-"]',
    ))
      tag.text.trim(),
  ].where((tag) => tag.isNotEmpty).toSet().toList();
  final String descriptionText =
      document.querySelector('.formatted_description')?.text.trim() ?? '';
  final bool adult =
      document.querySelector('.adult_content, .content_warning') != null ||
      itemTags.any((tag) => _tagSlug(tag) == 'adult');
  final List<int> children = [
    for (int i = 1; i < images.length; i++) itchScreenshotPostId(id, i),
  ];
  final int shownPage = page.clamp(0, images.isEmpty ? 0 : images.length - 1);
  return _itchPost(
    id: shownPage == 0 ? id : itchScreenshotPostId(id, shownPage),
    title:
        product['name']?.toString() ??
        document.querySelector('h1.game_title')?.text.trim() ??
        'itch.io project $id',
    url: url,
    creator: creator,
    creatorName: creatorName,
    cover: images.isEmpty ? null : images.first,
    file: images.isEmpty ? null : images[shownPage],
    price: price,
    blurb: product['description']?.toString() ?? '',
    extra: descriptionText,
    itemTags: itemTags,
    adult: adult,
    createdAt: listPost?.createdAt,
    relationships: Relationships(
      parentId: shownPage == 0 ? null : id,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// A listing card is partial until the detail page adds
/// screenshots/description (same epoch marker as BOOTH).
bool isItchPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0 &&
    post.relationships.children.isEmpty;

/// Creator profile from the creator page: display name,
/// avatar and bio; null when the page has neither a name
/// nor project cards (unknown creator).
User? itchUserFromCreatorHtml(String html, {required String creator}) {
  final Document document = parse(html);
  final String name =
      document.querySelector('.profile_header .name, h1')?.text.trim() ?? '';
  final bool hasProjects =
      document.querySelector('.game_cell[data-game_id]') != null;
  if (name.isEmpty && !hasProjects) return null;
  String? avatar = document
      .querySelector('.profile_header img, img.avatar, .user_avatar img')
      ?.attributes['src']
      ?.trim();
  if (avatar != null && avatar.startsWith('//')) avatar = 'https:$avatar';
  final String bio =
      document.querySelector('.profile_bio, .user_bio')?.text.trim() ?? '';
  return User(
    id: 0,
    name: creator,
    avatarId: null,
    avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
    about: UserAbout(
      bio: [
        if (name.isNotEmpty && name != creator) name,
        if (bio.isNotEmpty) bio,
        itchCreatorUrl(creator),
      ].join('\n'),
      comission: null,
    ),
    stats: const UserStats(
      createdAt: null,
      levelString: 'itch.io creator',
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

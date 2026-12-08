/// db.fursuit.me post and page parsing.
///
/// List pages (`/?c=browse&browsemode=full`) carry one
/// `div.card-item.card-mode-full` card per suit: thumbnail,
/// name, and Owner/Builders/Species meta rows. Detail pages
/// (`/?c=viewsuit&id=<n>`) carry a stats bar (Name/ID/Created/
/// Added/Updated/Views), Identity/Ownership/Details field
/// rows, and the photos: five directional slots (F/H/L/R/B)
/// plus "Other photos", each linking the full-size
/// `img/suits/<id>/<name>.jpg`. Shapes were checked against
/// live captures (fixtures in
/// `test/post/data/fixtures/fursuitdb/`, fetched 2026-12-06).
///
/// Multi-photo: a suit is one parent Post (the plain suit id,
/// main photo) whose `relationships.children` are the extra
/// photos as child Posts with synthetic ids (see
/// [fursuitDbChildPostId]); each child points back with
/// `parentId`. The main photo is the detail header photo (the
/// same one the list card shows); without a header it is the
/// head (H) slot, else the first photo.
///
/// Mapping notes: list cards carry no date, so a list post is
/// a partial with the epoch date and the detail fetch fills in
/// Added (the database date — Created is the suit's real-world
/// date, often empty or a `YYYY-01-01` placeholder, and is not
/// used), Views as `score` (the site's only counter; there
/// are no votes or favorites), description and children.
/// Tags are built from fields: species, builders (artist) and
/// general (species, special types, partial/fullsuit,
/// performing). Gender is a description line only, never a
/// tag, and no personal user data is read at all.
///
/// Everything here is defensive: a card that fails to parse
/// (including a photo-less suit) is skipped, while a detail
/// page without its stats/photos is a readable
/// [FursuitDbException].

library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('FursuitDb');

/// Whether [post] is only a db.fursuit.me list card, not the
/// full suit detail: cards carry no date (epoch), no Views
/// score and no children. The shared test detail/cache code
/// uses to fetch the detail instead of presenting the card as
/// a completed detail (the FurAffinity partial pattern).
bool isFursuitDbPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0;

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

String _cleanText(String? text) =>
    (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The suit id of a `?c=viewsuit&id=<n>` href, or `null`.
int? _suitIdFromHref(String? href) {
  if (href == null) return null;
  final Uri? uri = Uri.tryParse(href.replaceAll('&amp;', '&'));
  if (uri == null) return null;
  if (uri.queryParameters['c'] != 'viewsuit') return null;
  final int? id = int.tryParse(uri.queryParameters['id'] ?? '');
  return id != null && id > 0 ? id : null;
}

/// Values of the links in [element] whose href carries the
/// [param] filter (e.g. `fursuit_builders[]`): the link text,
/// in page order, de-duplicated. The builder info-icon link
/// (`builder_name=`) is not a filter link and is skipped.
List<String> _filterLinkValues(Element? element, String param) {
  if (element == null) return const [];
  final List<String> values = [];
  final Set<String> seen = {};
  for (final Element link in element.querySelectorAll('a[href]')) {
    final String href = (link.attributes['href'] ?? '').replaceAll(
      '&amp;',
      '&',
    );
    final Uri? uri = Uri.tryParse(href);
    if (uri == null || !uri.queryParameters.containsKey(param)) continue;
    final String text = _cleanText(link.text);
    if (text.isNotEmpty && seen.add(text.toLowerCase())) values.add(text);
  }
  return values;
}

Map<String, List<String>> _tags({
  required List<String> species,
  required List<String> builders,
  List<String> generalExtra = const [],
}) {
  List<String> normalized(List<String> values) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String value in values) {
      final String tag = fursuitDbNormalizeTag(value);
      if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
    }
    return tags;
  }

  return {
    'general': normalized([...species, ...generalExtra]),
    if (species.isNotEmpty) 'species': normalized(species),
    if (builders.isNotEmpty) 'artist': normalized(builders),
  };
}

Post _post({
  required int id,
  required String? file,
  required String? preview,
  required Map<String, List<String>> tags,
  required String? uploaderName,
  required DateTime createdAt,
  DateTime? updatedAt,
  int score = 0,
  required String description,
  required List<String> sources,
  required Relationships relationships,
}) => Post(
  id: id,
  file: file,
  // No intermediate sample tier: sample is the original, the
  // grid uses the 120px preview.
  sample: file,
  preview: preview,
  // The list thumbnail is a 120x120 crop and the detail page
  // publishes no dimensions; the viewer uses the real size
  // once the original loads.
  width: 120,
  height: 120,
  ext: _extensionOf(file, 'jpg'),
  size: 0,
  variants: null,
  tags: tags,
  uploaderId: 0,
  uploaderName: uploaderName,
  createdAt: createdAt,
  updatedAt: updatedAt,
  // Views on the detail page; 0 on list cards. The site has
  // no votes or favorites.
  score: score,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: description,
  sources: sources,
  pools: const [],
  relationships: relationships,
);

/// A parsed browse/search page: the suits on it and whether a
/// next page exists (the pager link titled `next page`).
/// Photo-less and malformed cards are skipped; an empty page
/// is an empty result (a search with no matches), not an
/// error.
({List<Post> posts, bool hasNextPage}) fursuitDbListPageFromHtml(
  String html, {
  String baseUrl = fursuitDbBaseUrl,
}) {
  final Document doc = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element card in doc.querySelectorAll(
    '.card-item.card-mode-full, a.photo-only-thumb',
  )) {
    final Post? post = fursuitDbPostFromCard(card, baseUrl: baseUrl);
    if (post != null && seen.add(post.id)) posts.add(post);
  }
  final bool hasNextPage = doc
      .querySelectorAll('table.pager a[title], a[title]')
      .any(
        (link) =>
            (link.attributes['title'] ?? '').trim().toLowerCase() ==
            'next page',
      );
  return (posts: posts, hasNextPage: hasNextPage);
}

/// One parsed `full` browse card (or a `photo` thumb link), or
/// `null` when it cannot be parsed — including a suit without
/// a photo, whose placeholder must never reach the grid.
Post? fursuitDbPostFromCard(Element card, {String baseUrl = fursuitDbBaseUrl}) {
  try {
    final Element? link =
        card.querySelector('a[href*="viewsuit"]') ??
        (card.localName == 'a' ? card : null);
    final int? id = _suitIdFromHref(link?.attributes['href']);
    if (id == null) return null;
    final Element? img = card.querySelector('img[src]');
    final String thumbSrc = (img?.attributes['src'] ?? '').trim();
    if (thumbSrc.isEmpty || thumbSrc.contains('img/site/')) return null;
    final String preview = fursuitDbImageUrl(thumbSrc);
    final String file = fursuitDbFullImageUrl(thumbSrc);

    final String name = _cleanText(
      card.querySelector('.card-title a')?.text ?? img?.attributes['alt'],
    );

    String? owner;
    List<String> builders = const [];
    List<String> species = const [];
    for (final Element meta in card.querySelectorAll('.card-meta')) {
      final String label = _cleanText(
        meta.querySelector('.label')?.text,
      ).toLowerCase();
      final Element? value = meta.querySelector('.value');
      if (value == null) continue;
      switch (label) {
        case 'owner':
          owner = _cleanText(value.querySelector('a')?.text ?? value.text);
          if (owner.isEmpty) owner = null;
        case 'builders':
          builders = _filterLinkValues(value, 'fursuit_builders[]');
        case 'species':
          species = _filterLinkValues(value, 'fursuit_species[]');
      }
    }

    return _post(
      id: id,
      file: file,
      preview: preview,
      tags: _tags(species: species, builders: builders),
      uploaderName: owner,
      // Cards carry no date: epoch marks the partial, the
      // detail fetch fills in Added.
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      description: name,
      sources: [
        fursuitDbSuitUrl(id),
        if (owner != null) fursuitDbUserUrl(owner),
      ],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable fursuit card', {'error': e});
    return null;
  }
}

/// One photo of a suit detail page.
typedef FursuitDbPhoto = ({String file, String? preview, String slot});

/// The photos of a suit detail page in stable order: the
/// directional slots F, H, L, R, B (from the
/// `BEGIN SWITCH:photo_<slot>` markers; a missing slot is a
/// placeholder image, never a link), then Other photos in
/// page order. De-duplicated by full-size URL.
List<FursuitDbPhoto> fursuitDbPhotosFromHtml(String html) {
  final Document doc = parse(html);
  final Map<String, Element> anchorsByFile = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    if (!href.contains('img/suits/')) continue;
    anchorsByFile[fursuitDbImageUrl(href)] = anchor;
  }

  final List<FursuitDbPhoto> photos = [];
  final Set<String> seen = {};
  void add(String file, String slot) {
    if (!seen.add(file)) return;
    final String? thumb = anchorsByFile[file]
        ?.querySelector('img[src]')
        ?.attributes['src'];
    photos.add((
      file: file,
      preview: thumb == null || thumb.trim().isEmpty
          ? null
          : fursuitDbImageUrl(thumb),
      slot: slot,
    ));
  }

  for (final String slot in const ['F', 'H', 'L', 'R', 'B']) {
    final RegExpMatch? match = RegExp(
      'BEGIN SWITCH:photo_$slot\\s*-->\\s*<a href="([^"]+)"',
    ).firstMatch(html);
    if (match != null) add(fursuitDbImageUrl(match.group(1)!), slot);
  }
  for (final Element anchor in doc.querySelectorAll('a.photos[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    if (href.contains('img/suits/')) {
      add(fursuitDbImageUrl(href), 'other');
    }
  }
  // Fallback for markup without the switch markers: every
  // remaining photo link in page order.
  for (final String file in anchorsByFile.keys) {
    add(file, 'other');
  }
  return photos;
}

DateTime? _parseDate(String? text) {
  final RegExpMatch? match = RegExp(
    r'(\d{4})-(\d{2})-(\d{2})',
  ).firstMatch(text ?? '');
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  );
}

/// Label -> value element of the detail field rows
/// (`.view-field-row`) and stats bar (`.info-item`), keyed by
/// lowercased label without its trailing colon.
Map<String, Element> _detailFields(Document doc) {
  final Map<String, Element> fields = {};
  for (final Element row in doc.querySelectorAll('.view-field-row')) {
    final String label = _cleanText(
      row.querySelector('.view-label')?.text,
    ).toLowerCase();
    final Element? value = row.querySelector('.view-value');
    if (label.isNotEmpty && value != null) fields[label] = value;
  }
  for (final Element item in doc.querySelectorAll(
    '.view-stats-bar .info-item',
  )) {
    final String label = _cleanText(
      item.querySelector('.stats-label')?.text,
    ).toLowerCase().replaceAll(RegExp(r':$'), '');
    if (label.isEmpty) continue;
    // The value is the item text after its label.
    final Element value = Element.tag('span')
      ..text = _cleanText(
        item.text,
      ).substring(_cleanText(item.querySelector('.stats-label')?.text).length);
    fields[label] = value;
  }
  return fields;
}

String _fieldText(Map<String, Element> fields, String label) =>
    _cleanText(fields[label]?.text);

/// Every Post of a suit detail page: the parent (main photo,
/// plain suit id) first, then one child per extra photo in
/// photo order. [listPost] is the cached list card when there
/// is one: its photo identifies the main photo and its preview
/// and owner survive.
///
/// Throws [FursuitDbException] when the page is not a suit
/// detail (deleted/unknown id, block page) or the suit has no
/// photos.
List<Post> fursuitDbSuitPostsFromDetailHtml(
  String html, {
  int? id,
  Post? listPost,
  String baseUrl = fursuitDbBaseUrl,
}) {
  final Document doc = parse(html);
  final Map<String, Element> fields = _detailFields(doc);
  final int suitId =
      int.tryParse(_fieldText(fields, 'id')) ?? id ?? listPost?.id ?? 0;
  final List<FursuitDbPhoto> photos = fursuitDbPhotosFromHtml(html);
  if (suitId <= 0 || fields.isEmpty || photos.isEmpty) {
    throw const FursuitDbException(
      'That fursuit is unavailable (deleted, unknown id, or '
      'it has no photos).',
    );
  }

  // The main photo: the header photo, else the list card's
  // photo, else the head slot, else the first photo.
  final String? headerSrc = doc
      .querySelector('img.suit-header-photo')
      ?.attributes['src'];
  final String? headerFile = headerSrc == null || headerSrc.trim().isEmpty
      ? null
      : fursuitDbFullImageUrl(headerSrc);
  int mainIndex = photos.indexWhere((photo) => photo.file == headerFile);
  if (mainIndex < 0 && listPost?.file != null) {
    mainIndex = photos.indexWhere((photo) => photo.file == listPost!.file);
  }
  if (mainIndex < 0) {
    mainIndex = photos.indexWhere((photo) => photo.slot == 'H');
  }
  if (mainIndex < 0) mainIndex = 0;

  final String name = _fieldText(fields, 'name').isNotEmpty
      ? _fieldText(fields, 'name')
      : _cleanText(doc.querySelector('.photo-name')?.text).isNotEmpty
      ? _cleanText(doc.querySelector('.photo-name')?.text)
      : listPost?.description ?? '';
  final List<String> species = _filterLinkValues(
    fields['species'],
    'fursuit_species[]',
  );
  final List<String> builders = _filterLinkValues(
    fields['built by'],
    'fursuit_builders[]',
  );

  String? owner;
  final Element? ownerField = fields['owner'];
  for (final Element link
      in ownerField?.querySelectorAll('a[href]') ?? const <Element>[]) {
    final Uri? uri = Uri.tryParse(
      (link.attributes['href'] ?? '').replaceAll('&amp;', '&'),
    );
    final String? nick = uri?.queryParameters['nick'];
    if (uri?.queryParameters['c'] == 'viewuser' && nick != null) {
      owner = nick.trim();
      break;
    }
  }
  owner ??= _cleanText(ownerField?.text).isEmpty
      ? listPost?.uploaderName
      : _cleanText(ownerField?.text);

  final DateTime createdAt =
      _parseDate(_fieldText(fields, 'added')) ??
      _parseDate(_fieldText(fields, 'updated')) ??
      listPost?.createdAt ??
      DateTime.fromMillisecondsSinceEpoch(0);
  final DateTime? updatedAt = _parseDate(_fieldText(fields, 'updated'));
  final int views =
      int.tryParse(_fieldText(fields, 'views').replaceAll(RegExp(r'\D'), '')) ??
      0;

  final String partial = _fieldText(fields, 'partial fursuit').toLowerCase();
  final String performing = _fieldText(
    fields,
    'available for performing',
  ).toLowerCase();
  final List<String> specialTypes = _fieldText(fields, 'special types')
      .split(',')
      .map(_cleanText)
      .where((value) => value.isNotEmpty && value != '-')
      .toList();
  final Map<String, List<String>> tags = _tags(
    species: species,
    builders: builders,
    generalExtra: [
      ...specialTypes,
      if (partial == 'yes') 'partial_fursuit',
      if (partial == 'no') 'fullsuit',
      if (performing == 'yes') 'performing',
    ],
  );

  String line(String label, String field) {
    final String value = _fieldText(fields, field);
    return value.isEmpty || value == '-' ? '' : '$label: $value';
  }

  final String description = [
    name,
    _fieldText(fields, 'description'),
    _fieldText(fields, 'characteristics'),
    _fieldText(fields, 'notes'),
    // Gender is a description line only, never a tag.
    line('Gender', 'gender'),
    line('Partial fursuit', 'partial fursuit'),
    line('Special types', 'special types'),
    line('Available for performing', 'available for performing'),
    line('Toonyness', 'toonyness'),
    line('Cons attended', 'cons attended'),
    line('Cons planned', 'cons planned'),
  ].where((part) => part.isNotEmpty).join('\n\n');

  final List<String> sources = [
    fursuitDbSuitUrl(suitId),
    if (owner != null && owner.isNotEmpty) fursuitDbUserUrl(owner),
  ];
  final List<int> childIds = [
    for (int i = 0; i < photos.length; i++)
      if (i != mainIndex) fursuitDbChildPostId(suitId, i),
  ];

  Post build(int index) {
    final FursuitDbPhoto photo = photos[index];
    final bool isMain = index == mainIndex;
    return _post(
      id: isMain ? suitId : fursuitDbChildPostId(suitId, index),
      file: photo.file,
      preview: isMain
          ? listPost?.preview ??
                (headerSrc == null || headerSrc.trim().isEmpty
                    ? photo.preview
                    : fursuitDbImageUrl(headerSrc))
          : photo.preview,
      tags: tags,
      uploaderName: owner,
      createdAt: createdAt,
      updatedAt: updatedAt,
      score: views,
      description: isMain
          ? description
          : [
              description,
              'Photo ${index + 1} of ${photos.length}.',
            ].where((part) => part.isNotEmpty).join('\n\n'),
      sources: sources,
      relationships: Relationships(
        parentId: isMain ? null : suitId,
        hasChildren: isMain && childIds.isNotEmpty,
        hasActiveChildren: isMain && childIds.isNotEmpty ? true : null,
        children: isMain ? childIds : const [],
      ),
    );
  }

  return [
    build(mainIndex),
    for (int i = 0; i < photos.length; i++)
      if (i != mainIndex) build(i),
  ];
}

/// The Post of a suit detail page: the parent (main photo),
/// or the child photo at [photoIndex] when given.
Post fursuitDbPostFromDetailHtml(
  String html, {
  int? id,
  Post? listPost,
  int? photoIndex,
  String baseUrl = fursuitDbBaseUrl,
}) {
  final List<Post> posts = fursuitDbSuitPostsFromDetailHtml(
    html,
    id: id,
    listPost: listPost,
    baseUrl: baseUrl,
  );
  if (photoIndex == null) return posts.first;
  final int suitId = posts.first.id;
  final int childId = fursuitDbChildPostId(suitId, photoIndex);
  for (final Post post in posts) {
    if (post.id == childId) return post;
  }
  throw const FursuitDbException(
    'That fursuit photo is unavailable (the suit has fewer '
    'photos now).',
  );
}

/// A minimal db.fursuit.me user from their page: the nick is
/// the identity. Personal fields the site publishes
/// (birthdate, country/city, last login, gender) are never
/// read. Returns `null` when the page carries no nick, so an
/// unknown user cannot be confirmed.
User? fursuitDbUserFromHtml(String html, {required String username}) {
  final Document doc = parse(html);
  final Map<String, Element> fields = _detailFields(doc);
  String nick = _fieldText(fields, 'nick');
  if (nick.isEmpty) nick = _fieldText(fields, 'name');
  if (nick.isEmpty) {
    // Fallback: a viewuser link naming this user.
    for (final Element link in doc.querySelectorAll('a[href]')) {
      final FursuitDbLink? parsed = parseFursuitDbLink(
        link.attributes['href'] ?? '',
      );
      if (parsed != null &&
          parsed.kind == 'user' &&
          parsed.username?.toLowerCase() == username.toLowerCase()) {
        nick = parsed.username!;
        break;
      }
    }
  }
  if (nick.isEmpty) return null;
  return User(
    id: 0,
    name: nick,
    avatarId: null,
    about: const UserAbout(bio: null, comission: null),
    stats: const UserStats(
      createdAt: null,
      levelString: null,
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

/// One guest HTML GET against db.fursuit.me, with readable
/// errors: 404 is "not found", 403/429 are the bot/rate-limit
/// walls, anything else names the HTTP status. Sequential
/// paged reads only — the site is small and old.
Future<String> fursuitDbHtmlGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
}) async {
  final Response response;
  try {
    response = await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        // Browser-navigation headers: the site is an old PHP
        // stack that never answered the app's bare request from
        // the phone (no Accept, app user agent, Cronet), while
        // plain browser-like clients load it fine.
        headers: const {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,'
              '*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
          'Upgrade-Insecure-Requests': '1',
          'Referer': '$fursuitDbBaseUrl/',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
        },
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status != null) throw _fursuitDbStatusError(status);
    throw FursuitDbException(
      'Could not reach db.fursuit.me: ${e.message ?? e.type.name}. '
      '$fursuitDbUnavailableHelp',
    );
  }
  final int status = response.statusCode ?? 200;
  if (status == 403 || status == 429) {
    // Last try: read through the hidden WebView (a real
    // browser), like FurAffinity. The phone's plain HTTP is
    // walled off (403, 2026-12-07) even with browser headers
    // over dart:io.
    final WebsiteDocumentReader? reader = websiteDocumentReader;
    if (reader != null) {
      try {
        final Uri uri = Uri.parse(url).replace(
          queryParameters: queryParameters?.map(
            (key, value) => MapEntry(key, value.toString()),
          ),
        );
        final String html = await reader(
          host: fursuitDbBaseUrl,
          url: uri.toString(),
        );
        if (html.contains('card-item') ||
            html.contains('viewsuit') ||
            html.contains('viewuser')) {
          return html;
        }
      } on Object catch (e) {
        _logger.debug('WebView fallback failed', {'error': '$e'});
      }
    }
  }
  if (status >= 400) throw _fursuitDbStatusError(status);
  final Object? data = response.data;
  if (data is String) return data;
  throw const FursuitDbException(
    'db.fursuit.me answered with a page the app could not '
    'read. Try again later.',
  );
}

FursuitDbException _fursuitDbStatusError(int status) => switch (status) {
  404 => const FursuitDbException(
    'db.fursuit.me could not find that suit or user (404).',
    statusCode: 404,
  ),
  403 => const FursuitDbException(
    'db.fursuit.me blocked this guest request (HTTP 403). '
    'Try again later or on another connection.',
    statusCode: 403,
  ),
  429 => const FursuitDbException(
    'db.fursuit.me rate-limited the guest request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => FursuitDbException(
    'db.fursuit.me answered with HTTP $status. '
    '$fursuitDbUnavailableHelp',
    statusCode: status,
  ),
};

/// Fetches the suit a db.fursuit.me link points at as guest,
/// for the shared References/tag-sync/template paths. Returns
/// `null` when the link is not a suit link.
Future<Post?> fetchFursuitDbPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final FursuitDbLink? parsed = parseFursuitDbLink(link);
  if (parsed == null || parsed.kind != 'suit' || parsed.suitId == null) {
    return null;
  }
  final String html = await fursuitDbHtmlGet(
    dio,
    fursuitDbSuitUrl(parsed.suitId!),
    cancelToken: cancelToken,
  );
  return fursuitDbPostFromDetailHtml(html, id: parsed.suitId);
}

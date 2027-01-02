/// Registry for the manually added Custom Host gallery sources.
///
/// None of these sites is a preset or a recommendation. The
/// adapter only activates after the user enables Custom Hosts
/// and types/pastes the exact host or a link on it. Reads are
/// user-initiated, sequential and read-only; purchases, bids,
/// messages, orders and payments are never automated.
library;

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import 'package:e1547/shared/data/ehentai.dart';
import 'package:e1547/shared/data/json_gallery.dart';

enum CustomHostSourceId {
  artistAlley,
  furYch,
  ychArt,
  commissionsGg,
  ychCommishes,
  commissIo,
  vgen,
  furForge,
  furTrack,
  eHentai,
  exHentai,
  // §482: Sheezy.Art is an official preset (Okami), not a
  // Custom Host; it reuses this HTML adapter machinery
  // because the site publishes no reader API.
  sheezy,
  // §261: a JSON gallery the user declared in Dev Tools.
  userJson,
}

class CustomHostSource {
  const CustomHostSource({
    required this.id,
    required this.name,
    required this.host,
    required this.baseUrl,
    required this.signInMethod,
    required this.websiteSession,
    required this.defaultRating,
  });

  final CustomHostSourceId id;
  final String name;
  final String host;
  final String baseUrl;
  final String signInMethod;

  /// Whether an optional website session unlocks real account
  /// content (mature/explicit settings, account listings or
  /// other content guests cannot see). FurTrack offers an
  /// optional website session too; automated reading still
  /// needs its approval/API (see its FAQ).
  final bool websiteSession;

  /// Rating used when a card/detail carries no rating signal:
  /// `s` only where the site itself forbids adult content,
  /// otherwise `q` instead of inventing a Safe tier.
  final String defaultRating;
}

const List<CustomHostSource> customHostGallerySources = [
  CustomHostSource(
    id: CustomHostSourceId.artistAlley,
    name: 'Artist Alley',
    host: 'artistalley.org',
    baseUrl: 'https://artistalley.org',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 's',
  ),
  CustomHostSource(
    id: CustomHostSourceId.furYch,
    name: 'FurYCH',
    host: 'furych.com',
    baseUrl: 'https://furych.com',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.ychArt,
    name: 'YCH.art',
    host: 'ych.art',
    baseUrl: 'https://ych.art',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.commissionsGg,
    name: 'Commissions.gg',
    host: 'commissions.gg',
    baseUrl: 'https://www.commissions.gg',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 's',
  ),
  CustomHostSource(
    id: CustomHostSourceId.ychCommishes,
    name: 'YCH.Commishes',
    host: 'ych.commishes.com',
    baseUrl: 'https://ych.commishes.com',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.commissIo,
    name: 'Commiss.io',
    host: 'commiss.io',
    baseUrl: 'https://commiss.io',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.vgen,
    name: 'VGen',
    host: 'vgen.co',
    baseUrl: 'https://vgen.co',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.furForge,
    name: 'FurForge',
    host: 'furforge.com',
    baseUrl: 'https://furforge.com',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  // E-Hentai / ExHentai (§213): compatibility only, manually
  // added, never presets or recommendations. Guest reads
  // public E-Hentai galleries; the optional website session
  // unlocks Favorites/Watched and ExHentai itself.
  CustomHostSource(
    id: CustomHostSourceId.eHentai,
    name: 'E-Hentai',
    host: 'e-hentai.org',
    baseUrl: 'https://e-hentai.org',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 'e',
  ),
  CustomHostSource(
    id: CustomHostSourceId.exHentai,
    name: 'ExHentai',
    host: 'exhentai.org',
    baseUrl: 'https://exhentai.org',
    signInMethod: 'Website session (required)',
    websiteSession: true,
    defaultRating: 'e',
  ),
  // §482 Sheezy.Art preset: browse/search/artist/detail
  // HTML. §681: guest browse did not load on Okami's
  // tablet, so the website session is required (explicit
  // also needs the site's age verification). Read-only:
  // no like/follow writes are guessed without a HAR.
  CustomHostSource(
    id: CustomHostSourceId.sheezy,
    name: 'Sheezy.Art',
    host: 'sheezy.art',
    baseUrl: 'https://sheezy.art',
    signInMethod: 'Website session (required)',
    websiteSession: true,
    defaultRating: 'q',
  ),
  CustomHostSource(
    id: CustomHostSourceId.furTrack,
    name: 'FurTrack',
    host: 'furtrack.com',
    baseUrl: 'https://www.furtrack.com',
    signInMethod: 'Website session (optional)',
    websiteSession: true,
    defaultRating: 's',
  ),
];

/// §1219 (Okami 2026-12-30): Commiss.io and FurTrack are
/// retired for now — FurTrack makes no sense until its API
/// access exists. They are no longer offered anywhere (no
/// Add tile, no Dev Tools tester entry, no new account), but
/// the registry entry, adapter and session machinery stay so
/// identities, bookmarks, downloads and works the user
/// already saved keep resolving; nothing user-owned is
/// deleted. Removing an id from this set brings it back.
const Set<CustomHostSourceId> retiredCustomHostIds = {
  CustomHostSourceId.commissIo,
  CustomHostSourceId.furTrack,
};

/// Custom Hosts the app may offer for adding (§1219).
List<CustomHostSource> get offeredCustomHostGallerySources =>
    customHostGallerySources
        .where((source) => !retiredCustomHostIds.contains(source.id))
        .toList(growable: false);

bool isRetiredCustomHostHost(String input) {
  final CustomHostSource? source = customHostGallerySourceForHost(input);
  return source != null && retiredCustomHostIds.contains(source.id);
}

class CustomHostException implements Exception {
  const CustomHostException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Bare host name for a host URL, bare host or pasted link.
String bareCustomHostName(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

CustomHostSource? customHostGallerySourceForHost(String input) {
  final String host = bareCustomHostName(input);
  for (final CustomHostSource source in customHostGallerySources) {
    if (source.host == host) return source;
  }
  // YCH.Commishes artist portfolios live on their own subdomain;
  // they belong to the same manually added source.
  if (host == 'portfolio.commishes.com' || host == 'loot.commishes.com') {
    return customHostGallerySources.firstWhere(
      (source) => source.id == CustomHostSourceId.ychCommishes,
    );
  }
  // §261: a spec the user built and saved in Dev Tools turns
  // that exact host into a guest JSON gallery Custom Host.
  final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(host);
  if (spec != null) {
    return CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: spec.name,
      host: spec.host,
      baseUrl: spec.baseUrl,
      signInMethod: spec.needsSignIn
          ? '${spec.authModeLabel} (optional, for '
                'favourites/follows/likes)'
          : 'Guest (JSON gallery spec from Dev Tools)',
      websiteSession: spec.authWeb,
      defaultRating: spec.defaultRating,
    );
  }
  return null;
}

bool isCustomHostGalleryHost(String input) =>
    customHostGallerySourceForHost(input) != null;

/// §278: a user JSON gallery that declared a like
/// endpoint is the one Custom Host that is not read-only
/// for the heart; everything else stays read-only.
bool jsonGalleryLikesEnabled(String input) =>
    JsonGallerySpecs.instance.forHost(bareCustomHostName(input))?.hasLikes ??
    false;

/// §354: the Dev Tools spec for a host, if any.
JsonGallerySpec? jsonGallerySpecForHost(String input) =>
    JsonGallerySpecs.instance.forHost(bareCustomHostName(input));

bool isCustomHostWebsiteSessionHost(String input) =>
    bareCustomHostName(input) == 'tailspace.com' ||
    (customHostGallerySourceForHost(input)?.websiteSession ?? false);

bool isFurTrackHost(String input) =>
    customHostGallerySourceForHost(input)?.id == CustomHostSourceId.furTrack;

/// §482: Sheezy.Art preset host (adapter registry above,
/// but never labelled CUSTOM and never gated behind the
/// Custom Hosts switch).
bool isSheezyHost(String input) => bareCustomHostName(input) == 'sheezy.art';

/// Every read-only Custom Host gallery, including the two that
/// already had dedicated adapters (Tailspace and FurPic).
bool isReadOnlyCustomHostGalleryHost(String input) {
  final String host = bareCustomHostName(input);
  return host == 'tailspace.com' ||
      host == 'furpic.net' ||
      isCustomHostGalleryHost(input);
}

String customHostDisplayName(String input) {
  final String host = bareCustomHostName(input);
  if (host == 'tailspace.com') return 'Tailspace';
  if (host == 'furpic.net') return 'FurPic';
  return customHostGallerySourceForHost(input)?.name ?? host;
}

String customHostNormalizeTag(String value) {
  const Map<String, String> accents = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ä': 'a',
    'ã': 'a',
    'å': 'a',
    'æ': 'ae',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'ö': 'o',
    'õ': 'o',
    'ø': 'o',
    'œ': 'oe',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
    'ñ': 'n',
    'ç': 'c',
    'ß': 'ss',
  };
  String text = value.trim().toLowerCase();
  accents.forEach((from, to) => text = text.replaceAll(from, to));
  return text
      .replaceAll(RegExp(r'[^a-z0-9-]+'), '_')
      .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
}

/// Stable in-app id for a Custom Host detail URL. Detail URLs
/// carry slugs/UUIDs/query ids, so the registry maps the hash
/// back to the canonical URL seen this run.
int customHostPostId(CustomHostSource source, String url) {
  final String key = '${source.host}|$url';
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _customHostPostUrls = {};

int registerCustomHostPostUrl(CustomHostSource source, String url) {
  final int id = customHostPostId(source, url);
  _customHostPostUrls[id] = url;
  return id;
}

String? customHostPostUrlForId(int id) => _customHostPostUrls[id];

class CustomHostLink {
  const CustomHostLink({
    required this.source,
    required this.kind,
    required this.url,
    this.username,
    this.searchTags,
  });

  final CustomHostSource source;

  /// `post`, `user` or `search`.
  final String kind;
  final String url;
  final String? username;
  final String? searchTags;

  int get postId => registerCustomHostPostUrl(source, url);
}

const Set<String> _reservedUsernames = {
  'about',
  'account',
  'admin',
  'api',
  'artists',
  'auctions',
  'become-a-creator',
  'blog',
  'browse',
  'categories',
  'category',
  'commissions',
  'dashboard',
  'discover',
  'explore',
  'faq',
  'help',
  'home',
  'index',
  'listings',
  'login',
  'logout',
  'messages',
  'news',
  'notifications',
  'persona',
  'rules',
  'staff',
  'orders',
  'portfolio',
  'privacy',
  'profile',
  'projects',
  'register',
  'search',
  'settings',
  'shop',
  'signup',
  'store',
  'support',
  'tags',
  'terms',
  'terms-condition',
  'user',
  'users',
};

bool _isUsername(String value) =>
    value.isNotEmpty &&
    !_reservedUsernames.contains(value.toLowerCase()) &&
    RegExp(r'^[A-Za-z0-9_.\-~]+$').hasMatch(value);

String customHostProfileUrl(CustomHostSource source, String username) {
  final String name = username.trim().replaceFirst('@', '');
  final String encoded = Uri.encodeComponent(name);
  return switch (source.id) {
    CustomHostSourceId.artistAlley => '${source.baseUrl}/@$encoded',
    CustomHostSourceId.furYch => '${source.baseUrl}/en/artists/$encoded',
    CustomHostSourceId.ychArt => '${source.baseUrl}/user/$encoded/auctions',
    CustomHostSourceId.commissionsGg => '${source.baseUrl}/$encoded',
    CustomHostSourceId.ychCommishes =>
      'https://portfolio.commishes.com/user/$encoded/',
    CustomHostSourceId.commissIo => '${source.baseUrl}/$encoded',
    CustomHostSourceId.vgen => '${source.baseUrl}/$encoded',
    CustomHostSourceId.furForge => '${source.baseUrl}/store/$encoded/',
    CustomHostSourceId.furTrack =>
      '${source.baseUrl}/user/$encoded/photography',
    // §482: profile at /<username>; uploads read through
    // the site search (@username) in the search plan.
    CustomHostSourceId.sheezy => '${source.baseUrl}/$encoded',
    CustomHostSourceId.eHentai ||
    CustomHostSourceId.exHentai => '${source.baseUrl}/uploader/$encoded',
    // §261: one artist, declared in the spec; their uploads
    // are the whole gallery.
    CustomHostSourceId.userJson => '${source.baseUrl}/',
  };
}

String customHostBrowseUrl(CustomHostSource source) => switch (source.id) {
  CustomHostSourceId.artistAlley => '${source.baseUrl}/browse?sort=newest',
  CustomHostSourceId.furYch => '${source.baseUrl}/en/listings',
  CustomHostSourceId.commissionsGg =>
    '${source.baseUrl}/commissions/illustrations',
  // §660: public home lists featured/recent; /listings/ 404s guest.
  CustomHostSourceId.furForge => '${source.baseUrl}/',
  // §482: newest first through the site's own search.
  CustomHostSourceId.sheezy =>
    '${source.baseUrl}/browse?q=${Uri.encodeQueryComponent('>date')}',
  _ => '${source.baseUrl}/',
};

/// Parses a detail/profile/search link on one of the nine
/// Custom Hosts. Anything else returns null instead of being
/// guessed into a post.
CustomHostLink? parseCustomHostLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final CustomHostSource? source = customHostGallerySourceForHost(uri.host);
  if (source == null) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final String canonical = uri
      .replace(query: '', fragment: '')
      .toString()
      .replaceFirst(RegExp(r'\?#?$'), '');

  CustomHostLink post(String url, {String? username}) => CustomHostLink(
    source: source,
    kind: 'post',
    url: url,
    username: username,
  );
  CustomHostLink user(String username, {String? url}) => CustomHostLink(
    source: source,
    kind: 'user',
    url: url ?? customHostProfileUrl(source, username),
    username: username,
  );

  switch (source.id) {
    case CustomHostSourceId.artistAlley:
      if (segments.isEmpty || !segments.first.startsWith('@')) return null;
      final String username = segments.first.substring(1);
      if (!_isUsername(username)) return null;
      if (segments.length == 1) return user(username);
      const Set<String> profileTabs = {'about', 'policies', 'reviews', 'shop'};
      if (segments.length == 2 && !profileTabs.contains(segments[1])) {
        return post(canonical, username: username);
      }
      return user(username);
    case CustomHostSourceId.furYch:
      final List<String> rest =
          segments.isNotEmpty &&
              RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first) &&
              segments.length > 1
          ? segments.sublist(1)
          : segments;
      if (rest.length == 2 && rest.first == 'listings') {
        return post(canonical);
      }
      if (rest.length == 2 &&
          const {'artist', 'artists', 'user', 'users'}.contains(rest.first) &&
          _isUsername(rest[1])) {
        return user(rest[1], url: canonical);
      }
      return null;
    case CustomHostSourceId.ychArt:
      if (segments.length >= 2 && segments.first == 'auction') {
        return post(canonical);
      }
      if (segments.length >= 2 &&
          segments.first == 'user' &&
          _isUsername(segments[1])) {
        return user(segments[1]);
      }
      return null;
    case CustomHostSourceId.commissionsGg:
      final String? detailId = uri.queryParameters['detailId'];
      if (detailId != null && detailId.isNotEmpty) {
        final String? username =
            segments.length == 1 && _isUsername(segments.first)
            ? segments.first
            : null;
        return post(
          username == null
              ? '${source.baseUrl}/?detailId=$detailId'
              : '${source.baseUrl}/$username?detailId=$detailId',
          username: username,
        );
      }
      if (segments.length == 1 && _isUsername(segments.first)) {
        return user(segments.first);
      }
      return null;
    case CustomHostSourceId.ychCommishes:
      if (bareCustomHostName(uri.host) == 'portfolio.commishes.com') {
        if (segments.length >= 3 &&
            segments[0] == 'upload' &&
            segments[1] == 'show') {
          return post(canonical);
        }
        if (segments.length >= 2 &&
            segments.first == 'user' &&
            _isUsername(segments[1])) {
          return user(segments[1], url: canonical);
        }
        return null;
      }
      if (segments.length >= 3 &&
          segments[0] == 'auction' &&
          segments[1] == 'show') {
        return post(canonical);
      }
      if (segments.length >= 2 &&
          segments.first == 'user' &&
          _isUsername(segments[1])) {
        return user(segments[1]);
      }
      return null;
    case CustomHostSourceId.commissIo:
      if (segments.length == 2 && segments.first == 'listings') {
        return post(canonical);
      }
      if (segments.length == 1 && _isUsername(segments.first)) {
        return user(segments.first);
      }
      if (segments.length == 2 &&
          segments[1] == 'workboard' &&
          _isUsername(segments.first)) {
        return user(segments.first, url: canonical);
      }
      return null;
    case CustomHostSourceId.vgen:
      if (segments.length == 2 && segments.first == 'service') {
        return post(canonical);
      }
      if (segments.isEmpty || !_isUsername(segments.first)) return null;
      final String username = segments.first;
      if (segments.length == 1) return user(username);
      if (segments.length >= 3 &&
          const {
            'service',
            'portfolio',
            'showcase',
            'collection',
          }.contains(segments[1])) {
        return post(canonical, username: username);
      }
      return user(username);
    case CustomHostSourceId.furForge:
      if (segments.length >= 3 && segments.first == 'listing') {
        return post(canonical);
      }
      if (segments.length >= 2 &&
          segments.first == 'store' &&
          _isUsername(segments[1])) {
        return user(segments[1]);
      }
      return null;
    case CustomHostSourceId.furTrack:
      if (segments.length == 2 &&
          segments.first == 'p' &&
          RegExp(r'^\d+$').hasMatch(segments[1])) {
        return post('${source.baseUrl}/p/${segments[1]}');
      }
      if (segments.length >= 2 &&
          segments.first == 'user' &&
          _isUsername(segments[1])) {
        return user(segments[1]);
      }
      if (segments.length == 2 && segments.first == 'index') {
        final String tags = segments[1]
            .split('+')
            .map((part) {
              final int colon = part.indexOf(':');
              if (colon > 0) {
                return '${part.substring(0, colon)}:'
                    '${customHostNormalizeTag(part.substring(colon + 1))}';
              }
              return customHostNormalizeTag(part);
            })
            .where((part) => part.isNotEmpty)
            .join(' ');
        return CustomHostLink(
          source: source,
          kind: 'search',
          url: canonical,
          searchTags: tags,
        );
      }
      return null;
    case CustomHostSourceId.sheezy:
      // §482: /<user>/gallery/<slug> artwork,
      // /<user>/persona/<persona>/gallery/<slug> persona
      // artwork, /<user> profile, /browse?q= search.
      if (segments.isNotEmpty && segments.first == 'browse') {
        final String q = (uri.queryParameters['q'] ?? '').trim();
        final List<String> terms = [
          for (final String token in q.split(RegExp(r'\s+')))
            if (token.startsWith('#') && token.length > 1)
              customHostNormalizeTag(token.substring(1))
            else if (token.startsWith('@') && token.length > 1)
              'user:${token.substring(1).split('\$').first}',
        ].where((term) => term.isNotEmpty).toList();
        return CustomHostLink(
          source: source,
          kind: 'search',
          url: canonical,
          searchTags: terms.join(' '),
        );
      }
      if (segments.isEmpty || !_isUsername(segments.first)) return null;
      final String username = segments.first;
      if (segments.length == 1) return user(username);
      if (segments.length == 3 && segments[1] == 'gallery') {
        return post(canonical, username: username);
      }
      if (segments.length == 5 &&
          segments[1] == 'persona' &&
          segments[3] == 'gallery') {
        return post(canonical, username: username);
      }
      if (segments.length == 2 &&
          const {'gallery', 'journal', 'friends'}.contains(segments[1])) {
        return user(username);
      }
      return null;
    case CustomHostSourceId.eHentai || CustomHostSourceId.exHentai:
      // Dedicated parser (parseEhentaiLink) handles gallery,
      // page, uploader, search, popular, watched, favorites.
      return null;
    case CustomHostSourceId.userJson:
      // §261: a detail link matches a section template with
      // the {id} filled in (path + query shape).
      final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(
        source.host,
      );
      if (spec == null) return null;
      // §263/§276: listing links open Gallery search:
      // ?q= search, ?filter= category, ?tag= tag and
      // ?artist= artist (detail posts use ?id= below).
      // Declared section parameter names win; canonical
      // aliases stay as fallback for older specs.
      String valueFor(List<String> names) {
        for (final String name in names) {
          final String value = (uri.queryParameters[name] ?? '').trim();
          if (value.isNotEmpty) return value;
        }
        return '';
      }

      final JsonGallerySection? listingSection = spec.sections.where((section) {
        final Uri? declared = Uri.tryParse(section.listingUrl);
        return declared != null && declared.path == uri.path;
      }).firstOrNull;
      final JsonGallerySection params =
          listingSection ??
          (spec.sections.isEmpty
              ? const JsonGallerySection(
                  label: '',
                  jsonUrl: '',
                  detailTemplate: '',
                )
              : spec.sections.first);
      final String q = valueFor([params.searchParam, 'q', 'search', 'query']);
      final String filter = valueFor([
        params.filterParam,
        'filter',
        'category',
      ]);
      final String tag = valueFor([params.tagParam, 'tag']);
      final String artist = valueFor([params.artistParam, 'artist']);
      final bool listing = listingSection != null;
      if ((q.isNotEmpty ||
              filter.isNotEmpty ||
              tag.isNotEmpty ||
              artist.isNotEmpty) &&
          (listing || uri.path.endsWith('.html'))) {
        final List<String> terms = [
          if (q.isNotEmpty) q,
          if (filter.isNotEmpty && filter.toLowerCase() != 'all')
            'category:${customHostNormalizeTag(filter)}',
          if (tag.isNotEmpty && tag.toLowerCase() != 'all')
            customHostNormalizeTag(tag),
          if (artist.isNotEmpty && artist.toLowerCase() != 'all')
            'artist:${customHostNormalizeTag(artist)}',
        ];
        if (terms.isNotEmpty) {
          return CustomHostLink(
            source: source,
            kind: 'search',
            url: uri.toString(),
            searchTags: terms.join(' '),
          );
        }
      }
      for (final JsonGallerySection section in spec.sections) {
        final Uri? template = Uri.tryParse(
          section.detailTemplate.replaceAll('{id}', 'X'),
        );
        if (template == null) continue;
        if (template.path == uri.path &&
            template.queryParameters.keys.every(
              (key) => uri.queryParameters.containsKey(key),
            )) {
          return post(uri.toString(), username: spec.artist);
        }
      }
      return null;
  }
}

class CustomHostSearchPlan {
  const CustomHostSearchPlan({
    required this.url,
    this.localTerms = const [],
    this.artist,
    this.rating,
    this.sort,
    this.detailUrl,
    this.category,
    this.queryText = '',
  });

  final String url;

  /// Terms the site has no verified search parameter for.
  /// They filter the one fetched page locally instead of
  /// pretending an invented endpoint searched them.
  final List<String> localTerms;
  final String? artist;
  final String? rating;
  final String? sort;
  final String? detailUrl;
  final String? category;
  final String queryText;
}

String _furTrackIndexPart(String prefix, String value) {
  final String tag = customHostNormalizeTag(value);
  return prefix.isEmpty ? tag : '$prefix:$tag';
}

/// Translates the Gallery tag box to one honest page read.
///
/// Supported everywhere: empty (browse), `user:`/`artist:`/
/// `uploader:` (the artist's uploads/profile), `rating:s|q|e`
/// where the site permits that tier, `category:`/`tag:` and
/// plain words (site route where one is verified, otherwise a
/// local filter over the fetched page), and `id:<detail link>`.
/// FurTrack additionally maps `character:`/`maker:`/
/// `photographer:`/`event:`/`species:` and plain tags to its
/// canonical `/index/<tag>+<credit:name>` routes.
CustomHostSearchPlan customHostSearchPlan(
  CustomHostSource source,
  String tags, {
  String? fallbackUsername,
  bool nsfwHidden = false,
}) {
  String? artist;
  String? rating;
  String? sort;
  String? category;
  String? detailUrl;
  final List<String> plain = [];
  final List<String> credits = [];
  final List<String> local = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final int colon = token.indexOf(':');
    final String prefix = colon > 0
        ? token.substring(0, colon).toLowerCase()
        : '';
    final String value = colon > 0 ? token.substring(colon + 1).trim() : token;
    switch (prefix) {
      case 'user' || 'artist' || 'uploader':
        artist = value.replaceFirst('@', '');
      case 'rating':
        rating = switch (value.toLowerCase()) {
          's' || 'safe' || 'general' => 's',
          'q' || 'questionable' || 'suggestive' || 'mature' => 'q',
          'e' || 'explicit' || 'adult' => 'e',
          _ => throw CustomHostException(
            '${source.name} rating must be rating:s, rating:q or rating:e.',
          ),
        };
      case 'order' || 'sort':
        sort = value.toLowerCase();
      case 'category' || 'type':
        category = customHostNormalizeTag(value);
      case 'tag':
        plain.add(value);
      case 'character' ||
          'maker' ||
          'photographer' ||
          'fursuiter' ||
          'event' ||
          'species':
        credits.add('$prefix:${customHostNormalizeTag(value)}');
        local.add(value.replaceAll('_', ' '));
      case 'id':
        final CustomHostLink? parsed = parseCustomHostLink(value);
        if (parsed != null && parsed.kind == 'post') {
          detailUrl = parsed.url;
        } else if (source.id == CustomHostSourceId.furTrack &&
            RegExp(r'^\d+$').hasMatch(value)) {
          detailUrl = '${source.baseUrl}/p/$value';
        } else {
          throw CustomHostException(
            'That ${source.name} post is not loaded yet. Open it '
            'from a gallery, a search or its link first.',
          );
        }
      case 'fav' || 'favorites' || 'favourites':
        throw CustomHostException(
          '${source.name} favorites are not read in the app; '
          'this Custom Host source is read-only.',
        );
      default:
        if (prefix.isEmpty) {
          plain.add(token);
        } else {
          local.add(value.replaceAll('_', ' '));
        }
    }
  }

  if (rating == 'e' &&
      (source.id == CustomHostSourceId.artistAlley ||
          source.id == CustomHostSourceId.commissionsGg)) {
    throw CustomHostException(
      '${source.name} does not permit explicit adult content, '
      'so rating:e has nothing to show there.',
    );
  }
  if ((rating == 'q' || rating == 'e') &&
      source.id == CustomHostSourceId.furTrack) {
    throw const CustomHostException(
      'FurTrack is SFW and does not permit adult content yet, '
      'so every post is rating:s there.',
    );
  }

  if (detailUrl != null) {
    return CustomHostSearchPlan(
      url: detailUrl,
      rating: rating,
      sort: sort,
      detailUrl: detailUrl,
    );
  }

  String url;
  final List<String> localTerms = [...local];
  if (source.id == CustomHostSourceId.sheezy) {
    // §482: the site's own search syntax (wiki): #tag,
    // @username, !rating, >sort, <type>. Plain words are
    // tags there; quoted text search is not invented.
    final List<String> terms = [
      for (final String term in plain)
        '#${customHostNormalizeTag(term).replaceAll('_', '-')}',
      if (artist != null) '@$artist',
      if (category != null) '<${category.replaceAll('_', '')}>',
      if (rating != null)
        switch (rating) {
          's' => '!general',
          'q' => '!mature',
          _ => '!explicit',
        },
      switch (sort) {
        'score' || 'likes' => '>likes',
        'views' => '>views',
        // §1328 (Okami 2026-12-31 19:10 CST: «home y hot
        // de sheezy son iguales»): the app Hot section
        // sends order:rank, which was unmapped and fell
        // through to >date — Home repeated. HAR §1316
        // hot is /browse?q=>trending.
        'rank' || 'hot' || 'trending' => '>trending',
        'old' || 'created_asc' => '<date',
        _ => '>date',
      },
    ].where((term) => term.length > 1).toList();
    return CustomHostSearchPlan(
      url:
          '${source.baseUrl}/browse'
          '?q=${Uri.encodeQueryComponent(terms.join(' '))}',
      artist: artist,
      rating: rating,
      sort: sort,
      category: category,
      queryText: plain.join(' '),
    );
  }
  if (source.id == CustomHostSourceId.furTrack) {
    final List<String> parts = [
      for (final String term in plain) _furTrackIndexPart('', term),
      for (final String credit in credits)
        _furTrackIndexPart(
          credit.split(':').first == 'fursuiter'
              ? 'character'
              : credit.split(':').first,
          credit.split(':').skip(1).join(':'),
        ),
      if (category != null) _furTrackIndexPart('', category),
    ].where((part) => part.isNotEmpty).toList();
    if (artist != null && parts.isEmpty) {
      url = customHostProfileUrl(source, artist);
    } else if (parts.isEmpty) {
      url = '${source.baseUrl}/';
    } else {
      url = '${source.baseUrl}/index/${parts.join('+')}';
    }
    return CustomHostSearchPlan(
      url: url,
      artist: artist,
      rating: rating,
      sort: sort,
      category: category,
      queryText: plain.join(' '),
    );
  }

  if (artist != null) {
    url = customHostProfileUrl(source, artist);
    localTerms.addAll(plain);
    if (category != null) localTerms.add(category.replaceAll('_', ' '));
  } else {
    localTerms.addAll(plain);
    url = switch (source.id) {
      CustomHostSourceId.artistAlley =>
        category != null
            ? '${source.baseUrl}/browse/${category.replaceAll('_', '-')}?sort=newest'
            : '${source.baseUrl}/browse?sort=newest',
      CustomHostSourceId.furYch => '${source.baseUrl}/en/listings',
      CustomHostSourceId.ychArt =>
        plain.isNotEmpty
            ? '${source.baseUrl}/search/${Uri.encodeComponent(plain.join('_'))}'
                  '?active_page=1&past_page=1&user_page=1'
            : '${source.baseUrl}/',
      CustomHostSourceId.vgen =>
        category != null
            ? '${source.baseUrl}/catalogue/${category.replaceAll('_', '-')}'
            : plain.isNotEmpty
            ? '${source.baseUrl}/search?q=${Uri.encodeQueryComponent(plain.join(' '))}'
            : '${source.baseUrl}/',
      CustomHostSourceId.commissionsGg =>
        category == 'shop'
            ? '${source.baseUrl}/?tab=shop'
            : '${source.baseUrl}/commissions/illustrations',
      // Default browse is the furry category (infinite
      // scroll), not the finite featured home; brony/human/
      // adopt/crafts via category:<name>.
      CustomHostSourceId.ychCommishes =>
        '${source.baseUrl}/category/${category ?? 'furry'}/',
      CustomHostSourceId.commissIo =>
        fallbackUsername != null && fallbackUsername.trim().isNotEmpty
            ? customHostProfileUrl(source, fallbackUsername)
            : throw const CustomHostException(
                'Commiss.io has no verified global browse. Search '
                'user:<handle> to read a creator profile and its '
                'listings.',
              ),
      CustomHostSourceId.furForge => switch (category) {
        'adult_18' ||
        'adult-18' ||
        'adult' => '${source.baseUrl}/category/adult-18-/?agree_adult=1',
        'literature' => '${source.baseUrl}/categories/literature',
        null when plain.isNotEmpty =>
          '${source.baseUrl}/search/?q=${Uri.encodeQueryComponent(plain.join(' '))}',
        null => '${source.baseUrl}/',
        _ => '${source.baseUrl}/category/$category/',
      },
      _ => '${source.baseUrl}/',
    };
    if (category != null &&
        source.id != CustomHostSourceId.ychCommishes &&
        source.id != CustomHostSourceId.furForge) {
      localTerms.add(category.replaceAll('_', ' '));
    }
  }

  // Commissions.gg rating filter (Okami, 2026-12-09): the
  // site encodes it as base64 JSON in `filters`. Ephemeral
  // read query from the global NSFW switch, never an account
  // change; the local NSFW filter stays as backup.
  if (source.id == CustomHostSourceId.commissionsGg && artist == null) {
    final String filters = (nsfwHidden || rating == 's')
        ? 'eyJyYXRpbmciOlsic2Z3Il19'
        : 'eyJyYXRpbmciOlsic2Z3Iiwic3VnZ2VzdGl2ZSIsInZpb2xlbmNlIl19';
    url = '$url${url.contains('?') ? '&' : '?'}filters=$filters';
  }

  // Adult opt-ins are only ever added when the user explicitly
  // asked for that tier/category in this search.
  if (source.id == CustomHostSourceId.commissIo && rating == 'e') {
    url = '$url${url.contains('?') ? '&' : '?'}view_nsfw=true';
  }
  if (source.id == CustomHostSourceId.furForge &&
      rating == 'e' &&
      !url.contains('agree_adult')) {
    url = '${source.baseUrl}/category/adult-18-/?agree_adult=1';
  }

  return CustomHostSearchPlan(
    url: url,
    localTerms: localTerms.where((term) => term.trim().isNotEmpty).toList(),
    artist: artist,
    rating: rating,
    sort: sort,
    category: category,
    queryText: plain.join(' '),
  );
}

/// Search tag for tapping a tag chip in the detail view.
String customHostTagSearchTag(String category, String tag) =>
    switch (category) {
      'artist' => 'user:$tag',
      'character' => 'character:$tag',
      'maker' => 'maker:$tag',
      'photographer' => 'photographer:$tag',
      'fursuiter' => 'fursuiter:$tag',
      'event' => 'event:$tag',
      'species' => 'species:$tag',
      'category' => 'category:$tag',
      'technique' => 'technique:$tag',
      _ => tag,
    };

/// Whether [uri] may receive this source's stored cookies.
/// Cookies only ever go to the source's own host (and its
/// `www.` variant); portfolio.commishes.com is a different
/// host and never receives the YCH.Commishes session.
bool customHostCookieAllowed(CustomHostSource source, Uri uri) {
  final String host = uri.host.toLowerCase();
  return host == source.host || host == 'www.${source.host}';
}

/// §699: shared candidate-session-cookie pattern, also
/// used by the Multimedia web-session capture.
bool isCandidateSessionCookieName(String name) {
  return _isCandidateSessionCookie(name);
}

bool _isCandidateSessionCookie(String name) {
  final String lower = name.toLowerCase();
  if (lower.startsWith('cf_') ||
      lower.startsWith('__cf') ||
      lower.contains('csrf') ||
      lower.contains('xsrf') ||
      lower.startsWith('_ga') ||
      lower.startsWith('_gid') ||
      lower.contains('consent') ||
      lower.contains('locale') ||
      lower.contains('theme') ||
      lower.contains('language')) {
    return false;
  }
  return RegExp(
    r'(session|auth|token|remember|login|logged|jwt|access|refresh|sid|user|ipb_member_id|ipb_pass_hash|igneous|sessdata|dedeuserid|bili_jct)',
  ).hasMatch(lower);
}

/// Internal identity-header key for a website session that
/// lives in Web Storage instead of cookies (SPA Custom Hosts
/// such as FurTrack, whose session is a Bearer token the web
/// app keeps in local/session storage). The value is a JSON
/// object of storage key -> token. It is never sent as an
/// HTTP header of its own (Dio strips it); only a source with
/// a verified Bearer route reads it back.
const String customHostWebStorageSessionHeader =
    'x-fluffyhoof-web-storage-session';

/// JavaScript probe shared by the mobile and desktop capture
/// pages for Custom Host / SoFurry / Tailspace / F-List
/// website sessions. It returns JSON with the visible page
/// text, link hrefs, accessible labels and the auth-shaped
/// Web Storage entries of the current origin only. Visible
/// text/hrefs replace `outerHTML`: SPA bundles carry strings
/// like "dashboard"/"logout" in script code even for guests,
/// which must never count as login proof. Values are only
/// read on the site the user is signing in on, are never
/// logged, and are saved only when the user taps the lit
/// check/Confirm button.
/// §896 (Okami 2026-12-21 20:52-20:54 CST: AniPM
/// reconnect sign-in black on phone and «tambien
/// aparece en negro en pc»): the Streaming capture
/// had none of the Gallery capture's §253 blank-page
/// guard — no progress, no main-frame error, no
/// blank detection — so an SPA that never mounts
/// (AniPM's dark shell) sat silent black forever and
/// the session could never be reconnected, leaving
/// the source guest. A finished capture page whose
/// probe text is still near-empty after several
/// polls is blank, not loading.
bool streamingCapturePageBlank(String probePageText) =>
    probePageText.replaceAll(RegExp(r'\s+'), ' ').trim().length < 40;

/// §900 (Okami 2026-12-21 21:43 CST: «Y el sign in de
/// anipm sigue en negro» on §899, no banner): AniPM's
/// SSR shell carries a clipped SEO block plus every
/// nav href, so the §896 probe text is long even when
/// the SPA never mounts and the page paints black —
/// the blank guard never fired. Blank is a *visible*
/// fact: text/elements actually rendered inside the
/// viewport. The probe counts visible characters and
/// visible elements; a black shell answers near zero
/// however much hidden text it carries.
const String streamingCaptureVisibleProbeScript = r'''
JSON.stringify((() => {
  let chars = 0;
  let elements = 0;
  const vw = window.innerWidth || 0;
  const vh = window.innerHeight || 0;
  const walker = document.createTreeWalker(
    document.body || document.documentElement,
    NodeFilter.SHOW_TEXT
  );
  let node;
  while ((node = walker.nextNode())) {
    const text = (node.nodeValue || '').trim();
    if (!text) continue;
    const parent = node.parentElement;
    if (!parent) continue;
    const rect = parent.getBoundingClientRect();
    if (rect.width < 8 || rect.height < 8) continue;
    if (rect.bottom < 0 || rect.top > vh ||
        rect.right < 0 || rect.left > vw) continue;
    const style = window.getComputedStyle(parent);
    if (style.visibility === 'hidden' ||
        style.display === 'none' ||
        parseFloat(style.opacity || '1') === 0) continue;
    chars += text.length;
    elements++;
    if (chars > 200) break;
  }
  return {chars: chars, elements: elements};
})())
''';

/// §900: parse a [streamingCaptureVisibleProbeScript]
/// result; anything unreadable proves nothing (null),
/// never a false blank banner over a loading page.
({int chars, int elements})? parseStreamingCaptureVisibleProbe(Object? result) {
  Object? decoded = result;
  if (result is String) {
    String text = result.trim();
    if (text.startsWith('"')) {
      try {
        final Object? unquoted = jsonDecode(text);
        if (unquoted is String) text = unquoted;
      } on Object {
        return null;
      }
    }
    try {
      decoded = jsonDecode(text);
    } on Object {
      return null;
    }
  }
  if (decoded is! Map) return null;
  final int? chars = int.tryParse('${decoded['chars']}');
  final int? elements = int.tryParse('${decoded['elements']}');
  if (chars == null || elements == null) return null;
  return (chars: chars, elements: elements);
}

/// §900: a capture page with almost nothing visible
/// rendered is blank/black, whatever its hidden SSR
/// text says. A real sign-in form or home paints
/// hundreds of visible characters.
bool streamingCaptureVisibleBlank(({int chars, int elements}) visible) =>
    visible.chars < 40 && visible.elements < 4;

/// §896: blank polls (2 s apart) before the capture
/// recovers once, and before it banners honestly.
const int streamingCaptureBlankRecoveryPolls = 5;
const int streamingCaptureBlankBannerPolls = 10;

/// §896: one automatic blank-page recovery per
/// capture, the §527 Kurosearch shape generalized:
/// drop the origin's service workers and Cache
/// Storage (never localStorage or cookies, where
/// the session lives), then the caller reloads the
/// sign-in page once. A stale PWA app-shell is the
/// known cause of a grey/black SPA capture.
const String streamingCaptureRecoveryScript = r'''
(async () => {
  try {
    if (navigator.serviceWorker) {
      const regs = await navigator.serviceWorker.getRegistrations();
      await Promise.all(regs.map((r) => r.unregister()));
    }
  } catch (_) {}
  try {
    if (window.caches) {
      const keys = await caches.keys();
      await Promise.all(keys.map((k) => caches.delete(k)));
    }
  } catch (_) {}
  return 'recovered';
})()
''';

const String customHostCaptureProbeScript = r'''
JSON.stringify((() => {
  const storage = {};
  // §825: SPA stores (redux-persist/pinia/vuex)
  // keep the token under persist:/state keys and
  // the blob can exceed the old 8 KB cap, so the
  // AnimeOnsen capture never saw its Bearer token.
  // §974: PawPalz's session IS its long x-xsrf-token;
  // blocking xsrf keys dropped it on save and its feed
  // answered no posts. Csrf stays blocked.
  const wanted = /(token|auth|session|jwt|user|account|login|persist|redux|vuex|pinia|state|credential|bearer|access|refresh|profile|xsrf)/i;
  const blocked = /(csrf|consent|locale|theme|language|analytics)/i;
  for (const store of [window.localStorage, window.sessionStorage]) {
    try {
      for (let i = 0; i < store.length; i++) {
        const key = store.key(i);
        if (!key || !wanted.test(key) || blocked.test(key)) continue;
        const value = store.getItem(key);
        if (value && value.length <= 65536) storage[key] = value;
      }
    } catch (e) {}
  }
  const labels = Array.from(
    document.querySelectorAll('[aria-label], [title], img[alt]')
  ).map((e) => e.getAttribute('aria-label') || e.getAttribute('title') ||
    e.getAttribute('alt') || '').join(' ') + ' ' +
    // §1222: VGen signed nav icons carry no aria-label;
    // their names live in svg <title> / sr-only button
    // text, which innerText+aria never carried, so the
    // §1220 trio never reached the proof. Header/nav
    // button text + svg titles + header img alts only,
    // after the hrefs marker (visible text stays first).
    Array.from(document.querySelectorAll(
      'header button, nav button, header svg title, nav svg title'))
      .map((e) => (e.textContent || '').trim()).join(' ') + ' ' +
    'fluffyhoofs-header-imgs=' +
    document.querySelectorAll('header img, nav img').length + ' ' +
    // §787: ToonKotsu's signed-in proof lives in
    // data-profile-button="in", which innerText/aria
    // labels never carried into the probe page.
    Array.from(document.querySelectorAll('[data-profile-button]'))
      .map((e) => 'data-profile-button="' +
        (e.getAttribute('data-profile-button') || '') + '"').join(' ');
  return {
    // §1180: visible text first, hrefs after a marker —
    // guest DOMs can carry hidden signed-only hrefs
    // (Pawchive logout) that must not prove a session;
    // proofs that need hrefs still search the whole page.
    page: (document.body ? document.body.innerText : '') +
      ' fluffyhoofs-hrefs: ' +
      Array.from(document.querySelectorAll('a')).map((a) => a.href).join(' ') +
      ' ' + labels + ' ' +
      // §1166: hidden-input ids only (never values) — signed
      // page proofs key on them (Inkbunny general-global_token)
      // and innerText/hrefs never carried them.
      Array.from(document.querySelectorAll('input[type="hidden"][id]'))
        .map((e) => e.id).join(' '),
    storage: storage,
  };
})())
''';

/// §1449 (Okami 2027-01-02 09:57 CST, Android build
/// §1433-§1445): signed-in MangaDex home (avatar +
/// bell visible) but the check stayed opaque again,
/// after §1403. The generic probe ships the whole SPA
/// body innerText (covers, latest-updates titles, ads)
/// across the bridge and the §1403 proof then vetoes
/// on any «sign in»/«log in» text anywhere in that
/// body, while the token scan only knew the exact
/// auth._token key spellings. This small probe ships
/// only header/nav text + labels + hrefs (where the
/// guest Sign In prompt vs the signed avatar lives)
/// and every token/auth/session storage entry, so the
/// proof judges the header, never a manga title.
const String mangaDexCaptureProbeScript = r"""
JSON.stringify((() => {
  const storage = {};
  const wanted = /(token|auth|session|refresh|access|jwt|credential)/i;
  const blocked = /(csrf|consent|locale|theme|language|analytics)/i;
  for (const store of [window.localStorage, window.sessionStorage]) {
    try {
      for (let i = 0; i < store.length; i++) {
        const key = store.key(i);
        if (!key || !wanted.test(key) || blocked.test(key)) continue;
        const value = store.getItem(key);
        if (value && value.length <= 65536) storage[key] = value;
      }
    } catch (e) {}
  }
  const head = Array.from(document.querySelectorAll('header, nav'))
    .map((e) => e.innerText || '').join(' ');
  const labels = Array.from(
    document.querySelectorAll('header [aria-label], nav [aria-label], header img[alt], nav img[alt]')
  ).map((e) => e.getAttribute('aria-label') || e.getAttribute('alt') || '')
    .join(' ');
  const hrefs = Array.from(document.querySelectorAll('header a, nav a'))
    .map((a) => a.href).join(' ');
  return {
    page: head + ' ' + labels + ' fluffyhoofs-hrefs: ' + hrefs,
    storage: storage,
  };
})())
""";

/// Parses a [customHostCaptureProbeScript] result. Accepts the
/// JSON string either bridge returns, or an already-decoded
/// map. Anything else is treated as plain page text with no
/// storage, so a failed probe proves nothing extra.
({String pageHtml, Map<String, String> webStorage}) parseCustomHostCaptureProbe(
  Object? result,
) {
  Object? decoded = result;
  if (result is String) {
    final String text = result.trim();
    if (text.startsWith('{')) {
      try {
        decoded = jsonDecode(text);
      } on Object {
        decoded = null;
      }
    }
    if (decoded is! Map) {
      return (pageHtml: result, webStorage: const {});
    }
  }
  if (decoded is Map) {
    final Map<String, String> storage = {};
    final Object? rawStorage = decoded['storage'];
    if (rawStorage is Map) {
      for (final MapEntry<Object?, Object?> entry in rawStorage.entries) {
        if (entry.value is String) {
          storage[entry.key.toString()] = entry.value as String;
        }
      }
    }
    return (pageHtml: decoded['page']?.toString() ?? '', webStorage: storage);
  }
  return (pageHtml: '', webStorage: const {});
}

bool _isCandidateWebStorageKey(String key) {
  final String lower = key.toLowerCase();
  // §974: xsrf-named session token (PawPalz) is a
  // candidate; plausibility still gates the value.
  if (lower.contains('csrf') ||
      lower.contains('consent') ||
      lower.contains('locale') ||
      lower.contains('theme') ||
      lower.contains('language') ||
      lower.contains('analytics')) {
    return false;
  }
  return RegExp(
    r'(token|auth|session|jwt|user|account|login|persist|redux|vuex|pinia|state|credential|bearer|access|refresh|profile|xsrf)',
  ).hasMatch(lower);
}

String? _normalizedSessionToken(String raw) {
  String value = raw.trim();
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.toLowerCase().startsWith('bearer ')) {
    value = value.substring(7).trim();
  }
  return value.isEmpty ? null : value;
}

bool _isPlausibleSessionToken(String raw) {
  final String? value = _normalizedSessionToken(raw);
  if (value == null || value.length < 20) return false;
  final String lower = value.toLowerCase();
  if (lower == 'null' ||
      lower == 'undefined' ||
      lower == 'false' ||
      lower.contains('guest') ||
      lower.contains('anonymous')) {
    return false;
  }
  if (value.contains(RegExp(r'\s'))) return false;
  final List<String> parts = value.split('.');
  if (parts.length == 3 &&
      parts.every((part) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(part))) {
    // JWT: reject expired tokens and explicit guest claims.
    try {
      String payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      payload = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
      final Object? claims = jsonDecode(utf8.decode(base64Decode(payload)));
      if (claims is Map) {
        final Object? exp = claims['exp'];
        if (exp is num &&
            exp * 1000 <
                DateTime.now().millisecondsSinceEpoch - 5 * 60 * 1000) {
          return false;
        }
        for (final String key in const ['role', 'type', 'scope', 'kind']) {
          final String claim = claims[key]?.toString().toLowerCase() ?? '';
          if (claim.contains('guest') || claim.contains('anonymous')) {
            return false;
          }
        }
      }
    } on Object {
      // Not decodable as a JWT payload: fall through to the
      // opaque-token shape check below.
    }
    return true;
  }
  return RegExp(r'^[A-Za-z0-9._~+/=-]+$').hasMatch(value);
}

void _collectWebStorageToken(
  Map<String, String> out,
  String key,
  Object? value,
  int depth,
) {
  if (depth > 4 || value == null) return;
  if (value is String) {
    final String trimmed = value.trim();
    if ((trimmed.startsWith('{') || trimmed.startsWith('[')) && depth < 4) {
      try {
        _collectWebStorageToken(out, key, jsonDecode(trimmed), depth + 1);
        return;
      } on Object {
        // Not JSON after all: judge it as a token below.
      }
    }
    if (_isCandidateWebStorageKey(key) && _isPlausibleSessionToken(trimmed)) {
      out[key] = _normalizedSessionToken(trimmed)!;
    }
    return;
  }
  if (value is Map) {
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      final String childKey = entry.key.toString();
      _collectWebStorageToken(out, '$key.$childKey', entry.value, depth + 1);
    }
  } else if (value is List) {
    for (int i = 0; i < value.length; i++) {
      _collectWebStorageToken(out, '$key.$i', value[i], depth + 1);
    }
  }
}

/// The plausible session tokens inside raw Web Storage
/// [storage]: direct token/auth/session entries and tokens
/// nested in a stored user/account JSON object. A stored
/// profile without a token proves nothing and is dropped.
Map<String, String> customHostWebStorageSessionEntries(
  Map<String, String> storage,
) {
  final Map<String, String> out = {};
  for (final MapEntry<String, String> entry in storage.entries) {
    if (!_isCandidateWebStorageKey(entry.key)) continue;
    _collectWebStorageToken(out, entry.key, entry.value, 0);
  }
  // §736: ToonKotsu keeps its account in localStorage
  // `tk:account` ({user, name, ...}, null when signed
  // out; HAR toonkotsu-home + /api/account/sync answer
  // user+name). The user id alone may not look like a
  // token, so a well-formed account object is kept as
  // the stored session proof; guest null/garbage drops.
  final String? account = storage['tk:account'];
  if (account != null && toonkotsuAccountFromStorage(account) != null) {
    out['tk:account'] = account.trim();
  }
  return out;
}

/// §736: the ToonKotsu account object from Web Storage
/// `tk:account`, or null for guest (the site stores
/// null signed out) / malformed values.
({String user, String name})? toonkotsuAccountFromStorage(String? raw) {
  if (raw == null) return null;
  try {
    final Object? decoded = jsonDecode(raw.trim());
    if (decoded is! Map) return null;
    // §787: accept the id/name spellings the account
    // object can carry (user/id/userId/username/email,
    // name/displayName/username); a nested user object
    // counts by its own id/name. Guest null/garbage
    // still drops.
    String pick(List<String> keys, [Map<dynamic, dynamic>? map]) {
      for (final String key in keys) {
        final Object? value = (map ?? decoded)[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
        if (value is num) return '$value';
      }
      return '';
    }

    String user = pick(const ['user', 'id', 'userId', 'user_id', 'email']);
    final Object? nested = decoded['user'];
    if (user.isEmpty && nested is Map) {
      user = pick(const [
        'id',
        'userId',
        'user_id',
        'username',
        'email',
      ], nested);
    }
    if (user.isEmpty) user = pick(const ['username']);
    String name = pick(const ['name', 'displayName', 'display_name']);
    if (name.isEmpty && nested is Map) {
      name = pick(const ['name', 'displayName', 'username'], nested);
    }
    if (name.isEmpty) name = pick(const ['username']);
    if (user.isEmpty || user == 'null') return null;
    return (user: user, name: name);
  } on Object {
    return null;
  }
}

/// Encodes validated Web Storage session [entries] for the
/// identity headers, or null when there is nothing to store.
String? encodeCustomHostWebStorageSession(Map<String, String> entries) {
  final Map<String, String> valid = customHostWebStorageSessionEntries(entries);
  // §1403: keep raw MangaDex token entries too — the
  // validated filter drops the expired access JWT
  // (§789 raw reader + §733 refresh expect it saved),
  // and a confirm that stores nothing is a false save.
  for (final MapEntry<String, String> entry in entries.entries) {
    if (mangaDexStorageHasToken({entry.key: entry.value})) {
      valid.putIfAbsent(entry.key, () => entry.value.trim());
    }
  }
  return valid.isEmpty ? null : jsonEncode(valid);
}

/// Validated Web Storage session entries stored in identity
/// [headers] (see [customHostWebStorageSessionHeader]).
Map<String, String> customHostWebStorageSessionFromHeaders(
  Map<String, String>? headers,
) {
  if (headers == null) return const {};
  String? raw;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == customHostWebStorageSessionHeader) {
      raw = entry.value;
    }
  }
  if (raw == null || raw.isEmpty) return const {};
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map) {
      return customHostWebStorageSessionEntries({
        for (final MapEntry<Object?, Object?> entry in decoded.entries)
          if (entry.value is String)
            entry.key.toString(): entry.value as String,
      });
    }
  } on Object {
    return const {};
  }
  return const {};
}

/// §789: raw saved Web Storage entries, without the
/// plausibility/expiry filter. MangaDex's access JWT
/// lives ~15 minutes, so the validated reader drops it
/// soon after confirming and Updates fell back to the
/// guest Library although the refresh token was saved.
/// Sources with a verified refresh flow read their own
/// known keys from here and renew instead.
Map<String, String> customHostWebStorageRawEntries(
  Map<String, String>? headers,
) {
  if (headers == null) return const {};
  String? raw;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == customHostWebStorageSessionHeader) {
      raw = entry.value;
    }
  }
  if (raw == null || raw.isEmpty) return const {};
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map) {
      return {
        for (final MapEntry<Object?, Object?> entry in decoded.entries)
          if (entry.value case final String value) entry.key.toString(): value,
      };
    }
  } on Object {
    return const {};
  }
  return const {};
}

/// §1393 (Okami 2027-01-01 14:27 CST, PC): MangaDex
/// Status saved locally «Sign in to sync» although a
/// session was saved. Its Library sync is Bearer-only
/// (auth._token.local / refresh in Web Storage); a
/// cookie-only capture lit Confirm through the generic
/// candidate-cookie + marker proof and saved a jar with
/// no token, so every Status/Follows read fell back to
/// guest-local under a «session saved» banner. The
/// token entries are the session for this host, never
/// cookies alone.
/// §1449: the raw MangaDex token value inside a storage
/// entry (unwrap JSON/Bearer/quotes), or null. Nested
/// spellings include access_token/refresh_token/id_token.
String? mangaDexCaptureTokenValue(String raw) {
  String value = raw.trim();
  if (value.startsWith('{')) {
    try {
      final Object? decoded = jsonDecode(value);
      if (decoded is Map) {
        for (final String nested in const [
          'token',
          'refresh',
          'refreshToken',
          'refresh_token',
          'accessToken',
          'access_token',
          'idToken',
          'id_token',
          'session',
          'value',
        ]) {
          final Object? inner = decoded[nested];
          if (inner is String && inner.trim().isNotEmpty) {
            value = inner.trim();
            break;
          }
        }
      }
    } on Object {
      // Judge the raw value below.
    }
  }
  final String? normalized = _normalizedSessionToken(value);
  if (normalized == null || normalized.length < 20) return null;
  final String lower = normalized.toLowerCase();
  if (lower == 'null' ||
      lower == 'undefined' ||
      lower == 'false' ||
      lower.contains('guest') ||
      lower.contains('anonymous') ||
      normalized.contains(RegExp(r'\s'))) {
    return null;
  }
  return normalized;
}

bool _mangaDexKnownTokenKey(String key) =>
    key.contains('auth._token') ||
    key.contains('auth._refresh') ||
    key == 'access_token' ||
    key == 'refresh_token' ||
    key == 'accesstoken' ||
    key == 'refreshtoken';

bool _isJwtShape(String value) {
  final List<String> parts = value.split('.');
  return parts.length == 3 &&
      parts.every((part) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(part));
}

/// §1449: the access-token candidate the capture proof
/// / authenticated probe presents: known keys first,
/// then any token/auth/session key carrying a JWT.
/// Refresh keys never ride as the access token.
String? mangaDexCaptureToken(Map<String, String> webStorage) {
  String? fallback;
  for (final MapEntry<String, String> entry in webStorage.entries) {
    final String key = entry.key.toLowerCase();
    if (key.contains('refresh')) continue;
    final String? value = mangaDexCaptureTokenValue(entry.value);
    if (value == null) continue;
    if (_mangaDexKnownTokenKey(key)) return value;
    if (fallback == null &&
        (key.contains('token') ||
            key.contains('auth') ||
            key.contains('session')) &&
        _isJwtShape(value)) {
      fallback = value;
    }
  }
  return fallback;
}

bool mangaDexStorageHasToken(Map<String, String> webStorage) =>
    webStorage.entries.any((entry) {
      final String key = entry.key.toLowerCase();
      final bool knownKey = _mangaDexKnownTokenKey(key);
      // §1449: an unknown token/auth/session key only
      // counts with a JWT-shaped value (guest storage
      // ids prove nothing); known keys keep §1403.
      final bool tokenKey =
          knownKey ||
          key.contains('token') ||
          key.contains('auth') ||
          key.contains('session');
      if (!tokenKey) return false;
      // §1403 (Okami 2027-01-01 15:28 CST, Android):
      // signed-in MangaDex home (avatar visible) but
      // the check stayed opaque. Judging through
      // customHostWebStorageSessionEntries dropped the
      // ~15-minute access JWT once expired (§789: the
      // validated reader drops it, the raw reader keeps
      // it and §733 refreshes on 401), so a page the
      // site itself shows signed in — renewed from the
      // refresh token — never proved. Judge the raw
      // entry shape here (unwrap JSON/Bearer/quotes,
      // length, never guest/null); expiry alone is not
      // guest. The capture proof below still vetoes a
      // visible guest prompt, so a leftover expired
      // token on a guest page lights nothing.
      final String? normalized = mangaDexCaptureTokenValue(entry.value);
      if (normalized == null) return false;
      return knownKey || _isJwtShape(normalized);
    });

bool mangaDexHeadersHaveToken(Map<String, String>? headers) =>
    customHostWebStorageRawEntries(headers).entries.any((entry) {
      final String key = entry.key.toLowerCase();
      final String value = entry.value.trim().toLowerCase();
      return (key.contains('auth._token') ||
              key.contains('auth._refresh') ||
              key == 'access_token' ||
              key == 'refresh_token' ||
              key == 'accesstoken' ||
              key == 'refreshtoken') &&
          value.length >= 20 &&
          !value.contains('guest') &&
          !value.contains('anonymous');
    });

/// §1394 (Okami 2027-01-01 14:33 CST, PC): nhentai
/// «sigue sin mantener la sesion guardada» — reopening
/// sign-in showed the guest Sign in/Register nav under
/// a saved-session banner. Same class as MangaDex
/// §1393: nhentai's account session IS its
/// access_token/refresh_token cookies (Android log
/// §1388 names exactly age_verified, refresh_token,
/// access_token), but the §1040 proof accepted ANY
/// non-transport cookie — age_verified alone lit
/// Confirm beside the signed nav and saved a tokenless
/// jar, and hasCustomHostSession then bannered it as
/// a saved session forever. The token cookies are the
/// session for this host, never age_verified alone.
bool nhentaiCookiesHaveToken(Map<String, String> cookies) =>
    cookies.entries.any((entry) {
      final String name = entry.key.trim().toLowerCase();
      final String value = entry.value.trim().toLowerCase();
      return (name == 'access_token' || name == 'refresh_token') &&
          value.length >= 8 &&
          !value.contains('guest') &&
          !value.contains('anonymous');
    });

bool nhentaiHeadersHaveToken(Map<String, String>? headers) {
  if (headers == null) return false;
  final Map<String, String> cookies = {};
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'cookie') continue;
    for (final String pair in entry.value.split(';')) {
      final int split = pair.indexOf('=');
      if (split <= 0) continue;
      // §1388: last twin wins, like every merge here.
      cookies[pair.substring(0, split).trim()] = pair
          .substring(split + 1)
          .trim();
    }
  }
  return nhentaiCookiesHaveToken(cookies);
}

/// §1394: seed domain for a capture host. nhentai's
/// token cookies are planted on the parent domain so
/// both the apex sign-in page and a www canonical
/// redirect receive them; a host-only apex seed is
/// invisible after that redirect and the page opens
/// guest over a saved session. One parent-domain
/// cookie per name, never apex+www duplicates
/// (§1166). Other hosts keep their seed domain.
String captureSeedDomainForHost(String host, String domain) =>
    bareCustomHostName(host) == 'nhentai.net' ? '.nhentai.net' : domain;

/// §1451 (Okami 2027-01-02 10:01 CST Android build
/// §1433–§1445: reconnected, still like/Favorites
/// 401 config=200 signed=true): the capture seeded
/// the stored opaque tokens, the SPA nav read them
/// as signed, SessionDetect lit ready ~0.6 s after
/// seeding and the check re-saved the same dead
/// pair — reconnect never reached a login form.
/// nhentai capture therefore never seeds the stored
/// session and expires its token cookies in the
/// capture jar first, so Reconnect is a fresh
/// /auth/login (HAR shape) minting a new pair. The
/// stored app session is untouched until Okami taps
/// the lit check on the fresh login.
bool captureSeedsStoredSession(String host) =>
    bareCustomHostName(host) != 'nhentai.net';

const Set<String> nhentaiCaptureClearCookieNames = {
  'access_token',
  'refresh_token',
};

/// The stored Bearer token for a source with a verified
/// Bearer route (FurTrack's API host), preferring
/// access/auth/token-shaped keys. Null when none is stored.
String? customHostBearerToken(Map<String, String>? headers) {
  final Map<String, String> entries = customHostWebStorageSessionFromHeaders(
    headers,
  );
  if (entries.isEmpty) return null;
  int rank(String key) {
    final String lower = key.toLowerCase();
    if (lower.contains('access')) return 0;
    if (lower.contains('auth')) return 1;
    if (lower.contains('token')) return 2;
    if (lower.contains('session')) return 3;
    if (lower.contains('jwt')) return 4;
    return 5;
  }

  final List<MapEntry<String, String>> sorted = entries.entries.toList()
    ..sort((a, b) => rank(a.key).compareTo(rank(b.key)));
  return sorted.first.value;
}

/// Whether stored headers carry a plausible website session
/// for a Custom Host source. This is local state only; the
/// capture proof below is what lights the manual save button.
/// F-List descriptor: Characters + Gallery image search +
/// optional website session. Never a Custom Host, never an
/// API key.
class FListSourceDescriptor {
  const FListSourceDescriptor();
  bool get characters => true;
  bool get websiteSession => true;
  bool get gallery => true;
  bool get customHost => false;
  bool get apiKey => false;
}

const FListSourceDescriptor fListSourceDescriptor = FListSourceDescriptor();

bool isFListHost(String input) {
  final String host = bareCustomHostName(input);
  return host == 'f-list.net' || host == 'www.f-list.net';
}

/// F-List website session: any stored cookie beyond the
/// age-warning acknowledgement. Its real cookie name falls
/// outside the generic candidate pattern (phone evidence
/// 2026-12-09: the manual check saved and toasted success,
/// yet Edit account still said no session connected), and
/// cookies only reach storage through that manual save
/// after the logged-in home proved the login — so any
/// non-warning, non-transport cookie counts here.
bool hasFListSession(Map<String, String>? headers) {
  if (headers == null) return false;
  if (customHostWebStorageSessionFromHeaders(headers).isNotEmpty) {
    return true;
  }
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty ||
        name == 'warning' ||
        name.startsWith('cf_') ||
        name.startsWith('__cf') ||
        name.startsWith('_ga') ||
        name.startsWith('_gid') ||
        name.contains('csrf') ||
        name.contains('xsrf') ||
        name.contains('consent') ||
        name.contains('locale') ||
        name.contains('theme') ||
        name.contains('language')) {
      continue;
    }
    return true;
  }
  return false;
}

bool hasCustomHostSession(Map<String, String>? headers) {
  if (headers == null) return false;
  if (customHostWebStorageSessionFromHeaders(headers).isNotEmpty) {
    return true;
  }
  // §761: the web-storage header only reaches storage
  // through the manual checkmark save, so any saved
  // entry counts even if its key name falls outside
  // the session-key filter (PawPalz).
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == customHostWebStorageSessionHeader &&
        entry.value.trim().isNotEmpty &&
        entry.value.trim() != '{}') {
      return true;
    }
  }
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    final String value = pair.substring(split + 1).trim();
    // §761 (Okami 2026-12-19): a saved session must
    // count as Signed in everywhere. Cookies only reach
    // storage through the manual checkmark after the
    // capture proof lit it, so any non-transport cookie
    // counts (F-List precedent) — re-checking candidate
    // names here marked Newgrounds/Picarto/MangaDex
    // Sign in right after confirming, because their
    // real cookie names fall outside the pattern.
    final String lower = name.toLowerCase();
    if (value.isNotEmpty &&
        !lower.startsWith('cf_') &&
        !lower.startsWith('__cf') &&
        // §757/§896: Bilibili guest transport cookies
        // (buvid3/buvid4/b_nut/_uuid) never count as a
        // signed-in session by themselves.
        lower != 'buvid3' &&
        lower != 'buvid4' &&
        lower != 'b_nut' &&
        lower != '_uuid' &&
        !lower.startsWith('_ga') &&
        !lower.startsWith('_gid') &&
        !lower.contains('csrf') &&
        !lower.contains('xsrf') &&
        !lower.contains('consent') &&
        !lower.contains('locale') &&
        !lower.contains('theme') &&
        !lower.contains('language')) {
      return true;
    }
  }
  return false;
}

/// Manual-save proof for a Custom Host website session.
///
/// Two real proofs light the check/Confirm button, and
/// nothing saves itself:
/// - a plausible Web Storage session token (SPA sources
///   such as FurTrack keep the login there, not in cookies,
///   and their signed-in markers hide inside a closed
///   profile menu), off a login form and a bot challenge;
/// - a candidate session cookie plus a loaded page that
///   proves the login (logout/account markers, or the
///   expected username off a login form).
/// Guest cookies/storage alone never light it.
bool customHostCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
  String? expectedUsername,
  Map<String, String> webStorage = const {},
  String? host,
  bool returnedFromExternalAuth = false,
}) {
  final String html = pageHtml.toLowerCase();
  if (html.contains('just a moment') ||
      html.contains('checking your browser') ||
      html.contains('verify you are human')) {
    return false;
  }
  // §728: Anikoto's proof is its user-panel endpoint
  // (anikotoSessionAuthenticated), never this generic
  // marker scan — its guest DOM carries member/logout
  // hrefs and a guest session cookie, which lit the
  // checkmark while Sign in still showed (Okami
  // 2026-12-19 20:07 CST).
  if (host != null &&
      const {
        'anikoto.cz',
        'anikototv.bz',
        'anikoto.site',
        // §728: Kick too (guest lit the check,
        // 2026-12-19 20:10 CST); its proof is
        // kickSessionAuthenticated's session route.
        'kick.com',
        // §896: AniPM too (Okami 2026-12-21 20:53 CST:
        // «anipm marca que estoy en guest»); its proof
        // is aniPmSessionAuthenticated's /api/auth/me,
        // guest answers {"user":null}.
        'anipm.pk',
        // §1097: Hanimu too; its proof is
        // hanimuSessionAuthenticated's /api/me, guest
        // answers a null user. The generic marker scan
        // must never light its check.
        'hanimu.tv',
      }.contains(bareCustomHostName(host))) {
    return false;
  }
  // §736: ToonKotsu false negative (Okami 2026-12-19
  // 20:34 CST: signed in, Continue reading + Your
  // library + username visible, check stayed opaque).
  // It was missing from the §701/§703 capture lists, and
  // its proof is its own: `tk:account` in Web Storage
  // plus the `tk-session` cookie / signed-in profile
  // button (HAR: data-profile-button in/out, aria-label
  // "<name>: your profile and account" vs "Sign in or
  // create an account"). Guest keeps tk:account null
  // and the sign-in label, so §728 stays intact.
  if (host != null && bareCustomHostName(host) == 'toonkotsu.com') {
    final bool account =
        toonkotsuAccountFromStorage(webStorage['tk:account']) != null;
    // §787: the session cookie name can vary; any
    // tk-* cookie counts, but only alongside the
    // account object or the signed-in profile marker.
    final bool cookie = cookies.entries.any(
      (entry) =>
          entry.value.isNotEmpty &&
          (entry.key.toLowerCase().startsWith('tk-') ||
              entry.key.toLowerCase().startsWith('tk_')),
    );
    final bool profileIn =
        html.contains('data-profile-button="in"') ||
        html.contains('your profile and account') ||
        (html.contains('continue reading') && html.contains('your library'));
    // The profile button itself is definitive: guest
    // renders data-profile-button="out" with the
    // sign-in label, never "in" / "your profile and
    // account", so it lights even if the storage or
    // cookie probe missed.
    final bool profileStrong =
        html.contains('data-profile-button="in"') ||
        html.contains('your profile and account');
    final bool signed =
        profileStrong ||
        (account && (cookie || profileIn)) ||
        (cookie && profileIn);
    if (signed) return true;
    // §845 (Okami 2026-12-21 12:17 CST, desktop):
    // Google sign-in completed and returned to the
    // site, but Confirm never lit — the SPA account
    // sync/profile marker had not settled in the
    // desktop window, so neither tk:account nor
    // data-profile-button="in" was readable, while
    // the callback had already minted the tk-*
    // session cookie. Same proof as the generic
    // external-auth return below (§745 HentaiLa):
    // round-trip made, back on toonkotsu.com off a
    // login form, session cookie present. Guest
    // browsing never makes the round-trip, so §728
    // stays intact.
    if (returnedFromExternalAuth && cookie) {
      final Uri? page = Uri.tryParse(pageUrl ?? '');
      final String pageHost = page?.host.toLowerCase() ?? '';
      final String path = page?.path.toLowerCase() ?? '';
      if ((pageHost == 'toonkotsu.com' ||
              pageHost.endsWith('.toonkotsu.com')) &&
          !path.contains('login') &&
          !path.contains('sign-in') &&
          !html.contains('type="password"')) {
        return true;
      }
    }
    // §787 (Okami 2026-12-20 01:14 CST: session
    // visible, check still opaque): the guest label
    // veto ran FIRST, so a signed-in page whose DOM
    // still carries "Sign in or create an account"
    // (hidden menu/label) never lit. The veto now
    // only blocks when no signed proof exists; guest
    // (tk:account null, profile out) still never
    // lights, so §728 stays intact.
    if (html.contains('sign in or create an account') ||
        html.contains('data-profile-button="out"')) {
      return false;
    }
    return false;
  }
  // §753: YouTube false negative (Okami 2026-12-19
  // 23:19 CST: Home with avatar in «Tú», session
  // started, check stayed opaque). Proof is Google's
  // signed-in cookie family (SAPISID/__Secure-*PAPISID
  // + LOGIN_INFO) on a YouTube page off the login
  // form; guests only carry VISITOR_INFO/YSC/PREF, so
  // §728 stays intact.
  final String pageHost = Uri.tryParse(pageUrl ?? '')?.host.toLowerCase() ?? '';
  final String bareHost = host == null ? '' : bareCustomHostName(host);
  if (pageHost.endsWith('youtube.com') ||
      bareHost == 'youtube.com' ||
      bareHost == 'accounts.google.com') {
    bool has(String name) => (cookies[name] ?? '').isNotEmpty;
    final bool sapisid =
        has('SAPISID') ||
        has('__Secure-1PAPISID') ||
        has('__Secure-3PAPISID') ||
        has('APISID');
    final bool loginInfo = has('LOGIN_INFO') || has('SID') || has('HSID');
    final bool onYouTube = pageHost.endsWith('youtube.com');
    final bool loginForm =
        html.contains('type="password"') ||
        html.contains("type='password'") ||
        pageHost == 'accounts.google.com';
    if (sapisid && loginInfo && onYouTube && !loginForm) return true;
    if (bareHost == 'accounts.google.com' && !onYouTube) return false;
  }
  // §757: Bilibili false negative (Okami 2026-12-19
  // 23:35 CST: avatar visible on the signed-in home,
  // check stayed opaque). Its account cookies
  // (SESSDATA + DedeUserID, bili_jct alongside) fell
  // outside the generic candidate pattern and the
  // Chinese page carries no English logout/account
  // marker the generic proof recognises. Proof is
  // that cookie family on a bilibili.com page off
  // the passport login; guests only carry
  // buvid3/b_nut/_uuid, so §728 stays intact.
  if (pageHost.endsWith('bilibili.com') || bareHost == 'bilibili.com') {
    bool has(String name) => (cookies[name] ?? '').isNotEmpty;
    final bool account =
        has('SESSDATA') && (has('DedeUserID') || has('bili_jct'));
    final bool onBilibili = pageHost.endsWith('bilibili.com');
    final bool loginForm =
        pageHost == 'passport.bilibili.com' ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    if (account && onBilibili && !loginForm) return true;
    if (bareHost == 'bilibili.com' && !onBilibili) return false;
  }
  // §760: Picarto false negative (Okami 2026-12-19
  // 23:50 CST: signed-in home, avatar + notifications
  // visible behind the cookie banner, check stayed
  // opaque). Its session cookie name falls outside the
  // generic candidate pattern, so the generic proof
  // never got past the candidate gate even though the
  // page carries signed-only hrefs. Proof: a real
  // (non-transport) cookie plus a signed-only marker
  // (settings/connections, notifications, own profile)
  // and no visible guest prompt; guests get the
  // Log in / Sign up prompt and none of those hrefs,
  // so §728 stays intact.
  if (pageHost.endsWith('picarto.tv') || bareHost == 'picarto.tv') {
    final bool guestPrompt =
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool strongMarker =
        html.contains('settings/connections') ||
        html.contains('/notifications');
    // §819: Okami's Picarto renders in Spanish
    // (avatar + bell visible, check opaque), so the
    // signed markers include the Spanish labels and
    // the expected username (avatar alt / profile
    // href in the visible-text probe).
    final String picartoUsername = (expectedUsername ?? '')
        .trim()
        .toLowerCase();
    final bool signedMarker =
        strongMarker ||
        html.contains('/settings') ||
        html.contains('notifications') ||
        html.contains('notificaciones') ||
        html.contains('/profile') ||
        (picartoUsername.isNotEmpty && html.contains('/$picartoUsername'));
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool loginForm =
        html.contains('type="password"') || html.contains("type='password'");
    // A strong signed-only href wins even if a footer
    // still carries Log in text; weaker markers need
    // no visible guest prompt.
    if (realCookie &&
        !loginForm &&
        (strongMarker || (signedMarker && !guestPrompt))) {
      return true;
    }
    if (bareHost == 'picarto.tv' && guestPrompt) return false;
  }
  // §767: Pawchive false negative (Okami 2026-12-20
  // 00:32 CST: Logout visible in the bar, check
  // opaque) and Itaku audit (§736 note). Both were
  // missing from the Gallery capture branch (§766)
  // and their cookie names can fall outside the
  // generic candidate gate, so the logout marker
  // never got evaluated. Proof: a real
  // (non-transport) cookie plus a signed-only marker
  // (logout/account/dashboard/messages) and no
  // password form; guests get Log in / Sign up and
  // none of those markers, so §728 stays intact.
  if (pageHost.endsWith('pawchive.pw') ||
      bareHost == 'pawchive.pw' ||
      pageHost.endsWith('itaku.ee') ||
      bareHost == 'itaku.ee') {
    // §1137 (Okami 2026-12-28 11:33 CST, PC): an
    // AliExpress popup lit Pawchive Confirm on the
    // Login page itself. An alien page never proves
    // this source, and the visible-text probe carries
    // no password field: guest DMs/Account hrefs plus
    // a guest cookie satisfied the old marker scan
    // because "Login"/"Register" (no space) missed
    // the guest prompt.
    final bool ownPage =
        (bareHost == 'pawchive.pw' && pageHost.endsWith('pawchive.pw')) ||
        (bareHost == 'itaku.ee' && pageHost.endsWith('itaku.ee')) ||
        (bareHost.isEmpty &&
            (pageHost.endsWith('pawchive.pw') ||
                pageHost.endsWith('itaku.ee')));
    if (!ownPage) return false;
    // §1180 (Okami 2026-12-30 09:14 CST, PC): after a
    // blocked blank popup returned to the guest home,
    // Confirm lit with no sign-in. The probe mixes
    // visible text with every DOM href; a hidden
    // logout href in the guest DOM beat the
    // Login/Register veto. Judge this branch on the
    // visible text before the hrefs marker; outerHTML
    // fallback (no marker) keeps the whole page but a
    // Login+Register pair vetoes below.
    final String visible = html.split('fluffyhoofs-hrefs:').first;
    final bool guestPrompt =
        visible.contains('log in') ||
        visible.contains('login') ||
        visible.contains('register') ||
        visible.contains('sign up') ||
        visible.contains('iniciar sesión') ||
        visible.contains('registrarse');
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool loginForm =
        visible.contains('type="password"') ||
        visible.contains("type='password'") ||
        (visible.contains('username') && visible.contains('password'));
    final bool logoutMarker =
        visible.contains('logout') || visible.contains('log out');
    final String expected = (expectedUsername ?? '').trim().toLowerCase();
    final bool namedUser = expected.isNotEmpty && visible.contains(expected);
    // §1180: no-marker fallback (outerHTML) — a visible
    // Login+Register pair is the guest account menu and
    // vetoes a hidden logout href in the markup.
    if (!html.contains('fluffyhoofs-hrefs:') &&
        visible.contains('login') &&
        visible.contains('register')) {
      return false;
    }
    // §1137: only Logout / the expected username on
    // the source's own page lights; guest hrefs
    // (/account, /messages) never do. §767 kept:
    // Logout beside a footer "Log in" still lights,
    // off the login form.
    if (realCookie &&
        !loginForm &&
        (logoutMarker || (namedUser && !guestPrompt))) {
      return true;
    }
    if ((bareHost == 'pawchive.pw' || bareHost == 'itaku.ee') && guestPrompt) {
      return false;
    }
  }
  // §897: Hentai Haven desktop false negative
  // (Okami 2026-12-21 21:09 CST: «Hentaihaven no me
  // deja confirmar sesion en escritorio» — signed-in
  // home with ACCOUNT/<username>/Sign out in the
  // sidebar, Confirm still opaque). Its §710 proof
  // is cms user-status, but on desktop that leg is
  // Cloudflare-walled over Dio and the WebView
  // fetcher fallback is the mobile hidden WebView,
  // so it can never light there; the generic scan
  // also missed because its cookie name falls
  // outside the candidate gate. Proof, mirroring
  // §767: a real (non-transport) cookie plus the
  // signed-only Sign out marker and no password
  // form; guests get Sign in/Register and never
  // Sign out, so §728 stays intact. The cms proof
  // still runs as a second leg on mobile.
  if (pageHost.endsWith('hentaihaven.xxx') || bareHost == 'hentaihaven.xxx') {
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool loginForm =
        html.contains('type="password"') || html.contains("type='password'");
    final bool signOut = html.contains('sign out') || html.contains('logout');
    // Terminal for this host, like Anikoto/Kick/AniPM:
    // the generic scan below would light on a
    // transport cookie + logout text alone. The cms
    // user-status leg still runs after a false here.
    return realCookie && !loginForm && signOut;
  }
  // §768: PawPalz false negative (Okami 2026-12-20
  // 00:33 CST: Create Story + composer with avatar +
  // Global feed visible, check opaque behind the
  // Passkeys/cookie banners). It was in the capture
  // branch, but its signed-in markers are its own and
  // its cookie name can fall outside the generic
  // candidate gate. Proof: real cookie plus
  // create-story/composer/logout marker, no password
  // form; guests get Log in / Sign up, §728 intact.
  if (pageHost.endsWith('pawpalz.us') ||
      bareHost == 'pawpalz.us' ||
      pageHost.endsWith('pawpalzsocial.com') ||
      bareHost == 'pawpalzsocial.com') {
    final bool guestPrompt =
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool signedMarker =
        html.contains('create story') ||
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('/settings') ||
        html.contains('/notifications') ||
        html.contains('/messages');
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool loginForm =
        html.contains('type="password"') || html.contains("type='password'");
    if (realCookie && !loginForm && signedMarker && !guestPrompt) {
      return true;
    }
    if ((bareHost == 'pawpalz.us' || bareHost == 'pawpalzsocial.com') &&
        guestPrompt) {
      return false;
    }
  }
  // §771: Twitch website-session false negative
  // (Okami 2026-12-20 00:37 CST: second sign-in
  // option, signed-in page visible, check opaque;
  // OAuth option works and stays untouched). Proof
  // is Twitch's account cookie family (auth-token +
  // login) on a twitch.tv page off the login form;
  // guests carry unique_id/server_session_id only,
  // so §728 stays intact.
  if (pageHost.endsWith('twitch.tv') || bareHost == 'twitch.tv') {
    bool has(String name) => (cookies[name] ?? '').isNotEmpty;
    final bool account = has('auth-token') && has('login');
    final bool loginForm =
        html.contains('type="password"') ||
        html.contains("type='password'") ||
        (Uri.tryParse(pageUrl ?? '')?.path.contains('login') ?? false);
    if (account && pageHost.endsWith('twitch.tv') && !loginForm) {
      return true;
    }
    if (bareHost == 'twitch.tv' && !account && loginForm) return false;
  }
  // §976: Tumblr false positive (Okami 2026-12-24
  // 14:55 CST: guest page with Regístrate/Inicia
  // sesión, Confirm lit «Session detected» without
  // signing in). The generic proof lit it: Tumblr's
  // guest jar carries candidate-shaped cookies
  // (logged_in among them) and its guest page/storage
  // carries account-shaped markers/tokens, and the
  // storage-token leg below bypasses the guest-prompt
  // veto entirely. Terminal proof for this host, like
  // Hentai Haven §897: Tumblr's own logged_in cookie
  // reading 1, or the signed-only dashboard/inbox
  // hrefs with Log out text, off the login page and
  // with no guest prompt. Guest (logged_in 0/absent,
  // Regístrate/Inicia sesión visible) never lights,
  // whatever storage or hrefs say; §728 stays intact.
  if (pageHost.endsWith('tumblr.com') || bareHost == 'tumblr.com') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    final bool guestPrompt =
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('inicia sesión') ||
        html.contains('iniciar sesión') ||
        html.contains('regístrate') ||
        html.contains('registrate') ||
        html.contains('crear cuenta');
    final bool logoutText =
        html.contains('log out') ||
        html.contains('cerrar sesión') ||
        html.contains('cerrar sesion');
    final bool signedHref =
        html.contains('tumblr.com/dashboard') ||
        html.contains('tumblr.com/inbox') ||
        html.contains('/dashboard') ||
        html.contains('/inbox');
    final bool loggedInCookie = (cookies['logged_in'] ?? '').trim() == '1';
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          name != 'logged_in' &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('consent') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    if (loginPage || (guestPrompt && !logoutText)) return false;
    return realCookie && (loggedInCookie || (signedHref && logoutText));
  }
  // §1174: Artist Alley false negative (Okami
  // 2026-12-29 23:45 CST, PC: saved-session banner,
  // signed-in home with avatar and the personalised
  // "Fresh for you" rail, Confirm opaque). The
  // generic proof knows no Artist Alley marker: its
  // signed nav is icon-only (avatar, heart, bookmark)
  // and its session cookie name can fall outside the
  // candidate gate. Proof mirrors §1037: a real
  // (non-transport) cookie or Web Storage token plus
  // a signed-only marker — "Fresh for you" (the guest
  // home, verified live 2026-12-29, shows the
  // marketing hero and "New on Artist Alley", never
  // that rail), logout/settings/notifications hrefs,
  // or the expected /@username — no guest prompt or
  // password form. Guest public browse stays (§1154)
  // and the session stays optional; nothing saves
  // itself, only Okami's tap on the lit Confirm.
  if (pageHost.endsWith('artistalley.org') || bareHost == 'artistalley.org') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    final bool guestPrompt =
        html.contains('sign in') ||
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('create account') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool logoutMarker =
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final String alleyUsername = (expectedUsername ?? '')
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^@'), '');
    final bool signedMarker =
        logoutMarker ||
        html.contains('fresh for you') ||
        html.contains('/settings') ||
        html.contains('/notifications') ||
        html.contains('/messages') ||
        html.contains('/dashboard') ||
        (alleyUsername.isNotEmpty && html.contains('/@$alleyUsername'));
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool token = customHostWebStorageSessionEntries(
      webStorage,
    ).isNotEmpty;
    // An alien popup page never proves this source.
    if (pageHost.isNotEmpty && !pageHost.endsWith('artistalley.org')) {
      return false;
    }
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    return (realCookie || token) && signedMarker;
  }
  // §1220: VGen false negative (Okami 2026-12-30
  // 14:03 CST, PC: signed-in home with avatar, bell
  // and basket, «Not signed in yet», Confirm opaque).
  // The generic proof knows no VGen marker: its signed
  // nav is icon-only (avatar/bell/basket, labels in
  // aria) and its session cookie name can fall outside
  // the candidate gate. Proof mirrors §1174: a real
  // (non-transport) cookie or Web Storage token plus a
  // signed marker — logout/dashboard/settings hrefs,
  // the expected /username, or the notifications +
  // messages + baskets label trio together — and no
  // guest prompt or password form. Guest DOMs can
  // carry those labels hidden, but the visible Log in
  // / Sign up prompt vetoes them (§728 intact);
  // nothing saves itself, only Okami's tap.
  if (pageHost.endsWith('vgen.co') || bareHost == 'vgen.co') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    // §1222: guest prompt counts only in the visible
    // segment (before the hrefs marker); hidden menu
    // labels harvested after it must not veto a signed
    // page (ToonKotsu §787 shape).
    final String visible = html.split('fluffyhoofs-hrefs:').first;
    final bool guestPrompt =
        visible.contains('sign in') ||
        visible.contains('log in') ||
        visible.contains('sign up') ||
        visible.contains('create account') ||
        visible.contains('iniciar sesión') ||
        visible.contains('registrarse');
    final bool logoutMarker =
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final String vgenUsername = (expectedUsername ?? '')
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^@'), '');
    final bool signedMarker =
        logoutMarker ||
        html.contains('/dashboard') ||
        html.contains('/settings') ||
        html.contains('/notifications') ||
        html.contains('/messages') ||
        (html.contains('notifications') &&
            html.contains('messages') &&
            html.contains('baskets')) ||
        (vgenUsername.isNotEmpty && html.contains('/$vgenUsername'));
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language') &&
          !name.contains('currency');
    });
    final bool token = customHostWebStorageSessionEntries(
      webStorage,
    ).isNotEmpty;
    // An alien popup page never proves this source.
    if (pageHost.isNotEmpty && !pageHost.endsWith('vgen.co')) {
      return false;
    }
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    // §1222: session may live in IndexedDB (no cookie/
    // storage token readable); signed trio + header
    // avatar img + no visible guest prompt also proves.
    final int headerImgs =
        int.tryParse(
          RegExp(r'fluffyhoofs-header-imgs=(\d+)').firstMatch(html)?.group(1) ??
              '',
        ) ??
        0;
    // Logo alone is 1; signed nav adds the avatar.
    final bool avatarMarker =
        headerImgs >= 2 &&
        html.contains('notifications') &&
        html.contains('messages') &&
        html.contains('baskets');
    return ((realCookie || token) && signedMarker) || avatarMarker;
  }
  // §1037: MyHentaiGallery/MyMangaGallery false
  // negative (Okami 2026-12-25 20:27 CST: signed-in
  // MyMangaGallery home, avatar visible, check
  // opaque). They were missing from the capture
  // probe/readiness lists (§701/§736/§766 omission),
  // and their session cookie name can fall outside
  // the generic candidate gate, so the proof is
  // theirs, mirroring §767: a real (non-transport)
  // cookie plus a signed-only marker (logout,
  // profile/account/favourites href) and no guest
  // prompt or password form. Guests get Log in /
  // Sign up and none of those markers, so §728
  // stays intact; nothing saves itself.
  if (pageHost.endsWith('myhentaigallery.com') ||
      bareHost == 'myhentaigallery.com' ||
      pageHost.endsWith('mymangagallery.com') ||
      bareHost == 'mymangagallery.com') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    final bool guestPrompt =
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('sign in') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool logoutMarker =
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final bool signedMarker =
        logoutMarker ||
        html.contains('/profile') ||
        html.contains('/account') ||
        html.contains('/favorites') ||
        html.contains('/favourites') ||
        html.contains('my favorites') ||
        html.contains('my favourites');
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    return realCookie && signedMarker;
  }
  // §1039: Comix false negative (Okami 2026-12-25
  // 20:32 CST: «Comix tampoco detecta sesion» —
  // signed-in home with avatar, bell and Reading
  // History visible, check opaque). §1037 wired it
  // into the capture probe/readiness lists, but the
  // generic proof still missed: its session cookie
  // name can fall outside the candidate gate (the
  // §1010 HARs are sanitized, cookie names unknown)
  // and its signed-in markers (Reading History,
  // notifications, /user — HAR /api/v1/user,
  // /api/v1/user/history,
  // /api/v1/user/notifications/unread-count) are
  // not generic logout/account markers. Proof
  // mirrors §1037: a real (non-transport) cookie or
  // a plausible Web Storage token plus a signed-only
  // marker, no guest prompt or password form.
  // Guests get the Sign in prompt, which vetoes
  // every marker here, so §728 stays intact;
  // nothing saves
  // itself, only Okami's tap on the lit check.
  if (pageHost.endsWith('comix.ws') ||
      bareHost == 'comix.ws' ||
      pageHost.endsWith('comix.li') ||
      bareHost == 'comix.li' ||
      pageHost.endsWith('comix.st') ||
      bareHost == 'comix.st' ||
      pageHost.endsWith('comix.to') ||
      bareHost == 'comix.to') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    final bool guestPrompt =
        html.contains('log in') ||
        html.contains('sign up') ||
        html.contains('sign in') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool logoutMarker =
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final String comixUsername = (expectedUsername ?? '').trim().toLowerCase();
    final bool strongMarker =
        logoutMarker ||
        html.contains('/notifications') ||
        html.contains('notifications') ||
        html.contains('comix.ws/user') ||
        html.contains('/users/') ||
        html.contains('following titles') ||
        (comixUsername.isNotEmpty && html.contains(comixUsername));
    final bool readingHistory = html.contains('reading history');
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool token = customHostWebStorageSessionEntries(
      webStorage,
    ).isNotEmpty;
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    return (realCookie || token) && (strongMarker || readingHistory);
  }
  // §1040: nhentai false negative (Okami 2026-12-25
  // 20:34 CST: «nhentai tampoco detecta sesion» —
  // signed-in home, Popular Now loaded, check
  // opaque). §1037 wired it into the capture
  // probe/readiness lists, but the generic proof
  // still missed: its signed-only markers are its
  // own (Favorites /users/<name> /logout hrefs,
  // §1014 HAR favorites account route) and its
  // session cookie name can fall outside the
  // candidate gate (HAR sanitized). Proof mirrors
  // §1037/§1039: a real (non-transport) cookie or
  // a plausible Web Storage token plus a
  // signed-only marker, no guest prompt or
  // password form. Guests get Sign in/Register,
  // which vetoes every marker here, so §728 stays
  // intact; nothing saves itself, only Okami's
  // tap on the lit check.
  if (pageHost.endsWith('nhentai.net') || bareHost == 'nhentai.net') {
    // §1411 HAR login: POST /auth/login (JSON, POW +
    // captcha) answers success/user and the SPA stays
    // on /login (galleries referer /login), so path
    // alone must not veto a fresh token pair once the
    // password form is gone. Guest login still vetoes
    // via password field + guest prompt below.
    final bool loginPage =
        html.contains('type="password"') || html.contains("type='password'");
    final bool guestPrompt =
        html.contains('sign in') ||
        html.contains('log in') ||
        html.contains('register') ||
        html.contains('iniciar sesión') ||
        html.contains('registrarse');
    final bool logoutMarker =
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final String nhentaiUsername = (expectedUsername ?? '')
        .trim()
        .toLowerCase();
    final bool signedMarker =
        logoutMarker ||
        html.contains('nhentai.net/user/favorites') ||
        html.contains('/user/favorites') ||
        html.contains('nhentai.net/favorites') ||
        html.contains('/favorites/') ||
        html.contains('nhentai.net/users/') ||
        html.contains('/users/') ||
        (nhentaiUsername.isNotEmpty && html.contains('/$nhentaiUsername'));
    // §1394: terminal proof — only the token cookies
    // light Confirm; age_verified/any real cookie
    // saved a tokenless jar (see nhentaiCookiesHaveToken).
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    return nhentaiCookiesHaveToken(cookies) && signedMarker;
  }
  // §1041: TMOHentai false negative (Okami
  // 2026-12-25 20:36 CST: «Tmohentai tampoco detecta
  // sesion» — signed-in home, check opaque). §1037
  // wired it into the capture probe/readiness lists,
  // but the generic proof still missed: the site is
  // Spanish, so its signed-only markers are its own
  // (cerrar sesión, mi perfil, favoritos hrefs) and
  // its session cookie name can fall outside the
  // candidate gate. Proof mirrors §1037/§1039/§1040:
  // a real (non-transport) cookie or a plausible Web
  // Storage token plus a signed-only marker, no guest
  // prompt or password form. Guests get Iniciar
  // sesión/Registrarse, which vetoes every marker
  // here, so §728 stays intact; nothing saves
  // itself, only Okami's tap on the lit check. The
  // loli/shota hard block (§1006/§1033) is content
  // filtering and untouched by session detection.
  if (pageHost.endsWith('tmohentai.app') || bareHost == 'tmohentai.app') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        path.contains('register') ||
        path.contains('registro') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    final bool guestPrompt =
        html.contains('iniciar sesión') ||
        html.contains('iniciar sesion') ||
        html.contains('registrarse') ||
        html.contains('crear cuenta') ||
        html.contains('sign in') ||
        html.contains('log in');
    final bool logoutMarker =
        html.contains('cerrar sesión') ||
        html.contains('cerrar sesion') ||
        html.contains('logout') ||
        html.contains('log out') ||
        html.contains('sign out');
    final String tmoUsername = (expectedUsername ?? '').trim().toLowerCase();
    final bool signedMarker =
        logoutMarker ||
        html.contains('mi perfil') ||
        html.contains('/perfil') ||
        html.contains('/profile') ||
        html.contains('/favoritos') ||
        html.contains('mis favoritos') ||
        html.contains('/mi-cuenta') ||
        html.contains('/account') ||
        html.contains('/usuario/') ||
        (tmoUsername.isNotEmpty && html.contains('/$tmoUsername'));
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.startsWith('_gid') &&
          !name.contains('csrf') &&
          !name.contains('xsrf') &&
          !name.contains('consent') &&
          !name.contains('cookie') &&
          !name.contains('locale') &&
          !name.contains('theme') &&
          !name.contains('language');
    });
    final bool token = customHostWebStorageSessionEntries(
      webStorage,
    ).isNotEmpty;
    if (loginPage || (guestPrompt && !logoutMarker)) return false;
    return (realCookie || token) && signedMarker;
  }
  // §969: AnimeOnsen verified account / Watch List
  // visible, Confirm stayed opaque (Okami 2026-12-24
  // 13:19 CST). Its Bearer lives in Web Storage; when
  // the probe misses the token shape, the signed-only
  // account markers plus any real cookie/storage entry
  // prove it. Guest gets Sign in and no Watch List.
  if (pageHost.endsWith('animeonsen.xyz') || bareHost == 'animeonsen.xyz') {
    final bool loginForm =
        html.contains('type="password"') ||
        html.contains("type='password'") ||
        (Uri.tryParse(pageUrl ?? '')?.path.toLowerCase().contains('login') ??
            false);
    final bool token = customHostWebStorageSessionEntries(
      webStorage,
    ).isNotEmpty;
    final bool markers =
        html.contains('watch list') ||
        html.contains('watchlist') ||
        html.contains('/account') ||
        html.contains('verified') ||
        html.contains('logout') ||
        html.contains('sign out');
    final bool realCookie = cookies.entries.any((entry) {
      final String name = entry.key.toLowerCase();
      return entry.value.isNotEmpty &&
          !name.startsWith('cf_') &&
          !name.startsWith('__cf') &&
          !name.startsWith('_ga') &&
          !name.contains('csrf') &&
          !name.contains('consent') &&
          !name.contains('locale') &&
          !name.contains('theme');
    });
    if (!loginForm &&
        (token || (markers && (realCookie || webStorage.isNotEmpty)))) {
      return true;
    }
    if (bareHost == 'animeonsen.xyz' && loginForm) return false;
  }
  // §1393: MangaDex terminal proof — only its Web
  // Storage auth token lights Confirm; a candidate
  // cookie + signed marker saved a tokenless jar and
  // Status stayed guest-local (see mangaDexStorageHasToken).
  if (pageHost.endsWith('mangadex.org') || bareHost == 'mangadex.org') {
    final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
    final bool loginPage =
        pageHost.startsWith('auth.') ||
        path.contains('login') ||
        path.contains('sign-in') ||
        path.contains('signin') ||
        html.contains('type="password"') ||
        html.contains("type='password'");
    // §1403: a visible guest prompt vetoes a leftover
    // (expired) token; the signed-in home shows the
    // avatar and no Sign in prompt. Visible text only
    // (before the hrefs marker) so a hidden auth href
    // cannot veto the signed page.
    final String visible = html.split(' fluffyhoofs-hrefs:').first;
    final bool guestPrompt =
        visible.contains('sign in') || visible.contains('log in');
    final bool signedMarker =
        visible.contains('log out') ||
        visible.contains('sign out') ||
        (expectedUsername != null &&
            expectedUsername.trim().isNotEmpty &&
            visible.contains(expectedUsername.trim().toLowerCase()));
    return !loginPage &&
        pageHost.endsWith('mangadex.org') &&
        mangaDexStorageHasToken(webStorage) &&
        (!guestPrompt || signedMarker);
  }
  final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
  final bool loginPage =
      path.contains('login') ||
      path.contains('sign-in') ||
      path.contains('signin') ||
      html.contains('type="password"') ||
      html.contains("type='password'");
  final bool hasToken = customHostWebStorageSessionEntries(
    webStorage,
  ).isNotEmpty;
  if (hasToken && !loginPage) return true;
  bool hasCandidate = cookies.entries.any(
    (entry) => entry.value.isNotEmpty && _isCandidateSessionCookie(entry.key),
  );
  // F-List logged-in home (phone evidence 2026-12-09):
  // Account / Bookmarks / Tracked Threads / Enter the Chat
  // with a real cookie is proof even when the cookie name
  // falls outside the generic candidate pattern. Guest home
  // offers the login form instead.
  final bool isFList = host != null && bareCustomHostName(host) == 'f-list.net';
  if (isFList &&
      !loginPage &&
      cookies.values.any((v) => v.isNotEmpty) &&
      html.contains('enter the chat') &&
      (html.contains('bookmarks') || html.contains('tracked threads'))) {
    return true;
  }
  // E-Hentai/ExHentai (§213): ipb/igneous cookies plus a
  // signed-in page; sad panda/blank never lights the check.
  if (host != null && isEhentaiFamilyHost(host)) {
    return ehentaiCaptureSessionReady(
      cookies: cookies,
      pageHtml: pageHtml,
      pageUrl: pageUrl,
      host: host,
    );
  }
  if (!hasCandidate && !hasToken) return false;
  // Returned from an external identity provider (Google
  // sign-in on Commissions.gg, phone evidence 2026-12-09:
  // the SPA came back grey/blank, so no logout/account
  // marker ever rendered, and the check stayed opaque).
  // Landing back on the source's own host, off a login
  // form, with a candidate session cookie the provider
  // round-trip minted is the proof. Guest browsing never
  // makes that round-trip, so this cannot light for guests.
  if (returnedFromExternalAuth && hasCandidate && !loginPage) {
    final String pageHost =
        Uri.tryParse(pageUrl ?? '')?.host.toLowerCase() ?? '';
    final String sourceHost = host == null ? '' : bareCustomHostName(host);
    if (pageHost.isNotEmpty &&
        (pageHost == sourceHost || pageHost == 'www.$sourceHost')) {
      return true;
    }
  }
  // §728: a visible guest prompt vetoes href-only
  // markers. Sites that render both states in the DOM
  // (hidden member menu + visible Sign in button) lit
  // the check for guests through /account-style hrefs
  // plus a guest candidate cookie. A real signed-in
  // page shows Log out / Sign out as text and no
  // Sign in / Log in prompt; F-List's proven special
  // case above and FurAffinity/Tailspace's own proofs
  // are untouched.
  final bool guestPrompt =
      html.contains('sign in') ||
      html.contains('log in') ||
      html.contains('sign up') ||
      html.contains('iniciar sesión') ||
      html.contains('iniciar sesion') ||
      html.contains('regístrate') ||
      html.contains('registrate') ||
      html.contains('crear cuenta');
  final bool logoutText =
      html.contains('log out') ||
      html.contains('sign out') ||
      html.contains('cerrar sesión') ||
      html.contains('cerrar sesion');
  if (guestPrompt && !logoutText) return false;
  final bool logoutMarker =
      logoutText ||
      html.contains('logout') ||
      html.contains('/logout') ||
      html.contains('/sign-out');
  final bool accountMarker =
      html.contains('/dashboard') ||
      html.contains('dashboard') ||
      html.contains('my account') ||
      html.contains('account settings') ||
      html.contains('account linking') ||
      html.contains('/account') ||
      html.contains('/settings') ||
      html.contains('/messages') ||
      html.contains('/notifications') ||
      html.contains('my orders') ||
      html.contains('my queue') ||
      html.contains('my profile') ||
      html.contains('/cuenta') ||
      html.contains('mis listas') ||
      html.contains('enter the chat') ||
      html.contains('tracked threads');
  if (logoutMarker || accountMarker) return true;
  if (loginPage) return false;
  final String username = (expectedUsername ?? '').trim().toLowerCase();
  if (username.isNotEmpty && html.contains(username)) return true;
  // FurTrack signed-in home: the profile menu carries the
  // upload/account entries; guest home only offers Log In /
  // Sign Up. With a credential already present, those
  // entries plus no guest prompt prove the login.
  if (host != null && isFurTrackHost(host)) {
    final bool guestPrompt =
        html.contains('log in') || html.contains('sign up');
    final bool signedInEntry =
        html.contains('upload') ||
        html.contains('account linking') ||
        (username.isNotEmpty && html.contains('/user/$username'));
    return signedInEntry && !guestPrompt;
  }
  return false;
}

/// A same-site HTML form the website itself served for an
/// account action (like/favorite/bookmark/save). Favorite
/// writes are only attempted through one of these discovered
/// forms — never through a guessed endpoint — and `/api/`
/// actions are excluded for Custom Host compatibility.
class WebSessionForm {
  const WebSessionForm({
    required this.url,
    required this.method,
    required this.fields,
    required this.label,
  });
  final String url;
  final String method;
  final Map<String, String> fields;
  final String label;
  bool get isPost => method.toLowerCase() == 'post';
}

/// Finds forms whose action, label or field values mention one
/// of [keywords], resolving relative actions against [baseUrl]
/// and keeping only same-host (or www) targets. `/api/`
/// actions are excluded for Custom Host compatibility;
/// [allowApiForms] is only for official presets (SoFurry)
/// where the site itself served that form on its detail page
/// — still never a guessed endpoint. Hidden fields (CSRF
/// tokens included) ride along verbatim; they are never
/// logged or shown.
List<WebSessionForm> webSessionForms(
  String html, {
  required String baseUrl,
  required List<String> keywords,
  bool allowApiForms = false,
}) {
  final Uri base = Uri.parse(baseUrl);
  final Document doc = parse(html);
  final List<WebSessionForm> forms = [];
  String clean(String? v) => (v ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final Element form in doc.querySelectorAll('form')) {
    String action = clean(form.attributes['action']);
    if (action.isEmpty || action.toLowerCase().startsWith('javascript:')) {
      // Some SPA shells serve the real same-site target in a
      // data attribute instead of action; only a served
      // path/URL counts, never a guessed route.
      for (final String attr in const [
        'data-action',
        'data-url',
        'data-href',
      ]) {
        final String v = clean(form.attributes[attr]);
        if (v.startsWith('/') || v.startsWith('http')) {
          action = v;
          break;
        }
      }
    }
    final Uri? resolved =
        action.isEmpty || action.toLowerCase().startsWith('javascript:')
        ? base
        : base.resolve(action);
    if (resolved == null) continue;
    final String host = resolved.host.toLowerCase();
    final String baseHost = base.host.toLowerCase();
    final bool sameSite =
        host == baseHost || host == 'www.$baseHost' || baseHost == 'www.$host';
    if (!sameSite || (!allowApiForms && resolved.path.startsWith('/api/'))) {
      continue;
    }
    final Map<String, String> fields = {};
    for (final Element input in form.querySelectorAll('input[name]')) {
      final String name = input.attributes['name'] ?? '';
      if (name.isEmpty) continue;
      final String type = (input.attributes['type'] ?? '').toLowerCase();
      if (type == 'checkbox' || type == 'radio') {
        if (!input.attributes.containsKey('checked')) continue;
      }
      fields[name] = input.attributes['value'] ?? '';
    }
    for (final Element select in form.querySelectorAll('select[name]')) {
      final String name = select.attributes['name'] ?? '';
      final Element? chosen =
          select.querySelector('option[selected]') ??
          select.querySelector('option');
      if (name.isNotEmpty && chosen != null) {
        fields.putIfAbsent(
          name,
          () => chosen.attributes['value'] ?? chosen.text.trim(),
        );
      }
    }
    for (final Element button in form.querySelectorAll('button[name]')) {
      final String name = button.attributes['name'] ?? '';
      if (name.isNotEmpty) {
        fields.putIfAbsent(name, () => button.attributes['value'] ?? '');
      }
    }
    // Controls can live outside the <form> and point back at
    // it with form="<id>" (React portals do this); they are
    // still part of the served form.
    final String formId = clean(form.attributes['id']);
    final List<Element> associated = formId.isEmpty
        ? const []
        : doc
              .querySelectorAll('[form]')
              .where((el) => clean(el.attributes['form']) == formId)
              .toList();
    for (final Element el in associated) {
      final String name = el.attributes['name'] ?? '';
      if (name.isNotEmpty) {
        fields.putIfAbsent(name, () => el.attributes['value'] ?? '');
      }
    }
    // Remix/React like buttons are often icon-only: the
    // intent lives in aria-label/title/data-*/class/testid,
    // an SVG <title>, or the submit button's name/value, not
    // visible text (SoFurry serves a bare heart + count).
    String attrsOf(Element el) => [
      for (final String attr in const [
        'aria-label',
        'title',
        'id',
        'class',
        'name',
        'value',
        'formaction',
        'data-intent',
        'data-action',
        'data-testid',
        'data-test',
        'data-icon',
        'data-state',
      ])
        el.attributes[attr] ?? '',
    ].join(' ');
    final String extras = [
      attrsOf(form),
      for (final Element el in form.querySelectorAll('*')) attrsOf(el),
      for (final Element el in associated) attrsOf(el),
      for (final Element el in form.querySelectorAll('svg title')) el.text,
    ].join(' ');
    final String label = clean(
      '${form.text} ${form.attributes['aria-label'] ?? ''} '
      '${form.attributes['id'] ?? ''} ${form.attributes['class'] ?? ''} '
      '$extras',
    );
    final String haystack =
        '${resolved.path} ${resolved.query} $label '
                '${fields.keys.join(' ')} ${fields.values.join(' ')}'
            .toLowerCase();
    if (!keywords.any((k) => haystack.contains(k.toLowerCase()))) continue;
    // A submit button's formaction overrides the form action.
    Uri target = resolved;
    for (final Element el in [
      ...form.querySelectorAll('[formaction]'),
      ...associated.where((el) => el.attributes.containsKey('formaction')),
    ]) {
      final String fa = clean(el.attributes['formaction']);
      if (fa.isEmpty) continue;
      final Uri? r = base.resolve(fa);
      if (r != null &&
          (r.host.toLowerCase() == baseHost ||
              r.host.toLowerCase() == 'www.$baseHost') &&
          (allowApiForms || !r.path.startsWith('/api/'))) {
        target = r;
      }
      break;
    }
    forms.add(
      WebSessionForm(
        url: target.toString(),
        method: (form.attributes['method'] ?? 'get').toLowerCase(),
        fields: fields,
        label: label,
      ),
    );
  }
  // Standalone same-site like/favorite links or formaction
  // buttons outside any <form> (server-rendered toggles).
  for (final Element el in doc.querySelectorAll(
    'a[href], button[formaction], input[formaction], '
    '[data-action], [data-url], [data-href]',
  )) {
    // Skip controls already covered by their enclosing form.
    Element? ancestor = el.parent;
    bool inForm = el.localName == 'form';
    while (ancestor != null) {
      if (ancestor.localName == 'form') {
        inForm = true;
        break;
      }
      ancestor = ancestor.parent;
    }
    if (inForm) continue;
    String raw = clean(el.attributes['href'] ?? el.attributes['formaction']);
    if (raw.isEmpty) {
      for (final String attr in const [
        'data-action',
        'data-url',
        'data-href',
      ]) {
        final String v = clean(el.attributes[attr]);
        if (v.startsWith('/') || v.startsWith('http')) {
          raw = v;
          break;
        }
      }
    }
    if (raw.isEmpty || raw.startsWith('#')) continue;
    final Uri? resolved = base.resolve(raw);
    if (resolved == null) continue;
    final String host = resolved.host.toLowerCase();
    final String baseHost = base.host.toLowerCase();
    if (!(host == baseHost || host == 'www.$baseHost') ||
        (!allowApiForms && resolved.path.startsWith('/api/'))) {
      continue;
    }
    final String label = clean(
      '${el.text} ${el.attributes['aria-label'] ?? ''} '
      '${el.attributes['title'] ?? ''} '
      '${el.attributes['class'] ?? ''} '
      '${el.attributes['data-intent'] ?? ''} '
      '${el.attributes['data-testid'] ?? ''} '
      '${el.attributes['data-icon'] ?? ''} '
      '${el.querySelectorAll('svg title').map((t) => t.text).join(' ')}',
    );
    final String haystack = '${resolved.path} ${resolved.query} $label'
        .toLowerCase();
    if (!keywords.any((k) => haystack.contains(k.toLowerCase()))) continue;
    // Only toggle-shaped paths, never a profile/search link
    // that merely mentions the word.
    if (!RegExp(
      r'/(un)?(like|favorite|favourite|bookmark|save)(/|$)',
    ).hasMatch(resolved.path.toLowerCase())) {
      continue;
    }
    forms.add(
      WebSessionForm(
        url: resolved.toString(),
        method: el.localName == 'a' ? 'get' : 'post',
        fields: const {},
        label: label,
      ),
    );
  }
  return forms;
}

/// Safe counts describing why no like/favorite form was
/// usable on a served detail page: how many forms arrived,
/// whether a like-looking button exists outside any form
/// (a JS-only fetcher toggle), and whether the page looks
/// like a login/guest page. Counts only — never field
/// values, cookies or tokens — so it can ride in the error
/// the user screenshots back.
String webSessionFavoriteDiagnostic(
  String html, {
  required List<String> keywords,
}) {
  final Document doc = parse(html);
  final List<Element> forms = doc.querySelectorAll('form');
  final int postForms = forms
      .where((f) => (f.attributes['method'] ?? 'get').toLowerCase() == 'post')
      .length;
  bool likeLooking(Element el) {
    final String hay = [
      el.text,
      for (final String attr in const [
        'aria-label',
        'title',
        'id',
        'class',
        'name',
        'value',
        'data-intent',
        'data-action',
        'data-testid',
        'data-icon',
      ])
        el.attributes[attr] ?? '',
      for (final Element t in el.querySelectorAll('svg title')) t.text,
    ].join(' ').toLowerCase();
    return keywords.any((k) => hay.contains(k.toLowerCase()));
  }

  final int jsButtons = doc
      .querySelectorAll('button')
      .where(
        (b) =>
            b.parent?.localName != 'form' &&
            !b.attributes.containsKey('formaction') &&
            !b.attributes.containsKey('form') &&
            likeLooking(b),
      )
      .length;
  final bool loginPage = doc.querySelector('input[type="password"]') != null;
  // Icon-only heart toggles (Lucide-style svg, no label) are
  // the usual JS fetcher shape; count them separately so a
  // screenshot distinguishes that from a guest page.
  final int heartButtons = doc.querySelectorAll('button').where((b) {
    Element? a = b.parent;
    while (a != null) {
      if (a.localName == 'form') return false;
      a = a.parent;
    }
    final String hay = [
      b.attributes['class'] ?? '',
      b.attributes['data-icon'] ?? '',
      b.attributes['data-lucide'] ?? '',
      for (final Element svg in b.querySelectorAll('svg'))
        '${svg.attributes['class'] ?? ''} ${svg.attributes['data-lucide'] ?? ''}',
    ].join(' ').toLowerCase();
    return hay.contains('heart');
  }).length;
  // Count only: a served /api/ like reference explains a
  // JS-only toggle; Custom Hosts never submit to /api/.
  final int apiLikeRefs = RegExp(
    r"/api/[^'\s<>]*(like|favorite|favourite|bookmark)",
    caseSensitive: false,
  ).allMatches(html).length;
  return 'Diagnostic: ${forms.length} form(s) served '
      '($postForms POST), $jsButtons like-looking button(s) '
      'outside any form, $heartButtons heart-icon button(s) '
      'outside any form, $apiLikeRefs /api/ like reference(s) '
      'in page (not used for Custom Hosts)'
      '${loginPage ? ', page contains a '
                'password field (guest/login page)' : ''}.';
}

/// Picks the form that performs [want] (true = add/like/save,
/// false = remove/unlike/unsave) from discovered [forms]:
/// explicit remove wording wins for removal, explicit add
/// wording for addition; a single neutral toggle form serves
/// both. Null when the site served no usable form.
WebSessionForm? pickWebSessionToggleForm(
  List<WebSessionForm> forms, {
  required bool want,
}) {
  if (forms.isEmpty) return null;
  bool mentions(WebSessionForm f, List<String> words) {
    final String hay =
        '${f.url} ${f.label} ${f.fields.keys.join(' ')} '
                '${f.fields.values.join(' ')}'
            .toLowerCase();
    return words.any(hay.contains);
  }

  const List<String> removeWords = [
    'unlike',
    'unfavorite',
    'unfavourite',
    'remove',
    'unsave',
    'unbookmark',
    'delete',
  ];
  const List<String> addWords = [
    'like',
    'favorite',
    'favourite',
    'save',
    'bookmark',
    'add',
  ];
  final List<WebSessionForm> posts = forms.where((f) => f.isPost).toList();
  final List<WebSessionForm> pool = posts.isEmpty ? forms : posts;
  if (!want) {
    for (final WebSessionForm f in pool) {
      if (mentions(f, removeWords)) return f;
    }
    return pool.length == 1 ? pool.first : null;
  }
  for (final WebSessionForm f in pool) {
    if (!mentions(f, removeWords) && mentions(f, addWords)) return f;
  }
  return pool.length == 1 ? pool.first : null;
}

/// Stored Cookie header value, whatever case the header key
/// was saved with (`cookie` vs `Cookie` — reading only one
/// case made the Tailspace feed claim no session while the
/// named identity had one saved).
String? customHostCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.isNotEmpty) {
      return entry.value;
    }
  }
  return null;
}

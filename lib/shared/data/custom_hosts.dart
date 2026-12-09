/// Registry for the manually added Custom Host gallery sources.
///
/// None of these sites is a preset or a recommendation. The
/// adapter only activates after the user enables Custom Hosts
/// and types/pastes the exact host or a link on it. Reads are
/// user-initiated, sequential and read-only; purchases, bids,
/// messages, orders and payments are never automated.
library;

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
  return null;
}

bool isCustomHostGalleryHost(String input) =>
    customHostGallerySourceForHost(input) != null;

bool isCustomHostWebsiteSessionHost(String input) =>
    bareCustomHostName(input) == 'tailspace.com' ||
    (customHostGallerySourceForHost(input)?.websiteSession ?? false);

bool isFurTrackHost(String input) =>
    customHostGallerySourceForHost(input)?.id == CustomHostSourceId.furTrack;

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
  'notifications',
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
    CustomHostSourceId.furForge => '${source.baseUrl}/store/$encoded',
    CustomHostSourceId.furTrack =>
      '${source.baseUrl}/user/$encoded/photography',
  };
}

String customHostBrowseUrl(CustomHostSource source) => switch (source.id) {
  CustomHostSourceId.artistAlley => '${source.baseUrl}/browse/commissions',
  CustomHostSourceId.furYch => '${source.baseUrl}/en/listings',
  CustomHostSourceId.commissionsGg => '${source.baseUrl}/?tab=commission',
  CustomHostSourceId.furForge => '${source.baseUrl}/listings/',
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
            ? '${source.baseUrl}/browse/${category.replaceAll('_', '-')}'
            : '${source.baseUrl}/browse/commissions',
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
            : '${source.baseUrl}/?tab=commission',
      CustomHostSourceId.ychCommishes =>
        category != null
            ? '${source.baseUrl}/category/$category/'
            : '${source.baseUrl}/',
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
        null => '${source.baseUrl}/listings/',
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
    r'(session|auth|token|remember|login|logged|jwt|access|refresh|sid|user)',
  ).hasMatch(lower);
}

/// Whether stored headers carry a plausible website session
/// for a Custom Host source. This is local state only; the
/// capture proof below is what lights the manual save button.
/// F-List descriptor: Characters + optional website session
/// only. Never a Gallery preset or Gallery switcher source,
/// never a Custom Host, never an API key.
class FListSourceDescriptor {
  const FListSourceDescriptor();
  bool get characters => true;
  bool get websiteSession => true;
  bool get gallery => false;
  bool get customHost => false;
  bool get apiKey => false;
}

const FListSourceDescriptor fListSourceDescriptor = FListSourceDescriptor();

bool isFListHost(String input) {
  final String host = bareCustomHostName(input);
  return host == 'f-list.net' || host == 'www.f-list.net';
}

/// F-List website session: any stored cookie beyond the
/// age-warning acknowledgement.
bool hasFListSession(Map<String, String>? headers) =>
    hasCustomHostSession(headers);

bool hasCustomHostSession(Map<String, String>? headers) {
  if (headers == null) return false;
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
    if (value.isNotEmpty && _isCandidateSessionCookie(name)) return true;
  }
  return false;
}

/// Manual-save proof for a Custom Host website session: a
/// candidate session cookie plus a loaded page that proves the
/// login (logout/dashboard/account markers, or the expected
/// username off a login form). Guest cookies alone never
/// light the check/Confirm button, and nothing saves itself.
bool customHostCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
  String? expectedUsername,
}) {
  final bool hasCandidate = cookies.entries.any(
    (entry) => entry.value.isNotEmpty && _isCandidateSessionCookie(entry.key),
  );
  if (!hasCandidate) return false;
  final String html = pageHtml.toLowerCase();
  if (html.contains('just a moment') ||
      html.contains('checking your browser') ||
      html.contains('verify you are human')) {
    return false;
  }
  final bool logoutMarker =
      html.contains('log out') ||
      html.contains('logout') ||
      html.contains('sign out') ||
      html.contains('/logout') ||
      html.contains('/sign-out');
  final bool accountMarker =
      html.contains('/dashboard') ||
      html.contains('dashboard') ||
      html.contains('my account') ||
      html.contains('account settings') ||
      html.contains('/account') ||
      html.contains('/settings') ||
      html.contains('/messages') ||
      html.contains('/notifications') ||
      html.contains('my orders') ||
      html.contains('my queue');
  if (logoutMarker || accountMarker) return true;
  final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
  final bool loginPage =
      path.contains('login') ||
      path.contains('sign-in') ||
      path.contains('signin') ||
      html.contains('type="password"') ||
      html.contains("type='password'");
  if (loginPage) return false;
  final String username = (expectedUsername ?? '').trim().toLowerCase();
  return username.isNotEmpty && html.contains(username);
}

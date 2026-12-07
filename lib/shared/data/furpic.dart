/// FurPic Custom Host compatibility.
///
/// FurPic is deliberately **not** a source preset and is not
/// recommended anywhere in the app. This adapter only activates
/// when a user manually adds `furpic.net` as a Custom Host;
/// whether to do so is that user's decision and responsibility,
/// including checking the site's current terms. Reads are
/// guest-only JSON, sequential, human-paced and read-only:
/// no sign-in, no likes, no comments, no uploads, no Drive.
///
/// Rating is honest about what the site publishes: its terms
/// forbid uploading adult (R18) material and the JSON carries
/// no rating/adult flag at all, so posts map to `Rating.s`.
/// Moderation there is reactive (report, then removal), so a
/// rule-breaking post could exist briefly with no signal the
/// app could filter on; that caveat is documented, not hidden.
const String furPicBaseUrl = 'https://furpic.net';

/// The site's own JSON API host (the web app reads from it as
/// a guest; there is no API key).
const String furPicApiBaseUrl = 'https://api.furpic.net';

const String furPicUnavailableHelp =
    'FurPic did not answer. Check your connection and try again.';

class FurPicException implements Exception {
  const FurPicException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

bool isFurPicHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'furpic.net';
}

String furPicPictureUrl(String snowflake) =>
    '$furPicBaseUrl/pictures/$snowflake';

/// The stable in-app id of a FurPic picture: FNV-1a of the
/// snowflake string, masked to a positive 31-bit int. The
/// snowflake itself (~3.8e17) exceeds 2^53, so it cannot be
/// the post id; the registry below maps ids seen this run
/// back to their snowflake for detail fetches.
int furPicPostId(String snowflake) {
  int hash = 0x811c9dc5;
  for (final int unit in snowflake.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

final Map<int, String> _furPicSnowflakes = {};

void registerFurPicPicture(String snowflake) {
  if (snowflake.isNotEmpty) {
    _furPicSnowflakes[furPicPostId(snowflake)] = snowflake;
  }
}

String? furPicSnowflakeForId(int postId) => _furPicSnowflakes[postId];

class FurPicLink {
  const FurPicLink({required this.snowflake});

  final String snowflake;

  int get postId => furPicPostId(snowflake);

  String get url => furPicPictureUrl(snowflake);
}

/// Parses a FurPic picture link (`/pictures/<snowflake>`).
/// Anything else on the host (drawings/photos lists, profiles,
/// events, Drive) is not a post link and returns `null`, so
/// those links are never guessed into a picture.
FurPicLink? parseFurPicLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isFurPicHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length == 2 &&
      segments[0] == 'pictures' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    return FurPicLink(snowflake: segments[1]);
  }
  return null;
}

String furPicNormalizeTag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

enum FurPicQueryKind { list, picture }

class FurPicSearchQuery {
  const FurPicSearchQuery({
    required this.kind,
    this.type,
    this.author,
    this.character,
    this.fursuit,
    this.order = '-createdAt',
    this.snowflake,
  });

  final FurPicQueryKind kind;

  /// `drawing`, `photo`, or null for both (the home list).
  final String? type;

  /// Username/display name to resolve to an `authorId`, or a
  /// raw author UUID.
  final String? author;
  final String? character;
  final String? fursuit;

  /// Verified API order values: `-createdAt` (default),
  /// `createdAt`, `-viewCount`, `-likeCount`.
  final String order;
  final String? snowflake;
}

bool _isUuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value);

bool furPicIsUuid(String value) => _isUuid(value);

/// Translates the Gallery tag box to FurPic guest reads.
///
/// The picture list has no text or tag search (verified: the
/// server ignores `query`/`tags`), so plain words and `tag:`
/// are a readable error instead of a silently unfiltered
/// list. Supported: empty (home, newest first),
/// `type:drawing|photo|all`, `user:`/`artist:`/`uploader:`,
/// `character:`, `fursuit:`, `order:new|old|views|likes`,
/// `rating:s`, and `id:<snowflake>`.
FurPicSearchQuery furPicSearchQuery(String tags) {
  String? type;
  String? author;
  String? character;
  String? fursuit;
  String order = '-createdAt';
  String? snowflake;

  String value(String token) => token.substring(token.indexOf(':') + 1).trim();

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('artist:') ||
        lower.startsWith('uploader:')) {
      // Usernames may contain underscores; keep them verbatim.
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) author = name;
    } else if (lower.startsWith('character:')) {
      final String name = value(token).replaceAll('_', ' ');
      if (name.isNotEmpty) character = name;
    } else if (lower.startsWith('fursuit:')) {
      final String name = value(token).replaceAll('_', ' ');
      if (name.isNotEmpty) fursuit = name;
    } else if (lower.startsWith('type:')) {
      final String name = lower.substring('type:'.length);
      type = switch (name) {
        'drawing' || 'drawings' => 'drawing',
        'photo' || 'photos' => 'photo',
        'all' => null,
        _ => throw FurPicException(
          'FurPic type must be drawing, photo or all, not $name.',
        ),
      };
    } else if (lower.startsWith('id:')) {
      final String name = value(token);
      if (RegExp(r'^\d{10,}$').hasMatch(name)) {
        snowflake = name;
      } else {
        final int? hashed = int.tryParse(name);
        final String? known = hashed == null
            ? null
            : furPicSnowflakeForId(hashed);
        if (known == null) {
          throw const FurPicException(
            'That FurPic picture is not loaded yet. Open it '
            'from a gallery, a search or its link first.',
          );
        }
        snowflake = known;
      }
    } else if (lower.startsWith('rating:')) {
      final String name = lower.substring('rating:'.length);
      if (name != 's' && name != 'safe') {
        throw const FurPicException(
          'FurPic forbids adult (R18) uploads and publishes '
          'no rating flag, so every post is rating:s here.',
        );
      }
    } else if (lower.startsWith('fav:')) {
      throw const FurPicException(
        'FurPic favorites need an account; this Custom Host '
        'source is guest-only and read-only.',
      );
    } else if (lower.startsWith('order:')) {
      final String name = lower.substring('order:'.length);
      order = switch (name) {
        'new' || 'created' || 'created_desc' || 'id_desc' => '-createdAt',
        'old' || 'created_asc' || 'id' || 'id_asc' => 'createdAt',
        'views' || 'viewcount' || 'popular' => '-viewCount',
        'likes' || 'score' || 'score_desc' => '-likeCount',
        _ => order,
      };
    } else if (lower.startsWith('tag:') || !lower.contains(':')) {
      throw const FurPicException(
        'FurPic pictures have no text or tag search. Use '
        'user:<name>, character:<name>, fursuit:<name> or '
        'type:drawing / type:photo instead.',
      );
    }
    // Unknown metatags are ignored, like other adapters.
  }

  if (snowflake != null) {
    return FurPicSearchQuery(
      kind: FurPicQueryKind.picture,
      snowflake: snowflake,
    );
  }
  return FurPicSearchQuery(
    kind: FurPicQueryKind.list,
    type: type,
    author: author,
    character: character,
    fursuit: fursuit,
    order: order,
  );
}

/// The Gallery query a tapped detail tag should run: FurPic
/// has no plain tag search, so artist/character/type tags
/// translate to the filters the API actually supports.
String furPicTagSearchTag(String category, String tag) => switch (category) {
  'artist' => 'user:$tag',
  'character' => 'character:$tag',
  _ => 'type:$tag',
};

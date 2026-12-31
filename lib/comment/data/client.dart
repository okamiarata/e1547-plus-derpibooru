import 'package:dio/dio.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

/// §979: whether [host] serves comments the app can read:
/// booru hosts (e621/Danbooru/custom, `/comments.json`),
/// Philomena (its JSON search) and DeviantArt (OAuth).
/// Every other known non-booru source (Newgrounds, Pawchive,
/// Tumblr, FurAffinity, …) has no comment route wired, so
/// asking it for `/comments.json` only 404s — the detail
/// hides the section and the client throws honestly.
/// Thread sources (Bluesky/Twitter/Reddit) are excluded:
/// their replies open as a thread, not this client.
bool hostHasInAppComments(String host) =>
    !isKnownNonBooruHost(host) ||
    isPhilomenaHost(host) ||
    isDeviantArtHost(host);

class CommentClient {
  CommentClient({
    required this.dio,
    required this.identity,
    DeviantArtSessionStore? deviantArtSession,
  }) : deviantArtSession =
           deviantArtSession ??
           DeviantArtSessionStore(headers: identity.headers);

  final Dio dio;
  final Identity identity;
  final DeviantArtSessionStore deviantArtSession;

  /// Whether this client talks to a Philomena host (Derpibooru, Furbooru,
  /// Ponybooru, Tantabus) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Whether this client talks to Twitter / X instead of an
  /// e621/Danbooru host. Twitter replies are not a comments section:
  /// the detail page hides it, and every call here throws.
  bool get _isTwitter => isTwitterHost(identity.host);

  /// Whether this client talks to DeviantArt instead of an
  /// e621/Danbooru host. Reads use the official OAuth
  /// `comments/deviation/{uuid}` endpoint; guest RSS/oEmbed
  /// carry no comment bodies.
  bool get _isDeviantArt => isDeviantArtHost(identity.host);

  /// Whether this client talks to the Yerf Historical Archive
  /// instead of an e621/Danbooru host. The archive has no
  /// comments, so every call here throws.
  bool get _isYerf => isYerfHost(identity.host);

  bool get _isBluesky => isBlueskyHost(identity.host);

  bool get _isPixiv => isPixivHost(identity.host);

  bool get _isReddit => isRedditHost(identity.host);

  bool get _isAnthroArt => isAnthroArtHost(identity.host);

  bool get _isInkbunny => isInkbunnyHost(identity.host);

  bool get _isRule34 => isRule34Host(identity.host);

  bool get _isFursuitDb => isFursuitDbHost(identity.host);

  bool get _isTailspace => isTailspaceHost(identity.host);

  bool get _isFurPic => isFurPicHost(identity.host);

  bool get _isCustomHost => isCustomHostGalleryHost(identity.host);

  bool get _isWildDream => isWildDreamHost(identity.host);

  bool get _isBooth => isBoothHost(identity.host);

  bool get _isItch => isItchHost(identity.host);

  bool get _isSoFurry => isSoFurryHost(identity.host);

  /// Throws when this host has no comments at all.
  void _throwIfNoComments() {
    if (_isTwitter) {
      throw UnsupportedError('Comments are not available on Twitter / X.');
    }
    if (_isYerf) {
      throw UnsupportedError('Comments are not available on Yerf.');
    }
    if (_isBluesky) {
      // Bluesky replies are a thread, not a comments section:
      // the detail page shows the thread as comments instead.
      throw UnsupportedError('Comments are not available on Bluesky.');
    }
    if (_isPixiv) {
      throw UnsupportedError(
        'Comments are not available in the app for Pixiv.',
      );
    }
    if (_isReddit) {
      throw UnsupportedError(
        'Comments are not available in the app for Reddit.',
      );
    }
    if (_isAnthroArt) {
      throw UnsupportedError(
        'Comments are not available in the app for anthro.art.',
      );
    }
    if (_isInkbunny) {
      throw UnsupportedError(
        'Comments are not available in the app for Inkbunny.',
      );
    }
    if (_isRule34) {
      throw UnsupportedError(
        'Comments are not available in the app for Rule34 (Kurosearch).',
      );
    }
    if (_isFursuitDb) {
      throw UnsupportedError('Comments are not available on db.fursuit.me.');
    }
    if (_isWildDream) {
      throw UnsupportedError(
        'Comments are not available in the app for WildDream.',
      );
    }
    if (_isBooth) {
      throw UnsupportedError('Comments are not available on BOOTH.');
    }
    if (_isItch) {
      throw UnsupportedError('Comments are not available on itch.io.');
    }
    if (_isSoFurry) {
      throw UnsupportedError(
        'Comments are not available in the app for SoFurry.',
      );
    }
    if (_isTailspace) {
      throw UnsupportedError(
        'Comments are not available in the app for Tailspace.',
      );
    }
    if (_isFurPic) {
      throw UnsupportedError(
        'Comments are not available in the app for FurPic.',
      );
    }
    if (_isCustomHost) {
      throw UnsupportedError(
        'Comments are not available in the app for '
        '${customHostDisplayName(identity.host)}.',
      );
    }
    // §979: known non-booru sources without their own
    // comment route (Newgrounds asked for the booru
    // `/comments.json` and 404ed) never fall through to
    // the e621-shaped routes below.
    if (!hostHasInAppComments(identity.host)) {
      throw UnsupportedError(
        'Comments are not available in the app for this source.',
      );
    }
  }

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  /// This host's "Everything" filter id, or `null` when it has no
  /// verified one (searches then use the site default filter).
  int? get _philomenaFilterId => philomenaFilterIdForHost(identity.host);

  static const String _philomenaWebSessionHelp =
      'Connect the website session: open this account, tap Edit, then '
      '"Website session", and sign in on the website (tick "Remember me").';

  /// Throws when a Philomena write needs a website session: the JSON
  /// API has no comment endpoints, and the website's comment form
  /// only accepts a signed-in session cookie.
  void _throwIfPhilomenaNoWebSession(String action) {
    if (_isPhilomena && !hasPhilomenaWebSession(identity.headers)) {
      throw UnsupportedError(
        '$action needs a website session, not just an API '
        'key. $_philomenaWebSessionHelp',
      );
    }
  }

  void _throwIfDeviantArtWrite() {
    if (_isDeviantArt) {
      throw UnsupportedError(
        'Posting comments on DeviantArt is not supported in '
        'the app (it needs the comment.post scope).',
      );
    }
  }

  Future<Comment> get({required int id, CancelToken? cancelToken}) async {
    if (_isDeviantArt) {
      throw UnsupportedError(
        'A single DeviantArt comment cannot be loaded by id; '
        'open the deviation comments instead.',
      );
    }
    // Twitter replies are not a comments section: the detail page
    // hides it, and the thread endpoint is not wired to comments
    // in v1.
    _throwIfNoComments();
    if (_isPhilomena) {
      final Response response = await dio.get(
        '/api/v1/json/comments/$id',
        queryParameters: {..._philomenaAuth}.toQuery(),
        cancelToken: cancelToken,
      );
      return PhilomenaComment.fromJson(
        (response.data as Map<String, dynamic>)['comment'],
      );
    }
    return dio
        .get('/comments/$id.json', cancelToken: cancelToken)
        .then((response) => E621Comment.fromJson(response.data));
  }

  Future<List<Comment>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    _throwIfNoComments();
    if (_isDeviantArt) {
      return _pageDeviantArt(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isPhilomena) {
      return _pagePhilomena(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    return dio
        .get(
          '/comments.json',
          queryParameters: {'page': page, 'limit': limit, ...?query}.toQuery(),
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<Comment>(E621Comment.fromJson)
              .toList(),
        );
  }

  Future<List<Comment>> _pageDeviantArt({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int? postId = int.tryParse(query?['search[post_id]'] ?? '');
    if (postId == null) {
      throw UnsupportedError(
        'DeviantArt comments are per deviation; open them '
        'from a deviation.',
      );
    }
    final DeviantArtApiClient api = DeviantArtApiClient(
      dio: dio,
      store: deviantArtSession,
    );
    if (!api.hasSession) {
      throw UnsupportedError(
        'DeviantArt comments need sign-in. $deviantArtSignInHelp',
      );
    }
    String? uuid = deviantArtDeviationUuid(postId);
    if (uuid == null) {
      // RSS/oEmbed carry no API UUID. Resolve it from the
      // author's OAuth gallery, bounded like the detail fetch.
      final String? canonical = deviantArtCanonicalUrl(postId);
      final String? author = canonical == null
          ? null
          : parseDeviantArtLink(canonical)?.username;
      if (author != null && author.isNotEmpty) {
        uuid = await api.resolveDeviationUuid(
          username: author,
          numericId: postId,
          maxPages: 4,
          canonicalUrl: canonical,
          cancelToken: cancelToken,
        );
      }
    }
    if (uuid == null) {
      throw UnsupportedError(
        'This deviation was loaded through guest RSS, which '
        'does not carry the id comments need. Open it from a '
        'signed-in gallery, collection or feed first.',
      );
    }
    final int pageLimit = (limit ?? 50).clamp(1, 50);
    final int offset = ((page ?? 1) - 1).clamp(0, 1 << 30) * pageLimit;
    try {
      final Map<String, dynamic> json = await api.deviationComments(
        uuid,
        offset: offset,
        limit: pageLimit,
        cancelToken: cancelToken,
      );
      final Object? thread = json['thread'];
      final List<Comment> comments = thread is List
          ? thread
                .whereType<Map>()
                .map(
                  (item) => DeviantArtComment.fromJson(
                    Map<String, dynamic>.from(item),
                    postId: postId,
                  ),
                )
                .toList()
          : const [];
      return query?['search[order]'] == 'id_asc'
          ? comments.reversed.toList()
          : comments;
    } on DeviantArtException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// Philomena comments: `GET /api/v1/json/search/comments`.
  ///
  /// The search is always newest-first (`comment_search_definition`
  /// hardcodes `sort: %{created_at: :desc}`), so when the page asks
  /// for oldest first the fetched page is reversed client-side —
  /// exact while one page holds every comment, approximate across
  /// pages, like the galleries sort (see `searchGalleries`). The
  /// response can hold `null` entries (destroyed comments) and
  /// comments with a `null` body (hidden from the user); both are
  /// handled by [PhilomenaComment.fromJson] and the null filter
  /// below.
  Future<List<Comment>> _pagePhilomena({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int? postId = int.tryParse(query?['search[post_id]'] ?? '');
    final bool oldestFirst = query?['search[order]'] == 'id_asc';
    final String q = postId != null ? 'image_id:$postId' : '*';
    // A search is a single request, so on a mobile connection a
    // transient failure fails the whole page ("Failed to load
    // comments", fixed only by "Try again"). Retry with a growing
    // backoff instead of making the user tap, like the post search
    // (see [_searchPhilomena] in the post client).
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/comments',
          queryParameters: {
            'page': page,
            // Philomena caps `per_page` at 50.
            'per_page': limit ?? 50,
            'q': q,
            ..._philomenaAuth,
            if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
          }.toQuery(),
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<Comment> comments = (data['comments'] as List)
            .whereType<Map<String, dynamic>>()
            .map<Comment>(PhilomenaComment.fromJson)
            .toList();
        return oldestFirst ? comments.reversed.toList() : comments;
      } on Object catch (error) {
        if (attempt == 4) rethrow;
        // A 501 is the site's anti-bot challenge: wait 10 seconds
        // instead of retrying immediately (see
        // [philomenaRetryDelay]).
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
  }

  Future<void> create({required int postId, required String content}) async {
    _throwIfNoComments();
    _throwIfDeviantArtWrite();
    if (_isPhilomena) {
      return _philomenaCommentWrite(postId: postId, content: content);
    }
    await dio.post(
      '/comments.json',
      data: FormData.fromMap({
        'comment[body]': content,
        'comment[post_id]': postId,
      }),
    );
  }

  Future<void> update({
    required int id,
    required int postId,
    required String content,
  }) async {
    _throwIfNoComments();
    _throwIfDeviantArtWrite();
    if (_isPhilomena) {
      // The website's update action answers a redirect on success,
      // which the website-write helper reads as an expired session,
      // so editing is not supported on Philomena hosts.
      throw UnsupportedError(
        'Editing comments is not supported on Philomena hosts '
        '(Derpibooru, Furbooru, Tantabus).',
      );
    }
    await dio.patch(
      '/comments/$id.json',
      data: FormData.fromMap({'comment[body]': content}),
    );
  }

  /// Posts a Philomena comment through the website's own form
  /// (`POST /images/:id/comments`), run inside a real browser — the
  /// hidden embedded WebView on mobile, a native browser window on
  /// desktop — because the JSON API has no comment endpoints and Dio
  /// cannot pass Anubis. The endpoint parses JSON bodies (see
  /// `Plug.Parsers` in Philomena's endpoint), so the same `write`
  /// helper the fave/vote flow uses carries the form fields. The
  /// site rate-limits comments to one every 15 seconds.
  Future<void> _philomenaCommentWrite({
    required int postId,
    required String content,
  }) async {
    _throwIfPhilomenaNoWebSession('Posting a comment');
    try {
      if (philomenaDesktopWebView) {
        await PhilomenaDesktopWebExecutor.write(
          host: identity.host,
          path: '/images/$postId/comments',
          method: 'POST',
          body: {
            'comment': {'body': content},
          },
          // §1216 sister: comment write seeded like the
          // fave leg, never born guest on Linux.
          seedCookies: hiddenSeedCookies(identity.headers),
          seedWebStorage: customHostWebStorageRawEntries(
            identity.headers,
          ),
        );
      } else {
        // §1266 sister: mobile comment write seeded
        // like the fave leg, never born guest.
        await PhilomenaWebExecutor.write(
          host: identity.host,
          path: '/images/$postId/comments',
          method: 'POST',
          body: {
            'comment': {'body': content},
          },
          seedCookies: hiddenSeedCookies(identity.headers),
          seedWebStorage: customHostWebStorageRawEntries(
            identity.headers,
          ),
        );
      }
    } on Object catch (error) {
      if (error is UnsupportedError) {
        throw UnsupportedError(_philomenaCommentError(error));
      }
      rethrow;
    }
  }

  /// Rewords the website-write errors (written for likes) for
  /// comments, keeping the session-expired guidance as-is.
  String _philomenaCommentError(Object error) {
    String message = error is UnsupportedError
        ? '${error.message ?? error}'
        : '$error';
    message = message.replaceAll('the like', 'the comment');
    if (message.contains('status 429')) {
      return 'The site rate-limited the comment: only one comment '
          'every 15 seconds. Wait a moment and try again.';
    }
    return message;
  }

  Future<VoteResult> vote({
    required int id,
    required bool upvote,
    required bool replace,
  }) {
    _throwIfNoComments();
    _throwIfDeviantArtWrite();
    if (_isPhilomena) {
      // Derpibooru comments have no votes: there is no vote endpoint
      // in the JSON API, and none on the website either.
      throw UnsupportedError(
        'Comment votes are not supported on Philomena hosts '
        '(Derpibooru, Furbooru, Tantabus).',
      );
    }
    return dio
        .post(
          '/comments/$id/votes.json',
          queryParameters: {'score': upvote ? 1 : -1, 'no_unvote': replace},
        )
        .then((response) => VoteResult.fromJson(response.data));
  }
}

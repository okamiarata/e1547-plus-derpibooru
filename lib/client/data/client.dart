import 'dart:async';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/foundation.dart';

export 'package:dio/dio.dart' show CancelToken;

class Client with Disposable {
  Client({
    required this.identity,
    required this.traits,
    required this.storage,
    this.onHeadersChanged,
  }) : dio = createDefaultDio(
         identity,
         queryCache: storage.queryCache,
         onHeadersChanged: onHeadersChanged,
       );

  final Dio dio;
  final AppStorage storage;
  final Identity identity;
  final ValueNotifier<Traits> traits;

  /// Persisted by the caller when a response rotates stored cookies
  /// (Philomena website session); see [createDefaultDio]. The
  /// caller persists silently (no client rebuild): the live Dio
  /// already carries the rotated header in memory.
  final void Function(Map<String, String> headers)? onHeadersChanged;

  /// The Bluesky session shared by the post/user/account clients
  /// of this identity, so a token refresh anywhere is the refresh
  /// everywhere. Refreshed tokens persist silently through
  /// [onHeadersChanged], like Philomena cookie rotation.
  late final BlueskySessionStore blueskySession = BlueskySessionStore(
    headers: identity.headers,
    onHeadersChanged: onHeadersChanged,
  );

  /// The DeviantArt OAuth session shared by the post/pool/upload
  /// clients of this identity, so a token refresh anywhere is
  /// the refresh everywhere. Refreshed tokens persist silently
  /// through [onHeadersChanged], like the Bluesky session.
  late final DeviantArtSessionStore deviantArtSession = DeviantArtSessionStore(
    headers: identity.headers,
    onHeadersChanged: onHeadersChanged,
  );

  /// The SoFurry sign-in (PAT/OAuth) shared by the
  /// post/pool/account clients of this identity.
  late final SoFurrySessionStore soFurrySession = SoFurrySessionStore(
    headers: identity.headers,
    onHeadersChanged: onHeadersChanged,
  );

  /// §1347: the Tumblr OAuth session shared by this
  /// identity's clients; refreshed tokens persist
  /// silently through [onHeadersChanged], like the
  /// DeviantArt session — a rotated refresh token kept
  /// only in memory died in storage (§1304 gap).
  late final TumblrOAuthSessionStore tumblrOAuthSession =
      TumblrOAuthSessionStore(
        headers: identity.headers,
        onHeadersChanged: onHeadersChanged,
      );

  late final AccountClient accounts = AccountClient(
    dio: dio,
    identity: identity,
    traits: traits,
    postsService: posts,
    blueskySession: blueskySession,
    deviantArtSession: deviantArtSession,
    soFurrySession: soFurrySession,
    ownProfileLoader: (username) => users.getByName(name: username),
  );
  late final UserClient users = UserClient(
    dio: dio,
    identity: identity,
    blueskySession: blueskySession,
    deviantArtSession: deviantArtSession,
  );

  late final PostClient posts = PostClient(
    dio: dio,
    pools: pools,
    traits: traits,
    identity: identity,
    blueskySession: blueskySession,
    deviantArtSession: deviantArtSession,
    soFurrySession: soFurrySession,
    tumblrOAuthSession: tumblrOAuthSession,
  );

  late final TagClient tags = TagClient(
    dio: dio,
    // §688: own Rule34 credentials only for that identity.
    rule34UserId: isRule34Host(identity.host) ? identity.username : null,
    rule34ApiKey: isRule34Host(identity.host)
        ? (identity.headers?[rule34ApiKeyHeader])
        : null,
  );
  late final WikiClient wikis = WikiClient(dio: dio);

  late final CommentClient comments = CommentClient(
    dio: dio,
    identity: identity,
    deviantArtSession: deviantArtSession,
  );

  late final PoolClient pools = PoolClient(
    dio: dio,
    identity: identity,
    deviantArtSession: deviantArtSession,
    soFurrySession: soFurrySession,
  );
  // TODO: add Sets

  late final UploadClient uploads = UploadClient(
    dio: dio,
    identity: identity,
    onHeadersChanged: onHeadersChanged,
  );

  late final TopicClient topics = TopicClient(dio: dio, identity: identity);
  late final ReplyClient replies = ReplyClient(dio: dio);

  late final FlagClient flags = FlagClient(dio: dio);
  late final TicketClient tickets = TicketClient(dio: dio);

  late final FollowClient follows = FollowClient(
    database: storage.sqlite,
    identity: identity,
    dio: dio,
  );

  late final FollowServer followServer = FollowServer(
    database: storage.sqlite,
    identity: identity,
    traits: traits,
    postsClient: posts,
    poolsClient: pools,
    tagsClient: tags,
    onSynced: () => dio.queryCache?.invalidateKey(follows.queryKey),
  );

  late final HistoryServer historyServer = HistoryServer(
    database: storage.sqlite,
    identity: identity,
    traits: traits,
  );

  late final HistoryClient histories = HistoryClient(
    server: historyServer,
    dio: dio,
  );

  @override
  void dispose() {
    // Do not close Dio under in-flight requests: Cronet throws
    // "Cannot shutdown with running requests" and FollowSync
    // then fails on the closed Dio (phone log 2026-12-06
    // 23:14). Defer the close past the receive timeout so
    // running requests finish; new work uses the new client.
    Timer(const Duration(seconds: 35), () {
      try {
        dio.close();
      } on Object {
        // Native adapter already gone; nothing to release.
      }
    });
    for (final client in [
      accounts,
      users,
      posts,
      tags,
      wikis,
      comments,
      pools,
      topics,
      replies,
      flags,
      tickets,
      follows,
      followServer,
      historyServer,
      histories,
    ]) {
      Disposable.tryDispose(client);
    }
    super.dispose();
  }
}

extension ClientExtension on Client {
  String get host => identity.host;
  bool get hasLogin => identity.username != null;
  String withHost(String path) => identity.withHost(path);
}

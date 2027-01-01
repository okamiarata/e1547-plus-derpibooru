import 'dart:async';

import 'package:drift/drift.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';

class FollowServer with Disposable {
  FollowServer({
    required GeneratedDatabase database,
    required this.identity,
    required this.traits,
    required this.postsClient,
    this.poolsClient,
    this.tagsClient,
    this.onSynced,
  }) : repository = FollowRepository(database: database);

  final FollowRepository repository;
  final Identity identity;
  final ValueNotifier<Traits> traits;
  final PostClient postsClient;
  final PoolClient? poolsClient;
  final TagClient? tagsClient;
  final VoidCallback? onSynced;

  final StreamController<FollowSync?> _syncStream =
      BehaviorSubject<FollowSync?>();

  Stream<FollowSync?> get syncStream => _syncStream.stream;

  FollowSync? get currentSync => _currentSync;
  FollowSync? _currentSync;

  // §1355 (Okami 2027-01-01 02:41 CST, Android build
  // §1344–§1351): Bad state add-after-close in sync —
  // dispose() closed the subject and nulled _currentSync
  // while a sync was in flight (its post-await add then
  // threw), and a later sync() on the disposed server
  // passed the null guard and added to the closed
  // subject. Disposal is terminal and named.
  bool _disposed = false;

  Future<void> sync({bool? force}) async {
    if (_disposed || _currentSync != null) return;
    final sync = FollowSync(
      repository: repository,
      identity: identity,
      traits: traits,
      postsClient: postsClient,
      poolsClient: poolsClient,
      tagsClient: tagsClient,
      force: force,
    );
    _currentSync = sync;
    _syncStream.add(sync);
    try {
      await sync.run();
    } finally {
      if (identical(_currentSync, sync)) _currentSync = null;
      if (!_disposed) _syncStream.add(null);
    }
    if (!_disposed) onSynced?.call();
  }

  Future<void> syncWith({
    required int id,
    List<Post>? posts,
    Pool? pool,
    bool? seen,
  }) async {
    final latest = posts == null || posts.isEmpty
        ? null
        : posts.reduce((a, b) => a.id > b.id ? a : b);
    await ((repository.update(
      repository.followsTable,
    ))..where((tbl) => tbl.id.equals(id))).write(
      FollowCompanion(
        latest: latest != null ? Value(latest.id) : const Value.absent(),
        thumbnail: latest != null
            ? Value(latest.sample ?? latest.preview)
            : const Value.absent(),
        title: pool != null
            ? Value(tagToName(pool.name))
            : const Value.absent(),
        unseen: seen ?? true ? const Value(0) : const Value.absent(),
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    super.dispose();
    _currentSync?.cancel();
    _currentSync = null;
    _syncStream.add(null);
    _syncStream.close();
  }
}

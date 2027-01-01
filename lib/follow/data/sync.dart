import 'dart:async';
import 'dart:io';

import 'package:async/async.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/pool/data/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';

/// §1377: a 429/501 during FollowSync is the host
/// saying stop (Derpibooru artist search 429 then
/// 501, Sync failed, remaining follows abandoned
/// mid-sync and re-burst next time). The sync ends
/// gracefully instead: follows already refreshed
/// stay saved, the rest stay outdated for the next
/// sync, and nothing else is sent into the limit.
int? followSyncRateLimitStatus(Object error) {
  if (error is! DioException) return null;
  final int? status = error.response?.statusCode;
  return status == 429 || status == 501 ? status : null;
}

class FollowSync {
  FollowSync({
    required this.repository,
    required this.identity,
    required this.traits,
    required this.postsClient,
    this.poolsClient,
    this.tagsClient,
    this.force,
  });

  late final Logger logger = Logger('FollowSync', {
    'identity': identity.id,
    'user': identity.usernameOrAnon,
    'host': identity.host,
  });

  final int refreshAmount = 5;
  final Duration refreshRate = const Duration(hours: 1);

  final FollowRepository repository;
  final Identity identity;
  final ValueNotifier<Traits> traits;
  final PostClient postsClient;
  final PoolClient? poolsClient;
  final TagClient? tagsClient;
  final bool? force;

  CancelableOperation<void>? _operation;

  bool get running => _operation != null;

  bool get completed => _operation?.isCompleted ?? false;

  bool get cancelled => _operation?.isCanceled ?? false;

  void cancel() {
    logger.debug('Sync cancelled for {user} on {host}');
    _operation?.cancel();
  }

  Object? get error => _error;
  Object? _error;

  Stream<double> get progress =>
      _remaining.stream.map((e) => _total == null ? 0 : e / _total!);

  late final StreamController<int> _remaining = BehaviorSubject()
    ..stream.listen(
      (value) => logger.debug('Synced {done} of {total} follows', {
        'done': (_total ?? 0) - value,
        'total': _total,
      }),
      onError: (exception, stacktrace) {
        _error = exception;
        // an Error means we are wrong, an Exception means the world is
        if (exception is Error) {
          logger.error(
            'Sync failed for {user} on {host}',
            null,
            exception,
            stacktrace,
          );
        } else {
          logger.warn(
            'Sync failed for {user} on {host}',
            null,
            exception,
            stacktrace,
          );
        }
      },
      onDone: () => logger.info('Synced {total} follows for {user} on {host}', {
        'total': _total,
      }),
    );

  int? _total;

  List<String> _previousTags = [];

  void _assertNoDuplicates(List<String> tags) {
    bool tagsAreDifferent = !const DeepCollectionEquality().equals(
      _previousTags,
      tags,
    );
    assert(tagsAreDifferent, 'Sync tried refreshing same follows twice!');
    _previousTags = tags;
  }

  Future<void> run() async {
    _operation ??= CancelableOperation.fromFuture(_run());
    await _operation!.valueOrCancellation();
  }

  Future<void> _run() async {
    logger.info('Sync started for {user} on {host}');
    // §1386: followed MangaDex pool refs are persisted;
    // load them before any pool: follow refreshes.
    await hydrateMangaDexRefs();
    try {
      if (force ?? false) {
        logger.debug('Force refreshing all follows');
        await repository.transaction(() async {
          List<Follow> follows = await repository.all(
            types: [FollowType.notify, FollowType.update],
          );
          for (final follow in follows) {
            await repository.replace(follow.copyWith(updated: null));
          }
        });
      }

      // §1367: a singles batch that updates nobody must
      // never re-run in this sync — the same follows
      // stayed outdated, so the loop re-fetched the same
      // searches every second (FurAffinity leftover 72,
      // Dio 503 + hidden ok, until the host limited).
      final Set<int> attemptedSingles = {};
      final Set<int> attemptedMultiples = {};
      while (!cancelled) {
        List<Follow> follows = [];

        follows.addAll(
          await repository.outdated(
            minAge: refreshRate,
            types: [FollowType.notify, FollowType.update],
            identity: identity.id,
          ),
        );

        follows.addAll(
          await repository.fresh(
            types: [FollowType.bookmark],
            identity: identity.id,
          ),
        );

        _total ??= follows.length;
        _remaining.add(_total! - follows.length);

        List<Follow> singles = follows
            .where((e) => e.isSingle && !attemptedSingles.contains(e.id))
            .toList();
        if (singles.isNotEmpty) {
          attemptedSingles.addAll(singles.take(40).map((e) => e.id));
          try {
            List<Follow> updates = await _refreshSingles(singles);
            await repository.transaction(() async {
              for (final update in updates) {
                await repository.replace(update);
              }
            });
          } on Object catch (error) {
            final int? limited = followSyncRateLimitStatus(error);
            if (limited != null) {
              logger.info(
                'Sync rate-limited status={status}, stopping',
                {'status': limited},
              );
              break;
            }
            logger.info('Sync singles skipped: {error}', {
              'error': error.runtimeType.toString(),
            });
          }
          continue;
        }

        // §1377: attempted singles are not multiples.
        // `whereNot(singles.contains)` reclassified a
        // leftover single follow as a multiple and
        // re-searched it one by one in the same sync,
        // feeding the 429/501 burst. Multiples are
        // only colon/spaced follows not yet attempted;
        // one failing multiple never kills the rest.
        List<Follow> multiples = follows
            .where((e) => !e.isSingle && !attemptedMultiples.contains(e.id))
            .toList();
        if (multiples.isNotEmpty) {
          attemptedMultiples.add(multiples.first.id);
          try {
            Follow update = await _refreshMultiples(multiples);
            await repository.replace(update);
          } on Object catch (error) {
            final int? limited = followSyncRateLimitStatus(error);
            if (limited != null) {
              logger.info(
                'Sync rate-limited status={status}, stopping',
                {'status': limited},
              );
              break;
            }
            logger.info('Sync follow skipped tags={tags}: {error}', {
              'tags': multiples.first.tags,
              'error': error.runtimeType.toString(),
            });
          }
          continue;
        }

        break;
      }
    } on Object catch (error, stacktrace) {
      _remaining.addError(error, stacktrace);
    } finally {
      _remaining.close();
    }
  }

  Future<List<Follow>> _refreshSingles(List<Follow> singles) async {
    List<Follow> follows = singles.take(40).toList();
    List<String> tags = follows.map((e) => e.tags).toList();
    _assertNoDuplicates(tags);

    int limit = follows.length * refreshAmount;
    List<Post> allPosts = await rateLimit(
      postsClient.byTags(tags: tags, page: 1, limit: limit),
    );

    Map<Follow, List<Post>> assign(List<Follow> follows, List<Post> posts) {
      Map<Follow, List<Post>> result = {};
      for (final follow in follows) {
        result.putIfAbsent(follow, () => []);
        for (final post in posts) {
          // §1377: match the followed tag itself too,
          // not only a stored alias that may be stale.
          if (post.hasTag(follow.tags) ||
              (follow.alias != null && post.hasTag(follow.alias!))) {
            result.update(follow, (value) => value..add(post));
          }
        }
      }
      return result;
    }

    Map<Follow, List<Post>> updates = assign(follows, allPosts);

    bool hasLeftovers() {
      List<Post> picked = updates.values.flattened.toList();
      List<Post> leftovers = allPosts.whereNot(picked.contains).toList();
      if (leftovers.isNotEmpty) {
        logger.info('Sync found {count} leftover posts', {
          'count': leftovers.length,
          'posts': leftovers.map((e) => e.id).toList(),
        });
      }
      return leftovers.isNotEmpty;
    }

    if (hasLeftovers() && tagsClient != null) {
      for (final update in Map.from(updates).entries) {
        Follow follow = update.key;
        List<Post> posts = update.value;
        if (posts.isNotEmpty) continue;
        // §939: an alias is an optional refinement; a host
        // without tag aliases (or a malformed answer) must
        // never kill the whole sync.
        String? alias;
        try {
          alias = await rateLimit(
            tagsClient!.aliases(
              query: {'search[antecedent_name]': follow.tags},
            ),
          );
        } on Object catch (error) {
          logger.info('Sync alias lookup skipped: {error}', {
            'error': error.runtimeType.toString(),
          });
          alias = follow.alias;
        }
        if (alias != follow.alias) {
          Follow updated = follow.copyWith(alias: alias);
          updates[updated] = updates.remove(follow)!;
          await repository.replace(updated);
          updates = assign(updates.keys.toList(), allPosts);
          if (!hasLeftovers()) break;
        }
      }
    }

    List<Follow> result = [];
    for (final update in updates.entries) {
      Follow follow = update.key;
      List<Post> posts = update.value;
      bool limitReached = posts.length >= 5;
      bool latestReached = posts.any((e) => e.id == follow.latest);
      bool depleted = allPosts.length < limit;
      if ([limitReached, latestReached, depleted].any((e) => e)) {
        posts.removeWhere((e) => e.isDeniedBy(traits.value.denylist));
        result.add(follow.withUnseen(posts, host: identity.host));
      }
    }
    return result;
  }

  Future<Follow> _refreshMultiples(List<Follow> multiples) async {
    Follow follow = multiples.first;
    _assertNoDuplicates([follow.tags]);

    List<Post> posts = await rateLimit(
      postsClient.page(query: {'tags': follow.tags}, limit: refreshAmount),
    );
    posts.removeWhere((e) => e.isDeniedBy(traits.value.denylist));
    follow = follow.withUnseen(posts, host: identity.host);
    if (poolsClient != null) {
      RegExpMatch? match = poolRegex().firstMatch(follow.tags);
      if (follow.title == null && match != null) {
        try {
          follow = follow.withPool(
            await poolsClient!.get(id: int.parse(match.namedGroup('id')!)),
          );
        // ignore: avoid_catching_errors
        } on UnsupportedError {
          // §1371: pool title enrichment is optional
          // decoration. Hosts without pools (Tailspace,
          // FurAffinity, Pixiv…) throw UnsupportedError
          // here; that must never kill the whole sync
          // after the posts already refreshed.
          logger.info('Pool title skipped for {tags}: unsupported host', {
            'tags': follow.tags,
          });
        } on ClientException catch (e) {
          if (e.response?.statusCode == HttpStatus.notFound) {
            follow = follow.copyWith(type: FollowType.bookmark);
            logger.info('No pool for {tags}, set to bookmarked', {
              'tags': follow.tags,
            });
          } else {
            rethrow;
          }
        }
      }
    }
    return follow;
  }
}

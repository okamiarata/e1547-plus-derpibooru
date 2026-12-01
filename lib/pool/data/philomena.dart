import 'package:e1547/pool/data/pool.dart';
import 'package:e1547/tag/tag.dart';

/// Philomena has no pools. A comic on Derpibooru is a set of images
/// sharing a `comic:<name>` tag (a series, `series:<name>`), so the
/// Pools page lists those tags as pools.
abstract final class PhilomenaPool {
  static Pool fromTag(Tag tag) => Pool(
    id: tag.id,
    name: tag.name,
    // Tags carry no dates; the pools page never shows them.
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
    description: '',
    // The first post is resolved lazily by the tile (see
    // PhilomenaPoolCover), not here: one search per tag would make
    // a page of pools cost a search per pool.
    postIds: const [],
    postCount: tag.count,
    active: true,
  );
}

import 'package:e1547/pool/data/pool.dart';
import 'package:e1547/shared/shared.dart';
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

/// A Philomena gallery (a user-curated collection).
///
/// The gallery search (`GET /api/v1/json/search/galleries`) returns
/// no image count and no dates, and there is no fetch-by-id endpoint
/// (a show request is a 404) — a gallery's images are listed with
/// the `gallery_id:<id>` image search field instead, and its cover
/// is the image with id [thumbnailId].
class PhilomenaGallery {
  const PhilomenaGallery({
    required this.id,
    required this.title,
    required this.creator,
    required this.creatorId,
    required this.description,
    required this.thumbnailId,
  });

  factory PhilomenaGallery.fromJson(dynamic json) {
    final Map<String, dynamic> data = json is Map<String, dynamic> ? json : {};
    // Tantabus runs an older Philomena (before the June 2025
    // creator rename) and still answers `user`/`user_id` where
    // Derpibooru answers `creator`/`creator_id`.
    return PhilomenaGallery(
      id: data['id'] as int? ?? 0,
      title: data['title'] as String? ?? '',
      creator: data['creator'] as String? ?? data['user'] as String? ?? '',
      creatorId: data['creator_id'] as int? ?? data['user_id'] as int? ?? 0,
      description: data['description'] as String? ?? '',
      thumbnailId: data['thumbnail_id'] as int?,
    );
  }

  final int id;
  final String title;
  final String creator;
  final int creatorId;
  final String description;
  final int? thumbnailId;
}

/// Skeleton placeholder for a gallery tile while the page loads
/// (see [PoolGhost]).
class PhilomenaGalleryGhost extends PhilomenaGallery with Ghost {
  PhilomenaGalleryGhost([this.index = 0])
    : super(
        id: -1 - index,
        title: '',
        creator: '',
        creatorId: 0,
        description: '',
        thumbnailId: null,
      );

  @override
  final int index;
}

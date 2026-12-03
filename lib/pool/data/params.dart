import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'params.freezed.dart';

enum PoolCategory { series, collection }

enum PoolOrder {
  name('name'),
  createdAt('created_at'),
  updatedAt('updated_at'),
  postCount('post_count');

  const PoolOrder(this.value);

  final String value;
}

@freezed
abstract class PoolParams with _$PoolParams {
  const factory PoolParams({
    String? name,
    String? description,
    String? creator,
    bool? active,
    PoolCategory? category,
    PoolOrder? order,
  }) = _PoolParams;

  const PoolParams._();

  factory PoolParams.fromQuery(QueryMap? query) {
    if (query == null) return const PoolParams();
    final activeStr = query['search[is_active]'];
    bool? active;
    if (activeStr == 'true') {
      active = true;
    } else if (activeStr == 'false') {
      active = false;
    }
    final categoryStr = query['search[category]'];
    final orderStr = query['search[order]'];
    return PoolParams(
      name: query['search[name_matches]'],
      description: query['search[description_matches]'],
      creator: query['search[creator_name]'],
      active: active,
      category: PoolCategory.values.asNameMap()[categoryStr ?? ''],
      order: PoolOrder.values.where((o) => o.value == orderStr).firstOrNull,
    );
  }

  QueryMap toQuery() => <String, Object?>{
    'search[name_matches]': name,
    'search[description_matches]': description,
    'search[creator_name]': creator,
    'search[is_active]': active == null ? null : (active! ? 'true' : 'false'),
    'search[category]': category?.name,
    'search[order]': order?.value,
  }.toQuery();
}

class PoolParamsController extends ValueNotifier<PoolParams> {
  PoolParamsController([PoolParams? initial])
    : super(initial ?? const PoolParams());

  void update(PoolParams Function(PoolParams) updater) =>
      value = updater(value);
}

/// Sort orders for the Philomena gallery search.
///
/// The JSON gallery search hardcodes its server sort to creation
/// date, newest first — the `sf`/`sd` parameters the website form
/// sends are ignored there (verified live: the same ten titles come
/// back for `sf=title`, `sf=created_at` and either direction).
/// So only the default order comes from the server; the rest are
/// applied to the loaded page by the gallery search: oldest first
/// reverses the server order, name sorts by title.
/// Modification date, image count, subscriber count and relevance
/// cannot be offered at all: the search response carries no dates
/// and no counts.
enum GalleryOrder {
  createdAsc('created_asc'),
  nameAsc('name_asc'),
  nameDesc('name_desc');

  const GalleryOrder(this.value);

  final String value;
}

/// Search parameters for the Philomena gallery search, mirroring
/// Derpibooru's "Search Galleries" form: title, description,
/// creator (exact match) and included image id, plus the sort
/// order. A plain class (not freezed): the generated file is
/// hand-maintained, so no new freezed class can be added here.
@immutable
class GalleryParams {
  const GalleryParams({
    this.title,
    this.description,
    this.creator,
    this.imageId,
    this.order,
  });

  factory GalleryParams.fromQuery(QueryMap? query) {
    if (query == null) return const GalleryParams();
    final imageIdStr = query['gallery[image_id]'];
    return GalleryParams(
      title: query['gallery[title]'],
      description: query['gallery[description]'],
      creator: query['gallery[creator]'],
      imageId: imageIdStr == null ? null : int.tryParse(imageIdStr),
      order: GalleryOrder.values
          .where((o) => o.value == query['gallery[order]'])
          .firstOrNull,
    );
  }

  final String? title;
  final String? description;
  final String? creator;
  final int? imageId;
  final GalleryOrder? order;

  GalleryParams copyWith({
    String? title,
    String? description,
    String? creator,
    int? imageId,
    GalleryOrder? order,
  }) => GalleryParams(
    title: title ?? this.title,
    description: description ?? this.description,
    creator: creator ?? this.creator,
    imageId: imageId ?? this.imageId,
    order: order ?? this.order,
  );

  QueryMap toQuery() => <String, Object?>{
    'gallery[title]': title,
    'gallery[description]': description,
    'gallery[creator]': creator,
    'gallery[image_id]': imageId?.toString(),
    'gallery[order]': order?.value,
  }.toQuery();

  @override
  bool operator ==(Object other) =>
      other is GalleryParams &&
      other.title == title &&
      other.description == description &&
      other.creator == creator &&
      other.imageId == imageId &&
      other.order == order;

  @override
  int get hashCode => Object.hash(title, description, creator, imageId, order);
}

class GalleryParamsController extends ValueNotifier<GalleryParams> {
  GalleryParamsController([GalleryParams? initial])
    : super(initial ?? const GalleryParams());

  void update(GalleryParams Function(GalleryParams) updater) =>
      value = updater(value);
}

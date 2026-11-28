import 'package:deep_pick/deep_pick.dart';
import 'package:e1547/tag/tag.dart';

abstract final class E621Tag {
  static Tag fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Tag(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      count: pick('post_count').asIntOrThrow(),
      category: pick('category').asIntOrThrow(),
    ),
  );
}

/// Parses Philomena (Derpibooru, Furbooru, Ponybooru) tag JSON, as returned
/// by `GET /api/v1/json/search/tags` (`{"total": ..., "tags": [...]}`).
///
/// Philomena tags have no `post_count`: the image count is in `images`.
/// Their `category` is a string (`"character"`, `"rating"`, ...) instead
/// of an e621 category id, so it is mapped through [TagCategory.byName]
/// and falls back to `general` for categories e621 does not know
/// (e.g. `rating`).
abstract final class PhilomenaTag {
  static Tag fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Tag(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      count: pick('images').asIntOrNull() ?? 0,
      category:
          TagCategory.byName(pick('category').asStringOrNull() ?? '')?.id ??
          TagCategory.general.id,
    ),
  );
}

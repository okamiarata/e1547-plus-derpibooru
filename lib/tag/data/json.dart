import 'package:deep_pick/deep_pick.dart';
import 'package:e1547/shared/shared.dart';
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

/// Parses Philomena (Derpibooru, Furbooru, Ponybooru, Tantabus) tag JSON, as returned
/// by `GET /api/v1/json/search/tags` (`{"total": ..., "tags": [...]}`).
///
/// Philomena tags have no `post_count`: the image count is in `images`.
/// Their `category` is one of Philomena's own strings (`origin`,
/// `oc`, `character`, `species`, `content-fanmade`,
/// `content-official`, `spoiler`, `body-type`, `rating`, `error`),
/// mapped to e621 category ids by [philomenaCategoryId].
abstract final class PhilomenaTag {
  static Tag fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Tag(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      count: pick('images').asIntOrNull() ?? 0,
      category: philomenaCategoryId(pick('category').asStringOrNull()),
    ),
  );
}

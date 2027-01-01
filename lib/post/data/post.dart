import 'package:e1547/shared/shared.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ghost.dart';
part 'post.freezed.dart';
part 'post.g.dart';

abstract class PostSummary {
  int get id;
  String? get file;
  String? get sample;
  String? get preview;
  int get width;
  int get height;
  String get ext;
  int get size;
  Iterable<String> get allTags;
  int get uploaderId;
  String? get uploaderName;
  DateTime get createdAt;
  int get score;
  int? get vote;
  bool get isDeleted;
  Rating get rating;
  int get favCount;
  bool get isFavorited;
  int get commentCount;
  List<int>? get pools;
}

@freezed
abstract class Post with _$Post implements PostSummary {
  const factory Post({
    required int id,
    required String? file,
    required String? sample,
    required String? preview,
    required int width,
    required int height,
    required String ext,
    required int size,
    required Map<String, String?>? variants,
    required Map<String, List<String>> tags,
    required int uploaderId,
    required String? uploaderName,
    required DateTime createdAt,
    required DateTime? updatedAt,
    required int score,
    required int? vote,
    required bool isDeleted,
    required Rating rating,
    required int favCount,
    required bool isFavorited,
    required int commentCount,
    required String description,
    required List<String> sources,
    required List<int>? pools,
    required Relationships relationships,
  }) = _Post;

  const Post._();

  factory Post.fromJson(dynamic json) {
    // §1379: cached posts from before §1369 can still carry
    // a lone surrogate in description/uploader/tags; clean
    // on read so TextSpan never throws at paint time.
    final Post post = _$PostFromJson(json as Map<String, dynamic>);
    return post.copyWith(
      description: wellFormedUtf16(post.description),
      uploaderName: post.uploaderName == null
          ? null
          : wellFormedUtf16(post.uploaderName!),
      tags: {
        for (final MapEntry<String, List<String>> e in post.tags.entries)
          e.key: e.value.map(wellFormedUtf16).toList(),
      },
    );
  }

  @override
  Iterable<String> get allTags => tags.values.expand((e) => e);
}

@freezed
abstract class PartialPost with _$PartialPost implements PostSummary {
  const factory PartialPost({
    required int id,
    required String? file,
    required String? sample,
    required String? preview,
    required int width,
    required int height,
    required String ext,
    required int size,
    required List<String> tags,
    required int uploaderId,
    required String? uploaderName,
    required DateTime createdAt,
    required int score,
    required int? vote,
    required bool isDeleted,
    required Rating rating,
    required int favCount,
    required bool isFavorited,
    required int commentCount,
    required List<int> pools,
  }) = _PartialPost;

  const PartialPost._();

  factory PartialPost.fromJson(dynamic json) {
    final PartialPost post = _$PartialPostFromJson(
      json as Map<String, dynamic>,
    );
    return post.copyWith(
      uploaderName: post.uploaderName == null
          ? null
          : wellFormedUtf16(post.uploaderName!),
      tags: post.tags.map(wellFormedUtf16).toList(),
    );
  }

  @override
  Iterable<String> get allTags => tags;
}

enum Rating { s, q, e }

@freezed
abstract class Relationships with _$Relationships {
  const factory Relationships({
    required int? parentId,
    required bool hasChildren,
    required bool? hasActiveChildren,
    required List<int> children,
  }) = _Relationships;

  factory Relationships.fromJson(dynamic json) => _$RelationshipsFromJson(json);
}

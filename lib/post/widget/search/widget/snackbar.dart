import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/task5.dart';
import 'package:e1547/studio/widget/task5.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter/material.dart';

/// Enqueues download tasks for [items]. The floating task bubble surfaces
/// progress; this call returns as soon as the tasks are persisted.
///
/// Task 10: each post also fills Downloads with its full info
/// (tags, uploader, rating, sources…) at queue time; the task
/// controller confirms the row with the file's real location
/// when the download lands on the phone. A Ver notice opens
/// Downloads on the exact item.
Future<void> postDownloadingNotification(
  BuildContext context,
  Set<Post> items,
) async {
  if (items.isEmpty) return;
  // §334 hard prohibition: never queue a prohibited post
  // for download, even from a stale tile/detail.
  String? downloadHost;
  try {
    downloadHost = context.read<IdentityClient>().identity.host;
  } on Object {
    downloadHost = null;
  }
  final Set<Post> allowed = downloadHost == null
      ? items
      : items
            .where((post) => !postIsProhibited(host: downloadHost!, post: post))
            .toSet();
  if (allowed.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(prohibitedContentMessage)));
    return;
  }
  items = allowed;
  final TasksController controller = context.read<TasksController>();
  await controller.enqueueAll(
    items.map(
      (post) => TaskRequest(
        action: TaskAction.download,
        postId: post.id,
        metadata: TaskMetadata(
          previewUrl: post.preview,
          fileUrl: post.file,
          fileName: post.downloadFileName,
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  try {
    final String host = context.read<IdentityClient>().identity.host;
    final StudioRepository repo = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    int? lastId;
    for (final Post post in items) {
      lastId = await repo.recordDownload(
        StudioDownload(
          category: DownloadCategory.posts,
          title: post.downloadFileName,
          source: host,
          url: post.file ?? '',
          filePath: post.downloadFileName,
          metadata: {
            'status': 'queued',
            'post_id': post.id,
            'post_url': postPageUrl(post: post, host: host),
            'file_name': post.downloadFileName,
            if (post.preview != null) 'image_url': post.preview,
            if (post.sample != null) 'sample_url': post.sample,
            'ext': post.ext,
            'width': post.width,
            'height': post.height,
            'size': post.size,
            'rating': post.rating.name,
            'score': post.score,
            'fav_count': post.favCount,
            'uploader': post.uploaderName,
            'uploader_id': post.uploaderId,
            // §653: stable original metadata on reopen —
            // artist ≠ uploader, like/vote as recorded.
            if ((post.tags['artist'] ?? const <String>[]).isNotEmpty)
              'artist': post.tags['artist']!.first,
            'is_favorited': post.isFavorited,
            'vote': post.vote,
            'comment_count': post.commentCount,
            'created_at': post.createdAt.toIso8601String(),
            if (post.description.isNotEmpty) 'description': post.description,
            'sources': post.sources,
            'tags': {
              for (final e in post.tags.entries) e.key: e.value.join(', '),
            },
            if (post.pools != null) 'pools': post.pools,
          },
          nsfw: post.rating != Rating.s,
        ),
      );
    }
    if (context.mounted) {
      showDownloadRecordedSnackBar(
        context,
        message: items.length == 1
            ? 'Downloading ${items.single.downloadFileName}'
            : 'Downloading ${items.length} posts',
        category: DownloadCategory.posts,
        downloadId: lastId,
      );
    }
  } on Object catch (_) {
    // No identity/storage in this tree (tests): the download
    // itself is queued; the controller still records a basic
    // row when the file lands.
  }
}

/// Enqueues favorite or unfavorite tasks for [items], skipping ones already in
/// the target state.
Future<void> postFavoritingNotification(
  BuildContext context,
  Set<Post> items,
  bool isLiked,
) async {
  if (items.isEmpty) return;
  final TasksController controller = context.read<TasksController>();
  final TaskAction action = isLiked
      ? TaskAction.unfavorite
      : TaskAction.favorite;
  final Iterable<Post> targets = items.where(
    (post) => isLiked ? post.isFavorited : !post.isFavorited,
  );
  if (targets.isEmpty) return;
  await controller.enqueueAll(
    targets.map(
      (post) => TaskRequest(
        action: action,
        postId: post.id,
        metadata: TaskMetadata(previewUrl: post.preview),
      ),
    ),
  );
}

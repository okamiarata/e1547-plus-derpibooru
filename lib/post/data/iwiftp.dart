import 'package:e1547/post/post.dart';
import 'package:e1547/shared/data/file_listing.dart';

/// §679 IWIFTP Gallery mapping (Okami 2026-12-18): one
/// image/video file of the iwiftp.yerf.org copyparty
/// archive as a Gallery [Post]. The archive is adult, so
/// every post is rating e (hidden while NSFW is off, and
/// the preset itself is NSFW-classified); folder path
/// segments ride as general tags so the detail says where
/// the file lives, and the file URL is its source. There
/// are no likes/votes/favourites on a file archive —
/// read-only guest, local bookmarks/Subscribe instead.
int iwiftpPostId(String url) {
  // Stable FNV-1a over the file URL, kept positive and
  // inside int32 so tile/detail identity survives pages.
  int hash = 0x811c9dc5;
  for (final int unit in url.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

Post iwiftpPostFromEntry(FileListingEntry entry) {
  final List<String> pathTags = [
    for (final String segment in entry.parentPath.split('/'))
      if (segment.trim().isNotEmpty)
        segment.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
  ];
  return Post(
    id: iwiftpPostId(entry.url),
    file: entry.url,
    sample: entry.url,
    preview: entry.kind == FileEntryKind.image ? entry.url : null,
    width: 0,
    height: 0,
    ext: entry.extension,
    size: entry.size,
    variants: null,
    tags: {
      'general': [
        'iwiftp',
        ...pathTags,
        if (entry.extension.isNotEmpty) entry.extension,
      ],
    },
    uploaderId: 0,
    uploaderName: 'IWIFTP',
    createdAt:
        entry.modified ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    updatedAt: entry.modified,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description:
        '${entry.name}\n${entry.parentPath}'
        '${entry.size > 0 ? '\n${entry.size} bytes' : ''}',
    sources: [entry.url],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// Gallery posts from file entries: images/video only,
/// folders are navigation (Pools/search), never tiles.
List<Post> iwiftpPostsFromEntries(List<FileListingEntry> entries) => [
  for (final FileListingEntry entry in entries)
    if (!entry.isFolder && fileEntryFitsGallery(entry))
      iwiftpPostFromEntry(entry),
];

import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/widget/creator_detail.dart';
import 'package:e1547/studio/widget/notes.dart';
import 'package:flutter/material.dart';

/// §491: the complete styled document of one post, shared
/// by detail, fullscreen and Gallery tiles so Share/Export
/// always offer link/text, Markdown, PDF and EPUB with the
/// whole post — image, description, artist, tags, sources
/// and metadata — never a bare .txt with only the link.
class PostDocument {
  const PostDocument({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.tags,
    required this.imageUrls,
  });

  final String title;
  final String? subtitle;
  final String body;
  final List<String> tags;
  final List<String> imageUrls;
}

/// §564: SoFurry Gallery export carried the whole post
/// except its image — the file/sample/preview URLs are
/// extensionless CDN paths, and the extension whitelist
/// dropped every candidate. A candidate from an image tier
/// (file of an image post, sample, preview, variant) is an
/// image unless its extension says otherwise.
bool _isKnownNonImageSource(String source) {
  final String path = (Uri.tryParse(source)?.path ?? source).toLowerCase();
  return const [
    '.mp4',
    '.webm',
    '.mov',
    '.mkv',
    '.avi',
    '.m3u8',
    '.mp3',
    '.ogg',
    '.oga',
    '.opus',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
    '.txt',
    '.html',
    '.htm',
    '.pdf',
    '.swf',
    '.glb',
    '.gltf',
    '.obj',
    '.stl',
    '.fbx',
    '.zip',
    '.epub',
  ].any(path.endsWith);
}

String _humanSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _ratingLabel(Rating rating) => switch (rating) {
  Rating.s => 'Safe',
  Rating.q => 'Questionable',
  Rating.e => 'Explicit',
};

PostDocument _document({
  required PostSummary post,
  String? description,
  Map<String, List<String>>? tagCategories,
  List<String> sources = const [],
  List<String> extraImages = const [],
  int? parentId,
  List<int> children = const [],
  String? artistName,
  String? host,
  String? fallbackTitle,
  String? notesSection,
}) {
  final List<String> lines = (description ?? '').trim().split('\n');
  final String firstLine = lines.isEmpty ? '' : lines.first.trim();
  final bool titleFromDescription =
      firstLine.length >= 3 &&
      firstLine.length <= 120 &&
      !firstLine.startsWith('http') &&
      !firstLine.contains(': http');
  final String title = titleFromDescription
      ? firstLine
      : (fallbackTitle ?? 'Post #${post.id}');
  final String descriptionBody = titleFromDescription
      ? lines.skip(1).join('\n').trim()
      : (description ?? '').trim();
  final String? artist = (artistName?.trim().isNotEmpty ?? false)
      ? artistName!.trim()
      : post.uploaderName;
  final List<String> details = [
    if (artist != null && artist.isNotEmpty) '- Artist: $artist',
    if (post.uploaderName != null &&
        post.uploaderName!.isNotEmpty &&
        post.uploaderName != artist)
      '- Uploaded by: ${post.uploaderName}',
    if (host != null && host.isNotEmpty) '- Source: $host',
    '- Date: ${post.createdAt.toIso8601String().split('T').first}',
    '- Rating: ${_ratingLabel(post.rating)}',
    '- Score: ${post.score} · Favourites: ${post.favCount} · Comments: ${post.commentCount}',
    if (post.width > 0 && post.height > 0)
      '- Size: ${post.width}×${post.height}${post.ext.isEmpty ? '' : ' · ${post.ext.toUpperCase()}'}${_humanSize(post.size).isEmpty ? '' : ' · ${_humanSize(post.size)}'}',
    if (post.pools != null && post.pools!.isNotEmpty)
      '- Pools: ${post.pools!.join(', ')}',
    if (parentId != null) '- Parent post: #$parentId',
    if (children.isNotEmpty) '- Child posts: ${children.join(', ')}',
    if (post.file != null &&
        post.file!.startsWith('http') &&
        _isKnownNonImageSource(post.file!))
      '- File: ${Share.sanitizeUrl(post.file!)}',
  ];
  final List<String> tagLines = [
    if (tagCategories != null)
      for (final MapEntry<String, List<String>> entry in tagCategories.entries)
        if (entry.value.isNotEmpty) '- ${entry.key}: ${entry.value.join(', ')}',
  ];
  final List<String> sourceLines = [
    for (final String source in sources)
      if (source.trim().isNotEmpty)
        '- ${source.startsWith('http') ? Share.sanitizeUrl(source) : source}',
  ];
  final String body = [
    if (descriptionBody.isNotEmpty) descriptionBody,
    '## Details\n${details.join('\n')}',
    if (tagLines.isNotEmpty) '## Tags\n${tagLines.join('\n')}',
    if (sourceLines.isNotEmpty) '## Sources\n${sourceLines.join('\n')}',
    // §531: notes added to this post in Creator, complete.
    if (notesSection != null && notesSection.trim().isNotEmpty)
      notesSection.trim(),
  ].join('\n\n');
  final bool imagePost = post.type == PostType.image && post.ext != 'txt';
  final List<String> candidates = [
    if (imagePost) ...[
      ?post.file,
      if (post.file == null || _isKnownNonImageSource(post.file!))
        ?(post.preview ?? post.sample),
      ...extraImages,
    ],
    // Video/audio/reading: the cover only, never the
    // media file dressed as an image.
    if (!imagePost) ?(post.preview ?? post.sample),
  ];
  final List<String> images = [];
  for (final String candidate in candidates) {
    final String source = candidate.trim();
    if (source.isEmpty || images.contains(source)) continue;
    if (source.startsWith('http') && _isKnownNonImageSource(source)) {
      continue;
    }
    images.add(source);
  }
  final String subtitle = [
    if (artist != null && artist.isNotEmpty) artist,
    if (host != null && host.isNotEmpty) host,
  ].join(' · ');
  return PostDocument(
    title: title,
    subtitle: subtitle.isEmpty ? null : subtitle,
    body: body,
    tags: post.allTags.toList(),
    imageUrls: images,
  );
}

/// §491: complete document from a full post detail.
PostDocument postDocument(
  Post post, {
  String? artistName,
  String? host,
  String? fallbackTitle,
  String? notesSection,
}) => _document(
  post: post,
  description: post.description,
  tagCategories: post.tags,
  sources: post.sources,
  extraImages: [
    for (final String? variant in (post.variants ?? const {}).values) ?variant,
  ],
  parentId: post.relationships.parentId,
  children: post.relationships.children,
  artistName: artistName,
  host: host,
  fallbackTitle: fallbackTitle,
  notesSection: notesSection,
);

/// §491: document from a Gallery tile summary (no
/// description loaded yet): image, artist, tags and
/// metadata still travel in every format.
PostDocument postSummaryDocument(PostSummary post, {String? host}) =>
    _document(post: post, host: host);

/// §531: notes added to this post in Creator, complete —
/// loaded by its exact source identity so exporting the
/// same post from Gallery (detail or tile) carries them
/// too, not only exporting from Creator. Best-effort: a
/// post with no added notes (or no local database in scope)
/// exports exactly as before.
Future<String?> _creatorNotesSection(
  BuildContext context, {
  required String? host,
  required int postId,
}) async {
  if (host == null || host.trim().isEmpty) return null;
  try {
    return await creatorNotesExportSection(
      context,
      repository: StudioRepository(database: context.read<AppStorage>().sqlite),
      itemKey: creatorSourceItemKey(host, postId),
    );
  } on Object {
    return null;
  }
}

/// §491: Share/Export one post through the shared format
/// chooser. A local Creator file also offers itself as-is.
Future<void> shareOrExportPost(
  BuildContext context,
  Post post, {
  required bool export,
  String? shareUrl,
  String? artistName,
  String? host,
  String? fallbackTitle,
  String? notesSection,
}) async {
  final String? section =
      notesSection ??
      await _creatorNotesSection(context, host: host, postId: post.id);
  if (!context.mounted) return;
  final PostDocument document = postDocument(
    post,
    artistName: artistName,
    host: host,
    fallbackTitle: fallbackTitle,
    notesSection: section,
  );
  return Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    body: document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
    url: shareUrl,
    // §495: local or direct remote file, both export as-is.
    filePath: post.file,
  );
}

/// §491: Share/Export a Gallery tile post the same way.
Future<void> shareOrExportPostSummary(
  BuildContext context,
  PostSummary post, {
  required bool export,
  String? shareUrl,
  String? host,
  String? notesSection,
}) async {
  final String? section =
      notesSection ??
      await _creatorNotesSection(context, host: host, postId: post.id);
  if (!context.mounted) return;
  final PostDocument document = _document(
    post: post,
    host: host,
    notesSection: section,
  );
  return Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    body: document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
    url: shareUrl,
    // §495: local or direct remote file, both export as-is.
    filePath: post.file,
  );
}

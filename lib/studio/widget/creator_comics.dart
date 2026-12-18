import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/studio/widget/category_segmented.dart';
import 'package:e1547/studio/widget/cover_image.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/studio/widget/manual_editor.dart';
import 'package:e1547/studio/widget/materials.dart'
    show studioImagePickerExtensions;
import 'package:e1547/studio/widget/section_folders.dart';
import 'package:e1547/traits/traits.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:notified_preferences/notified_preferences.dart';

export 'package:e1547/shared/widget/comic_view_mode.dart';

/// Creator Comics: a comic is a folder of posts/pages of the
/// same comic. Pages come from a local file, a direct image
/// URL, or a source post link; the cover/hover likewise.
/// Chapters are nested subfolders, each with its own cover,
/// title, NSFW/AI marks, pages and subchapters. Stored
/// locally only, deduped by [CreatorComic.sourceKey]. The
/// JSON is a superset of the v1 shape, so existing comics
/// migrate in place without losing pages or relations.
class CreatorComicPage {
  const CreatorComicPage({
    required this.title,
    this.imageUrl,
    this.postUrl,
    this.fileName,
    this.manualWorkId,
    this.previewUrl,
    this.sampleUrl,
    this.fullUrl,
    this.artist,
    this.host,
    this.sourcePostId,
    this.width,
    this.height,
  });
  final String title;
  final String? imageUrl;
  final String? postUrl;

  /// Persisted media tiers from the source post, so the grid
  /// shows the real thumbnail without re-resolving the post
  /// link (pool imports used to store only "Post <id>" titles
  /// and rendered folder tiles — phone evidence 2026-12-09).
  final String? previewUrl;
  final String? sampleUrl;
  final String? fullUrl;
  final String? artist;
  final String? host;
  final int? sourcePostId;

  /// Source dimensions when known (§141): Read down reserves
  /// the page's real aspect while the sample loads, so loaded
  /// pages never collapse/disappear on scroll.
  final int? width;
  final int? height;

  double? get aspectRatio =>
      width != null && height != null && width! > 0 && height! > 0
      ? width! / height!
      : null;

  /// Stored local file name (notes folder), from the picker.
  final String? fileName;

  /// Linked Creator manual work (Commission / Artwork / YCH /
  /// Art Trade / Fan Art metadata), if filled in. The page and
  /// the work are the same image; editing either reflects in
  /// both, and the link never duplicates the page.
  final int? manualWorkId;

  CreatorComicPage copyWith({
    String? title,
    String? imageUrl,
    String? postUrl,
    String? fileName,
    int? manualWorkId,
    bool clearManualWork = false,
    String? previewUrl,
    String? sampleUrl,
    String? fullUrl,
    String? artist,
    String? host,
    int? sourcePostId,
    int? width,
    int? height,
    bool clearHost = false,
    bool clearPostUrl = false,
  }) => CreatorComicPage(
    title: title ?? this.title,
    imageUrl: imageUrl ?? this.imageUrl,
    postUrl: clearPostUrl ? postUrl : (postUrl ?? this.postUrl),
    fileName: fileName ?? this.fileName,
    manualWorkId: clearManualWork ? null : (manualWorkId ?? this.manualWorkId),
    previewUrl: previewUrl ?? this.previewUrl,
    sampleUrl: sampleUrl ?? this.sampleUrl,
    fullUrl: fullUrl ?? this.fullUrl,
    artist: artist ?? this.artist,
    host: clearHost ? host : (host ?? this.host),
    sourcePostId: sourcePostId ?? this.sourcePostId,
    width: width ?? this.width,
    height: height ?? this.height,
  );

  /// Grid thumbnail: persisted preview first, then sample,
  /// full, legacy imageUrl, and only then the post link
  /// resolver.
  NoteImage? get image => fileName != null
      ? NoteImage.file(fileName!)
      : previewUrl != null
      ? NoteImage.url(previewUrl!)
      : sampleUrl != null
      ? NoteImage.url(sampleUrl!)
      : imageUrl != null
      ? NoteImage.url(imageUrl!)
      : fullUrl != null
      ? NoteImage.url(fullUrl!)
      : postUrl != null
      ? NoteImage.post(postUrl!)
      : null;

  Map<String, dynamic> toJson() => {
    'title': title,
    'imageUrl': imageUrl,
    'postUrl': postUrl,
    'fileName': fileName,
    'manualWorkId': manualWorkId,
    'previewUrl': previewUrl,
    'sampleUrl': sampleUrl,
    'fullUrl': fullUrl,
    'artist': artist,
    'host': host,
    'sourcePostId': sourcePostId,
    'width': width,
    'height': height,
  };
  factory CreatorComicPage.fromJson(Map<String, dynamic> j) => CreatorComicPage(
    title: '${j['title'] ?? ''}',
    imageUrl: j['imageUrl'] as String?,
    postUrl: j['postUrl'] as String?,
    fileName: j['fileName'] as String?,
    manualWorkId: (j['manualWorkId'] as num?)?.toInt(),
    previewUrl: j['previewUrl'] as String?,
    sampleUrl: j['sampleUrl'] as String?,
    fullUrl: j['fullUrl'] as String?,
    artist: j['artist'] as String?,
    host: j['host'] as String?,
    sourcePostId: (j['sourcePostId'] as num?)?.toInt(),
    width: (j['width'] as num?)?.toInt(),
    height: (j['height'] as num?)?.toInt(),
  );
}

/// Read-down tier (§141): the sample is enough at phone
/// width and far lighter than the full file; the full file
/// stays for sideways/fullscreen zoom. Legacy imageUrl (the
/// old full URL) only stands in when no sample persisted.
String? creatorComicReadDownUrl(CreatorComicPage page) =>
    page.sampleUrl ?? page.imageUrl ?? page.previewUrl ?? page.fullUrl;

/// Full tier for sideways/fullscreen reading.
String? creatorComicFullUrl(CreatorComicPage page) =>
    page.fullUrl ?? page.sampleUrl ?? page.imageUrl ?? page.previewUrl;

/// §532: every persisted tier of a page in reader order, so a
/// failing sample/full falls back to the next tier instead of
/// "Could not load" while a usable image is stored.
List<String> creatorComicPageTierUrls(
  CreatorComicPage page, {
  bool full = false,
}) {
  final List<String?> tiers = full
      ? [page.fullUrl, page.sampleUrl, page.imageUrl, page.previewUrl]
      : [page.sampleUrl, page.imageUrl, page.previewUrl, page.fullUrl];
  final List<String> urls = [];
  for (final String? tier in tiers) {
    final String url = tier?.trim() ?? '';
    if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
  }
  return urls;
}

/// §532/§566: a source page needs its full post detail
/// when the complete tiers are missing or stale — a lone
/// low-resolution preview thumbnail (page 1 of the imported
/// comic, phone 2026-12-16 again) is not a readable page,
/// pages with no tier at all rendered black/"Could not
/// load", and an import that stored the preview as its
/// sample/full (or the post page itself as a tier) never
/// re-resolved because both fields were non-null. The ref
/// may come from the post URL alone (imports that never
/// persisted host/source id).
bool creatorComicPageNeedsDetail(CreatorComicPage page) {
  if (page.fileName != null) return false;
  if (page.sourcePostId == null && comicPostRefFromPage(page) == null) {
    return false;
  }
  bool stale(String? tier) {
    final String url = tier?.trim() ?? '';
    if (url.isEmpty) return true;
    if (page.previewUrl != null && url == page.previewUrl!.trim()) {
      return true;
    }
    if (page.postUrl != null && url == page.postUrl!.trim()) return true;
    return false;
  }

  return stale(page.sampleUrl) || stale(page.fullUrl);
}

/// §637: per-page download state in the comic reader.
enum ComicPageDownloadStatus { idle, downloading, done, error }

/// §637: a page imported from a file (or already downloaded)
/// carries its stored local file name; the corner download
/// button only appears when that file is not actually saved
/// locally, never on file-imported pages that are present.
bool creatorComicPageHasLocalFile(CreatorComicPage page) =>
    page.fileName != null && page.fileName!.trim().isNotEmpty;

/// §637: full-page tiers to download, best first. The post
/// page itself is never a download target.
List<String> creatorComicPageDownloadUrls(CreatorComicPage page) => [
  for (final String url in creatorComicPageTierUrls(page, full: true))
    if (url != page.postUrl?.trim()) url,
];

/// §637: downloadable when a full tier is stored, or when the
/// page still points at its source post so the full detail
/// can be resolved at download time.
bool creatorComicPageCanDownload(CreatorComicPage page) =>
    creatorComicPageDownloadUrls(page).isNotEmpty ||
    comicPostRefFromPage(page) != null;

/// §637: stable per-page key for download status, unchanged
/// when the downloaded file name lands on the page.
String creatorComicPageDownloadKey(CreatorComicPage page, int index) =>
    '${page.host ?? ''}:${page.sourcePostId ?? ''}:'
    '${page.fullUrl ?? page.imageUrl ?? page.postUrl ?? page.title}:$index';

typedef ComicPageBytesFetcher =
    Future<({List<int> bytes, String? contentType})> Function(
      String url,
      void Function(double? progress)? onProgress,
    );

Future<({List<int> bytes, String? contentType})> _dioComicPageBytes(
  String url,
  void Function(double? progress)? onProgress,
) async {
  final Response<List<int>> response = await Dio().get<List<int>>(
    url,
    options: Options(
      responseType: ResponseType.bytes,
      headers: mediaHttpHeaders(url),
      receiveTimeout: const Duration(seconds: 60),
    ),
    onReceiveProgress: (received, total) =>
        onProgress?.call(total > 0 ? received / total : null),
  );
  return (
    bytes: response.data ?? const <int>[],
    contentType: response.headers.value(Headers.contentTypeHeader),
  );
}

bool _looksLikeHtml(List<int> bytes, String? contentType) {
  if ((contentType ?? '').toLowerCase().contains('text/html')) return true;
  final String head = String.fromCharCodes(
    bytes.take(64),
  ).trimLeft().toLowerCase();
  return head.startsWith('<!doctype') || head.startsWith('<html');
}

String _comicPageDownloadFileName(
  CreatorComicPage page,
  String url,
  String? contentType,
) {
  final String base = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
  if (base.contains('.') && base.length > 4) return base;
  final String type = (contentType ?? '').toLowerCase();
  final String ext = type.contains('png')
      ? 'png'
      : type.contains('webp')
      ? 'webp'
      : type.contains('gif')
      ? 'gif'
      : 'jpg';
  final String title = page.title.trim().isEmpty ? 'comic-page' : page.title;
  return '$title.$ext';
}

/// §637: downloads the COMPLETE page image into local storage
/// and returns the page pointing at that file, so the reader
/// shows it offline from then on. Stored tiers are tried best
/// first; when they are stale/missing (the imported pages that
/// stopped loading), the full post detail is resolved with the
/// page's own source account and its fresh tiers are tried.
/// Throws when no tier yields a real image.
Future<CreatorComicPage> downloadCreatorComicPage(
  BuildContext context,
  CreatorComicPage page, {
  void Function(double? progress)? onProgress,
  ComicPageBytesFetcher? fetchBytes,
}) async {
  final ComicPageBytesFetcher fetch = fetchBytes ?? _dioComicPageBytes;
  CreatorComicPage candidate = page;
  Object? lastError;

  Future<CreatorComicPage?> attempt(CreatorComicPage from) async {
    for (final String url in creatorComicPageDownloadUrls(from)) {
      try {
        final ({List<int> bytes, String? contentType}) result = await fetch(
          url,
          onProgress,
        );
        if (result.bytes.isEmpty ||
            _looksLikeHtml(result.bytes, result.contentType)) {
          lastError = StateError('not an image: $url');
          continue;
        }
        if (!context.mounted) return null;
        final StudioRepository repository = StudioRepository(
          database: context.read<AppStorage>().sqlite,
        );
        final String stored = await repository.storeLocalNotesFileBytes(
          Uint8List.fromList(result.bytes),
          _comicPageDownloadFileName(from, url, result.contentType),
        );
        return from.copyWith(fileName: stored);
      } on Object catch (error) {
        lastError = error;
      }
    }
    return null;
  }

  CreatorComicPage? downloaded = await attempt(candidate);
  if (downloaded != null) return downloaded;

  // Stale/missing tiers: resolve the full detail from the
  // page's own source, then download its fresh full tier.
  final ComicPostRef? ref = comicPostRefFromPage(page);
  final String host = comicBareHost(
    page.host ?? ref?.host ?? Uri.tryParse(page.postUrl ?? '')?.host ?? '',
  );
  final int? postId = page.sourcePostId ?? ref?.postId;
  if (host.isNotEmpty && postId != null && context.mounted) {
    final Client? active = context.read<Client?>();
    final Client? client = await _clientForComicHost(context, host);
    if (client != null) {
      try {
        final Post post = await client.posts.get(id: postId);
        final CreatorComicPage fresh = creatorComicPageFromPost(
          post,
          host: page.host ?? host,
        );
        candidate = page.copyWith(
          imageUrl: fresh.imageUrl ?? page.imageUrl,
          postUrl: fresh.postUrl ?? page.postUrl,
          previewUrl: fresh.previewUrl ?? page.previewUrl,
          sampleUrl: fresh.sampleUrl ?? page.sampleUrl,
          fullUrl: fresh.fullUrl ?? page.fullUrl,
          artist: fresh.artist ?? page.artist,
          host: page.host ?? fresh.host,
          sourcePostId: page.sourcePostId ?? fresh.sourcePostId,
          width: fresh.width ?? page.width,
          height: fresh.height ?? page.height,
        );
        downloaded = await attempt(candidate);
        if (downloaded != null) return downloaded;
      } on Object catch (error) {
        lastError = error;
      } finally {
        if (!identical(client, active)) client.dispose();
      }
    }
  }
  throw lastError ?? StateError('no downloadable image for this page');
}

/// §637: the corner download button of one comic page:
/// download, progress, saved check, or retry after an error.
class ComicPageDownloadButton extends StatelessWidget {
  const ComicPageDownloadButton({
    super.key,
    required this.status,
    this.progress,
    required this.onPressed,
  });
  final ComicPageDownloadStatus status;
  final double? progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final Widget child = switch (status) {
      ComicPageDownloadStatus.downloading => SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          value: progress,
          strokeWidth: 2.5,
          color: Colors.white,
        ),
      ),
      ComicPageDownloadStatus.done => const Icon(
        Icons.check,
        color: Colors.white,
        size: 20,
      ),
      ComicPageDownloadStatus.error => const Icon(
        Icons.refresh,
        color: Colors.white,
        size: 20,
      ),
      ComicPageDownloadStatus.idle => const Icon(
        Icons.download,
        color: Colors.white,
        size: 20,
      ),
    };
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        tooltip: status == ComicPageDownloadStatus.error
            ? context.tr('Retry')
            : context.tr('Download page'),
        onPressed:
            status == ComicPageDownloadStatus.downloading ||
                status == ComicPageDownloadStatus.done
            ? null
            : onPressed,
        icon: child,
      ),
    );
  }
}

/// §637: shows the corner button only while the page is not
/// saved locally. A page imported from a file whose file is
/// present never shows it; a stored file name whose file went
/// missing shows it again so the page can be re-downloaded.
class _ComicPageDownloadCorner extends StatefulWidget {
  const _ComicPageDownloadCorner({
    required this.page,
    required this.status,
    this.progress,
    required this.onPressed,
  });
  final CreatorComicPage page;
  final ComicPageDownloadStatus status;
  final double? progress;
  final VoidCallback onPressed;

  @override
  State<_ComicPageDownloadCorner> createState() =>
      _ComicPageDownloadCornerState();
}

class _ComicPageDownloadCornerState extends State<_ComicPageDownloadCorner> {
  Future<bool>? _localExists;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _localExists ??= _check();
  }

  @override
  void didUpdateWidget(_ComicPageDownloadCorner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.fileName != widget.page.fileName) {
      _localExists = _check();
    }
  }

  Future<bool> _check() async {
    if (!creatorComicPageHasLocalFile(widget.page)) return false;
    try {
      final File? file = await StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).localNotesFile(widget.page.fileName!);
      return file != null;
    } on Object {
      // Cannot verify: a file-imported page keeps no button.
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.status != ComicPageDownloadStatus.idle) {
      return ComicPageDownloadButton(
        status: widget.status,
        progress: widget.progress,
        onPressed: widget.onPressed,
      );
    }
    if (!creatorComicPageCanDownload(widget.page)) {
      return const SizedBox.shrink();
    }
    if (!creatorComicPageHasLocalFile(widget.page)) {
      return ComicPageDownloadButton(
        status: widget.status,
        progress: widget.progress,
        onPressed: widget.onPressed,
      );
    }
    return FutureBuilder<bool>(
      future: _localExists,
      builder: (context, snapshot) => snapshot.data == false
          ? ComicPageDownloadButton(
              status: widget.status,
              progress: widget.progress,
              onPressed: widget.onPressed,
            )
          : const SizedBox.shrink(),
    );
  }
}

/// §532: byIds in bounded chunks — one bulk call silently
/// truncated at the page limit, leaving later comic pages
/// unresolved.
Future<List<Post>> creatorComicPostsByIds(Client client, List<int> ids) async {
  final List<Post> posts = [];
  for (int start = 0; start < ids.length; start += 100) {
    final int end = start + 100 > ids.length ? ids.length : start + 100;
    posts.addAll(await client.posts.byIds(ids: ids.sublist(start, end)));
  }
  return posts;
}

/// §388: every chapter title + page image of a comic, for
/// PDF/Markdown/EPUB export — nothing excluded.
List<String> creatorComicChapterLines(List<CreatorComicChapter> chapters) => [
  for (final CreatorComicChapter chapter in chapters) ...[
    '${chapter.title} (${chapter.pageCount} pages)',
    ...creatorComicChapterLines(chapter.children),
  ],
];

List<String> creatorComicAllPageUrls(CreatorComic comic) {
  List<String> chapterUrls(List<CreatorComicChapter> chapters) => [
    for (final CreatorComicChapter chapter in chapters) ...[
      if (chapter.coverUrl != null) chapter.coverUrl!,
      for (final CreatorComicPage page in chapter.pages)
        if (creatorComicFullUrl(page) case final String url) url,
      ...chapterUrls(chapter.children),
    ],
  ];
  final List<String> all = [
    if (comic.coverUrl != null) comic.coverUrl!,
    for (final CreatorComicPage page in comic.pages)
      if (creatorComicFullUrl(page) case final String url) url,
    ...chapterUrls(comic.chapters),
  ];
  // §495: the cover is usually also the first page (and a
  // chapter cover its first page); exporting must not add
  // that image again as an extra page.
  final List<String> deduped = [];
  for (final String url in all) {
    if (deduped.isEmpty || deduped.last != url) deduped.add(url);
  }
  return deduped;
}

/// §569: the large export cover of a comic — the first
/// page's full/sample tier, never the stored preview
/// thumbnail that opened the document tiny/black.
String? creatorComicExportCover(CreatorComic comic) {
  CreatorComicPage? firstPage(List<CreatorComicChapter> chapters) {
    for (final CreatorComicChapter chapter in chapters) {
      if (chapter.pages.isNotEmpty) return chapter.pages.first;
      final CreatorComicPage? nested = firstPage(chapter.children);
      if (nested != null) return nested;
    }
    return null;
  }

  final CreatorComicPage? first =
      comic.pages.firstOrNull ?? firstPage(comic.chapters);
  return (first == null ? null : creatorComicFullUrl(first)) ??
      comic.coverUrl ??
      comic.chapters.firstOrNull?.coverUrl;
}

/// §569: complete comic export body (Creator and Fiction):
/// details/info, then every chapter and page in reading
/// order with its FULL page image inline and its info
/// (title, artist, source, dimensions, original page link)
/// — never chapter lines plus a thumbnail gallery.
String creatorComicExportBody(CreatorComic comic) {
  final List<String> out = [
    '## Details',
    '- Pages: ${comic.pageCount}',
    '- Chapters: ${comic.chapters.length}',
    '- Status: ${comic.publicationStatus.label}',
    '- Section: ${comic.scope == 'fiction' ? 'Fiction' : 'Creator'} Comics',
    if (comic.nsfw) '- NSFW: yes',
    if (comic.ai) '- AI content: yes',
    if (comic.coverPostUrl != null && comic.coverPostUrl!.trim().isNotEmpty)
      '- Source: ${comic.coverPostUrl!.trim()}',
  ];
  int pageNumber = 0;
  void addPages(List<CreatorComicPage> pages) {
    for (final CreatorComicPage page in pages) {
      pageNumber++;
      final String? image = creatorComicFullUrl(page);
      if (image != null) out.add('![Page $pageNumber]($image)');
      final List<String> info = [
        if (page.title.trim().isNotEmpty) page.title.trim(),
        if (page.artist != null && page.artist!.trim().isNotEmpty)
          'by ${page.artist!.trim()}',
        if (page.host != null && page.host!.trim().isNotEmpty)
          comicBareHost(page.host!),
        if (page.width != null && page.height != null)
          '${page.width}×${page.height}',
        if (page.fileName != null) 'Local file: ${page.fileName}',
      ];
      out.add(
        '$pageNumber. ${info.isEmpty ? 'Page $pageNumber' : info.join(' · ')}'
        '${page.postUrl == null || page.postUrl!.trim().isEmpty ? '' : ' — [Original page](${page.postUrl!.trim()})'}',
      );
    }
  }

  void addChapters(List<CreatorComicChapter> chapters, int depth) {
    for (final CreatorComicChapter chapter in chapters) {
      out.add(
        '${'#' * (depth + 2)} ${chapter.title} (${chapter.pageCount} pages)',
      );
      addPages(chapter.pages);
      addChapters(chapter.children, depth + 1);
    }
  }

  addPages(comic.pages);
  addChapters(comic.chapters, 0);
  return out.join('\n\n');
}

/// One chapter: a nested subfolder of a comic (or of another
/// chapter), with cover/hover, title, NSFW/AI, ordered pages
/// and ordered subchapters.
class CreatorComicChapter {
  const CreatorComicChapter({
    required this.id,
    required this.title,
    this.coverUrl,
    this.coverPostUrl,
    this.coverFileName,
    this.pages = const [],
    this.children = const [],
    this.nsfw = false,
    this.ai = false,
  });
  final String id;
  final String title;
  final String? coverUrl;
  final String? coverPostUrl;
  final String? coverFileName;
  final List<CreatorComicPage> pages;
  final List<CreatorComicChapter> children;
  final bool nsfw;
  final bool ai;

  NoteImage? get cover => coverFileName != null
      ? NoteImage.file(coverFileName!)
      : coverUrl != null
      ? NoteImage.url(coverUrl!)
      : coverPostUrl != null
      ? NoteImage.post(coverPostUrl!)
      : pages.firstOrNull?.image ?? children.firstOrNull?.cover;

  int get pageCount =>
      pages.length + children.fold(0, (sum, child) => sum + child.pageCount);

  CreatorComicChapter copyWith({
    String? title,
    String? coverUrl,
    String? coverPostUrl,
    String? coverFileName,
    bool clearCover = false,
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? children,
    bool? nsfw,
    bool? ai,
  }) => CreatorComicChapter(
    id: id,
    title: title ?? this.title,
    coverUrl: clearCover ? coverUrl : (coverUrl ?? this.coverUrl),
    coverPostUrl: clearCover
        ? coverPostUrl
        : (coverPostUrl ?? this.coverPostUrl),
    coverFileName: clearCover
        ? coverFileName
        : (coverFileName ?? this.coverFileName),
    pages: pages ?? this.pages,
    children: children ?? this.children,
    nsfw: nsfw ?? this.nsfw,
    ai: ai ?? this.ai,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'coverPostUrl': coverPostUrl,
    'coverFileName': coverFileName,
    'pages': pages.map((p) => p.toJson()).toList(),
    'children': children.map((c) => c.toJson()).toList(),
    'nsfw': nsfw,
    'ai': ai,
  };
  factory CreatorComicChapter.fromJson(Map<String, dynamic> j) =>
      CreatorComicChapter(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        coverUrl: j['coverUrl'] as String?,
        coverPostUrl: j['coverPostUrl'] as String?,
        coverFileName: j['coverFileName'] as String?,
        pages: [
          for (final Object? p in (j['pages'] as List? ?? const []))
            if (p is Map) CreatorComicPage.fromJson(p.cast<String, dynamic>()),
        ],
        children: [
          for (final Object? c in (j['children'] as List? ?? const []))
            if (c is Map)
              CreatorComicChapter.fromJson(c.cast<String, dynamic>()),
        ],
        nsfw: j['nsfw'] == true,
        ai: j['ai'] == true,
      );
}

/// Publication status of a comic (§160, Okami 2026-12-12):
/// Ongoing (still publishing, the default — comics land in
/// the updates/Ongoing category), Finished (marked by hand),
/// and Unknown (Fiction only: not finished, but it is not
/// known whether it will keep updating).
enum ComicPublicationStatus {
  ongoing('Ongoing'),
  finished('Finished'),
  unknown('Unknown');

  const ComicPublicationStatus(this.label);
  final String label;

  static ComicPublicationStatus fromName(String? name) =>
      ComicPublicationStatus.values.firstWhere(
        (status) => status.name == name,
        orElse: () => ComicPublicationStatus.ongoing,
      );
}

class CreatorComic {
  const CreatorComic({
    required this.id,
    required this.title,
    this.coverUrl,
    this.coverPostUrl,
    this.coverFileName,
    this.pages = const [],
    this.chapters = const [],
    this.nsfw = false,
    this.ai = false,
    this.sourceKey,
    this.parentId,
    this.childIds = const [],
    this.scope = 'creator',
    this.liked = false,
    this.watchLater = false,
    this.read = false,
    this.publicationStatus = ComicPublicationStatus.ongoing,
  });
  final String id;
  final String title;
  final String? coverUrl;
  final String? coverPostUrl;
  final String? coverFileName;
  final List<CreatorComicPage> pages;
  final List<CreatorComicChapter> chapters;
  final bool nsfw;
  final bool ai;
  final String? sourceKey;
  final String? parentId;
  final List<String> childIds;

  /// 'creator' (original content) or 'fiction' (fan comics).
  /// Lists/data stay separate per scope.
  final String scope;
  final bool liked;
  final bool watchLater;
  final bool read;
  final ComicPublicationStatus publicationStatus;

  NoteImage? get cover => coverFileName != null
      ? NoteImage.file(coverFileName!)
      : coverUrl != null
      ? NoteImage.url(coverUrl!)
      : coverPostUrl != null
      ? NoteImage.post(coverPostUrl!)
      : pages.firstOrNull?.image ?? chapters.firstOrNull?.cover;

  int get pageCount =>
      pages.length +
      chapters.fold(0, (sum, chapter) => sum + chapter.pageCount);

  CreatorComic copyWith({
    String? title,
    String? coverUrl,
    String? coverPostUrl,
    String? coverFileName,
    bool clearCover = false,
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? chapters,
    bool? nsfw,
    bool? ai,
    String? parentId,
    bool clearParent = false,
    List<String>? childIds,
    String? scope,
    bool? liked,
    bool? watchLater,
    bool? read,
    ComicPublicationStatus? publicationStatus,
  }) => CreatorComic(
    id: id,
    title: title ?? this.title,
    coverUrl: clearCover ? coverUrl : (coverUrl ?? this.coverUrl),
    coverPostUrl: clearCover
        ? coverPostUrl
        : (coverPostUrl ?? this.coverPostUrl),
    coverFileName: clearCover
        ? coverFileName
        : (coverFileName ?? this.coverFileName),
    pages: pages ?? this.pages,
    chapters: chapters ?? this.chapters,
    nsfw: nsfw ?? this.nsfw,
    ai: ai ?? this.ai,
    sourceKey: sourceKey,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    childIds: childIds ?? this.childIds,
    scope: scope ?? this.scope,
    liked: liked ?? this.liked,
    watchLater: watchLater ?? this.watchLater,
    read: read ?? this.read,
    publicationStatus: publicationStatus ?? this.publicationStatus,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'coverPostUrl': coverPostUrl,
    'coverFileName': coverFileName,
    'pages': pages.map((p) => p.toJson()).toList(),
    'chapters': chapters.map((c) => c.toJson()).toList(),
    'nsfw': nsfw,
    'ai': ai,
    'sourceKey': sourceKey,
    'parentId': parentId,
    'childIds': childIds,
    'scope': scope,
    'liked': liked,
    'watchLater': watchLater,
    'read': read,
    'publicationStatus': publicationStatus.name,
  };
  factory CreatorComic.fromJson(Map<String, dynamic> j) => CreatorComic(
    id: '${j['id']}',
    title: '${j['title'] ?? ''}',
    coverUrl: j['coverUrl'] as String?,
    coverPostUrl: j['coverPostUrl'] as String?,
    coverFileName: j['coverFileName'] as String?,
    pages: [
      for (final Object? p in (j['pages'] as List? ?? const []))
        if (p is Map) CreatorComicPage.fromJson(p.cast<String, dynamic>()),
    ],
    chapters: [
      for (final Object? c in (j['chapters'] as List? ?? const []))
        if (c is Map) CreatorComicChapter.fromJson(c.cast<String, dynamic>()),
    ],
    nsfw: j['nsfw'] == true,
    ai: j['ai'] == true,
    sourceKey: j['sourceKey'] as String?,
    parentId: j['parentId'] as String?,
    childIds: [
      for (final Object? e in (j['childIds'] as List? ?? const [])) '$e',
    ],
    scope: j['scope'] as String? ?? 'creator',
    liked: j['liked'] == true,
    watchLater: j['watchLater'] == true,
    read: j['read'] == true,
    publicationStatus: ComicPublicationStatus.fromName(
      j['publicationStatus'] as String?,
    ),
  );
}

/// One imported pool page from a loaded source [Post]:
/// preview/sample/full, title, artist, host and source id all
/// persist, so grid, cover and reader never depend on
/// re-resolving the post link.
CreatorComicPage creatorComicPageFromPost(
  Post post, {
  required String host,
  String? title,
}) {
  final String? artist = post.tags['artist']?.firstOrNull ?? post.uploaderName;
  final String descriptionTitle = post.description.split('\n').first.trim();
  return CreatorComicPage(
    title:
        title ??
        (descriptionTitle.isNotEmpty && descriptionTitle.length <= 120
            ? descriptionTitle
            : 'Post ${post.id}'),
    imageUrl: post.file ?? post.sample ?? post.preview,
    postUrl: postPageUrl(post: post, host: host),
    previewUrl: post.preview,
    sampleUrl: post.sample,
    fullUrl: post.file,
    artist: artist,
    host: host,
    sourcePostId: post.id,
    width: post.width > 0 ? post.width : null,
    height: post.height > 0 ? post.height : null,
  );
}

/// Backfills pages of comics imported before media tiers were
/// persisted: a `pool:<host>:<poolKey>` comic whose pages are
/// only "Post <id>" titles gains host, source id and the
/// canonical post URL, so the grid resolver can show the real
/// thumbnail. §410: the host may be a full URL
/// (`pool:https://derpibooru.org:123`, because Identity.host
/// is a full URL) or a legacy bare hostname, and a page an
/// earlier broken backfill stamped with host `https` (and a
/// `https://https/…` post URL) is repaired from the pool
/// origin or its own post link. Order, chapters and relations
/// are untouched.
CreatorComic backfillCreatorComic(CreatorComic comic) {
  final String? rootHost =
      (parseComicPoolSource(comic.sourceKey) ?? parseComicPoolSource(comic.id))
          ?.host;
  CreatorComicPage fix(CreatorComicPage page, String? inheritedHost) {
    final bool bogusHost = page.host != null && !_isUsableComicHost(page.host);
    final bool bogusPostUrl =
        page.postUrl != null &&
        const {
          'http',
          'https',
        }.contains(comicBareHost(Uri.tryParse(page.postUrl!)?.host ?? ''));
    if (page.previewUrl != null &&
        page.postUrl != null &&
        page.sourcePostId != null &&
        page.host != null &&
        !bogusHost &&
        !bogusPostUrl) {
      return page;
    }
    final RegExpMatch? titleMatch = RegExp(
      r'^Post (\d+)$',
    ).firstMatch(page.title.trim());
    final ({String host, int postId})? fromUrl = bogusPostUrl
        ? null
        : comicPostRefFromUrl(page.postUrl);
    final int? postId =
        page.sourcePostId ??
        fromUrl?.postId ??
        (titleMatch == null ? null : int.tryParse(titleMatch.group(1)!));
    final String? host = !bogusHost && page.host != null
        ? page.host
        : inheritedHost ?? fromUrl?.host;
    if (postId == null || host == null) {
      // Nothing trustworthy to derive from: at least drop a
      // bogus `https` host / post URL instead of keeping the
      // broken stamp for the update fallback to trip over.
      if (!bogusHost && !bogusPostUrl) return page;
      return page.copyWith(clearHost: bogusHost, clearPostUrl: bogusPostUrl);
    }
    final String url = manualPublishedUrl(host: host, postId: postId);
    final bool usableUrl = url.isNotEmpty && !url.endsWith('/');
    return page.copyWith(
      host: host,
      sourcePostId: postId,
      postUrl: page.postUrl != null && !bogusPostUrl
          ? page.postUrl
          : usableUrl
          ? url
          : null,
      clearPostUrl: bogusPostUrl && !usableUrl,
    );
  }

  List<CreatorComicChapter> fixChapters(
    List<CreatorComicChapter> chapters,
    String? inheritedHost,
  ) => [
    for (final CreatorComicChapter chapter in chapters)
      chapter.copyWith(
        pages: [
          for (final CreatorComicPage p in chapter.pages)
            fix(p, parseComicPoolSource(chapter.id)?.host ?? inheritedHost),
        ],
        children: fixChapters(
          chapter.children,
          parseComicPoolSource(chapter.id)?.host ?? inheritedHost,
        ),
      ),
  ];
  final List<CreatorComicPage> pages = [
    for (final CreatorComicPage p in comic.pages) fix(p, rootHost),
  ];
  return comic.copyWith(
    pages: pages,
    chapters: fixChapters(comic.chapters, rootHost),
    coverUrl:
        comic.coverUrl ??
        pages.firstOrNull?.previewUrl ??
        pages.firstOrNull?.sampleUrl,
  );
}

/// Merges freshly imported [incoming] pages into [existing]
/// (same sourceKey re-send): enriched media/metadata fills
/// gaps by source id, then by position; existing order,
/// chapters, relations and manual links survive.
CreatorComic mergeCreatorComicImport(
  CreatorComic existing,
  CreatorComic incoming,
) {
  CreatorComicPage enrich(CreatorComicPage page, int index) {
    CreatorComicPage? match;
    for (final CreatorComicPage candidate in incoming.pages) {
      if (page.sourcePostId != null &&
          candidate.sourcePostId == page.sourcePostId) {
        match = candidate;
        break;
      }
    }
    match ??= index < incoming.pages.length ? incoming.pages[index] : null;
    if (match == null) return page;
    return page.copyWith(
      title: page.title.startsWith('Post ') && match.title.isNotEmpty
          ? match.title
          : page.title,
      imageUrl: page.imageUrl ?? match.imageUrl,
      postUrl: page.postUrl ?? match.postUrl,
      previewUrl: page.previewUrl ?? match.previewUrl,
      sampleUrl: page.sampleUrl ?? match.sampleUrl,
      fullUrl: page.fullUrl ?? match.fullUrl,
      artist: page.artist ?? match.artist,
      host: page.host ?? match.host,
      sourcePostId: page.sourcePostId ?? match.sourcePostId,
      width: page.width ?? match.width,
      height: page.height ?? match.height,
    );
  }

  final List<CreatorComicPage> pages = [
    for (int i = 0; i < existing.pages.length; i++)
      enrich(existing.pages[i], i),
    // Pages the pool gained since the first import append in
    // pool order; nothing existing moves.
    for (final CreatorComicPage candidate in incoming.pages)
      if (candidate.sourcePostId != null &&
          !existing.pages.any((p) => p.sourcePostId == candidate.sourcePostId))
        candidate,
  ];
  return existing.copyWith(
    pages: pages,
    coverUrl:
        existing.coverUrl ?? incoming.coverUrl ?? pages.firstOrNull?.previewUrl,
    nsfw: existing.nsfw || incoming.nsfw,
  );
}

/// §410: the bare hostname of a stored host value, which may
/// be a full URL (`https://derpibooru.org`, how Identity.host
/// is stored), a bare hostname, or either with `www.` / a
/// port. Never returns a scheme: `https` alone stays `https`
/// so callers can reject it instead of treating it as a host
/// (the "no saved source for https" bug).
String comicBareHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split(':').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

bool _isUsableComicHost(String? host) {
  if (host == null) return false;
  final String bare = comicBareHost(host);
  return bare.isNotEmpty &&
      bare != 'http' &&
      bare != 'https' &&
      !bare.contains(' ') &&
      (bare.contains('.') || bare == 'localhost');
}

/// Pool keys the update fetch knows how to read back, plus a
/// bare numeric pool id. Used to tell where the host ends and
/// the pool key begins in a persisted source key.
bool _isKnownComicPoolKey(String key) => RegExp(
  r'^(\d+|(comic|series|pool|parent|tailspace|tailspace-collection|'
  r'sf-folder|fa-folder|yerf-artist|flist-character|pixiv-collection|'
  r'booth-item|json-gallery|wilddream-folder|post):.+)$',
  dotAll: true,
).hasMatch(key);

bool _isComicHostCandidate(String host) {
  if (host.isEmpty || host.contains(' ')) return false;
  final String lower = host.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    final String authority = host
        .substring(host.indexOf('://') + 3)
        .split('/')
        .first;
    return RegExp(r'^[A-Za-z0-9.-]+(:\d+)?$').hasMatch(authority) &&
        comicBareHost(host) != 'http' &&
        comicBareHost(host) != 'https';
  }
  if (lower == 'http' || lower == 'https') return false;
  // Legacy bare hostname, optionally with a numeric port; a
  // purely numeric candidate is a pool id, not a host.
  return RegExp(r'^[A-Za-z0-9.-]+(:\d+)?$').hasMatch(host) &&
      !RegExp(r'^\d+$').hasMatch(comicBareHost(host));
}

/// §161 (Okami 2026-12-12): Check for updates on a comic
/// imported from a pool. The origin is the persisted
/// `pool:<host>:<poolKey>` sourceKey (root comic) or a
/// `chapter:pool:<host>:<poolKey>` chapter id (pool sent into
/// an existing comic as a chapter).
///
/// §410: <host> is whatever Identity.host held at import
/// time — a full URL (`pool:https://derpibooru.org:123`,
/// `pool:https://derpibooru.org:comic:foo`) for current
/// imports, a bare hostname (`pool:e621.net:123`) for legacy
/// ones. The old `^pool:([^:]+):(.+)$` captured `https` as
/// the host of every full-URL key, so the update check looked
/// for a saved source named "https". Every `:` in the key is
/// tried as the host/pool-key split: the first split whose
/// pool key has a known shape wins (so a port in the host URL
/// is not mistaken for the pool key), otherwise the last
/// plausible split (so a generic key containing `:` keeps the
/// longest host). A key with no usable host/pool-key split —
/// `pool:https:123`, `pool:https://derpibooru.org` — is
/// malformed and returns null, which sends the caller to the
/// page/post fallback below.
({String host, String poolKey})? parseComicPoolSource(String? key) {
  if (key == null) return null;
  String value = key.trim();
  if (value.startsWith('chapter:')) value = value.substring(8).trim();
  if (!value.startsWith('pool:')) return null;
  final String rest = value.substring(5).trim();
  if (rest.isEmpty) return null;
  ({String host, String poolKey})? generic;
  for (int i = 0; i < rest.length; i++) {
    if (rest[i] != ':') continue;
    final String host = rest.substring(0, i).trim();
    final String poolKey = rest.substring(i + 1).trim();
    if (poolKey.isEmpty || !_isComicHostCandidate(host)) continue;
    if (_isKnownComicPoolKey(poolKey)) {
      return (host: host, poolKey: poolKey);
    }
    if (!poolKey.contains(RegExp(r'[\s/]'))) {
      generic = (host: host, poolKey: poolKey);
    }
  }
  return generic;
}

typedef ComicUpdateSource = ({
  String host,
  String poolKey,
  String? chapterId,
  String title,
});

/// A source post a comic page/cover still points at: the
/// §410 fallback origin when the persisted pool sourceKey is
/// missing or malformed.
typedef ComicPostRef = ({String host, int postId});

/// The post ref of a stored post/cover URL, or null when
/// [url] is not a post on a supported source (a direct image
/// CDN link, a folder tile, …). Parsing registers the ref
/// for sources whose ids need it (Tailspace comic links,
/// SoFurry submissions), exactly like the link resolver.
ComicPostRef? comicPostRefFromUrl(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final ({String host, int? postId, String url})? parsed =
      parsePublishedPostUrl(url.trim());
  if (parsed?.postId == null) return null;
  return (host: parsed!.host, postId: parsed.postId!);
}

/// The post ref of one comic page: its post URL first (the
/// exact canonical link), then its stored host +
/// sourcePostId, then host + a legacy "Post <id>" title. A
/// bogus stored host (`https`, from the §410 backfill bug)
/// never counts.
ComicPostRef? comicPostRefFromPage(CreatorComicPage page) {
  final ComicPostRef? fromUrl = comicPostRefFromUrl(page.postUrl);
  if (fromUrl != null) return fromUrl;
  if (!_isUsableComicHost(page.host)) return null;
  final int? postId =
      page.sourcePostId ??
      int.tryParse(
        RegExp(r'^Post (\d+)$').firstMatch(page.title.trim())?.group(1) ?? '',
      );
  if (postId == null || postId == 0) return null;
  return (host: page.host!.trim(), postId: postId);
}

/// §410 fallback update source for the comic root
/// ([chapterId] null) or one chapter: a `post:<id>` pool key
/// on the host of the first page (or the cover post) that
/// still points at a source post. The fetch resolves that
/// post to its real pool/tag/folder/parent before reading
/// pages. Null when no page/cover carries a source post.
ComicUpdateSource? comicFallbackUpdateSource(
  CreatorComic comic, {
  String? chapterId,
  String? title,
}) {
  final CreatorComicChapter? chapter = chapterId == null
      ? null
      : findCreatorChapter(comic.chapters, chapterId);
  if (chapterId != null && chapter == null) return null;
  final List<CreatorComicPage> pages = chapter?.pages ?? comic.pages;
  final String? coverPostUrl = chapter?.coverPostUrl ?? comic.coverPostUrl;
  ComicPostRef? ref;
  for (final CreatorComicPage page in pages) {
    ref = comicPostRefFromPage(page);
    if (ref != null) break;
  }
  ref ??= comicPostRefFromUrl(coverPostUrl);
  if (ref == null) return null;
  return (
    host: ref.host,
    poolKey: 'post:${ref.postId}',
    chapterId: chapterId,
    title: title ?? chapter?.title ?? comic.title,
  );
}

/// Every checkable pool origin of [comic]: its own sourceKey
/// (or id) plus each chapter imported from a pool. §410:
/// when the root sourceKey/id is missing or malformed, the
/// root falls back to a `post:<id>` source derived from its
/// pages/cover; a malformed `chapter:pool:…` chapter id
/// falls back the same way from that chapter's pages/cover.
/// A manual chapter (no `chapter:` import id) is not an
/// origin of its own — its pages belong to the comic root.
List<ComicUpdateSource> comicUpdateSources(CreatorComic comic) {
  final List<ComicUpdateSource> sources = [];
  final Set<String> seen = {};
  void add(ComicUpdateSource? source) {
    if (source == null) return;
    final String key =
        '${source.chapterId ?? ''}|${comicBareHost(source.host)}|'
        '${source.poolKey}';
    if (seen.add(key)) sources.add(source);
  }

  final ({String host, String poolKey})? root =
      parseComicPoolSource(comic.sourceKey) ?? parseComicPoolSource(comic.id);
  if (root != null) {
    add((
      host: root.host,
      poolKey: root.poolKey,
      chapterId: null,
      title: comic.title,
    ));
  } else {
    add(comicFallbackUpdateSource(comic));
  }
  void walk(List<CreatorComicChapter> chapters) {
    for (final CreatorComicChapter chapter in chapters) {
      final ({String host, String poolKey})? source = parseComicPoolSource(
        chapter.id,
      );
      if (source != null) {
        add((
          host: source.host,
          poolKey: source.poolKey,
          chapterId: chapter.id,
          title: chapter.title,
        ));
      } else if (chapter.id.startsWith('chapter:')) {
        add(
          comicFallbackUpdateSource(
            comic,
            chapterId: chapter.id,
            title: chapter.title,
          ),
        );
      }
      walk(chapter.children);
    }
  }

  walk(comic.chapters);
  return sources;
}

/// §410: the real pool key behind a fetched source [post] on
/// [host], mirroring the comic grouping the timelines use
/// (comicKeyForPost): a FurAffinity / SoFurry folder the
/// detail fetch registered, a Tailspace comic, a numeric
/// pool, a `comic:`/`series:` (or `pool:`) tag, then the
/// parent/children chain. Null when the post is in none of
/// those — the update check then says so honestly instead of
/// inventing a pool.
String? comicPoolKeyForPost(Post post, {required String host}) {
  final List<FurAffinityFolder> faFolders = furAffinityFoldersForPost(post.id);
  if (faFolders.isNotEmpty) return faFolders.first.poolKey;
  final List<SoFurryFolderPool> sfFolders = soFurryFoldersForPost(post.id);
  if (sfFolders.isNotEmpty) return sfFolders.first.poolKey;
  if (isTailspaceHost(host)) {
    // A regular post's synthetic id also decodes as a child
    // id, so it must be ruled out before the child decode:
    // only a parent link makes a regular post a comic page.
    final int? comicId =
        post.relationships.parentId ??
        (isTailspacePostId(post.id)
            ? null
            : tailspaceDecodeChildPostId(post.id)?.comicId ??
                  post.pools?.firstOrNull ??
                  post.id);
    return comicId != null && comicId > 0 ? 'tailspace:$comicId' : null;
  }
  if (post.pools?.isNotEmpty ?? false) return '${post.pools!.first}';
  for (final String tag in post.allTags) {
    if (tag.startsWith('comic:') || tag.startsWith('series:')) return tag;
  }
  for (final String tag in post.allTags) {
    if (tag.startsWith('pool:')) return tag;
  }
  if (post.relationships.parentId != null) {
    return 'parent:${post.relationships.parentId}';
  }
  if (post.relationships.children.isNotEmpty) return 'parent:${post.id}';
  return null;
}

/// §410: a temporary guest identity for [host], only where
/// guest reading is a documented, complete mode of a known
/// source: a preset host (its canonical preset URL), a known
/// Philomena booru, or Tailspace (guest public reads, session
/// optional). Login-only / own-key sources (FurAffinity,
/// Rule34) and unknown custom hosts return null — the update
/// check then reports the correct host as having no saved
/// source instead of guessing an adapter or a session. The
/// identity is never persisted; its negative id only keys
/// the query cache apart from saved identities.
Identity? comicGuestIdentityForHost(String host) {
  final String bare = comicBareHost(host);
  if (!_isUsableComicHost(host) ||
      isFurAffinityHost(host) ||
      isRule34Host(host)) {
    return null;
  }
  final String? guestHost =
      sourcePresetForHost(host)?.host ??
      (isTailspaceHost(host)
          ? 'https://tailspace.com'
          : isPhilomenaHost(host)
          ? 'https://$bare'
          : null);
  if (guestHost == null) return null;
  return Identity(id: -410, host: guestHost, username: null, headers: null);
}

/// Whether a temporary guest client may read [host] (§410).
bool comicGuestClientSafe(String host) =>
    comicGuestIdentityForHost(host) != null;

Set<String> _allComicPageKeys(CreatorComic comic) {
  final Set<String> keys = {for (final p in comic.pages) _comicPageKey(p)};
  void walk(List<CreatorComicChapter> chapters) {
    for (final CreatorComicChapter chapter in chapters) {
      keys.addAll(chapter.pages.map(_comicPageKey));
      walk(chapter.children);
    }
  }

  walk(comic.chapters);
  return keys;
}

/// Pages in [incoming] the comic does not have yet (root or
/// any chapter), deduped within [incoming] too.
List<CreatorComicPage> newComicUpdatePages(
  CreatorComic comic,
  List<CreatorComicPage> incoming,
) {
  final Set<String> seen = _allComicPageKeys(comic);
  return [
    for (final CreatorComicPage page in incoming)
      if (seen.add(_comicPageKey(page))) page,
  ];
}

/// Appends [pages] (already filtered to new ones) to the
/// comic root or to chapter [chapterId]; order and existing
/// pages never move, nothing duplicates.
CreatorComic applyComicUpdate(
  CreatorComic comic, {
  String? chapterId,
  required List<CreatorComicPage> pages,
  bool nsfw = false,
}) {
  final List<CreatorComicPage> fresh = newComicUpdatePages(comic, pages);
  if (fresh.isEmpty) return comic;
  if (chapterId == null) {
    return comic.copyWith(
      pages: [...comic.pages, ...fresh],
      nsfw: comic.nsfw || nsfw,
    );
  }
  return comic.copyWith(
    chapters: updateCreatorChapter(
      comic.chapters,
      chapterId,
      (chapter) => chapter.copyWith(
        pages: [...chapter.pages, ...fresh],
        nsfw: chapter.nsfw || nsfw,
      ),
    ),
    nsfw: comic.nsfw || nsfw,
  );
}

/// Fetches every page of a pool/comic/series tag (reading
/// order). Capped at 1000 posts. Shared by Send to Comics
/// (pool About) and Check for updates (§161).
Future<List<Post>> fetchPoolTagPosts(Client client, String tag) async {
  final List<Post> all = [];
  final String order = tag.startsWith('pool:') ? 'order:pool' : 'order:id';
  for (int page = 1; page <= 10; page++) {
    final List<Post> batch = await client.posts.page(
      page: page,
      limit: 100,
      query: {'tags': '$tag $order'},
    );
    all.addAll(batch);
    if (batch.length < 100) break;
  }
  return all;
}

/// Current pages of a `parent:<rootId>` chain (§410): the
/// root post plus its children in reading order. FurAffinity
/// chains walk the next-page link (`children.first`) like
/// the synthetic pool reader, capped the same way; other
/// sources read the `parent:` search, falling back to the
/// root's listed children when the search answers nothing.
/// Tailspace `parent:` already lists the comic pages, and
/// its root is the comic cover, not a page, so it is not
/// prepended there.
Future<List<Post>> _fetchComicParentPosts(
  Client client, {
  required String host,
  required int rootId,
}) async {
  if (rootId == 0) return const [];
  if (isTailspaceHost(host)) {
    try {
      final List<Post> pages = await fetchPoolTagPosts(
        client,
        'parent:$rootId',
      );
      if (pages.isNotEmpty) return pages;
    } on Object {
      // Fall through to the comic parent post below.
    }
    return client.posts.byIds(ids: [rootId]);
  }
  final Post root = await client.posts.get(id: rootId);
  if (isFurAffinityHost(host)) {
    final List<Post> posts = [root];
    final Set<int> seen = {root.id};
    int? next = root.relationships.children.firstOrNull;
    while (next != null && posts.length < 200 && seen.add(next)) {
      final Post post = await client.posts.get(id: next);
      posts.add(post);
      next = post.relationships.children.firstOrNull;
    }
    return posts;
  }
  List<Post> children = const [];
  try {
    children = await fetchPoolTagPosts(client, 'parent:$rootId');
  } on Object {
    children = const [];
  }
  if (children.isEmpty && root.relationships.children.isNotEmpty) {
    try {
      children = await client.posts.byIds(ids: root.relationships.children);
    } on Object {
      children = const [];
    }
  }
  final Set<int> seen = {root.id};
  return [
    root,
    for (final Post child in children)
      if (seen.add(child.id)) child,
  ];
}

/// Current pages of the origin pool [poolKey] on [client],
/// mirroring the Send to Comics import branches so an update
/// reads the pool exactly the way it was imported.
Future<List<CreatorComicPage>> fetchComicPoolPages(
  Client client, {
  required String host,
  required String poolKey,
  required String title,
}) async {
  // §410 fallback origin: fetch the source post itself and
  // derive its real pool/tag/folder/parent, then read that
  // pool exactly like an explicit sourceKey would.
  if (poolKey.startsWith('post:')) {
    final int? postId = int.tryParse(poolKey.substring(5));
    if (postId == null || postId == 0) {
      throw StateError(
        'cannot check for updates from malformed post reference '
        '"$poolKey" on ${comicBareHost(host)}',
      );
    }
    final Post post = await client.posts.get(id: postId);
    final String? derived = comicPoolKeyForPost(post, host: host);
    if (derived == null) {
      throw StateError(
        'post $postId on ${comicBareHost(host)} is not in a pool, '
        'comic tag, folder or parent chain that can be checked '
        'for updates',
      );
    }
    return fetchComicPoolPages(
      client,
      host: host,
      poolKey: derived,
      title: title,
    );
  }
  List<Post> posts = const [];
  final int? numericId = int.tryParse(poolKey);
  if (numericId != null) {
    final pool = await client.pools.get(id: numericId);
    posts = await creatorComicPostsByIds(client, pool.postIds);
    final Map<int, Post> byId = {for (final Post p in posts) p.id: p};
    return [
      for (final int id in pool.postIds)
        if (byId[id] != null)
          creatorComicPageFromPost(byId[id]!, host: host)
        else
          CreatorComicPage(title: 'Post $id', host: host, sourcePostId: id),
    ];
  }
  if (poolKey.startsWith('comic:') ||
      poolKey.startsWith('series:') ||
      poolKey.startsWith('pool:')) {
    posts = await fetchPoolTagPosts(client, poolKey);
  } else if (poolKey.startsWith('tailspace:')) {
    final int id = int.tryParse(poolKey.split(':').last) ?? 0;
    // The comic's pages, in reading order — byIds([id]) alone
    // only re-reads the comic parent post, so an update check
    // could never see a new page. The parent post stays the
    // fallback when the pages query answers nothing.
    try {
      posts = await fetchPoolTagPosts(client, 'parent:$id');
    } on Object {
      posts = const [];
    }
    if (posts.isEmpty) posts = await client.posts.byIds(ids: [id]);
  } else if (poolKey.startsWith('parent:')) {
    final int id = int.tryParse(poolKey.split(':').last) ?? 0;
    posts = await _fetchComicParentPosts(client, host: host, rootId: id);
  } else if (poolKey.startsWith('sf-folder:')) {
    final List<String> parts = poolKey.split(':');
    if (parts.length >= 3) {
      final SoFurryFolderPool? folder = parseSoFurryFolderUrl(
        'https://sofurry.com/u/${parts[1]}/gallery?folder='
        '${parts.sublist(2).join(':')}',
        title: title,
      );
      if (folder != null) {
        posts = (await client.posts.soFurryFolderPool(folder: folder)).posts;
      }
    }
  } else if (poolKey.startsWith('fa-folder:')) {
    final List<String> parts = poolKey.split(':');
    if (parts.length >= 3) {
      final FurAffinityFolder? folder = parseFurAffinityFolderUrl(
        'https://www.furaffinity.net/gallery/${parts[1]}/folder/'
        '${parts.sublist(2).join(':')}/',
        title: title,
      );
      if (folder != null) {
        posts = (await client.posts.furAffinityFolderPool(
          folder: folder,
        )).posts;
      }
    }
  } else if (poolKey.startsWith('yerf-artist:')) {
    final YerfArtistPool? pool = yerfArtistPoolFromKey(poolKey, title: title);
    if (pool != null) {
      posts = (await client.posts.yerfArtistPool(pool: pool)).posts;
    }
  } else if (poolKey.startsWith('flist-character:')) {
    final FListCharacterPool? pool = fListCharacterPoolFromKey(
      poolKey,
      title: title,
    );
    if (pool != null) {
      posts = (await client.posts.fListCharacterPool(pool: pool)).posts;
    }
  } else {
    throw StateError(
      'checking for updates for "$poolKey" on ${comicBareHost(host)} '
      'is not supported yet',
    );
  }
  if (posts.isEmpty) {
    throw StateError('the original pool returned no pages');
  }
  return [
    for (final Post post in posts) creatorComicPageFromPost(post, host: host),
  ];
}

/// The client for the saved identity on [host] (the active
/// one when it already is that source), so updates read the
/// pool with its own session, never the selected source's.
/// §410: with no saved identity for the host, a temporary
/// guest client is built through the same factory when guest
/// reading is safe for that known source
/// ([comicGuestIdentityForHost]); otherwise null, and the
/// caller reports the correct bare host — never `https`.
Future<Client?> _clientForComicHost(BuildContext context, String host) async {
  final Client? active = context.read<Client?>();
  if (active != null &&
      comicBareHost(active.identity.host) == comicBareHost(host)) {
    return active;
  }
  final List<Identity> all = await context.read<IdentityClient>().all();
  Identity? match;
  for (final Identity e in all) {
    if (comicBareHost(e.host) != comicBareHost(host)) continue;
    if (match == null || (e.username != null && match.username == null)) {
      match = e;
    }
  }
  if (!context.mounted) return null;
  final Identity? identity = match ?? comicGuestIdentityForHost(host);
  if (identity == null) return null;
  return context.read<ClientFactory>().create(
    ClientConfig(
      identity: identity,
      traits: context.read<TraitsClient>().notifier,
      storage: context.read<AppStorage>(),
    ),
  );
}

/// §161: Check for updates — re-reads each origin pool, and
/// when it gained pages, offers Update to append only the
/// new pages/chapter pages, without duplicating existing
/// ones. No new pages and failures are said honestly.
Future<void> checkComicForUpdates(
  BuildContext context,
  CreatorComic comic, {
  void Function(CreatorComic updated)? onUpdated,
}) async {
  final List<ComicUpdateSource> sources = comicUpdateSources(comic);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  if (sources.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            'No pool or source post found to check this comic for updates',
          ),
        ),
      ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text(context.tr('Checking for updates…'))),
        ],
      ),
    ),
  );
  CreatorComic current = comic;
  final List<({ComicUpdateSource source, List<CreatorComicPage> pages})> found =
      [];
  final List<String> errors = [];
  for (final ComicUpdateSource source in sources) {
    try {
      ComicUpdateSource effective = source;
      Client? client = context.mounted
          ? await _clientForComicHost(context, source.host)
          : null;
      if (client == null && context.mounted) {
        // §410: the persisted origin's host has no saved (or
        // safe guest) source — resolve by the pages' own
        // post/host instead when that points somewhere
        // readable, before giving up on this origin.
        final ComicUpdateSource? fallback = comicFallbackUpdateSource(
          comic,
          chapterId: source.chapterId,
          title: source.title,
        );
        if (fallback != null &&
            (comicBareHost(fallback.host) != comicBareHost(source.host) ||
                fallback.poolKey != source.poolKey)) {
          client = await _clientForComicHost(context, fallback.host);
          if (client != null) effective = fallback;
        }
      }
      if (client == null) {
        throw StateError(
          'no saved source for ${comicBareHost(source.host)}; '
          'add or select it first',
        );
      }
      final List<CreatorComicPage> pages = await fetchComicPoolPages(
        client,
        host: effective.host,
        poolKey: effective.poolKey,
        title: effective.title,
      );
      final List<CreatorComicPage> fresh = newComicUpdatePages(current, pages);
      if (fresh.isNotEmpty) {
        found.add((source: source, pages: fresh));
        current = applyComicUpdate(
          current,
          chapterId: source.chapterId,
          pages: fresh,
        );
      }
    } on Object catch (error) {
      errors.add('${source.title}: $error');
    }
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (found.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          errors.isEmpty
              ? 'No new pages — this comic is up to date'
              : 'Could not check for updates: ${errors.join('; ')}',
        ),
      ),
    );
    return;
  }
  final int total = found.fold(0, (sum, e) => sum + e.pages.length);
  final bool? update = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Updates found')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$total new page${total == 1 ? '' : 's'} in the original pool:'),
          const SizedBox(height: 8),
          for (final entry in found)
            Text('• ${entry.source.title}: +${entry.pages.length}'),
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Could not check: ${errors.join('; ')}'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.tr('Later')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.tr('Update')),
        ),
      ],
    ),
  );
  if (update != true) return;
  await CreatorComicsStore.update(current);
  onUpdated?.call(current);
  messenger.showSnackBar(
    SnackBar(content: Text('Added $total new page${total == 1 ? '' : 's'}')),
  );
}

/// Pure chapter-tree helpers (unit-tested): find, update,
/// remove, flatten with depth, and cycle-safe moves. A chapter
/// can never be moved into itself or a descendant.
CreatorComicChapter? findCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
) {
  for (final CreatorComicChapter chapter in chapters) {
    if (chapter.id == id) return chapter;
    final CreatorComicChapter? found = findCreatorChapter(chapter.children, id);
    if (found != null) return found;
  }
  return null;
}

Set<String> creatorChapterSubtreeIds(CreatorComicChapter chapter) => {
  chapter.id,
  for (final CreatorComicChapter child in chapter.children)
    ...creatorChapterSubtreeIds(child),
};

List<CreatorComicChapter> updateCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
  CreatorComicChapter Function(CreatorComicChapter chapter) update,
) => [
  for (final CreatorComicChapter chapter in chapters)
    if (chapter.id == id)
      update(chapter)
    else
      chapter.copyWith(
        children: updateCreatorChapter(chapter.children, id, update),
      ),
];

List<CreatorComicChapter> removeCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
) => [
  for (final CreatorComicChapter chapter in chapters)
    if (chapter.id != id)
      chapter.copyWith(children: removeCreatorChapter(chapter.children, id)),
];

/// Chapters flattened with depth, for move-to pickers.
List<({CreatorComicChapter chapter, int depth})> flattenCreatorChapters(
  List<CreatorComicChapter> chapters, [
  int depth = 0,
]) => [
  for (final CreatorComicChapter chapter in chapters) ...[
    (chapter: chapter, depth: depth),
    ...flattenCreatorChapters(chapter.children, depth + 1),
  ],
];

/// Moves chapter [id] under [newParentId] (null = comic root).
/// Returns null when that would create a cycle.
List<CreatorComicChapter>? moveCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
  String? newParentId,
) {
  final CreatorComicChapter? moving = findCreatorChapter(chapters, id);
  if (moving == null) return null;
  if (newParentId != null &&
      creatorChapterSubtreeIds(moving).contains(newParentId)) {
    return null;
  }
  final List<CreatorComicChapter> without = removeCreatorChapter(chapters, id);
  if (newParentId == null) return [...without, moving];
  return updateCreatorChapter(
    without,
    newParentId,
    (parent) => parent.copyWith(children: [...parent.children, moving]),
  );
}

class CreatorComicsStore {
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static List<CreatorComic>? _cache;
  static Future<List<CreatorComic>> all({String? scope}) async {
    final List<CreatorComic> list = await _allRaw();
    return scope == null ? list : list.where((c) => c.scope == scope).toList();
  }

  static Future<List<CreatorComic>> _allRaw() async {
    if (_cache != null) return _cache!;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('creatorComics.v1');
      _cache = raw == null
          ? []
          : [
              for (final Object? e in jsonDecode(raw) as List)
                if (e is Map) CreatorComic.fromJson(e.cast<String, dynamic>()),
            ];
    } on Object {
      _cache = [];
    }
    return _cache!;
  }

  static Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'creatorComics.v1',
        jsonEncode(_cache!.map((c) => c.toJson()).toList()),
      );
    } on Object {}
    version.value++;
  }

  /// Adds unless [CreatorComic.sourceKey] already exists.
  /// Returns true when added.
  static Future<bool> add(CreatorComic comic) async {
    final List<CreatorComic> list = await _allRaw();
    if (comic.sourceKey != null) {
      final int existing = list.indexWhere(
        (c) => c.sourceKey == comic.sourceKey && c.scope == comic.scope,
      );
      if (existing >= 0) {
        // Re-sending a pool backfills thumbnails/metadata into
        // the existing comic instead of duplicating it.
        list[existing] = mergeCreatorComicImport(list[existing], comic);
        await _save();
        return false;
      }
    }
    list.add(comic);
    await _save();
    return true;
  }

  static Future<void> update(CreatorComic comic) async {
    final List<CreatorComic> list = await _allRaw();
    final int i = list.indexWhere((c) => c.id == comic.id);
    if (i >= 0) list[i] = comic;
    await _save();
  }

  static bool wouldCycle(
    List<CreatorComic> all,
    String comicId,
    String? parentId,
  ) {
    if (parentId == null) return false;
    if (parentId == comicId) return true;
    final Map<String, CreatorComic> byId = {for (final c in all) c.id: c};
    String? cur = parentId;
    final Set<String> seen = {};
    while (cur != null && seen.add(cur)) {
      if (cur == comicId) return true;
      cur = byId[cur]?.parentId;
    }
    return false;
  }

  static Future<bool> setRelations(
    CreatorComic comic, {
    String? parentId,
    required List<String> childIds,
  }) async {
    final List<CreatorComic> list = await _allRaw();
    if (wouldCycle(list, comic.id, parentId)) return false;
    if (childIds.contains(comic.id)) return false;
    for (final String child in childIds) {
      if (wouldCycle(list, child, comic.id)) return false;
    }
    await update(
      comic.copyWith(
        parentId: parentId,
        clearParent: parentId == null,
        childIds: childIds,
      ),
    );
    return true;
  }

  static Future<void> remove(String id) async {
    (await _allRaw()).removeWhere((c) => c.id == id);
    await _save();
  }

  /// Every comic root and chapter as an Add to comic option,
  /// marking where [manualWorkId] already lives.
  static Future<List<ManualComicLinkOption>> linkOptions(
    int? manualWorkId,
  ) async {
    final List<CreatorComic> comics = await _allRaw();
    bool hasPage(List<CreatorComicPage> pages) =>
        manualWorkId != null &&
        pages.any((p) => p.manualWorkId == manualWorkId);
    return [
      for (final CreatorComic comic in comics) ...[
        ManualComicLinkOption(
          comicId: comic.id,
          label: comic.title,
          selected: hasPage(comic.pages),
        ),
        for (final entry in flattenCreatorChapters(comic.chapters))
          ManualComicLinkOption(
            comicId: comic.id,
            chapterId: entry.chapter.id,
            label:
                '${comic.title} / ${'  ' * entry.depth}'
                '${entry.chapter.title}',
            selected: hasPage(entry.chapter.pages),
          ),
      ],
    ];
  }

  /// Links [page] (carrying its manualWorkId) into [pick], or
  /// unlinks it everywhere when [pick] is null. An existing
  /// page for the same work is moved/updated, never duplicated;
  /// staying in the same folder keeps its position.
  static Future<void> applyLink(
    CreatorComicPage page,
    ManualComicLinkOption? pick,
  ) async {
    final List<CreatorComic> comics = await _allRaw();
    CreatorComicPage? existing;
    String? fromComicId;
    String? fromChapterId;
    int fromIndex = -1;
    List<CreatorComicPage> strip(
      List<CreatorComicPage> pages,
      String comicId,
      String? chapterId,
    ) {
      final List<CreatorComicPage> kept = [];
      for (int i = 0; i < pages.length; i++) {
        if (page.manualWorkId != null &&
            pages[i].manualWorkId == page.manualWorkId) {
          existing = pages[i];
          fromComicId = comicId;
          fromChapterId = chapterId;
          fromIndex = kept.length;
        } else {
          kept.add(pages[i]);
        }
      }
      return kept;
    }

    List<CreatorComicChapter> stripChapters(
      List<CreatorComicChapter> chapters,
      String comicId,
    ) => [
      for (final CreatorComicChapter chapter in chapters)
        chapter.copyWith(
          pages: strip(chapter.pages, comicId, chapter.id),
          children: stripChapters(chapter.children, comicId),
        ),
    ];
    for (int i = 0; i < comics.length; i++) {
      comics[i] = comics[i].copyWith(
        pages: strip(comics[i].pages, comics[i].id, null),
        chapters: stripChapters(comics[i].chapters, comics[i].id),
      );
    }
    if (pick != null) {
      final CreatorComicPage linked = page.copyWith(
        fileName: page.fileName ?? existing?.fileName,
        imageUrl: page.imageUrl ?? existing?.imageUrl,
        postUrl: page.postUrl ?? existing?.postUrl,
      );
      final int i = comics.indexWhere((c) => c.id == pick.comicId);
      if (i >= 0) {
        final bool sameFolder =
            fromComicId == pick.comicId && fromChapterId == pick.chapterId;
        List<CreatorComicPage> insert(List<CreatorComicPage> pages) {
          final List<CreatorComicPage> next = [...pages];
          next.insert(
            sameFolder && fromIndex >= 0 && fromIndex <= next.length
                ? fromIndex
                : next.length,
            linked,
          );
          return next;
        }

        comics[i] = pick.chapterId == null
            ? comics[i].copyWith(pages: insert(comics[i].pages))
            : comics[i].copyWith(
                chapters: updateCreatorChapter(
                  comics[i].chapters,
                  pick.chapterId!,
                  (c) => c.copyWith(pages: insert(c.pages)),
                ),
              );
      }
    }
    await _save();
  }
}

/// Add to comic callbacks for the manual metadata editor, so
/// creating/editing a Commission / Artwork / YCH / Art Trade /
/// Fan Art can link it into a comic/chapter (or unlink it),
/// reflecting the work's title and image on the page.
({
  Future<List<ManualComicLinkOption>> Function(int?) options,
  Future<void> Function(int, ManualComicLinkOption?) apply,
})
creatorComicLinkCallbacks(StudioRepository repository) => (
  options: CreatorComicsStore.linkOptions,
  apply: (manualWorkId, pick) async {
    final ManualPublishedWork? work = await repository.getManualPublished(
      manualWorkId,
    );
    if (work == null) return;
    String? fileName;
    if (pick != null && work.localFile != null) {
      final File? file = await repository.localManualFile(work.localFile!);
      if (file != null) {
        fileName = await repository.storeLocalNotesFile(file, work.localFile!);
      }
    }
    final bool isPost = work.postId != null || work.host.isNotEmpty;
    await CreatorComicsStore.applyLink(
      CreatorComicPage(
        title: work.title.isEmpty ? 'Page' : work.title,
        fileName: fileName,
        postUrl: isPost && work.url.isNotEmpty ? work.url : null,
        imageUrl: !isPost && work.url.isNotEmpty ? work.url : work.thumbnailUrl,
        manualWorkId: manualWorkId,
      ),
      pick,
    );
  },
);

String _newId() => '${DateTime.now().microsecondsSinceEpoch}';

Widget _coverTile(NoteImage? cover) => cover == null
    ? const Center(child: Icon(Icons.folder_outlined, size: 48))
    : CoverImage(image: cover, interactive: false);

/// Adjacent Send to Comics destination pair (Okami,
/// 2026-12-09): Creator and Fiction side by side, each with
/// its section as opaque grey secondary text, instead of two
/// identical buttons at opposite ends opening a chooser.
class SendToComicsButtons extends StatelessWidget {
  const SendToComicsButtons({super.key, required this.onSend});

  final Future<void> Function(String scope) onSend;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    Widget label(String section) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.tr('Send to Comics'), maxLines: 1),
        Text(
          section,
          maxLines: 1,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
          ),
        ),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ActionButton(
          icon: const Icon(Icons.auto_stories),
          label: label('Creator'),
          onTap: () => onSend('creator'),
        ),
        ActionButton(
          icon: const Icon(Icons.auto_stories),
          label: label('Fiction'),
          onTap: () => onSend('fiction'),
        ),
      ],
    );
  }
}

String _comicPageKey(CreatorComicPage page) =>
    '${page.host ?? ''}:${page.sourcePostId ?? page.postUrl ?? page.imageUrl ?? page.title}';

List<CreatorComicPage> _appendComicPages(
  List<CreatorComicPage> existing,
  List<CreatorComicPage> incoming,
) {
  final Set<String> seen = existing.map(_comicPageKey).toSet();
  return [
    ...existing,
    for (final CreatorComicPage page in incoming)
      if (seen.add(_comicPageKey(page))) page,
  ];
}

/// Appends [incoming] into an existing comic: a single post
/// becomes a page; a pool becomes a chapter (deduped).
CreatorComic appendIncomingComic(CreatorComic target, CreatorComic incoming) {
  if (incoming.pages.length <= 1) {
    return target.copyWith(
      pages: _appendComicPages(target.pages, incoming.pages),
      nsfw: target.nsfw || incoming.nsfw,
    );
  }
  final String firstKey = _comicPageKey(incoming.pages.first);
  final bool exists = target.chapters.any(
    (chapter) =>
        chapter.title == incoming.title &&
        chapter.pages.isNotEmpty &&
        _comicPageKey(chapter.pages.first) == firstKey,
  );
  if (exists) return target;
  return target.copyWith(
    chapters: [
      ...target.chapters,
      CreatorComicChapter(
        id: 'chapter:${incoming.sourceKey ?? incoming.id}',
        title: incoming.title,
        coverUrl: incoming.coverUrl,
        pages: incoming.pages,
        nsfw: incoming.nsfw,
        ai: incoming.ai,
      ),
    ],
    nsfw: target.nsfw || incoming.nsfw,
  );
}

List<CreatorComicChapter> _appendToChapter(
  List<CreatorComicChapter> chapters,
  String chapterId,
  CreatorComic incoming,
) => [
  for (final CreatorComicChapter chapter in chapters)
    if (chapter.id == chapterId)
      chapter.copyWith(
        pages: _appendComicPages(chapter.pages, incoming.pages),
        nsfw: chapter.nsfw || incoming.nsfw,
      )
    else
      chapter.copyWith(
        children: _appendToChapter(chapter.children, chapterId, incoming),
      ),
];

/// Destination picker after Creator/Fiction is chosen
/// (Okami, 2026-12-09): create a new comic or add into an
/// existing comic/subfolder of that same section only.
/// Returns null when cancelled.
Future<bool?> sendToComicsDestination(
  BuildContext context,
  CreatorComic incoming,
) async {
  final List<CreatorComic> existing = await CreatorComicsStore.all(
    scope: incoming.scope,
  );
  if (!context.mounted) return null;
  if (existing.isEmpty) return CreatorComicsStore.add(incoming);
  final ({String comicId, String? chapterId})?
  choice = await showDialog<({String comicId, String? chapterId})>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(
        'Add to ${incoming.scope == 'fiction' ? 'Fiction' : 'Creator'} Comics',
      ),
      children: [
        SimpleDialogOption(
          onPressed: () =>
              Navigator.pop(context, (comicId: '', chapterId: null)),
          child: ListTile(
            leading: Icon(Icons.add),
            title: Text(context.tr('New comic')),
          ),
        ),
        for (final CreatorComic comic in existing) ...[
          SimpleDialogOption(
            onPressed: () =>
                Navigator.pop(context, (comicId: comic.id, chapterId: null)),
            child: ListTile(
              leading: const Icon(Icons.auto_stories),
              title: Text(comic.title),
              subtitle: Text('${comic.pageCount} pages'),
            ),
          ),
          for (final flat in flattenCreatorChapters(comic.chapters))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, (
                comicId: comic.id,
                chapterId: flat.chapter.id,
              )),
              child: Padding(
                padding: EdgeInsets.only(left: 24.0 * (flat.depth + 1)),
                child: ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(flat.chapter.title),
                  subtitle: Text('${comic.title} · subfolder'),
                ),
              ),
            ),
        ],
      ],
    ),
  );
  if (choice == null) return null;
  if (choice.comicId.isEmpty) return CreatorComicsStore.add(incoming);
  final CreatorComic target = existing.firstWhere(
    (comic) => comic.id == choice.comicId,
  );
  final CreatorComic updated = choice.chapterId == null
      ? appendIncomingComic(target, incoming)
      : target.copyWith(
          chapters: _appendToChapter(
            target.chapters,
            choice.chapterId!,
            incoming,
          ),
          nsfw: target.nsfw || incoming.nsfw,
        );
  await CreatorComicsStore.update(updated);
  return true;
}

/// §538: comic ⋮ options (updates / Share / Export /
/// wallpaper / publication status, Fiction watch-later and
/// read), shared by the Comics section tile and the Home
/// comic tiles (Creator and Fiction Home had no ⋮).
/// §594/§598: the one comic tile (ElementTile post design:
/// cover fills, title/counts on the translucent strip,
/// comic bubble top-right, white ⋮ options in the strip) —
/// shared by Comics section, Creator All, Fiction Home and
/// Fiction Favourites/Read/Watch Later so no surface keeps
/// the old Card + text-below design without options.
class CreatorComicTile extends StatelessWidget {
  const CreatorComicTile({super.key, required this.comic, this.scope});

  final CreatorComic comic;

  /// 'creator' or 'fiction'; defaults to the comic's scope.
  /// Fiction tiles carry the like heart + watch/read marks.
  final String? scope;

  @override
  Widget build(BuildContext context) {
    final String effectiveScope = scope ?? comic.scope;
    return ElementTile(
      cover: comic.cover == null
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Center(child: Icon(Icons.auto_stories, size: 40)),
            )
          : SizedBox.expand(
              child: CoverImage(image: comic.cover!, interactive: false),
            ),
      title: comic.title,
      subtitle:
          '${comic.pageCount} files · ${comic.chapters.length} subfolders'
          '${comic.nsfw ? ' · NSFW' : ''}${comic.ai ? ' · AI' : ''}',
      sectionIcon: Icons.auto_stories,
      liked: comic.liked,
      onLike: effectiveScope == 'fiction'
          ? () => CreatorComicsStore.update(comic.copyWith(liked: !comic.liked))
          : null,
      menuWidget: CreatorComicOptionsButton(
        comic: comic,
        scope: effectiveScope,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => CreatorComicReaderPage(comic: comic),
        ),
      ),
    );
  }
}

class CreatorComicOptionsButton extends StatelessWidget {
  const CreatorComicOptionsButton({
    super.key,
    required this.comic,
    this.scope = 'creator',
  });

  final CreatorComic comic;
  final String scope;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        padding: const EdgeInsets.all(6),
        tooltip: context.tr('Comic options'),
        onSelected: (value) {
          if (value == 'share' || value == 'export') {
            Share.chooseDocument(
              context,
              export: value == 'export',
              title: comic.title,
              subtitle:
                  '${comic.pageCount} pages · '
                  '${comic.publicationStatus.label}',
              // §569: full page images inline + info,
              // large cover on top (Creator and Fiction).
              body: creatorComicExportBody(comic),
              imageUrls: [?creatorComicExportCover(comic)],
              url: comic.coverPostUrl,
            );
            return;
          }
          if (value == 'wallpaper') {
            // §399: comic cover
            // as background.
            final List<String> pages = creatorComicAllPageUrls(comic);
            if (pages.isNotEmpty) {
              showWallpaperResult(
                context,
                setBackgroundFromUrl(pages.first, title: comic.title),
              );
            }
            return;
          }
          if (value == 'check-updates') {
            checkComicForUpdates(context, comic);
            return;
          }
          CreatorComicsStore.update(
            comic.copyWith(
              publicationStatus: ComicPublicationStatus.fromName(value),
            ),
          );
        },
        itemBuilder: (context) => [
          if (comicUpdateSources(comic).isNotEmpty)
            PopupMenuItem<String>(
              value: 'check-updates',
              child: ListTile(
                leading: Icon(Icons.update),
                title: Text(context.tr('Check for updates')),
              ),
            ),
          Share.popupMenuItem(context: context),
          Share.exportPopupMenuItem(context: context),
          if (creatorComicAllPageUrls(comic).any(wallpaperImageUrl))
            wallpaperPopupMenuItem(),
          for (final ComicPublicationStatus status in [
            ComicPublicationStatus.ongoing,
            ComicPublicationStatus.finished,
            if (scope == 'fiction') ComicPublicationStatus.unknown,
          ])
            CheckedPopupMenuItem<String>(
              value: status.name,
              checked: status == comic.publicationStatus,
              child: Text('Mark as ${status.label}'),
            ),
        ],
      ),
      if (scope == 'fiction') ...[
        IconButton(
          icon: Icon(
            comic.watchLater ? Icons.watch_later : Icons.watch_later_outlined,
            color: Colors.white,
            size: 20,
          ),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          tooltip: context.tr('Watch Later'),
          onPressed: () => CreatorComicsStore.update(
            comic.copyWith(watchLater: !comic.watchLater),
          ),
        ),
        IconButton(
          icon: Icon(
            comic.read ? Icons.check_circle : Icons.check_circle_outline,
            color: Colors.white,
            size: 20,
          ),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          tooltip: context.tr('Mark as Read'),
          onPressed: () =>
              CreatorComicsStore.update(comic.copyWith(read: !comic.read)),
        ),
      ],
    ],
  );
}

/// §567: what an import URL names — a whole pool/folder
/// ([poolKey]) or one page of a comic ([postId], whose pool
/// is derived from the fetched post). Pure, for tests.
({String host, String? poolKey, int? postId})? parseComicImportUrl(
  String input,
) {
  final String link = input.trim();
  final Uri? uri = Uri.tryParse(link);
  if (uri == null || uri.host.isEmpty) return null;
  final String host = comicBareHost(uri.host);
  // Only Kurosearch, never rule34.xxx — not even as import.
  if (host == 'rule34.xxx' || host.endsWith('.rule34.xxx')) return null;
  final FurAffinityFolder? faFolder = parseFurAffinityFolderUrl(link);
  if (faFolder != null) {
    return (host: host, poolKey: faFolder.poolKey, postId: null);
  }
  final SoFurryFolderPool? sfFolder = parseSoFurryFolderUrl(link);
  if (sfFolder != null) {
    return (host: host, poolKey: sfFolder.poolKey, postId: null);
  }
  final TailspaceLink? tailspace = parseTailspaceLink(link);
  if (tailspace != null && tailspace.kind == 'comic') {
    return (
      host: host,
      poolKey: 'tailspace:${registerTailspaceComicLink(link)}',
      postId: null,
    );
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 &&
      const {'pools', 'galleries'}.contains(segments[0]) &&
      int.tryParse(segments[1]) != null) {
    return (host: host, poolKey: segments[1], postId: null);
  }
  final CharacterPublicationLink? parsed = parseCharacterPublicationLink(link);
  if (parsed != null && parsed.kind != 'rule34') {
    return (host: parsed.host, poolKey: null, postId: parsed.id);
  }
  final ComicPostRef? ref = comicPostRefFromUrl(link);
  if (ref != null) {
    return (host: comicBareHost(ref.host), poolKey: null, postId: ref.postId);
  }
  return null;
}

class CreatorComicsPage extends StatefulWidget {
  const CreatorComicsPage({
    super.key,
    this.scope = 'creator',
    this.autoAdd = false,
  });

  /// Open the new-comic flow on arrival (Fiction Home selector).
  final bool autoAdd;

  /// 'creator' = original content; 'fiction' = fan comics.
  final String scope;
  @override
  State<CreatorComicsPage> createState() => _CreatorComicsPageState();
}

class _CreatorComicsPageState extends State<CreatorComicsPage> {
  String _markFilter = 'all';

  /// §160: comics open on Ongoing (the updates category).
  ComicPublicationStatus? _statusFilter = ComicPublicationStatus.ongoing;

  @override
  void initState() {
    super.initState();
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _create(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(widget.scope == 'fiction' ? 'Fiction Comics' : 'Comics'),
        actions: [
          SectionFoldersButton(
            section: 'comics-${widget.scope}',
            label: widget.scope == 'fiction' ? 'Fiction Comics' : 'Comics',
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: context.tr('New comic'),
            onPressed: () => _create(context),
          ),
          IconButton(
            icon: const Icon(Icons.download_outlined),
            tooltip: context.tr('Import comic'),
            onPressed: () => _import(context),
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      // §303: Comics (Creator and Fiction) also gets the
      // FAB + the other Creator sections have.
      floatingActionButton: PlaybackFabPadding(
        child: FloatingActionButton(
          onPressed: () => _create(context),
          tooltip: context.tr('New comic'),
          child: const Icon(Icons.add),
        ),
      ),
      // §496: last comic clear above the playback bar,
      // only while the player is open.
      body: PlaybackBodyPadding(
        child: ValueListenableBuilder<int>(
          valueListenable: CreatorComicsStore.version,
          builder: (context, _, _) => FutureBuilder<List<CreatorComic>>(
            future: CreatorComicsStore.all(scope: widget.scope),
            builder: (context, snapshot) {
              final List<CreatorComic> comics = (snapshot.data ?? const [])
                  .where(
                    (c) =>
                        !(nsfwHiddenSwitch.value && c.nsfw) &&
                        !(aiHiddenSwitch.value && c.ai) &&
                        switch (_markFilter) {
                          'favorites' => c.liked,
                          'watchLater' => c.watchLater,
                          'read' => c.read,
                          _ => true,
                        } &&
                        (_statusFilter == null ||
                            c.publicationStatus == _statusFilter),
                  )
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: CategorySegmentedButton<ComicPublicationStatus?>(
                      segments: [
                        (
                          value: null,
                          label: context.tr('All'),
                          icon: Icons.select_all,
                        ),
                        (
                          value: ComicPublicationStatus.ongoing,
                          label: context.tr('Ongoing'),
                          icon: Icons.autorenew,
                        ),
                        (
                          value: ComicPublicationStatus.finished,
                          label: context.tr('Finished'),
                          icon: Icons.check_circle_outline,
                        ),
                        if (widget.scope == 'fiction')
                          (
                            value: ComicPublicationStatus.unknown,
                            label: context.tr('Unknown'),
                            icon: Icons.help_outline,
                          ),
                      ],
                      selected: _statusFilter,
                      onChanged: (value) =>
                          setState(() => _statusFilter = value),
                    ),
                  ),
                  SectionFoldersStrip(
                    section: 'comics-${widget.scope}',
                    label: widget.scope == 'fiction'
                        ? 'Fiction Comics'
                        : 'Comics',
                  ),
                  if (widget.scope == 'fiction')
                    HorizontalWheelScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Row(
                        children: [
                          for (final (String value, String label) in const [
                            ('all', 'All'),
                            ('favorites', 'Favorites'),
                            ('watchLater', 'Watch Later'),
                            ('read', 'Read'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(label),
                                selected: _markFilter == value,
                                onSelected: (_) =>
                                    setState(() => _markFilter = value),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: comics.isEmpty
                        ? Center(
                            child: Text(switch (_statusFilter) {
                              ComicPublicationStatus.ongoing =>
                                'No ongoing comics',
                              ComicPublicationStatus.finished =>
                                'No finished comics',
                              ComicPublicationStatus.unknown =>
                                'No comics with unknown status',
                              null => 'No comics yet',
                            }),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.all(12),
                            gridDelegate: customGridDelegate(
                              context,
                              aspectRatio: 1 / 1.2,
                              spacing: 12,
                            ),
                            itemCount: comics.length,
                            itemBuilder: (context, i) {
                              final CreatorComic comic = comics[i];
                              // §536/§594: shared comic tile.
                              return CreatorComicTile(
                                comic: comic,
                                scope: widget.scope,
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _create(BuildContext context) async {
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: context.tr('New comic'),
      initialTitle: '',
      nsfw: false,
      ai: false,
    );
    if (edit == null || edit.title.isEmpty) return;
    await CreatorComicsStore.add(
      CreatorComic(
        id: _newId(),
        title: edit.title,
        coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
        coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
        coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
        nsfw: edit.nsfw,
        ai: edit.ai,
        scope: widget.scope,
      ),
    );
  }

  /// §567: import a comic into this section (Creator or
  /// Fiction) by source + page/pool URL. The old dialog
  /// stored a one-page stub ("Pool", postUrl only) that
  /// rendered page 1 as a thumbnail and the rest black.
  /// Now the chosen saved source (or the URL host's exact
  /// account/guest) fetches the page, derives its pool /
  /// comic tag / folder / parent chain and imports every
  /// page with complete tiers, exactly like Send to Comics.
  Future<void> _import(BuildContext context) async {
    List<Identity> identities = const [];
    try {
      identities = await context.read<IdentityClient>().all();
    } on Object {
      identities = const [];
    }
    if (!context.mounted) return;
    final Client? active = context.read<Client?>();
    Identity? source;
    for (final Identity identity in identities) {
      if (active != null && identity.id == active.identity.id) {
        source = identity;
        break;
      }
    }
    final TextEditingController url = TextEditingController();
    final TextEditingController title = TextEditingController();
    bool nsfw = false;
    bool ai = false;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('Import comic')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (identities.isNotEmpty)
                  DropdownButtonFormField<Identity?>(
                    initialValue: source,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.tr('Source'),
                    ),
                    items: [
                      DropdownMenuItem<Identity?>(
                        value: null,
                        child: Text(context.tr('From the URL')),
                      ),
                      for (final Identity identity in identities)
                        DropdownMenuItem<Identity?>(
                          value: identity,
                          child: Text(
                            identity.username == null
                                ? comicBareHost(identity.host)
                                : '${comicBareHost(identity.host)} · '
                                      '${identity.username}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => source = value),
                  ),
                TextField(
                  controller: url,
                  decoration: InputDecoration(
                    labelText: context.tr('Page / pool URL'),
                    hintText: 'https://…',
                  ),
                ),
                TextField(
                  controller: title,
                  decoration: InputDecoration(
                    labelText: context.tr('Title (optional)'),
                  ),
                ),
                CheckboxListTile(
                  title: const Text('NSFW'),
                  value: nsfw,
                  onChanged: (v) => setState(() => nsfw = v ?? false),
                ),
                CheckboxListTile(
                  title: Text(context.tr('AI Content')),
                  value: ai,
                  onChanged: (v) => setState(() => ai = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.tr('Import')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || url.text.trim().isEmpty || !context.mounted) return;
    final String link = url.text.trim();
    final parsed = parseComicImportUrl(link);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'That URL is not a comic page or pool on a known source.',
            ),
          ),
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Importing comic…')),
          ],
        ),
      ),
    );
    Client? client;
    bool owned = false;
    try {
      final String host = source == null
          ? parsed.host
          : comicBareHost(source!.host);
      if (source != null &&
          (active == null || active.identity.id != source!.id)) {
        client = context.read<ClientFactory>().create(
          ClientConfig(
            identity: source!,
            traits: context.read<TraitsClient>().notifier,
            storage: context.read<AppStorage>(),
          ),
        );
        owned = true;
      } else if (source != null) {
        client = active;
      } else {
        client = await _clientForComicHost(context, parsed.host);
        owned = client != null && !identical(client, active);
      }
      if (client == null) {
        throw StateError(
          'no saved source for ${parsed.host}; add or select it first',
        );
      }
      String comicTitle = title.text.trim();
      String? poolKey = parsed.poolKey;
      List<CreatorComicPage> pages;
      bool anyNsfw = nsfw;
      if (poolKey != null) {
        pages = await fetchComicPoolPages(
          client,
          host: host,
          poolKey: poolKey,
          title: comicTitle.isEmpty ? link : comicTitle,
        );
      } else {
        final Post post = await client.posts.get(id: parsed.postId!);
        anyNsfw = anyNsfw || post.rating != Rating.s;
        if (comicTitle.isEmpty) {
          final String first = post.description.split('\n').first.trim();
          comicTitle = first.isNotEmpty && first.length <= 120
              ? first
              : 'Comic ${post.id}';
        }
        poolKey = comicPoolKeyForPost(post, host: host);
        pages = poolKey == null
            ? [creatorComicPageFromPost(post, host: host)]
            : await fetchComicPoolPages(
                client,
                host: host,
                poolKey: poolKey,
                title: comicTitle,
              );
      }
      if (pages.isEmpty) {
        throw StateError('that pool/page served no comic pages');
      }
      if (comicTitle.isEmpty) {
        comicTitle = pages.first.title.startsWith('Post ')
            ? link
            : pages.first.title;
      }
      final String sourceKey = poolKey == null
          ? 'url:$link'
          : 'pool:$host:$poolKey';
      final bool added = await CreatorComicsStore.add(
        CreatorComic(
          id: sourceKey,
          title: comicTitle,
          coverUrl: pages.first.previewUrl ?? pages.first.sampleUrl,
          coverPostUrl: link,
          pages: pages,
          nsfw: anyNsfw,
          ai: ai,
          sourceKey: sourceKey,
          scope: widget.scope,
        ),
      );
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added
                ? 'Imported to Comics (${pages.length} pages)'
                : 'Already in Comics',
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not import that comic: $error')),
      );
    } finally {
      if (owned) client?.dispose();
    }
  }
}

typedef _FolderEdit = ({String title, NoteImage? cover, bool nsfw, bool ai});

/// Title + cover (file / URL / post) + NSFW/AI for a comic or
/// chapter folder. Cover picking reuses the shared cover
/// dialog (FileType.custom, never FileType.image).
Future<_FolderEdit?> _editFolderDialog(
  BuildContext context, {
  required String title,
  required String initialTitle,
  NoteImage? initialCover,
  required bool nsfw,
  required bool ai,
}) {
  final TextEditingController titleController = TextEditingController(
    text: initialTitle,
  );
  NoteImage? cover = initialCover;
  bool nsfwValue = nsfw;
  bool aiValue = ai;
  return showDialog<_FolderEdit>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(labelText: 'Title *'),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 120,
                child: cover == null
                    ? const Center(child: Icon(Icons.folder_outlined))
                    : CoverImage(image: cover!, interactive: false),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.image_outlined),
                    label: Text(context.tr('Cover: file / URL / post')),
                    onPressed: () async {
                      final NoteImage? picked = await showCoverImageDialog(
                        context,
                      );
                      if (picked != null) setState(() => cover = picked);
                    },
                  ),
                  if (cover != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: context.tr('Clear cover'),
                      onPressed: () => setState(() => cover = null),
                    ),
                ],
              ),
              CheckboxListTile(
                title: const Text('NSFW'),
                value: nsfwValue,
                onChanged: (v) => setState(() => nsfwValue = v ?? false),
              ),
              CheckboxListTile(
                title: Text(context.tr('AI Content')),
                value: aiValue,
                onChanged: (v) => setState(() => aiValue = v ?? false),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              title: titleController.text.trim(),
              cover: cover,
              nsfw: nsfwValue,
              ai: aiValue,
            )),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    ),
  );
}

/// One comic folder: chapters as pool-like grid cards plus the
/// folder's own pages in grid; tapping a page opens the
/// fullscreen pool reader at natural aspect.
class CreatorComicReaderPage extends StatefulWidget {
  const CreatorComicReaderPage({super.key, required this.comic});
  final CreatorComic comic;
  @override
  State<CreatorComicReaderPage> createState() => _CreatorComicReaderPageState();
}

class _CreatorComicReaderPageState extends State<CreatorComicReaderPage> {
  late CreatorComic _comic = backfillCreatorComic(widget.comic);
  String? _chapterId;
  ComicViewMode _viewMode = ComicViewMode.grid;
  int _lateralIndex = 0;
  PageController? _lateralController;
  bool _resolving = false;
  String? _resolveError;
  // §637: per-page download status/progress by page key.
  final Map<String, ComicPageDownloadStatus> _downloadStatus = {};
  final Map<String, double?> _downloadProgress = {};

  @override
  void initState() {
    super.initState();
    _loadViewMode();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolveMissing());
  }

  /// §532: every source page missing its complete tiers
  /// brings its full post detail — grouped by the page's own
  /// source (exact saved identity/guest, never only the
  /// active source or an exact host-string match), byIds in
  /// chunks, then a per-page detail fetch for any post the
  /// bulk read left without sample/full. Fresh tiers replace
  /// stale stored ones and persist, so grid, Read down,
  /// Sideways and fullscreen all show the complete page.
  Future<void> _resolveMissing() async {
    if (_resolving || !mounted) return;
    final Map<String, List<int>> idsByHost = {};
    void collect(List<CreatorComicPage> pages) {
      for (final CreatorComicPage page in pages) {
        if (!creatorComicPageNeedsDetail(page)) continue;
        // §566: ref from the post URL when the import never
        // persisted host/source id — those pages stayed
        // black because collect skipped them entirely.
        final ComicPostRef? ref = comicPostRefFromPage(page);
        final String host = comicBareHost(
          page.host ??
              ref?.host ??
              Uri.tryParse(page.postUrl ?? '')?.host ??
              '',
        );
        final int? postId = page.sourcePostId ?? ref?.postId;
        if (host.isEmpty || postId == null) continue;
        final List<int> ids = idsByHost.putIfAbsent(host, () => []);
        if (!ids.contains(postId)) ids.add(postId);
      }
    }

    collect(_comic.pages);
    void collectChapters(List<CreatorComicChapter> chapters) {
      for (final CreatorComicChapter chapter in chapters) {
        collect(chapter.pages);
        collectChapters(chapter.children);
      }
    }

    collectChapters(_comic.chapters);
    if (idsByHost.isEmpty) return;
    setState(() {
      _resolving = true;
      _resolveError = null;
    });
    final Client? active = context.read<Client?>();
    final List<Client> owned = [];
    try {
      final Map<String, Post> byHostId = {};
      int unresolved = 0;
      for (final MapEntry<String, List<int>> entry in idsByHost.entries) {
        if (!mounted) return;
        final Client? client = await _clientForComicHost(context, entry.key);
        if (client == null) {
          unresolved += entry.value.length;
          continue;
        }
        if (!identical(client, active)) owned.add(client);
        List<Post> posts = const [];
        try {
          posts = await creatorComicPostsByIds(client, entry.value);
        } on Object {
          posts = const [];
        }
        final Map<int, Post> byId = {
          for (final Post post in posts) post.id: post,
        };
        // Full detail per page the bulk read could not
        // complete (missing post, or no sample/full tier).
        for (final int id in entry.value) {
          final Post? bulk = byId[id];
          if (bulk != null && bulk.file != null && bulk.sample != null) {
            continue;
          }
          try {
            byId[id] = await client.posts.get(id: id);
          } on Object {
            // Keep the bulk copy; counted unresolved below
            // only when it still has no complete tier.
          }
        }
        for (final int id in entry.value) {
          final Post? post = byId[id];
          if (post == null || (post.file == null && post.sample == null)) {
            unresolved++;
          } else {
            byHostId['${entry.key}:$id'] = post;
          }
        }
      }
      CreatorComicPage enrich(CreatorComicPage page) {
        if (!creatorComicPageNeedsDetail(page)) return page;
        final ComicPostRef? ref = comicPostRefFromPage(page);
        final String host = comicBareHost(
          page.host ??
              ref?.host ??
              Uri.tryParse(page.postUrl ?? '')?.host ??
              '',
        );
        final Post? post =
            byHostId['$host:${page.sourcePostId ?? ref?.postId}'];
        if (post == null) return page;
        final CreatorComicPage fresh = creatorComicPageFromPost(
          post,
          host: page.host ?? host,
        );
        return page.copyWith(
          title: page.title.startsWith('Post ') ? fresh.title : page.title,
          imageUrl: fresh.imageUrl ?? page.imageUrl,
          postUrl: fresh.postUrl ?? page.postUrl,
          previewUrl: fresh.previewUrl ?? page.previewUrl,
          sampleUrl: fresh.sampleUrl ?? page.sampleUrl,
          fullUrl: fresh.fullUrl ?? page.fullUrl,
          artist: fresh.artist ?? page.artist,
          host: page.host ?? fresh.host,
          sourcePostId: page.sourcePostId ?? fresh.sourcePostId,
          width: fresh.width ?? page.width,
          height: fresh.height ?? page.height,
        );
      }

      List<CreatorComicChapter> enrichChapters(
        List<CreatorComicChapter> chapters,
      ) => [
        for (final CreatorComicChapter chapter in chapters)
          chapter.copyWith(
            pages: [for (final CreatorComicPage p in chapter.pages) enrich(p)],
            children: enrichChapters(chapter.children),
          ),
      ];
      final List<CreatorComicPage> pages = [
        for (final CreatorComicPage p in _comic.pages) enrich(p),
      ];
      final CreatorComic updated = _comic.copyWith(
        pages: pages,
        chapters: enrichChapters(_comic.chapters),
        coverUrl:
            pages.firstOrNull?.previewUrl ??
            pages.firstOrNull?.sampleUrl ??
            _comic.coverUrl,
      );
      if (!mounted) return;
      setState(() => _comic = updated);
      await CreatorComicsStore.update(updated);
      if (unresolved > 0 && mounted) {
        setState(
          () => _resolveError =
              'Could not load the full detail of $unresolved '
              'page${unresolved == 1 ? '' : 's'}. Check the '
              'connection/source account and retry.',
        );
      }
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _resolveError = 'Could not resolve page images: $error. Retry.',
        );
      }
    } finally {
      for (final Client client in owned) {
        client.dispose();
      }
      if (mounted) setState(() => _resolving = false);
    }
  }

  /// §637: corner button for one page of the current folder
  /// (root or chapter), in grid, Read down and Sideways.
  Widget _downloadCorner(CreatorComicPage page, int index) {
    final String key = creatorComicPageDownloadKey(page, index);
    return _ComicPageDownloadCorner(
      page: page,
      status: _downloadStatus[key] ?? ComicPageDownloadStatus.idle,
      progress: _downloadProgress[key],
      onPressed: () => _downloadPageAt(index),
    );
  }

  /// §637: replaces [original] wherever it lives in the comic
  /// tree (root pages or any nested chapter) with [updated]
  /// and persists, so a downloaded page stays local offline.
  Future<void> _persistDownloadedPage(
    CreatorComicPage original,
    CreatorComicPage updated,
  ) async {
    bool matches(CreatorComicPage page) =>
        page.host == original.host &&
        page.sourcePostId == original.sourcePostId &&
        page.fullUrl == original.fullUrl &&
        page.imageUrl == original.imageUrl &&
        page.postUrl == original.postUrl &&
        page.title == original.title;
    bool replaced = false;
    List<CreatorComicPage> swap(List<CreatorComicPage> pages) => [
      for (final CreatorComicPage page in pages)
        if (!replaced && matches(page)) ...[
          () {
            replaced = true;
            return updated;
          }(),
        ] else
          page,
    ];
    List<CreatorComicChapter> swapChapters(
      List<CreatorComicChapter> chapters,
    ) => [
      for (final CreatorComicChapter chapter in chapters)
        chapter.copyWith(
          pages: swap(chapter.pages),
          children: swapChapters(chapter.children),
        ),
    ];
    final CreatorComic comic = _comic.copyWith(
      pages: swap(_comic.pages),
      chapters: swapChapters(_comic.chapters),
    );
    if (replaced) await _save(comic);
  }

  Future<void> _downloadPageAt(int index) async {
    final List<CreatorComicPage> pages = _pages;
    if (index < 0 || index >= pages.length) return;
    final CreatorComicPage page = pages[index];
    final String key = creatorComicPageDownloadKey(page, index);
    if (_downloadStatus[key] == ComicPageDownloadStatus.downloading) return;
    setState(() {
      _downloadStatus[key] = ComicPageDownloadStatus.downloading;
      _downloadProgress[key] = null;
    });
    try {
      final CreatorComicPage updated = await downloadCreatorComicPage(
        context,
        page,
        onProgress: (progress) {
          if (mounted) {
            setState(() => _downloadProgress[key] = progress);
          }
        },
      );
      await _persistDownloadedPage(page, updated);
      if (!mounted) return;
      setState(() {
        _downloadStatus[key] = ComicPageDownloadStatus.done;
        _downloadProgress[key] = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Page saved locally — available offline')),
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _downloadStatus[key] = ComicPageDownloadStatus.error;
        _downloadProgress[key] = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Could not download this page.')),
          action: SnackBarAction(
            label: context.tr('Retry'),
            onPressed: () => _downloadPageAt(index),
          ),
        ),
      );
    }
  }

  CreatorComicChapter? get _chapter => _chapterId == null
      ? null
      : findCreatorChapter(_comic.chapters, _chapterId!);
  List<CreatorComicPage> get _pages => _chapter?.pages ?? _comic.pages;
  List<CreatorComicChapter> get _chapters =>
      (_chapter?.children ?? _comic.chapters)
          .where(
            (c) =>
                !(nsfwHiddenSwitch.value && c.nsfw) &&
                !(aiHiddenSwitch.value && c.ai),
          )
          .toList();
  String get _title => _chapter?.title ?? _comic.title;

  Future<void> _save(CreatorComic comic) async {
    setState(() => _comic = comic);
    await CreatorComicsStore.update(comic);
  }

  CreatorComic _withFolder({
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? chapters,
  }) {
    if (_chapterId == null) {
      return _comic.copyWith(pages: pages, chapters: chapters);
    }
    return _comic.copyWith(
      chapters: updateCreatorChapter(
        _comic.chapters,
        _chapterId!,
        (chapter) => chapter.copyWith(pages: pages, children: chapters),
      ),
    );
  }

  Future<void> _loadViewMode() async {
    final ComicViewMode mode = await loadComicViewMode();
    if (mounted && mode != _viewMode) setState(() => _viewMode = mode);
  }

  Future<void> _setViewMode(ComicViewMode mode) async {
    setState(() => _viewMode = mode);
    await saveComicViewMode(mode);
  }

  @override
  void dispose() {
    _lateralController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<CreatorComicChapter> chapters = _chapters;
    final List<CreatorComicPage> pages = _pages;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_title),
        leading: _chapterId == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _chapterId = _parentOf()),
              ),
        actions: [
          if (comicUpdateSources(_comic).isNotEmpty)
            IconButton(
              icon: const Icon(Icons.update),
              tooltip: context.tr('Check for updates'),
              onPressed: () => checkComicForUpdates(
                context,
                _comic,
                onUpdated: (updated) => setState(() => _comic = updated),
              ),
            ),
          ComicViewModeMenuButton(
            mode: _viewMode,
            enabled: pages.isNotEmpty,
            onChanged: _setViewMode,
          ),
          PopupMenuButton<String>(
            tooltip: context.tr('Add'),
            icon: Icon(Icons.add),
            onSelected: (value) {
              if (value == 'files') _addPageFiles(context);
              if (value == 'link') _addPageLink(context);
              if (value == 'chapter') _addChapter(context);
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'files',
                child: Text(context.tr('Add pages from files')),
              ),
              PopupMenuItem(
                value: 'link',
                child: Text(context.tr('Add page by URL / post link')),
              ),
              PopupMenuItem(
                value: 'chapter',
                child: Text(context.tr('Add chapter')),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: context.tr('Edit folder'),
            onPressed: () => _editFolder(context),
          ),
          if (_chapterId == null)
            IconButton(
              icon: const Icon(Icons.account_tree_outlined),
              tooltip: context.tr('Parent / Children'),
              onPressed: () => _editRelations(context),
            ),
          if (_chapterId == null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete comic'),
              onPressed: () async {
                await CreatorComicsStore.remove(_comic.id);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
        ],
      ),
      // §496: last page clear above the playback bar,
      // only while the player is open.
      body: PlaybackBodyPadding(
        child: Column(
          children: [
            if (_resolving) const LinearProgressIndicator(minHeight: 2),
            if (_resolveError != null)
              MaterialBanner(
                content: Text(_resolveError!),
                actions: [
                  TextButton(
                    onPressed: _resolveMissing,
                    child: Text(context.tr('Retry')),
                  ),
                ],
              ),
            if (_chapterId == null) _relationsBar(context),
            Expanded(
              child: chapters.isEmpty && pages.isEmpty
                  ? Center(
                      child: Text(
                        context.tr(
                          'No pages yet. Add pages from files, a URL or a post link, or add a chapter.',
                        ),
                      ),
                    )
                  : (switch (_viewMode) {
                      ComicViewMode.vertical when pages.isNotEmpty =>
                        _verticalReader(context, pages, chapters),
                      ComicViewMode.lateral when pages.isNotEmpty =>
                        _lateralReader(context, pages),
                      _ => GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: customGridDelegate(
                          context,
                          aspectRatio: 0.72,
                          spacing: 12,
                        ),
                        itemCount: chapters.length + pages.length,
                        // Pages first; subfolders/chapters at the bottom.
                        itemBuilder: (context, i) => i < pages.length
                            ? _pageCard(context, pages[i], i)
                            : _chapterCard(
                                context,
                                chapters[i - pages.length],
                                i - pages.length,
                              ),
                      ),
                    }),
            ),
          ],
        ),
      ),
    );
  }

  /// Continuous downward reading: every page in order at
  /// natural aspect (fit width, never square-cropped), loaded
  /// progressively by the list; chapters follow the pages,
  /// like the grid. Tapping a page opens it sideways.
  Widget _verticalReader(
    BuildContext context,
    List<CreatorComicPage> pages,
    List<CreatorComicChapter> chapters,
  ) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 12),
      // §141: pages already loaded stay alive (and decoded at
      // sample size) instead of disappearing/reloading when
      // scrolled past and back; the wide cache extent starts
      // the next pages before they are on screen.
      scrollCacheExtent: const ScrollCacheExtent.pixels(2400),
      itemCount: pages.length + chapters.length,
      itemBuilder: (context, i) {
        if (i >= pages.length) {
          final CreatorComicChapter chapter = chapters[i - pages.length];
          return Padding(
            key: ValueKey('comic-chapter-${chapter.id}'),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: SizedBox(
              height: 220,
              child: _chapterCard(context, chapter, i - pages.length),
            ),
          );
        }
        final CreatorComicPage page = pages[i];
        return _KeepAliveComicItem(
          key: ValueKey(
            'comic-page-${page.host ?? ''}-${page.sourcePostId ?? page.fileName ?? page.fullUrl ?? page.title}',
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              onTap: () => _openReader(context, i),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      _verticalPageImage(page),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: _downloadCorner(page, i),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Text(
                      '${i + 1} / ${pages.length} · ${page.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _verticalPageImage(CreatorComicPage page) {
    if (page.fileName != null) {
      return _LocalComicImage(
        fileName: page.fileName!,
        fit: BoxFit.fitWidth,
        aspectRatio: page.aspectRatio,
      );
    }
    final String? url = creatorComicReadDownUrl(page);
    if (url != null) {
      return _ReaderNetworkImage(
        url: url,
        fallbackUrls: creatorComicPageTierUrls(page),
        placeholderUrl: page.previewUrl,
        aspectRatio: page.aspectRatio,
        fit: BoxFit.fitWidth,
      );
    }
    if (page.postUrl != null) {
      // Unresolved post link: the shared resolver cover in a
      // page-shaped box until the grid resolution persists
      // real media tiers for this page.
      return AspectRatio(
        aspectRatio: 0.75,
        child: CoverImage(
          image: NoteImage.post(page.postUrl!),
          interactive: false,
        ),
      );
    }
    return const SizedBox(
      height: 200,
      child: Center(child: Icon(Icons.image_not_supported, size: 48)),
    );
  }

  /// Sideways reading inline: one page at a time with the
  /// same counter as the fullscreen reader.
  Widget _lateralReader(BuildContext context, List<CreatorComicPage> pages) {
    final int index = _lateralIndex.clamp(0, pages.length - 1);
    _lateralController ??= PageController(initialPage: index);
    return Stack(
      children: [
        SidewaysPageScope(
          controller: _lateralController,
          counterCount: pages.length,
          child: PageView.builder(
            controller: _lateralController,
            itemCount: pages.length,
            onPageChanged: (i) => setState(() => _lateralIndex = i),
            itemBuilder: (context, i) => _KeepAliveComicItem(
              key: ValueKey(
                'comic-lateral-${pages[i].host ?? ''}-${pages[i].sourcePostId ?? pages[i].fileName ?? pages[i].fullUrl ?? i}',
              ),
              child: Stack(
                children: [
                  InkWell(
                    onTap: () => _openReader(context, i),
                    child: LateralComicPage(
                      pageKey: i,
                      child: _readerPageImage(pages[i]),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _downloadCorner(pages[i], i),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 700
                ? const SizedBox.shrink()
                : LateralPageCounter(index: index, count: pages.length),
          ),
        ),
      ],
    );
  }

  /// Inline sideways uses the read-down sample tier (§141);
  /// tapping opens the fullscreen reader with the full file.
  Widget _readerPageImage(CreatorComicPage page) {
    if (page.fileName != null) {
      return _LocalComicImage(
        fileName: page.fileName!,
        aspectRatio: page.aspectRatio,
      );
    }
    final String? url = creatorComicReadDownUrl(page);
    if (url != null) {
      return _ReaderNetworkImage(
        url: url,
        fallbackUrls: creatorComicPageTierUrls(page),
        placeholderUrl: page.previewUrl,
        aspectRatio: page.aspectRatio,
      );
    }
    if (page.postUrl != null) {
      return CoverImage(image: NoteImage.post(page.postUrl!));
    }
    return const Icon(Icons.image_not_supported, size: 48);
  }

  String? _parentOf() {
    String? search(List<CreatorComicChapter> chapters, String? parent) {
      for (final CreatorComicChapter chapter in chapters) {
        if (chapter.id == _chapterId) return parent;
        final String? found = search(chapter.children, chapter.id);
        if (found != null) return found;
      }
      return null;
    }

    return search(_comic.chapters, null);
  }

  Widget _relationsBar(BuildContext context) {
    return FutureBuilder<List<CreatorComic>>(
      future: CreatorComicsStore.all(scope: _comic.scope),
      builder: (context, snapshot) {
        final List<CreatorComic> all = snapshot.data ?? const [];
        final CreatorComic? parent = all
            .where((c) => c.id == _comic.parentId)
            .firstOrNull;
        final List<CreatorComic> children = [
          for (final String id in _comic.childIds)
            ...all.where((c) => c.id == id),
          ...all.where(
            (c) => c.parentId == _comic.id && !_comic.childIds.contains(c.id),
          ),
        ];
        if (parent == null && children.isEmpty) {
          return const SizedBox.shrink();
        }
        return Wrap(
          spacing: 8,
          children: [
            if (parent != null)
              ActionChip(
                avatar: const Icon(Icons.arrow_upward, size: 16),
                label: Text('Parent: ${parent.title}'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreatorComicReaderPage(comic: parent),
                  ),
                ),
              ),
            for (final CreatorComic child in children)
              ActionChip(
                avatar: const Icon(Icons.arrow_downward, size: 16),
                label: Text('Child: ${child.title}'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreatorComicReaderPage(comic: child),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _chapterCard(
    BuildContext context,
    CreatorComicChapter chapter,
    int index,
  ) {
    // §536: chapter tile = Home ElementTile + ⋮ in strip.
    return ElementTile(
      cover: chapter.cover == null
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Icon(Icons.auto_stories, size: 40),
            )
          : _coverTile(chapter.cover),
      title: chapter.title,
      subtitle:
          '${chapter.pageCount} files · '
          '${chapter.children.length} subfolders'
          '${chapter.nsfw ? ' · NSFW' : ''}'
          '${chapter.ai ? ' · AI' : ''}',
      sectionIcon: Icons.folder_outlined,
      onTap: () => setState(() => _chapterId = chapter.id),
      menuWidget: PopupMenuButton<String>(
        onSelected: (value) => _chapterAction(context, chapter, index, value),
        itemBuilder: (context) => [
          PopupMenuItem(value: 'edit', child: Text(context.tr('Edit chapter'))),
          PopupMenuItem(value: 'up', child: Text(context.tr('Move up'))),
          PopupMenuItem(value: 'down', child: Text(context.tr('Move down'))),
          PopupMenuItem(value: 'move', child: Text(context.tr('Move to…'))),
          PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
        ],
        icon: const Icon(Icons.more_vert, color: Colors.white),
        padding: const EdgeInsets.all(6),
      ),
    );
  }

  Widget _pageCard(BuildContext context, CreatorComicPage page, int index) {
    // §536: page tile = Home ElementTile + ⋮ in strip.
    return ElementTile(
      cover: Stack(
        fit: StackFit.expand,
        children: [
          _coverTile(page.image),
          Positioned(top: 4, left: 4, child: _downloadCorner(page, index)),
        ],
      ),
      title: '${index + 1}. ${page.title}',
      subtitle: page.manualWorkId == null ? '' : 'Creator',
      sectionIcon: Icons.image_outlined,
      onTap: () => _openReader(context, index),
      menuWidget: PopupMenuButton<String>(
        onSelected: (value) => _pageAction(context, page, index, value),
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'details',
            child: Text(context.tr('Creator details / category')),
          ),
          PopupMenuItem(value: 'up', child: Text(context.tr('Move up'))),
          PopupMenuItem(value: 'down', child: Text(context.tr('Move down'))),
          PopupMenuItem(value: 'move', child: Text(context.tr('Move to…'))),
          PopupMenuItem(value: 'remove', child: Text(context.tr('Remove'))),
        ],
        icon: const Icon(Icons.more_vert, color: Colors.white),
        padding: const EdgeInsets.all(6),
      ),
    );
  }

  void _openReader(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ComicPoolReaderPage(
          title: _title,
          pages: _pages,
          initialIndex: index,
          onPageDownloaded: _persistDownloadedPage,
        ),
      ),
    );
  }

  Future<void> _addPageFiles(BuildContext context) async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick comic pages',
        // Never FileType.image: broken round-trip on the phone.
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        allowMultiple: true,
        withData: true,
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick files: $error')));
      }
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !context.mounted) return;
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<CreatorComicPage> added = [];
    for (final PlatformFile file in picked) {
      try {
        final String stored = file.bytes != null
            ? await repository.storeLocalNotesFileBytes(file.bytes!, file.name)
            : file.path != null
            ? await repository.storeLocalNotesFile(File(file.path!), file.name)
            : throw Exception('no readable data');
        added.add(CreatorComicPage(title: file.name, fileName: stored));
      } on Object {
        // Skip unreadable picks; the rest still land.
      }
    }
    if (added.isEmpty) return;
    await _save(_withFolder(pages: [..._pages, ...added]));
  }

  Future<void> _addPageLink(BuildContext context) async {
    final NoteImage? picked = await showCoverImageDialog(context);
    if (picked == null) return;
    final CreatorComicPage page = switch (picked.kind) {
      'file' => CreatorComicPage(title: picked.value, fileName: picked.value),
      'post' => CreatorComicPage(
        title: context.tr('Post page'),
        postUrl: picked.value,
      ),
      _ => CreatorComicPage(title: context.tr('Page'), imageUrl: picked.value),
    };
    await _save(_withFolder(pages: [..._pages, page]));
  }

  Future<void> _addChapter(BuildContext context) async {
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: context.tr('New chapter'),
      initialTitle: '',
      nsfw: false,
      ai: false,
    );
    if (edit == null || edit.title.isEmpty) return;
    final CreatorComicChapter chapter = CreatorComicChapter(
      id: _newId(),
      title: edit.title,
      coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
      coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
      coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
      nsfw: edit.nsfw,
      ai: edit.ai,
    );
    await _save(
      _withFolder(
        chapters: [...(_chapter?.children ?? _comic.chapters), chapter],
      ),
    );
  }

  Future<void> _editFolder(BuildContext context) async {
    final CreatorComicChapter? chapter = _chapter;
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: chapter == null ? 'Edit comic' : 'Edit chapter',
      initialTitle: _title,
      initialCover: chapter?.cover ?? _comic.cover,
      nsfw: chapter?.nsfw ?? _comic.nsfw,
      ai: chapter?.ai ?? _comic.ai,
    );
    if (edit == null || edit.title.isEmpty) return;
    if (chapter == null) {
      await _save(
        _comic.copyWith(
          title: edit.title,
          clearCover: true,
          coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
          coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
          coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
          nsfw: edit.nsfw,
          ai: edit.ai,
        ),
      );
    } else {
      await _save(
        _comic.copyWith(
          chapters: updateCreatorChapter(
            _comic.chapters,
            chapter.id,
            (c) => c.copyWith(
              title: edit.title,
              clearCover: true,
              coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
              coverPostUrl: edit.cover?.kind == 'post'
                  ? edit.cover!.value
                  : null,
              coverFileName: edit.cover?.kind == 'file'
                  ? edit.cover!.value
                  : null,
              nsfw: edit.nsfw,
              ai: edit.ai,
            ),
          ),
        ),
      );
    }
  }

  Future<String?> _pickDestination(
    BuildContext context, {
    Set<String> excludeIds = const {},
  }) {
    final List<({CreatorComicChapter chapter, int depth})> flat =
        flattenCreatorChapters(
          _comic.chapters,
        ).where((e) => !excludeIds.contains(e.chapter.id)).toList();
    return showDialog<String?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Move to…')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(context.tr('Comic root')),
          ),
          for (final entry in flat)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, entry.chapter.id),
              child: Text('${'  ' * entry.depth}${entry.chapter.title}'),
            ),
        ],
      ),
    );
  }

  Future<void> _pageAction(
    BuildContext context,
    CreatorComicPage page,
    int index,
    String action,
  ) async {
    final List<CreatorComicPage> pages = [..._pages];
    switch (action) {
      case 'details':
        await _editPageDetails(context, page);
      case 'up':
        if (index == 0) return;
        pages.insert(index - 1, pages.removeAt(index));
        await _save(_withFolder(pages: pages));
      case 'down':
        if (index >= pages.length - 1) return;
        pages.insert(index + 1, pages.removeAt(index));
        await _save(_withFolder(pages: pages));
      case 'remove':
        pages.removeAt(index);
        await _save(_withFolder(pages: pages));
      case 'move':
        final String? destination = await _pickDestination(context);
        if (destination == null) return;
        final String? destinationId = destination.isEmpty ? null : destination;
        if (destinationId == _chapterId) return;
        pages.removeAt(index);
        CreatorComic comic = _withFolder(pages: pages);
        if (destinationId == null) {
          comic = comic.copyWith(pages: [...comic.pages, page]);
        } else {
          comic = comic.copyWith(
            chapters: updateCreatorChapter(
              comic.chapters,
              destinationId,
              (c) => c.copyWith(pages: [...c.pages, page]),
            ),
          );
        }
        await _save(comic);
    }
  }

  /// Fills this page with Creator data/category through the
  /// shared manual metadata editor (Commission, Artwork, YCH,
  /// Art Trade, Fan Art; title/tags/description/date/requester/
  /// links/NSFW as they apply). Saving links the work to this
  /// page in place; unlinking in the editor removes the page.
  Future<void> _editPageDetails(
    BuildContext context,
    CreatorComicPage page,
  ) async {
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final ManualPublishedWork? existing = page.manualWorkId == null
        ? null
        : await repository.getManualPublished(page.manualWorkId!);
    if (!context.mounted) return;
    ManualWorkPendingSource? source;
    if (existing == null) {
      if (page.fileName != null) {
        final File? file = await repository.localNotesFile(page.fileName!);
        if (file == null) return;
        final String stored = await repository.storeLocalManualFile(
          file,
          page.fileName!,
        );
        source = ManualWorkPendingSource.localFile(
          localFile: stored,
          titleSuggestion: page.title,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else if (page.postUrl != null) {
        source = ManualWorkPendingSource.post(
          host: Uri.tryParse(page.postUrl!)?.host ?? '',
          postId: null,
          url: page.postUrl!,
          titleSuggestion: page.title,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else if (page.imageUrl != null) {
        source = ManualWorkPendingSource.imageUrl(
          url: page.imageUrl!,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else {
        return;
      }
    }
    if (!context.mounted) return;
    final callbacks = creatorComicLinkCallbacks(repository);
    // A brand-new work has no page link yet: preselect this
    // folder so saving links it here instead of duplicating.
    Future<List<ManualComicLinkOption>> options(int? id) async {
      final List<ManualComicLinkOption> all = await callbacks.options(id);
      if (id != null || page.manualWorkId != null) return all;
      return [
        for (final ManualComicLinkOption option in all)
          ManualComicLinkOption(
            comicId: option.comicId,
            chapterId: option.chapterId,
            label: option.label,
            selected:
                option.comicId == _comic.id && option.chapterId == _chapterId,
          ),
      ];
    }

    Future<void> apply(int id, ManualComicLinkOption? pick) async {
      if (page.manualWorkId == null && pick != null) {
        // The unlinked original page becomes the linked page:
        // remove it first so linking never duplicates it.
        bool removed = false;
        List<CreatorComicPage> strip(List<CreatorComicPage> pages) {
          final List<CreatorComicPage> kept = [];
          for (final CreatorComicPage p in pages) {
            if (!removed &&
                p.manualWorkId == null &&
                p.title == page.title &&
                p.fileName == page.fileName &&
                p.imageUrl == page.imageUrl &&
                p.postUrl == page.postUrl) {
              removed = true;
            } else {
              kept.add(p);
            }
          }
          return kept;
        }

        final CreatorComic stripped = _chapterId == null
            ? _comic.copyWith(pages: strip(_comic.pages))
            : _comic.copyWith(
                chapters: updateCreatorChapter(
                  _comic.chapters,
                  _chapterId!,
                  (c) => c.copyWith(pages: strip(c.pages)),
                ),
              );
        await CreatorComicsStore.update(stripped);
      }
      await callbacks.apply(id, pick);
    }

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ManualWorkEditorPage(
          repository: repository,
          existing: existing,
          source: source,
          comicLinkOptions: options,
          onComicLinkSaved: apply,
        ),
      ),
    );
    final List<CreatorComic> comics = await CreatorComicsStore.all();
    final CreatorComic? fresh = comics
        .where((c) => c.id == _comic.id)
        .firstOrNull;
    if (fresh != null && mounted) setState(() => _comic = fresh);
  }

  Future<void> _chapterAction(
    BuildContext context,
    CreatorComicChapter chapter,
    int index,
    String action,
  ) async {
    final List<CreatorComicChapter> siblings = [
      ...(_chapter?.children ?? _comic.chapters),
    ];
    switch (action) {
      case 'edit':
        setState(() => _chapterId = chapter.id);
        await _editFolder(context);
      case 'up':
        if (index == 0) return;
        siblings.insert(index - 1, siblings.removeAt(index));
        await _save(_withFolder(chapters: siblings));
      case 'down':
        if (index >= siblings.length - 1) return;
        siblings.insert(index + 1, siblings.removeAt(index));
        await _save(_withFolder(chapters: siblings));
      case 'delete':
        await _save(
          _comic.copyWith(
            chapters: removeCreatorChapter(_comic.chapters, chapter.id),
          ),
        );
      case 'move':
        final String? destination = await _pickDestination(
          context,
          excludeIds: creatorChapterSubtreeIds(chapter),
        );
        if (destination == null) return;
        final List<CreatorComicChapter>? moved = moveCreatorChapter(
          _comic.chapters,
          chapter.id,
          destination.isEmpty ? null : destination,
        );
        if (moved == null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('That would create a cycle'))),
            );
          }
          return;
        }
        await _save(_comic.copyWith(chapters: moved));
    }
  }

  Future<void> _editRelations(BuildContext context) async {
    final List<CreatorComic> all = await CreatorComicsStore.all();
    if (!context.mounted) return;
    String? parentId = _comic.parentId;
    final Set<String> childIds = {..._comic.childIds};
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('Parent / Children')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.tr('Parent comic')),
                DropdownButton<String?>(
                  value: parentId,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.tr('None')),
                    ),
                    for (final CreatorComic c in all)
                      if (c.id != _comic.id &&
                          !CreatorComicsStore.wouldCycle(all, _comic.id, c.id))
                        DropdownMenuItem(value: c.id, child: Text(c.title)),
                  ],
                  onChanged: (v) => setState(() => parentId = v),
                ),
                const SizedBox(height: 12),
                Text(context.tr('Child comics')),
                for (final CreatorComic c in all)
                  if (c.id != _comic.id)
                    CheckboxListTile(
                      title: Text(c.title),
                      value: childIds.contains(c.id),
                      onChanged:
                          CreatorComicsStore.wouldCycle(all, c.id, _comic.id)
                          ? null
                          : (v) => setState(() {
                              if (v ?? false) {
                                childIds.add(c.id);
                              } else {
                                childIds.remove(c.id);
                              }
                            }),
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final bool saved = await CreatorComicsStore.setRelations(
      _comic,
      parentId: parentId,
      childIds: childIds.toList(),
    );
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('That would create a cycle'))),
      );
      return;
    }
    final List<CreatorComic> refreshed = await CreatorComicsStore.all();
    if (mounted) {
      setState(() {
        _comic =
            refreshed.where((c) => c.id == _comic.id).firstOrNull ?? _comic;
      });
    }
  }
}

/// Fullscreen pool reader: one page at a time, natural aspect
/// (contain, never square-cropped), pinch zoom, swipe order.
class _ComicPoolReaderPage extends StatefulWidget {
  const _ComicPoolReaderPage({
    required this.title,
    required this.pages,
    required this.initialIndex,
    this.onPageDownloaded,
  });
  final String title;
  final List<CreatorComicPage> pages;
  final int initialIndex;

  /// §637: persists a page downloaded in fullscreen into the
  /// comic (root or chapter) so it stays local offline.
  final Future<void> Function(
    CreatorComicPage original,
    CreatorComicPage updated,
  )?
  onPageDownloaded;
  @override
  State<_ComicPoolReaderPage> createState() => _ComicPoolReaderPageState();
}

class _ComicPoolReaderPageState extends State<_ComicPoolReaderPage> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  // §637: local copy so a downloaded page swaps to its file
  // in place; status/progress per page key.
  late List<CreatorComicPage> _pages = widget.pages;
  final Map<String, ComicPageDownloadStatus> _downloadStatus = {};
  final Map<String, double?> _downloadProgress = {};

  Future<void> _downloadPageAt(int index) async {
    final CreatorComicPage page = _pages[index];
    final String key = creatorComicPageDownloadKey(page, index);
    if (_downloadStatus[key] == ComicPageDownloadStatus.downloading) return;
    setState(() {
      _downloadStatus[key] = ComicPageDownloadStatus.downloading;
      _downloadProgress[key] = null;
    });
    try {
      final CreatorComicPage updated = await downloadCreatorComicPage(
        context,
        page,
        onProgress: (progress) {
          if (mounted) {
            setState(() => _downloadProgress[key] = progress);
          }
        },
      );
      await widget.onPageDownloaded?.call(page, updated);
      if (!mounted) return;
      setState(() {
        _pages = [
          for (int i = 0; i < _pages.length; i++)
            i == index ? updated : _pages[i],
        ];
        _downloadStatus[key] = ComicPageDownloadStatus.done;
        _downloadProgress[key] = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Page saved locally — available offline')),
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _downloadStatus[key] = ComicPageDownloadStatus.error;
        _downloadProgress[key] = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Could not download this page.')),
          action: SnackBarAction(
            label: context.tr('Retry'),
            onPressed: () => _downloadPageAt(index),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${widget.title} · ${_index + 1} / ${_pages.length}'),
      ),
      // §496: page ends above the playback bar, only
      // while the player is open.
      body: PlaybackBodyPadding(
        child: SidewaysPageScope(
          controller: _controller,
          counterCount: _pages.length,
          child: PageView.builder(
            controller: _controller,
            itemCount: _pages.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final CreatorComicPage page = _pages[i];
              return _KeepAliveComicItem(
                key: ValueKey(
                  'comic-full-${page.host ?? ''}-${page.sourcePostId ?? page.fileName ?? page.fullUrl ?? i}',
                ),
                child: Stack(
                  children: [
                    InteractiveViewer(
                      minScale: 1,
                      maxScale: 5,
                      child: MediaKindOverlay(
                        kind: mediaKindForNames([
                          page.fileName,
                          page.fullUrl,
                          page.sampleUrl,
                          page.imageUrl,
                          page.previewUrl,
                          page.postUrl,
                        ]),
                        prominentVideo: true,
                        child: Center(child: _readerImage(page)),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _ComicPageDownloadCorner(
                        page: page,
                        status:
                            _downloadStatus[creatorComicPageDownloadKey(
                              page,
                              i,
                            )] ??
                            ComicPageDownloadStatus.idle,
                        progress:
                            _downloadProgress[creatorComicPageDownloadKey(
                              page,
                              i,
                            )],
                        onPressed: () => _downloadPageAt(i),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _readerImage(CreatorComicPage page) {
    if (page.fileName != null) {
      return _LocalComicImage(
        fileName: page.fileName!,
        aspectRatio: page.aspectRatio,
      );
    }
    final String? url = creatorComicFullUrl(page);
    if (url != null) {
      return _ReaderNetworkImage(
        url: url,
        fallbackUrls: creatorComicPageTierUrls(page, full: true),
        // The sample already read down/sideways is the
        // placeholder while the full file arrives (§141).
        placeholderUrl: creatorComicReadDownUrl(page),
        aspectRatio: page.aspectRatio,
      );
    }
    if (page.postUrl != null) {
      // Post link resolved to its real image by the shared
      // cover resolver; tap opens the post.
      return CoverImage(image: NoteImage.post(page.postUrl!));
    }
    return _ReaderError(
      message:
          'This page has no resolved image yet'
          '${page.host == null ? '' : ' (${page.host} post ${page.sourcePostId})'}. '
          'Go back to the grid to resolve it, or re-send the '
          'pool to Comics.',
    );
  }
}

/// Keeps a loaded comic page alive in Read down / Sideways /
/// fullscreen (§141): scrolling away and back must not
/// dispose, re-download or re-decode a page already shown.
class _KeepAliveComicItem extends StatefulWidget {
  const _KeepAliveComicItem({super.key, required this.child});

  final Widget child;

  @override
  State<_KeepAliveComicItem> createState() => _KeepAliveComicItemState();
}

class _KeepAliveComicItemState extends State<_KeepAliveComicItem>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _LocalComicImage extends StatefulWidget {
  const _LocalComicImage({
    required this.fileName,
    this.fit = BoxFit.contain,
    this.aspectRatio,
  });
  final String fileName;
  final BoxFit fit;
  final double? aspectRatio;
  @override
  State<_LocalComicImage> createState() => _LocalComicImageState();
}

class _LocalComicImageState extends State<_LocalComicImage> {
  Future<File?>? _file;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _file ??= _load();
  }

  @override
  void didUpdateWidget(_LocalComicImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileName != widget.fileName) _file = _load();
  }

  Future<File?> _load() => StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).localNotesFile(widget.fileName);

  Widget _placeholder(Widget child) => AspectRatio(
    aspectRatio: widget.aspectRatio ?? 1,
    child: Center(child: child),
  );

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final int cacheWidth = (media.size.width * media.devicePixelRatio)
        .round()
        .clamp(720, 1600);
    return FutureBuilder<File?>(
      future: _file,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file == null) {
          return _placeholder(
            snapshot.connectionState == ConnectionState.waiting
                ? const CircularProgressIndicator(color: Colors.white)
                : const Icon(
                    Icons.image_not_supported,
                    color: Colors.white,
                    size: 48,
                  ),
          );
        }
        return Image.file(
          file,
          width: widget.fit == BoxFit.fitWidth ? double.infinity : null,
          fit: widget.fit,
          cacheWidth: cacheWidth,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => _placeholder(
            const Icon(Icons.image_not_supported, color: Colors.white),
          ),
        );
      },
    );
  }
}

/// Reader page image on the app's disk cache (§141): the old
/// Image.network had no cache manager, so every scroll back
/// re-downloaded/re-decoded the full file and the spinner
/// collapsed the page height. Now the sample (Read down /
/// inline Sideways) or full file (fullscreen) is disk-cached,
/// decoded near display width, and the already-cached
/// preview/sample holds the page's aspect while it loads.
class _ReaderNetworkImage extends StatefulWidget {
  const _ReaderNetworkImage({
    required this.url,
    this.fallbackUrls = const [],
    this.placeholderUrl,
    this.aspectRatio,
    this.fit = BoxFit.contain,
  });
  final String url;

  /// §532: remaining stored tiers, tried in order before
  /// the page is declared unloadable.
  final List<String> fallbackUrls;
  final String? placeholderUrl;
  final double? aspectRatio;
  final BoxFit fit;
  @override
  State<_ReaderNetworkImage> createState() => _ReaderNetworkImageState();
}

class _ReaderNetworkImageState extends State<_ReaderNetworkImage> {
  int _attempt = 0;
  int _tier = 0;

  @override
  void didUpdateWidget(_ReaderNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // §566: after _resolveMissing enriches a page, the same
    // kept-alive state kept its old tier index — page 1
    // stayed on the preview thumbnail and later pages
    // painted a stale/black tier instead of the fresh
    // sample. New tier URLs restart from the best tier.
    if (oldWidget.url != widget.url ||
        oldWidget.fallbackUrls.join('\n') != widget.fallbackUrls.join('\n')) {
      _tier = 0;
      _attempt++;
    }
  }

  List<String> get _urls {
    final List<String> urls = [widget.url];
    for (final String url in widget.fallbackUrls) {
      if (!urls.contains(url)) urls.add(url);
    }
    return urls;
  }

  String get _url => _urls[_tier.clamp(0, _urls.length - 1)];

  Future<void> _retry() async {
    final BaseCacheManager cacheManager = context.read<BaseCacheManager>();
    PaintingBinding.instance.imageCache.evict(
      CachedNetworkImageProvider(
        _url,
        headers: mediaHttpHeaders(_url),
        cacheManager: cacheManager,
      ),
    );
    try {
      await cacheManager.removeFile(_url);
    } on Object {
      // A cache that cannot evict still gets the retry.
    }
    if (mounted) {
      setState(() {
        _attempt++;
        _tier = 0;
      });
    }
  }

  Widget _placeholder(BuildContext context, int cacheWidth) {
    final String? placeholderUrl = widget.placeholderUrl;
    if (placeholderUrl != null && placeholderUrl != _url) {
      return CachedNetworkImage(
        imageUrl: placeholderUrl,
        httpHeaders: mediaHttpHeaders(placeholderUrl),
        cacheManager: context.read<BaseCacheManager>(),
        width: widget.fit == BoxFit.fitWidth ? double.infinity : null,
        fit: widget.fit,
        memCacheWidth: cacheWidth,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (context, url) => AspectRatio(
          aspectRatio: widget.aspectRatio ?? 1,
          child: const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        ),
        errorWidget: (context, url, error) => AspectRatio(
          aspectRatio: widget.aspectRatio ?? 1,
          child: const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        ),
      );
    }
    return AspectRatio(
      aspectRatio: widget.aspectRatio ?? 1,
      child: const Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final int cacheWidth = (media.size.width * media.devicePixelRatio)
        .round()
        .clamp(720, widget.fit == BoxFit.fitWidth ? 1600 : 2048);
    return CachedNetworkImage(
      key: ValueKey('$_url#$_attempt'),
      imageUrl: _url,
      httpHeaders: mediaHttpHeaders(_url),
      cacheManager: context.read<BaseCacheManager>(),
      width: widget.fit == BoxFit.fitWidth ? double.infinity : null,
      fit: widget.fit,
      memCacheWidth: cacheWidth,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      useOldImageOnUrlChange: true,
      placeholder: (context, url) => _placeholder(context, cacheWidth),
      errorWidget: (context, url, error) {
        // §532: next stored tier before giving up.
        if (_tier < _urls.length - 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _tier++);
          });
          return _placeholder(context, cacheWidth);
        }
        return _ReaderError(
          message: 'Could not load this page image.',
          onRetry: _retry,
        );
      },
    );
  }
}

class _ReaderError extends StatelessWidget {
  const _ReaderError({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.image_not_supported,
              color: Colors.white,
              size: 64,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onRetry,
                child: Text(context.tr('Retry')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

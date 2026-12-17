import 'dart:io';
import 'dart:ui' as ui;

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

/// §409: Creator element detail in the Gallery shape.
///
/// Opening a Creator element (manual file, imported post or
/// marked source upload) shows the same [PostDetail] Gallery
/// uses — media playing at the top (no separate Play button),
/// artist row, description card, tags with their category
/// colour strip, file and source sections — with the Creator
/// swaps Okami named: Edit where Gallery puts Save to
/// Multimedia, Notes instead of Comments, references that can
/// be added/created inside From the artist, folder
/// Parent/Children and Pool only when the element is filed in
/// a Creator folder, and likes/dislikes only when a published
/// post link was added. A manual file shows artist `Me`; an
/// imported post shows its artist.

String creatorManualItemKey(ManualPublishedWork entry) =>
    'manual:${entry.id ?? entry.title.hashCode.abs()}';

String creatorSourceItemKey(String host, int postId) =>
    publishedPostFolderItemId(host, postId);

/// Artist of an imported/source post: first artist tag,
/// else the uploader, else `Me` (never a fake name).
String creatorArtistName(Post post) {
  for (final String tag in post.tags['artist'] ?? const <String>[]) {
    final String clean = tag.trim();
    if (clean.isNotEmpty && clean.toLowerCase() != 'unknown_artist') {
      return clean;
    }
  }
  final String uploader = post.uploaderName?.trim() ?? '';
  return uploader.isEmpty ? 'Me' : uploader;
}

/// True only when the manual entry carries a published post
/// link (host+postId, or a publication URL). A direct media
/// URL or a local file is not a publication: no likes there.
bool creatorManualHasPublishedLink(ManualPublishedWork entry) {
  if (entry.host.trim().isNotEmpty && entry.postId != null) return true;
  for (final String url in [entry.url, ...entry.publicationLinks]) {
    if (url.trim().isNotEmpty &&
        parseCharacterPublicationLink(url.trim()) != null) {
      return true;
    }
  }
  return false;
}

String? _creatorPublishedUrl(ManualPublishedWork entry) {
  for (final String url in [entry.url, ...entry.publicationLinks]) {
    if (url.trim().isNotEmpty &&
        parseCharacterPublicationLink(url.trim()) != null) {
      return url.trim();
    }
  }
  return null;
}

const Set<String> _tagCategories = {
  'artist',
  'character',
  'copyright',
  'species',
  'general',
  'meta',
  'lore',
  'contributor',
  'gender',
  'sexuality',
};

/// Manual tags merged into Gallery tag categories so
/// [TagDisplay]/TagCard paint the colour strip (§409).
/// `artist:foo` style prefixes keep their category; the rest
/// are general. Deduped case-insensitively.
Map<String, List<String>> creatorMergedTags(
  ManualPublishedWork entry, [
  Map<String, List<String>> base = const {},
]) {
  final Map<String, List<String>> result = {
    for (final MapEntry<String, List<String>> e in base.entries)
      e.key: [...e.value],
  };
  bool has(String category, String tag) => (result[category] ?? const []).any(
    (t) => t.toLowerCase() == tag.toLowerCase(),
  );
  for (final String raw in entry.tags) {
    String tag = raw.trim();
    if (tag.isEmpty) continue;
    String category = 'general';
    final int colon = tag.indexOf(':');
    if (colon > 0) {
      final String prefix = tag.substring(0, colon).trim().toLowerCase();
      if (_tagCategories.contains(prefix)) {
        category = prefix;
        tag = tag.substring(colon + 1).trim();
      }
    }
    if (tag.isEmpty || has(category, tag)) continue;
    result.putIfAbsent(category, () => []).add(tag);
  }
  return result;
}

NoteLink creatorNoteLink(String itemKey, {int? manualId}) => manualId != null
    ? NoteLink(targetType: 'manual', targetId: manualId)
    : NoteLink(targetType: 'creator', targetLink: itemKey);

List<StudioNote> creatorNotesFor(
  List<StudioNote> notes,
  String itemKey, {
  int? manualId,
}) => [
  for (final StudioNote note in notes)
    if (note.links.any(
      (link) =>
          (manualId != null &&
              link.targetType == 'manual' &&
              link.targetId == manualId) ||
          (link.targetType == 'creator' && link.targetLink == itemKey),
    ))
      note,
];

String _extOf(String? path) {
  if (path == null || path.isEmpty) return '';
  final String clean = Uri.tryParse(path)?.path ?? path;
  final int dot = clean.lastIndexOf('.');
  if (dot < 0 || dot == clean.length - 1) return '';
  final String ext = clean.substring(dot + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : '';
}

/// Synthetic Gallery post for a manual Creator element with
/// no resolved source post. Media file/URL rides in `file`
/// so audio/video play at the top of the detail; cover/
/// thumbnail ride in preview/sample.
Post creatorManualPost(
  ManualPublishedWork entry, {
  String? localFilePath,
  String? coverPath,
  String? localText,
  int fileSize = 0,
  int? mediaWidth,
  int? mediaHeight,
}) {
  String ext = _extOf(localFilePath ?? entry.localFile ?? entry.url);
  const Set<String> known = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
    'mp4',
    'webm',
    'mov',
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
    'txt',
    'md',
    'pdf',
  };
  if (!known.contains(ext)) {
    ext = switch (entry.contentType) {
      'video' => 'mp4',
      'music' => 'mp3',
      'writing' => 'txt',
      _ => 'jpg',
    };
  }
  if (ext == 'md') ext = 'txt';
  final String? youtube = youtubeThumbnailUrl(entry.url);
  final bool directMedia =
      entry.url.isNotEmpty &&
      (isDirectImageUrl(entry.url) ||
          const {
            'mp4',
            'webm',
            'mov',
            'mp3',
            'ogg',
            'oga',
            'opus',
            'wav',
            'flac',
            'm4a',
            'aac',
            'pdf',
          }.contains(_extOf(entry.url)));
  final String? file = localFilePath ?? (directMedia ? entry.url : null);
  final String? cover =
      coverPath ??
      (entry.cover?.kind == 'url' ? entry.cover!.value : null) ??
      entry.thumbnailUrl ??
      youtube ??
      (entry.contentType == 'image' ? file : null);
  final String title = entry.title.trim();
  final String description = [
    if (title.isNotEmpty) title,
    if (entry.description.trim().isNotEmpty) entry.description.trim(),
    if (localText != null && localText.trim().isNotEmpty) localText.trim(),
  ].join('\n\n');
  return Post(
    id: entry.postId ?? -(entry.id ?? title.hashCode.abs() + 1),
    file: file,
    sample: cover,
    preview: cover,
    // §420: real media dimensions when decoded; a fixed
    // square box left a huge gap under landscape images
    // before Me/Edit. Music covers stay square, video
    // defaults 16:9, image square only as last resort.
    width: mediaWidth ?? (entry.contentType == 'video' ? 1280 : 800),
    height: mediaHeight ?? (entry.contentType == 'video' ? 720 : 800),
    ext: ext,
    size: fileSize,
    variants: null,
    tags: creatorMergedTags(entry),
    uploaderId: 0,
    uploaderName: 'Me',
    createdAt: entry.uploadDate ?? entry.createdAt,
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: entry.nsfw ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description,
    sources: [
      if (entry.url.isNotEmpty) entry.url,
      for (final String link in entry.publicationLinks)
        if (link.isNotEmpty && link != entry.url) link,
    ],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// Manual metadata merged over a resolved published post:
/// manual title/tags/description win, source score/favCount/
/// media stay — likes only exist because the link does.
Post _mergeManualOverPost(ManualPublishedWork entry, Post post) {
  final String title = entry.title.trim();
  final String description = [
    if (title.isNotEmpty) title,
    if (entry.description.trim().isNotEmpty)
      entry.description.trim()
    else if (post.description.trim().isNotEmpty)
      post.description.trim(),
  ].join('\n\n');
  return post.copyWith(
    tags: creatorMergedTags(entry, post.tags),
    description: description,
    rating: entry.nsfw ? Rating.e : post.rating,
    sources: {
      ...post.sources,
      if (entry.url.isNotEmpty) entry.url,
      ...entry.publicationLinks.where((l) => l.isNotEmpty),
    }.toList(),
  );
}

/// §467: one Creator element in a swipeable sibling list —
/// a manual entry or a marked source post, in the order the
/// section grid showed them. Swiping in the detail (and in
/// fullscreen) moves to the previous/next element, like
/// Gallery posts.
sealed class CreatorDetailSibling {
  const CreatorDetailSibling();

  const factory CreatorDetailSibling.manual({
    required ManualPublishedWork entry,
    required StudioRepository repository,
    PublicationLinkResolver? linkResolver,
  }) = _CreatorManualSibling;

  const factory CreatorDetailSibling.source({
    required String host,
    required Post post,
    required StudioRepository repository,
    PublishedWorkKind? kind,
    PublishedWorkMark? mark,
    String? renamedTitle,
    Client? clientOverride,
  }) = _CreatorSourceSibling;

  bool get nsfw;

  /// Stable identity for finding this element in its list.
  String get swipeKey;
  Widget detailPage({VoidCallback? onTapImage});
  Widget fullscreenPage();
}

class _CreatorManualSibling extends CreatorDetailSibling {
  const _CreatorManualSibling({
    required this.entry,
    required this.repository,
    this.linkResolver,
  });

  final ManualPublishedWork entry;
  final StudioRepository repository;
  final PublicationLinkResolver? linkResolver;

  @override
  bool get nsfw => entry.nsfw;

  @override
  String get swipeKey => creatorManualItemKey(entry);

  @override
  Widget detailPage({VoidCallback? onTapImage}) => CreatorManualDetailPage(
    entry: entry,
    repository: repository,
    linkResolver: linkResolver,
    onTapImage: onTapImage,
  );

  @override
  Widget fullscreenPage() => CreatorManualDetailPage(
    entry: entry,
    repository: repository,
    linkResolver: linkResolver,
    fullscreenOnly: true,
  );
}

class _CreatorSourceSibling extends CreatorDetailSibling {
  const _CreatorSourceSibling({
    required this.host,
    required this.post,
    required this.repository,
    this.kind,
    this.mark,
    this.renamedTitle,
    this.clientOverride,
  });

  final String host;
  final Post post;
  final StudioRepository repository;
  final PublishedWorkKind? kind;
  final PublishedWorkMark? mark;
  final String? renamedTitle;
  final Client? clientOverride;

  @override
  bool get nsfw => effectivePublishedNsfw(mark: mark, rating: post.rating);

  @override
  String get swipeKey => creatorSourceItemKey(host, post.id);

  @override
  Widget detailPage({VoidCallback? onTapImage}) => _CreatorSourceDetailPage(
    host: host,
    post: post,
    kind: kind ?? mark?.kind,
    repository: repository,
    clientOverride: clientOverride,
    renamedTitle: renamedTitle,
    mark: mark,
    onTapImage: onTapImage,
  );

  @override
  Widget fullscreenPage() => _CreatorSourceDetailPage(
    host: host,
    post: post,
    kind: kind ?? mark?.kind,
    repository: repository,
    clientOverride: clientOverride,
    renamedTitle: renamedTitle,
    mark: mark,
    fullscreenOnly: true,
  );
}

/// Siblings safe to swipe through (§467): with NSFW hidden,
/// other NSFW elements never join the swipe — only the tapped
/// element (already through its gate) stays.
({List<CreatorDetailSibling> siblings, int index}) creatorSwipeSiblings(
  List<CreatorDetailSibling> siblings,
  int initialIndex,
) {
  if (siblings.isEmpty) return (siblings: siblings, index: 0);
  final int initial = initialIndex.clamp(0, siblings.length - 1);
  if (!nsfwHiddenSwitch.value) return (siblings: siblings, index: initial);
  final List<CreatorDetailSibling> visible = [];
  int index = 0;
  for (int i = 0; i < siblings.length; i++) {
    if (siblings[i].nsfw && i != initial) continue;
    if (i == initial) index = visible.length;
    visible.add(siblings[i]);
  }
  return (siblings: visible, index: index);
}

/// §467: Creator detail gallery — swipe sideways to the
/// previous/next element of the section; tapping the image
/// opens the fullscreen gallery at the same element and
/// settling there syncs this gallery back.
class CreatorDetailGallery extends StatefulWidget {
  const CreatorDetailGallery({
    super.key,
    required this.siblings,
    required this.initialIndex,
  });

  final List<CreatorDetailSibling> siblings;
  final int initialIndex;

  @override
  State<CreatorDetailGallery> createState() => _CreatorDetailGalleryState();
}

class _CreatorDetailGalleryState extends State<CreatorDetailGallery> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex.clamp(0, widget.siblings.length - 1),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pushFullscreen(int index) {
    Navigator.of(context).push(
      DismissRoute<void>(
        builder: (_) => _CreatorFullscreenGallery(
          siblings: widget.siblings,
          initialIndex: index,
          onPageSettled: _controller.jumpToPage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GalleryButtons(
      controller: _controller,
      child: SidewaysPageScope(
        showArrows: false,
        controller: _controller,
        child: PageView.builder(
          controller: _controller,
          itemCount: widget.siblings.length,
          itemBuilder: (context, index) => widget.siblings[index].detailPage(
            onTapImage: () => _pushFullscreen(index),
          ),
        ),
      ),
    );
  }
}

class _CreatorFullscreenGallery extends StatefulWidget {
  const _CreatorFullscreenGallery({
    required this.siblings,
    required this.initialIndex,
    this.onPageSettled,
  });

  final List<CreatorDetailSibling> siblings;
  final int initialIndex;
  final ValueChanged<int>? onPageSettled;

  @override
  State<_CreatorFullscreenGallery> createState() =>
      _CreatorFullscreenGalleryState();
}

class _CreatorFullscreenGalleryState extends State<_CreatorFullscreenGallery> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex.clamp(0, widget.siblings.length - 1),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldFrame(
      child: GalleryButtons(
        controller: _controller,
        child: NotificationListener<ScrollEndNotification>(
          onNotification: (notification) {
            final metrics = notification.metrics;
            final page = metrics is PageMetrics ? metrics.page : null;
            if (notification.depth == 0 && page != null) {
              widget.onPageSettled?.call(page.round());
            }
            return false;
          },
          child: SidewaysPageScope(
            showArrows: false,
            controller: _controller,
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.siblings.length,
              itemBuilder: (context, index) =>
                  widget.siblings[index].fullscreenPage(),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openCreatorManualDetail(
  BuildContext context, {
  required ManualPublishedWork entry,
  required StudioRepository repository,
  PublicationLinkResolver? linkResolver,
  List<CreatorDetailSibling>? siblings,
  int initialIndex = 0,
}) async {
  final swipe = siblings == null
      ? null
      : creatorSwipeSiblings(siblings, initialIndex);
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => swipe != null && swipe.siblings.length > 1
          ? CreatorDetailGallery(
              siblings: swipe.siblings,
              initialIndex: swipe.index,
            )
          : CreatorManualDetailPage(
              entry: entry,
              repository: repository,
              linkResolver: linkResolver,
            ),
    ),
  );
}

Future<void> openCreatorSourceDetail(
  BuildContext context, {
  required String host,
  required Post post,
  PublishedWorkKind? kind,
  StudioRepository? repository,
  Client? clientOverride,
  String? renamedTitle,
  PublishedWorkMark? mark,
  List<CreatorDetailSibling>? siblings,
  int initialIndex = 0,
}) async {
  final StudioRepository repo =
      repository ??
      StudioRepository(database: context.read<AppStorage>().sqlite);
  final swipe = siblings == null
      ? null
      : creatorSwipeSiblings(siblings, initialIndex);
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => swipe != null && swipe.siblings.length > 1
          ? CreatorDetailGallery(
              siblings: swipe.siblings,
              initialIndex: swipe.index,
            )
          : _CreatorSourceDetailPage(
              host: host,
              post: post,
              kind: kind ?? mark?.kind,
              repository: repo,
              clientOverride: clientOverride,
              renamedTitle: renamedTitle,
              mark: mark,
            ),
    ),
  );
}

class _LoadedManual {
  const _LoadedManual({
    required this.entry,
    required this.post,
    required this.artistName,
    required this.publishedLink,
    required this.synthetic,
    required this.client,
    required this.clientMatches,
    this.traits,
    this.ownedClient,
  });

  final ManualPublishedWork entry;
  final Post post;
  final String artistName;
  final bool publishedLink;
  final bool synthetic;
  final Client? client;
  final bool clientMatches;
  final TraitsClient? traits;
  final Client? ownedClient;

  void disposeOwned() {
    ownedClient?.dispose();
    traits?.dispose();
  }
}

class CreatorManualDetailPage extends StatefulWidget {
  const CreatorManualDetailPage({
    super.key,
    required this.entry,
    required this.repository,
    this.linkResolver,
    this.onTapImage,
    this.fullscreenOnly = false,
  });

  final ManualPublishedWork entry;
  final StudioRepository repository;
  final PublicationLinkResolver? linkResolver;

  /// §467: in the Creator gallery, tapping the image opens
  /// the fullscreen gallery at this element.
  final VoidCallback? onTapImage;

  /// §467: render only the fullscreen media (fullscreen
  /// gallery page), loading the element the same way.
  final bool fullscreenOnly;

  @override
  State<CreatorManualDetailPage> createState() =>
      _CreatorManualDetailPageState();
}

class _CreatorManualDetailPageState extends State<CreatorManualDetailPage> {
  late ManualPublishedWork _entry = widget.entry;
  late Future<_LoadedManual> _future = _load();
  _LoadedManual? _loaded;

  @override
  void dispose() {
    _loaded?.disposeOwned();
    super.dispose();
  }

  Future<_LoadedManual> _load() async {
    final ManualPublishedWork entry = _entry;
    final bool published = creatorManualHasPublishedLink(entry);
    Post? resolved;
    String? resolvedHost;
    final String? publishedUrl = _creatorPublishedUrl(entry);
    if (publishedUrl != null) {
      try {
        final String? cookie =
            isFurAffinityHost(Uri.tryParse(publishedUrl)?.host ?? '')
            ? await furAffinitySessionCookie(context)
            : null;
        final PublicationLinkResolution result =
            await (widget.linkResolver?.resolve(
                  publishedUrl,
                  furAffinityCookie: cookie,
                ) ??
                resolvePublicationLink(
                  publishedUrl,
                  furAffinityCookie: cookie,
                ));
        if (result is PublicationLinkResolved) {
          resolved = result.post;
          resolvedHost = result.host;
        }
      } on Object {
        resolved = null;
      }
    }

    // Client of the published post's own source, when a saved
    // identity matches it; otherwise the active client renders
    // the page but server actions stay off (clientMatches).
    Client? active;
    try {
      active = context.read<Client?>();
    } on Object {
      active = null;
    }
    Client? client = active;
    Client? owned;
    TraitsClient? traits;
    bool matches = false;
    final String hostKey = publishedHostKey(resolvedHost ?? entry.host);
    if (published && hostKey.isNotEmpty) {
      if (active != null && publishedHostKey(active.identity.host) == hostKey) {
        matches = true;
      } else {
        try {
          final IdentityClient identities = context.read<IdentityClient>();
          Identity? identity;
          for (final Identity candidate in await identities.all()) {
            if (publishedHostKey(candidate.host) == hostKey) {
              identity = candidate;
              break;
            }
          }
          if (identity != null && mounted) {
            final (TraitsClient t, Client c) = await createClientForIdentity(
              identity: identity,
              storage: context.read<AppStorage>(),
              factory: context.read<ClientFactory>(),
              identities: identities,
            );
            traits = t;
            owned = c;
            client = c;
            matches = true;
          }
        } on Object {
          // No identity providers (tests) / dead source: render
          // read-only with the active client.
        }
      }
    }

    final Post post;
    final String artist;
    if (resolved != null) {
      post = _mergeManualOverPost(entry, resolved);
      artist = creatorArtistName(resolved);
    } else {
      String? localPath;
      String? coverPath;
      String? localText;
      int size = 0;
      if (entry.localFile != null) {
        File? file;
        try {
          file = await widget.repository.localManualFile(entry.localFile!);
        } on Object {
          file = null;
        }
        if (file != null) {
          localPath = file.path;
          try {
            size = await file.length();
          } on Object {}
          if (entry.contentType == 'writing' &&
              const {'txt', 'md'}.contains(_extOf(file.path))) {
            try {
              localText = await file.readAsString();
            } on Object {}
          }
          if (entry.contentType == 'video' || entry.contentType == 'music') {
            try {
              coverPath = await saveEmbeddedMediaCover(
                file.path,
                video: entry.contentType == 'video',
              );
            } on Object {
              coverPath = null;
            }
          }
        }
      }
      if (entry.cover != null && entry.cover!.kind != 'url') {
        try {
          final File? coverFile = await widget.repository.localNotesFile(
            entry.cover!.value,
          );
          coverPath ??= coverFile?.path;
        } on Object {}
      }
      // §420: decode the real image/cover size so the
      // detail box hugs the media like Gallery.
      int? mediaWidth;
      int? mediaHeight;
      final String? sizePath = entry.contentType == 'image'
          ? (localPath ?? coverPath)
          : coverPath;
      if (sizePath != null) {
        try {
          final ui.Codec codec = await ui.instantiateImageCodec(
            await File(sizePath).readAsBytes(),
          );
          final ui.FrameInfo frame = await codec.getNextFrame();
          mediaWidth = frame.image.width;
          mediaHeight = frame.image.height;
          frame.image.dispose();
          codec.dispose();
        } on Object {
          mediaWidth = null;
          mediaHeight = null;
        }
      }
      post = creatorManualPost(
        entry,
        localFilePath: localPath,
        coverPath: coverPath,
        localText: localText,
        fileSize: size,
        mediaWidth: mediaWidth,
        mediaHeight: mediaHeight,
      );
      // Imported by link but unresolved: still not "Me" if the
      // entry knows its host; a manual file is Me (§409).
      artist = 'Me';
    }
    final _LoadedManual loaded = _LoadedManual(
      entry: entry,
      post: post,
      artistName: artist,
      publishedLink: published,
      synthetic: resolved == null,
      client: client,
      clientMatches: matches && resolved != null,
      traits: traits,
      ownedClient: owned,
    );
    _loaded?.disposeOwned();
    _loaded = loaded;
    return loaded;
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _edit() async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ManualWorkEditorPage(
          repository: widget.repository,
          existing: _entry,
          linkResolver: widget.linkResolver,
          comicLinkOptions: creatorComicLinkCallbacks(
            widget.repository,
          ).options,
          onComicLinkSaved: creatorComicLinkCallbacks(widget.repository).apply,
        ),
      ),
    );
    if (saved == true && _entry.id != null) {
      final ManualPublishedWork? fresh = await widget.repository
          .getManualPublished(_entry.id!);
      if (!mounted) return;
      if (fresh != null) _entry = fresh;
      _reload();
    }
  }

  Future<void> _confirmDelete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Delete this entry?')),
        content: Text(
          _entry.isLocalFile
              ? '"${_entry.title}" and its local file will be deleted.'
              : '"${_entry.title}" will be removed from Creator.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true && _entry.id != null) {
      await widget.repository.deleteManualPublished(_entry.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LoadedManual>(
      future: _future,
      builder: (context, snapshot) {
        final _LoadedManual? loaded = snapshot.data;
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(context.tr('Creator element'))),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load this element: ${snapshot.error}'),
              ),
            ),
          );
        }
        if (loaded == null) {
          return const Scaffold(
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }
        final ManualPublishedWork entry = loaded.entry;
        final String itemKey = creatorManualItemKey(entry);
        final CreatorDetailData data = CreatorDetailData(
          itemKey: itemKey,
          artistName: loaded.artistName,
          publishedLink: loaded.publishedLink,
          synthetic: loaded.synthetic,
          clientMatches: loaded.clientMatches,
          onEdit: _edit,
          onDelete: _confirmDelete,
          shareUrl: entry.url.isEmpty ? null : entry.url,
          exportNotesSection: () => creatorNotesExportSection(
            context,
            repository: widget.repository,
            itemKey: itemKey,
            manualId: entry.id,
          ),
          notesBuilder: (_) => CreatorNotesSection(
            repository: widget.repository,
            itemKey: itemKey,
            manualId: entry.id,
          ),
          fromArtistBuilder: (_) => CreatorFromArtistSection(
            repository: widget.repository,
            itemKey: itemKey,
            post: loaded.post,
            showRecommendations:
                loaded.publishedLink &&
                !loaded.synthetic &&
                loaded.clientMatches,
          ),
          relationshipBuilder: (_) => CreatorFolderRelationshipSection(
            kind: entry.kind,
            folderItemId: '${entry.id}',
            repository: widget.repository,
          ),
          poolBuilder: (_) => CreatorFolderPoolSection(
            kind: entry.kind,
            folderItemId: '${entry.id}',
            repository: widget.repository,
          ),
          extraBuilder: (_) => _CreatorManualExtra(
            entry: entry,
            repository: widget.repository,
            onDelete: _confirmDelete,
          ),
        );
        if (widget.fullscreenOnly) {
          return _creatorFullscreenShell(
            context,
            post: loaded.post,
            client: loaded.client,
          );
        }
        return _creatorDetailShell(
          context,
          post: loaded.post,
          data: data,
          client: loaded.client,
          onTapImage: widget.onTapImage,
        );
      },
    );
  }
}

class _CreatorSourceDetailPage extends StatefulWidget {
  const _CreatorSourceDetailPage({
    required this.host,
    required this.post,
    required this.repository,
    this.kind,
    this.clientOverride,
    this.renamedTitle,
    this.mark,
    this.onTapImage,
    this.fullscreenOnly = false,
  });

  final String host;
  final Post post;
  final PublishedWorkKind? kind;
  final StudioRepository repository;
  final Client? clientOverride;
  final String? renamedTitle;
  final PublishedWorkMark? mark;
  final VoidCallback? onTapImage;
  final bool fullscreenOnly;

  @override
  State<_CreatorSourceDetailPage> createState() =>
      _CreatorSourceDetailPageState();
}

class _CreatorSourceDetailPageState extends State<_CreatorSourceDetailPage> {
  late PublishedWorkKind? _kind = widget.kind;
  late PublishedWorkMark? _mark = widget.mark;
  late String? _renamedTitle = widget.renamedTitle;

  /// §467: swiping to a source element whose host is not the
  /// active Gallery account resolves that host's saved
  /// identity client, so like/bookmark act on its own source.
  Client? _resolvedClient;
  Client? _ownedClient;
  TraitsClient? _ownedTraits;

  @override
  void initState() {
    super.initState();
    if (widget.clientOverride == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveClient());
    }
  }

  Future<void> _resolveClient() async {
    if (!mounted) return;
    Client? active;
    try {
      active = context.read<Client?>();
    } on Object {
      active = null;
    }
    if (active != null &&
        publishedHostKey(active.identity.host) ==
            publishedHostKey(widget.host)) {
      return;
    }
    try {
      final IdentityClient identities = context.read<IdentityClient>();
      Identity? identity;
      for (final Identity candidate in await identities.all()) {
        if (publishedHostKey(candidate.host) == publishedHostKey(widget.host)) {
          identity = candidate;
          break;
        }
      }
      if (identity == null || !mounted) return;
      final (
        TraitsClient traits,
        Client client,
      ) = await createClientForIdentity(
        identity: identity,
        storage: context.read<AppStorage>(),
        factory: context.read<ClientFactory>(),
        identities: identities,
      );
      if (!mounted) {
        client.dispose();
        traits.dispose();
        return;
      }
      setState(() {
        _ownedTraits = traits;
        _ownedClient = client;
        _resolvedClient = client;
      });
    } on Object {
      // No identity providers / dead source: read-only.
    }
  }

  @override
  void dispose() {
    _ownedClient?.dispose();
    _ownedTraits?.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final ({
      String? title,
      PublishedWorkKind? kind,
      StudioMedium? medium,
      bool nsfw,
    })?
    result = await showCreatorSourceEditDialog(
      context,
      currentTitle:
          _renamedTitle ?? publishedPostTitle(widget.post, widget.host),
      kind: _kind,
      medium: _mark?.medium,
      nsfw: effectivePublishedNsfw(mark: _mark, rating: widget.post.rating),
    );
    if (result == null || !mounted) return;
    final StudioRepository repo = widget.repository;
    await repo.setPublishedTitle(widget.host, widget.post.id, result.title);
    if (result.kind != null) {
      if (_kind != null && _kind != result.kind) {
        await removeSectionItemFromFolder(
          section: publishedFolderSection(_kind!),
          itemId: creatorSourceItemKey(widget.host, widget.post.id),
        );
      }
      await repo.setMark(
        widget.host,
        widget.post.id,
        result.kind!,
        nsfw: result.nsfw,
        medium: result.medium,
      );
      if (result.medium == null) {
        await repo.setMarkMedium(widget.host, widget.post.id, null);
      }
    }
    final List<PublishedWorkMark> marks = await repo.allPublishedMarks();
    if (!mounted) return;
    setState(() {
      _renamedTitle = result.title;
      _kind = result.kind ?? _kind;
      _mark = marks
          .where(
            (m) =>
                publishedHostKey(m.host) == publishedHostKey(widget.host) &&
                m.postId == widget.post.id,
          )
          .firstOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    Client? active;
    try {
      active = context.read<Client?>();
    } on Object {
      active = null;
    }
    final Client? client = widget.clientOverride ?? _resolvedClient ?? active;
    final bool matches =
        client != null &&
        publishedHostKey(client.identity.host) == publishedHostKey(widget.host);
    final String itemKey = creatorSourceItemKey(widget.host, widget.post.id);
    final Post post = (_renamedTitle?.trim().isNotEmpty ?? false)
        ? widget.post.copyWith(
            description: [
              _renamedTitle!.trim(),
              if (widget.post.description.trim().isNotEmpty)
                widget.post.description.trim(),
            ].join('\n\n'),
          )
        : widget.post;
    final CreatorDetailData data = CreatorDetailData(
      itemKey: itemKey,
      artistName: creatorArtistName(widget.post),
      publishedLink: true,
      synthetic: false,
      clientMatches: matches,
      onEdit: _edit,
      shareUrl: post.sources.firstOrNull,
      exportNotesSection: () => creatorNotesExportSection(
        context,
        repository: widget.repository,
        itemKey: itemKey,
      ),
      notesBuilder: (_) =>
          CreatorNotesSection(repository: widget.repository, itemKey: itemKey),
      fromArtistBuilder: (_) => CreatorFromArtistSection(
        repository: widget.repository,
        itemKey: itemKey,
        post: post,
        showRecommendations: matches,
      ),
      relationshipBuilder: _kind == null
          ? (_) => const SizedBox.shrink()
          : (_) => CreatorFolderRelationshipSection(
              kind: _kind!,
              folderItemId: itemKey,
              repository: widget.repository,
            ),
      poolBuilder: _kind == null
          ? (_) => const SizedBox.shrink()
          : (_) => CreatorFolderPoolSection(
              kind: _kind!,
              folderItemId: itemKey,
              repository: widget.repository,
            ),
    );
    if (widget.fullscreenOnly) {
      return _creatorFullscreenShell(context, post: post, client: client);
    }
    return _creatorDetailShell(
      context,
      post: post,
      data: data,
      client: client,
      onTapImage: widget.onTapImage,
    );
  }
}

Widget _creatorDetailShell(
  BuildContext context, {
  required Post post,
  required CreatorDetailData data,
  required Client? client,
  VoidCallback? onTapImage,
}) {
  final int? cacheSize = context.read<ImageCacheSize?>()?.size;
  final PostFilter? filter = context.read<PostFilter?>();
  return ImageCacheSizeProvider(
    size: cacheSize,
    child: PostRouteScope(
      params: null,
      filter: filter,
      client: client,
      child: CreatorDetailScope(
        data: data,
        child: PostDetail(post: post, onTapImage: onTapImage),
      ),
    ),
  );
}

/// §467: fullscreen media of one Creator element inside the
/// fullscreen gallery, keeping its source client in scope.
Widget _creatorFullscreenShell(
  BuildContext context, {
  required Post post,
  required Client? client,
}) {
  final int? cacheSize = context.read<ImageCacheSize?>()?.size;
  final PostFilter? filter = context.read<PostFilter?>();
  return ImageCacheSizeProvider(
    size: cacheSize,
    child: PostRouteScope(
      params: null,
      filter: filter,
      client: client,
      child: PostFullscreen(post: post),
    ),
  );
}

/// Edit Creator metadata of a marked source post: local
/// rename, category, medium, NSFW. The source post itself is
/// never touched.
Future<
  ({String? title, PublishedWorkKind? kind, StudioMedium? medium, bool nsfw})?
>
showCreatorSourceEditDialog(
  BuildContext context, {
  required String currentTitle,
  PublishedWorkKind? kind,
  StudioMedium? medium,
  bool nsfw = false,
}) {
  final TextEditingController controller = TextEditingController(
    text: currentTitle,
  );
  PublishedWorkKind? selectedKind = kind;
  StudioMedium? selectedMedium = medium;
  bool selectedNsfw = nsfw;
  return showDialog<
    ({String? title, PublishedWorkKind? kind, StudioMedium? medium, bool nsfw})
  >(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(context.tr('Edit Creator element')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<PublishedWorkKind?>(
                initialValue: selectedKind,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  DropdownMenuItem<PublishedWorkKind?>(
                    value: null,
                    child: Text(context.tr('Uncategorized')),
                  ),
                  if (kind != null && kind.isCustom)
                    DropdownMenuItem<PublishedWorkKind?>(
                      value: kind,
                      child: Text(kind.label),
                    ),
                  for (final PublishedWorkKind k in PublishedWorkKind.values)
                    DropdownMenuItem<PublishedWorkKind?>(
                      value: k,
                      child: Text(k.label),
                    ),
                ],
                onChanged: (value) => setState(() => selectedKind = value),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<StudioMedium?>(
                initialValue: selectedMedium,
                decoration: const InputDecoration(labelText: 'Medium'),
                items: [
                  DropdownMenuItem<StudioMedium?>(
                    value: null,
                    child: Text(context.tr('No medium')),
                  ),
                  for (final StudioMedium m in StudioMedium.values)
                    DropdownMenuItem<StudioMedium?>(
                      value: m,
                      child: Text(m.label),
                    ),
                ],
                onChanged: (value) => setState(() => selectedMedium = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('NSFW'),
                value: selectedNsfw,
                onChanged: (value) => setState(() => selectedNsfw = value),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((
              title: controller.text.trim().isEmpty
                  ? null
                  : controller.text.trim(),
              kind: selectedKind,
              medium: selectedMedium,
              nsfw: selectedNsfw,
            )),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    ),
  );
}

/// §409 Notes instead of Comments.
class CreatorNotesSection extends StatefulWidget {
  const CreatorNotesSection({
    super.key,
    required this.repository,
    required this.itemKey,
    this.manualId,
  });

  final StudioRepository repository;
  final String itemKey;
  final int? manualId;

  @override
  State<CreatorNotesSection> createState() => _CreatorNotesSectionState();
}

class _CreatorNotesSectionState extends State<CreatorNotesSection> {
  late Future<List<StudioNote>> _future = _load();

  Future<List<StudioNote>> _load() async => creatorNotesFor(
    await widget.repository.allNotes(),
    widget.itemKey,
    manualId: widget.manualId,
  );

  @override
  void initState() {
    super.initState();
    StudioRepository.notesVersion.addListener(_refresh);
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.notesVersion.removeListener(_refresh);
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() => _future = _load());
  }

  Future<void> _newNote() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          initialType: StudioNoteType.note,
          initialLinks: [
            creatorNoteLink(widget.itemKey, manualId: widget.manualId),
          ],
        ),
      ),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Notes'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: _newNote,
              icon: const Icon(Icons.add),
              label: Text(context.tr('New note')),
            ),
          ],
        ),
        FutureBuilder<List<StudioNote>>(
          future: _future,
          builder: (context, snapshot) {
            final List<StudioNote> notes = snapshot.data ?? const [];
            if (notes.isEmpty) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(context.tr('No notes yet for this element.')),
              );
            }
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.9,
              ),
              itemCount: notes.length,
              itemBuilder: (context, index) => NoteCard(
                note: notes[index],
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => NoteEditorPage(note: notes[index]),
                    ),
                  );
                  _refresh();
                },
              ),
            );
          },
        ),
        const Divider(),
      ],
    );
  }
}

/// §409 From the artist + references: add existing or create
/// new references for this Creator element; real artist
/// recommendations only for a published post on its own
/// source (never faked for a manual file).
class CreatorFromArtistSection extends StatefulWidget {
  const CreatorFromArtistSection({
    super.key,
    required this.repository,
    required this.itemKey,
    required this.post,
    required this.showRecommendations,
  });

  final StudioRepository repository;
  final String itemKey;
  final Post post;
  final bool showRecommendations;

  @override
  State<CreatorFromArtistSection> createState() =>
      _CreatorFromArtistSectionState();
}

class _CreatorFromArtistSectionState extends State<CreatorFromArtistSection> {
  late Future<List<StudioReference>> _future = _load();

  Future<List<StudioReference>> _load() async => creatorReferences(
    await widget.repository.allReferences(),
    widget.itemKey,
  );

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('From the artist'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ReferencePickerPage(creatorItemKey: widget.itemKey),
                  ),
                );
                _refresh();
              },
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(context.tr('Add references')),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ReferenceEditorPage(creatorItemKey: widget.itemKey),
                  ),
                );
                _refresh();
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('Create new')),
            ),
          ],
        ),
        FutureBuilder<List<StudioReference>>(
          future: _future,
          builder: (context, snapshot) {
            final List<StudioReference> references = snapshot.data ?? const [];
            if (references.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.85,
                ),
                itemCount: references.length,
                itemBuilder: (context, index) {
                  final StudioReference reference = references[index];
                  final String? thumb =
                      reference.thumbnailPath ??
                      (isOpenableReferencePath(reference.path) &&
                              isDirectImageUrl(reference.path)
                          ? reference.path
                          : null);
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ReferenceViewerPage(reference: reference),
                        ),
                      ),
                      onLongPress: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                ReferenceEditorPage(reference: reference),
                          ),
                        );
                        _refresh();
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: thumb == null
                                ? const Center(
                                    child: Icon(Icons.image_outlined, size: 36),
                                  )
                                : Image.network(
                                    thumb,
                                    fit: BoxFit.cover,
                                    headers: mediaHttpHeaders(thumb),
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        size: 36,
                                      ),
                                    ),
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              reference.title.isEmpty
                                  ? 'Reference'
                                  : reference.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
        if (widget.showRecommendations)
          ArtistRecommendations(post: widget.post),
        const Divider(),
      ],
    );
  }
}

Future<SectionFolder?> _creatorFolderOf(
  PublishedWorkKind kind,
  String folderItemId,
) async {
  final List<SectionFolder> folders = await SectionFoldersStore.all();
  return folders
      .where(
        (folder) =>
            folder.section == publishedFolderSection(kind) &&
            folder.itemIds.contains(folderItemId),
      )
      .firstOrNull;
}

/// §419: one folder element resolved to its real title and
/// thumbnail. Folder item ids are internal (`999`,
/// `post:host:123`) and must never paint: Children showed
/// the raw id with a generic icon (Okami capture).
class _CreatorFolderChild {
  const _CreatorFolderChild({
    required this.title,
    this.thumbnailUrl,
    this.cover,
    this.localImagePath,
    this.entry,
    this.post,
    this.host,
  });

  final String title;
  final String? thumbnailUrl;
  final NoteImage? cover;
  final String? localImagePath;
  final ManualPublishedWork? entry;
  final Post? post;
  final String? host;

  bool get hasThumbnail =>
      cover != null ||
      (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) ||
      (localImagePath != null && localImagePath!.isNotEmpty);
}

Future<_CreatorFolderChild?> _resolveCreatorFolderChild({
  required String itemId,
  required StudioRepository repository,
  required bool hideNsfw,
  required IdentityClient? identities,
  required AppStorage? storage,
  required ClientFactory? factory,
}) async {
  final int? manualId = int.tryParse(itemId);
  if (manualId != null) {
    final ManualPublishedWork? entry = await repository.getManualPublished(
      manualId,
    );
    if (entry == null) return null;
    if (hideNsfw && entry.nsfw) return null;
    String? localImagePath;
    if (entry.cover == null &&
        (entry.thumbnailUrl == null ||
            manualThumbnailIsMediaFile(entry.thumbnailUrl)) &&
        entry.localFile != null &&
        entry.localFile!.isNotEmpty) {
      final File? file = await repository.localManualFile(entry.localFile!);
      if (file != null) {
        localImagePath = entry.contentType == 'image'
            ? file.path
            : await saveEmbeddedMediaCover(
                file.path,
                video: entry.contentType == 'video',
              );
      }
    }
    final String? thumb =
        entry.thumbnailUrl != null &&
            !manualThumbnailIsMediaFile(entry.thumbnailUrl)
        ? entry.thumbnailUrl
        : (entry.url.isNotEmpty && isDirectImageUrl(entry.url)
              ? entry.url
              : null);
    return _CreatorFolderChild(
      title: entry.title.trim().isEmpty ? entry.kind.label : entry.title,
      thumbnailUrl: thumb,
      cover: entry.cover,
      localImagePath: localImagePath,
      entry: entry,
    );
  }
  if (itemId.startsWith('post:')) {
    final int split = itemId.lastIndexOf(':');
    final String host = itemId.substring(5, split);
    final int? postId = int.tryParse(itemId.substring(split + 1));
    if (host.isEmpty || postId == null) return null;
    // Real post through the saved identity on that host;
    // no identity/failure keeps an honest host label, never
    // the raw folder/post id.
    if (identities == null || storage == null || factory == null) {
      return _CreatorFolderChild(title: 'Published work · $host');
    }
    try {
      Identity? identity;
      for (final Identity candidate in await identities.all()) {
        if (publishedHostKey(candidate.host) == publishedHostKey(host)) {
          identity = candidate;
          break;
        }
      }
      if (identity == null) {
        return _CreatorFolderChild(title: 'Published work · $host');
      }
      final (
        TraitsClient traits,
        Client client,
      ) = await createClientForIdentity(
        identity: identity,
        storage: storage,
        factory: factory,
        identities: identities,
      );
      try {
        final Post post = await client.posts.get(id: postId);
        if (hideNsfw && post.rating != Rating.s) return null;
        return _CreatorFolderChild(
          title: publishedPostTitle(post, host),
          thumbnailUrl:
              manualPostThumbnailUrl(post) ??
              (post.file != null && isDirectImageUrl(post.file!)
                  ? post.file
                  : null),
          post: post,
          host: host,
        );
      } finally {
        client.dispose();
        traits.dispose();
      }
    } on Object {
      return _CreatorFolderChild(title: 'Published work · $host');
    }
  }
  return null;
}

Future<({SectionFolder folder, List<_CreatorFolderChild> children})?>
_loadCreatorFolder(
  BuildContext context, {
  required PublishedWorkKind kind,
  required String folderItemId,
  required StudioRepository repository,
}) async {
  bool hideNsfw = false;
  IdentityClient? identities;
  AppStorage? storage;
  ClientFactory? factory;
  try {
    hideNsfw = context.read<Settings>().hideNsfwPublished.value;
  } on Object {
    hideNsfw = false;
  }
  try {
    identities = context.read<IdentityClient>();
    storage = context.read<AppStorage>();
    factory = context.read<ClientFactory>();
  } on Object {
    identities = null;
    storage = null;
    factory = null;
  }
  final SectionFolder? folder = await _creatorFolderOf(kind, folderItemId);
  if (folder == null) return null;
  final List<_CreatorFolderChild> children = [];
  for (final String id in folder.itemIds) {
    if (id == folderItemId) continue;
    final _CreatorFolderChild? child = await _resolveCreatorFolderChild(
      itemId: id,
      repository: repository,
      hideNsfw: hideNsfw,
      identities: identities,
      storage: storage,
      factory: factory,
    );
    if (child != null) children.add(child);
  }
  return (folder: folder, children: children);
}

Widget _creatorChildThumbnail(_CreatorFolderChild? child) {
  if (child?.cover != null) {
    return CoverImage(image: child!.cover!, interactive: false);
  }
  if (child?.localImagePath != null && child!.localImagePath!.isNotEmpty) {
    return Image.file(
      File(child.localImagePath!),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          const Center(child: Icon(Icons.image_outlined, size: 32)),
    );
  }
  if (child?.thumbnailUrl != null && child!.thumbnailUrl!.isNotEmpty) {
    return Image.network(
      child.thumbnailUrl!,
      fit: BoxFit.cover,
      headers: mediaHttpHeaders(child.thumbnailUrl!),
      errorBuilder: (_, _, _) =>
          const Center(child: Icon(Icons.broken_image_outlined, size: 32)),
    );
  }
  return const Center(child: Icon(Icons.folder_outlined, size: 32));
}

/// §409 Parent/Children only inside a Creator folder:
/// Parent is the folder, Children are its other elements.
/// §419: real thumbnails/titles, never folder/post ids.
class CreatorFolderRelationshipSection extends StatefulWidget {
  const CreatorFolderRelationshipSection({
    super.key,
    required this.kind,
    required this.folderItemId,
    required this.repository,
  });

  final PublishedWorkKind kind;
  final String folderItemId;
  final StudioRepository repository;

  @override
  State<CreatorFolderRelationshipSection> createState() =>
      _CreatorFolderRelationshipSectionState();
}

class _CreatorFolderRelationshipSectionState
    extends State<CreatorFolderRelationshipSection> {
  late Future<({SectionFolder folder, List<_CreatorFolderChild> children})?>
  _future;

  @override
  void initState() {
    super.initState();
    SectionFoldersStore.version.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future = _loadCreatorFolder(
      context,
      kind: widget.kind,
      folderItemId: widget.folderItemId,
      repository: widget.repository,
    );
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(
        () => _future = _loadCreatorFolder(
          context,
          kind: widget.kind,
          folderItemId: widget.folderItemId,
          repository: widget.repository,
        ),
      );
    }
  }

  void _openFolder(SectionFolder folder) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SectionFoldersPage(
          section: folder.section,
          label: folder.title,
          parentId: folder.id,
        ),
      ),
    );
  }

  void _openChild(_CreatorFolderChild child, SectionFolder folder) {
    if (child.entry != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CreatorManualDetailPage(
            entry: child.entry!,
            repository: widget.repository,
          ),
        ),
      );
    } else if (child.post != null && child.host != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _CreatorSourceDetailPage(
            host: child.host!,
            post: child.post!,
            repository: widget.repository,
            kind: widget.kind,
          ),
        ),
      );
    } else {
      _openFolder(folder);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
      ({SectionFolder folder, List<_CreatorFolderChild> children})?
    >(
      future: _future,
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        if (loaded == null) return const SizedBox.shrink();
        final SectionFolder folder = loaded.folder;
        final List<_CreatorFolderChild> children = loaded.children;
        final _CreatorFolderChild? firstThumb = children
            .where((child) => child.hasThumbnail)
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('Parent'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: SizedBox(
                  width: 48,
                  height: 48,
                  child: folder.cover != null
                      ? CoverImage(image: folder.cover!, interactive: false)
                      : _creatorChildThumbnail(firstThumb),
                ),
                title: Text(folder.title),
                subtitle: Text(widget.kind.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openFolder(folder),
              ),
            ),
            if (children.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                context.tr('Children'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1,
                ),
                itemCount: children.length,
                itemBuilder: (context, index) {
                  final _CreatorFolderChild child = children[index];
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _openChild(child, folder),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _creatorChildThumbnail(child),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.55),
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                child.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            const Divider(),
          ],
        );
      },
    );
  }
}

/// §409 Pool is the Creator folder the element is filed in.
/// §419: leading thumbnail is the folder cover or the first
/// element's real thumbnail, never a bare folder icon when
/// an element image exists.
class CreatorFolderPoolSection extends StatefulWidget {
  const CreatorFolderPoolSection({
    super.key,
    required this.kind,
    required this.folderItemId,
    required this.repository,
  });

  final PublishedWorkKind kind;
  final String folderItemId;
  final StudioRepository repository;

  @override
  State<CreatorFolderPoolSection> createState() =>
      _CreatorFolderPoolSectionState();
}

class _CreatorFolderPoolSectionState extends State<CreatorFolderPoolSection> {
  late Future<({SectionFolder folder, List<_CreatorFolderChild> children})?>
  _future;

  @override
  void initState() {
    super.initState();
    SectionFoldersStore.version.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future = _loadCreatorFolder(
      context,
      kind: widget.kind,
      folderItemId: widget.folderItemId,
      repository: widget.repository,
    );
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(
        () => _future = _loadCreatorFolder(
          context,
          kind: widget.kind,
          folderItemId: widget.folderItemId,
          repository: widget.repository,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
      ({SectionFolder folder, List<_CreatorFolderChild> children})?
    >(
      future: _future,
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        if (loaded == null) return const SizedBox.shrink();
        final SectionFolder folder = loaded.folder;
        final _CreatorFolderChild? firstThumb = loaded.children
            .where((child) => child.hasThumbnail)
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pool', style: Theme.of(context).textTheme.titleMedium),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: SizedBox(
                  width: 48,
                  height: 48,
                  child: folder.cover != null
                      ? CoverImage(image: folder.cover!, interactive: false)
                      : _creatorChildThumbnail(firstThumb),
                ),
                title: Text(folder.title),
                subtitle: Text(
                  '${folder.itemIds.length} elements · ${widget.kind.label}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SectionFoldersPage(
                      section: folder.section,
                      label: folder.title,
                      parentId: folder.id,
                    ),
                  ),
                ),
              ),
            ),
            const Divider(),
          ],
        );
      },
    );
  }
}

/// Manual metadata Gallery has no slot for, kept below the
/// Gallery sections so nothing is lost in the move (§409).
class _CreatorManualExtra extends StatelessWidget {
  const _CreatorManualExtra({
    required this.entry,
    required this.repository,
    required this.onDelete,
  });

  final ManualPublishedWork entry;
  final StudioRepository repository;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final List<String> links = {
      if (entry.url.isNotEmpty) entry.url,
      ...entry.publicationLinks.where((l) => l.isNotEmpty),
    }.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            entry.kind.label,
            entry.contentType,
            if (entry.medium != null) entry.medium!.label,
            if (entry.uploadDate != null)
              formatManualUploadDate(entry.uploadDate!),
            if (entry.nsfw) 'NSFW',
          ].join(' • '),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (entry.requesterName?.trim().isNotEmpty ?? false)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Requested by ${entry.requesterName!.trim()}'),
          ),
        if (entry.id != null)
          FutureBuilder<List<DepictedCharacter>>(
            future: repository.depictedCharactersForManual(entry.id!),
            builder: (context, snapshot) {
              final List<DepictedCharacter> characters =
                  snapshot.data ?? const [];
              if (characters.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Depicted characters'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.8,
                        ),
                    itemCount: characters.length,
                    itemBuilder: (context, index) {
                      final DepictedCharacter character = characters[index];
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DepictedCharacterAvatar(
                            repository: repository,
                            character: character,
                            radius: 36,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            character.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                          Text(
                            character.franchise.isEmpty
                                ? character.kind.label
                                : character.franchise,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        if (links.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            context.tr('Published at'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final String link in links)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => openInlineLink(context, link),
            ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
          label: Text(context.tr('Delete')),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

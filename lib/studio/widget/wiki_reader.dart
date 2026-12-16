import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Opens a tag's wiki page in the reader ("Watch in wiki" —
/// the tag info actions): resolves the tag against the current
/// gallery source's wiki ([resolveTagWikiArticle] — the e621
/// wiki for e621/blep.art, the Philomena tag description for
/// Philomena hosts, WikiFur + Wikipedia as fallback) and pushes
/// [WikiReaderPage]. When the host has no wiki page for the
/// tag, a short message instead — never a browser, never a
/// crash.
Future<void> openTagWikiPage(
  BuildContext context, {
  required String tag,
  // The fallback-search client (a test seam; production
  // passes nothing and gets a real client).
  WikiClient? wikiClient,
}) async {
  final Client client = context.read<Client>();
  final WikiArticle? article = await resolveTagWikiArticle(
    host: client.host,
    tag: tag,
    tagClient: client.tags,
    wikiClient: wikiClient,
    e621Client: client.wikis,
  );
  if (!context.mounted) return;
  if (article == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('No wiki page for this tag'))),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (context) => WikiReaderPage(article: article)),
  );
}

/// The studio repository for the offline fallback, when the
/// widget tree provides one ([AppStorage]). Null in a bare
/// context — the reader still renders, just without the saved
/// copy (same pattern as [FeedItemCard]).
StudioRepository? _maybeStudioRepository(BuildContext context) {
  try {
    return StudioRepository(database: context.read<AppStorage>().sqlite);
  } on Object catch (_) {
    return null;
  }
}

/// The in-app wiki reader (Part C): a wiki article as journal
/// blocks — no browser, no WebView.
///
/// - The app bar carries the title plus the same heart and "+"
///   as the feed reader ([FeedItemActions] on a synthetic
///   [FeedItem] — link = article URL, feedTitle = wiki name —
///   so liking, Watch Later, Mark as read, Edit tags and notes
///   and Download all work like feed items, with the mark key
///   = article URL).
/// - The first CONTENT image is a 16:9 header (same as the
///   Journal cards); logo / social-icon / button images never
///   become it (see [WikiArticle.headerImageUrl]).
/// - The article body renders in [BlockListView] (headings,
///   tables, images, links — the shared block engine).
/// - Offline: when the live fetch fails or returns nothing,
///   the reader falls back to the downloaded copy
///   ([FeedMark.content] — the blocks JSON stored by Download)
///   and says so, instead of showing an error.
///
/// Built two ways: [WikiReaderPage.new] with an already-loaded
/// [WikiArticle] (the wiki search, a saved article), or
/// [WikiReaderPage.load] with a [loader] that fetches one (the
/// "Watch in wiki" tag resolution).
class WikiReaderPage extends StatefulWidget {
  const WikiReaderPage({
    super.key,
    required this.article,
    this.postSectionsLoader,
  }) : loader = null,
       title = '',
       wikiName = '',
       articleUrl = '';

  const WikiReaderPage.load({
    super.key,
    required this.title,
    required this.wikiName,
    required this.articleUrl,
    required this.loader,
    this.postSectionsLoader,
  }) : article = null;

  /// The loaded article, when the caller already has it.
  final WikiArticle? article;

  /// The loader, when the article still has to be fetched.
  final Future<WikiArticle?> Function()? loader;

  /// The title, wiki name and article URL — the app bar while
  /// the loader runs, and the mark key for the offline lookup.
  final String title;

  final String wikiName;

  final String articleUrl;

  /// Test seam for example/recent post sections.
  final Future<({List<Post> examples, List<Post> recent})> Function(
    WikiArticle article,
  )?
  postSectionsLoader;

  @override
  State<WikiReaderPage> createState() => _WikiReaderPageState();
}

class _WikiReaderPageState extends State<WikiReaderPage> {
  WikiArticle? _article;

  bool _loading = false;

  String? _error;

  /// True when the shown article is the downloaded copy, not
  /// the live fetch (the banner says so).
  bool _offline = false;

  int _urbanPage = 1;

  bool _loadingMore = false;

  bool _urbanExhausted = false;

  Future<({List<Post> examples, List<Post> recent})>? _postSections;

  String? _resolvedCover;

  @override
  void initState() {
    super.initState();
    if (widget.article != null) {
      _article = widget.article;
      _startPostSections(widget.article!);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final Future<WikiArticle?> Function()? loader = widget.loader;
    WikiArticle? article;
    if (loader != null) {
      try {
        article = await loader();
      } on Object catch (_) {
        article = null;
      }
    }
    if (!mounted) return;
    if (article != null) {
      setState(() {
        _article = article;
        _loading = false;
      });
      _startPostSections(article);
      return;
    }
    // The live fetch failed or found nothing — the downloaded
    // copy, when there is one, renders instead of an error.
    final WikiArticle? saved = await _loadSavedArticle();
    if (!mounted) return;
    if (saved != null) {
      setState(() {
        _article = saved;
        _offline = true;
        _loading = false;
      });
      _startPostSections(saved);
      return;
    }
    setState(() {
      _error = 'No wiki page for this tag — or it could not be loaded.';
      _loading = false;
    });
  }

  void _startPostSections(WikiArticle article) {
    if (article.sourceKind != 'e621' && article.sourceKind != 'philomena') {
      return;
    }
    if ((article.tag == null || article.tag!.isEmpty) &&
        article.examplePostIds.isEmpty) {
      return;
    }
    final Future<({List<Post> examples, List<Post> recent})> future =
        widget.postSectionsLoader?.call(article) ??
        fetchWikiPostSections(
          sourceKind: article.sourceKind,
          sourceHost: article.sourceHost,
          examplePostIds: article.examplePostIds,
          tag: article.tag,
        );
    _postSections = future;
    future.then((sections) {
      if (!mounted) return;
      final String? cover = wikiCoverUrlFromPosts([
        ...sections.examples,
        ...sections.recent,
      ]);
      if (cover != null && cover != _resolvedCover) {
        setState(() => _resolvedCover = cover);
      }
    });
  }

  /// The downloaded copy of this article, when one exists: the
  /// mark's stored blocks JSON ([FeedMark.content]) as an
  /// article. Null when nothing was downloaded or the stored
  /// content parses to no blocks.
  Future<WikiArticle?> _loadSavedArticle() async {
    final StudioRepository? repository = _maybeStudioRepository(context);
    if (repository == null) return null;
    final FeedMark? mark = await repository.getFeedMark(widget.articleUrl);
    if (mark == null || !mark.saved) return null;
    return wikiArticleFromStoredContent(
      mark.content,
      fallbackTitle: widget.title,
      fallbackWikiName: widget.wikiName,
      fallbackArticleUrl: widget.articleUrl,
    );
  }

  Future<void> _loadMoreUrban(WikiArticle article) async {
    final String term = article.tag ?? article.title;
    setState(() => _loadingMore = true);
    try {
      final WikiArticle? next = await UrbanDictionaryClient().fetchArticle(
        term,
        page: _urbanPage + 1,
      );
      if (!mounted) return;
      if (next == null || next.blocks.isEmpty) {
        setState(() {
          _urbanExhausted = true;
          _loadingMore = false;
        });
        return;
      }
      setState(() {
        _urbanPage += 1;
        _article = article.copyWith(
          blocks: [...article.blocks, ...next.blocks],
        );
        _loadingMore = false;
      });
    } on Object catch (_) {
      if (!mounted) return;
      setState(() {
        _urbanExhausted = true;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final WikiArticle? article = _article;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            article?.title ?? widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (article != null)
              FeedItemActions(
                key: ValueKey(article.articleUrl),
                item: FeedItem(
                  title: article.title,
                  link: article.articleUrl,
                  feedTitle: article.wikiName,
                  feedUrl: article.articleUrl,
                  imageUrl:
                      article.headerImageBlock?.imageValue ??
                      _resolvedCover ??
                      article.coverImageUrl,
                ),
                direction: Axis.horizontal,
                // The download snapshot: the article's blocks
                // JSON — the reader renders the stored blocks
                // offline (see [_loadSavedArticle]).
                downloadCategory: DownloadCategory.wikis,
                contentSnapshot: () => wikiArticleToStoredJson(
                  article.copyWith(
                    coverImageUrl: _resolvedCover ?? article.coverImageUrl,
                  ),
                ),
                // §495: Share/Export in the "+" carry the
                // complete article (every block and image,
                // its tag, the sanitized original link),
                // not only title + wiki name + cover.
                shareBody: journalBlocksExportBody(article.blocks),
                shareImageUrls: journalBlocksExportImages(
                  article.blocks,
                  extra: [
                    article.headerImageBlock?.imageValue,
                    _resolvedCover,
                    article.coverImageUrl,
                  ],
                ),
                shareTags: [
                  if (article.tag != null && article.tag!.trim().isNotEmpty)
                    article.tag!.trim(),
                ],
                shareUrl: shareableOriginalUrl(article.articleUrl),
              ),
            if (widget.articleUrl.isNotEmpty)
              BrowseCopyLinkActions(url: widget.articleUrl),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        ),
      ),
      // The drawer keeps the menu button (☰) on this pushed
      // page too, next to the back button — the menu is
      // reachable from every section instead of the back arrow
      // replacing it.
      drawer: routerDrawerFor(context),
      body: _body(context, article),
    );
  }

  Widget _body(BuildContext context, WikiArticle? article) {
    if (_loading && article == null) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (article == null) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Text(_error ?? 'Could not load this article'),
        action: Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: Text(context.tr('Retry')),
            ),
          ],
        ),
      );
    }
    final String? headerImage =
        article.headerImageBlock?.imageValue ??
        _resolvedCover ??
        article.coverImageUrl;
    final JournalBlock? headerBlock = article.headerImageBlock;
    return LimitedWidthLayout.builder(
      builder: (context) => SingleChildScrollView(
        padding: LimitedWidthLayout.of(
          context,
        ).padding.add(defaultActionListPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_offline)
              Card(
                child: ListTile(
                  leading: Icon(Icons.download),
                  title: Text(context.tr('Offline copy')),
                  subtitle: Text(
                    context.tr(
                      'The live article could not be loaded — showing the downloaded copy.',
                    ),
                  ),
                ),
              ),
            if (headerImage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: InkWell(
                    onTap: () => openMediaViewer(
                      context,
                      imageUrl: headerImage,
                      caption: headerBlock?.imageCaption ?? article.title,
                      referer: headerBlock?.imageReferer ?? article.articleUrl,
                      title: context.tr('Image'),
                    ),
                    child: CachedNetworkImage(
                      imageUrl: headerImage,
                      httpHeaders: mediaHttpHeaders(
                        headerImage,
                        referer:
                            headerBlock?.imageReferer ?? article.articleUrl,
                      ),
                      fit: BoxFit.cover,
                      cacheManager: context.read<BaseCacheManager>(),
                      placeholder: (context, url) =>
                          const Center(child: HexagonalLoadingIndicator()),
                      errorWidget: (context, url, error) => ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_not_supported, size: 48),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                const Icon(Icons.menu_book, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    article.wikiName,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            BlockListView(
              blocks: article.blocks,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
            ),
            if (_postSections != null)
              _WikiPostSections(article: article, future: _postSections!),
            if (article.sourceKind == 'urban-dictionary' && !_urbanExhausted)
              AutoLoadMoreFooter(
                onLoadMore: () => _loadMoreUrban(article),
                loading: _loadingMore,
              ),
          ],
        ),
      ),
    );
  }
}

class _WikiPostSections extends StatelessWidget {
  const _WikiPostSections({required this.article, required this.future});

  final WikiArticle article;
  final Future<({List<Post> examples, List<Post> recent})> future;

  String get _host =>
      article.sourceHost ??
      (article.sourceKind == 'philomena' ? 'derpibooru.org' : 'e621.net');

  Widget _grid(List<Post> posts) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: posts.length,
      itemBuilder: (context, index) {
        final Post post = posts[index];
        return PostImageTile(
          post: post,
          onTap: () => pushResolvedPostDetail(context, post),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final String tag = article.tag ?? '';
    return FutureBuilder<({List<Post> examples, List<Post> recent})>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: HexagonalLoadingIndicator()),
          );
        }
        final ({List<Post> examples, List<Post> recent}) data =
            snapshot.data ?? (examples: const <Post>[], recent: const <Post>[]);
        if (data.examples.isEmpty && data.recent.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.examples.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                context.tr('Example posts'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _grid(data.examples),
            ],
            if (data.recent.isNotEmpty) ...[
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('Recent posts'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (tag.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => ArtistGalleryPage(
                            host: _host,
                            artist: tag,
                            searchTags: tag,
                            pageUrl: article.sourceKind == 'philomena'
                                ? 'https://$_host/tags/${Uri.encodeComponent(tag)}'
                                : 'https://$_host/posts?tags=${Uri.encodeQueryComponent(tag)}',
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.grid_view),
                      label: Text(context.tr('View all')),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _grid(data.recent),
            ],
          ],
        );
      },
    );
  }
}

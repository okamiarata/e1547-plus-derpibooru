import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// The Gallery Wiki / Tags page (`/wiki`, drawer collections
/// group between Pools and Forum, viewer mode): the tag's ABOUT,
/// scoped to the CURRENT gallery source's wiki only — never the
/// general wikis.
///
/// - **e621 / blep.art**: the e621 wiki article for the tag
///   ([fetchE621WikiArticle] — resolved by tag name).
/// - **Philomena hosts**: the tag's description from the
///   Philomena API ([TagClient.philomenaTagInfo] — the API
///   exposes tag descriptions, so no wiki search is needed;
///   see [resolveTagWikiArticle] for the mapping decision).
/// - **Other hosts**: the WikiFur + Wikipedia fallback search
///   scoped to the tag.
///
/// Results use the shared wiki Card (cover, like, "+").
/// Below the search, a Saved section lists the downloaded
/// wikis for this source (saved marks whose key belongs to
/// this source's wiki — e621 wiki pages for e621-family
/// sources, wiki article links for the others).
class WikiTagsPage extends StatefulWidget {
  const WikiTagsPage({super.key, this.tagClient, this.wikiClient});

  /// Test seams: clients answering with fixtures instead of
  /// the network. Production passes nothing.
  final TagClient? tagClient;

  final WikiClient? wikiClient;

  @override
  State<WikiTagsPage> createState() => _WikiTagsPageState();
}

class _WikiTagsPageState extends State<WikiTagsPage> {
  final TextEditingController _searchController = TextEditingController();

  late final StudioRepository _studio = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  String _query = '';

  WikiArticle? _result;

  bool _loading = false;

  String? _error;

  List<FeedMark> _savedWikis = const [];

  @override
  void initState() {
    super.initState();
    _reloadSavedWikis();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isCurrent && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// The saved wikis for THIS source: an e621-family source
  /// shows saved e621 wiki pages; any other source shows saved
  /// wiki article links (the WikiFur / Wikipedia fallback
  /// articles downloaded from a tag lookup).
  Future<void> _reloadSavedWikis() async {
    final List<FeedMark> saved = await _studio.listSavedFeedMarks();
    if (!mounted) return;
    final Client client = context.read<Client>();
    final String host = client.host;
    setState(() {
      _savedWikis = saved.where((mark) {
        if (!isWikiArticleUrl(mark.key)) return false;
        if (isDanbooruUploadHost(host)) {
          return mark.key.contains('/wiki_pages/');
        }
        return true;
      }).toList();
    });
  }

  Future<void> _search() async {
    final String query = _query;
    if (query.isEmpty) {
      setState(() {
        _result = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final Client client = context.read<Client>();
    final WikiArticle? article = await resolveTagWikiArticle(
      host: client.host,
      tag: query,
      tagClient: widget.tagClient ?? client.tags,
      wikiClient: widget.wikiClient,
      e621Client: client.wikis,
    );
    if (!mounted) return;
    setState(() {
      _result = article;
      _error = article == null ? 'No wiki page for this tag.' : null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.read<Client>();
    final String host = client.host;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Wiki / Tags'))),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) => Column(
          children: [
            Padding(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText:
                      isBlueskyHost(host) ||
                          isPixivHost(host) ||
                          isRedditHost(host) ||
                          isAnthroArtHost(host) ||
                          isFursuitDbHost(host) ||
                          isReadOnlyCustomHostGalleryHost(host) ||
                          isWildDreamHost(host) ||
                          isSoFurryHost(host)
                      ? 'Search WikiFur / Wikipedia by tag'
                      : 'Search the $host wiki by tag',
                  border: const OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (value) {
                  setState(() => _query = value.trim());
                  _search();
                },
                onChanged: (value) {
                  if (value.trim().isEmpty && _query.isNotEmpty) {
                    setState(() => _query = '');
                    _search();
                  }
                },
              ),
            ),
            Expanded(
              child: ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  if (_loading)
                    const Center(child: HexagonalLoadingIndicator())
                  else if (_query.isEmpty)
                    _SearchHint(
                      icon: Icons.menu_book,
                      title: context.tr('Search the wiki by tag'),
                      body:
                          isBlueskyHost(host) ||
                              isPixivHost(host) ||
                              isRedditHost(host) ||
                              isAnthroArtHost(host) ||
                              isFursuitDbHost(host) ||
                              isReadOnlyCustomHostGalleryHost(host) ||
                              isWildDreamHost(host) ||
                              isSoFurryHost(host)
                          ? '${isRedditHost(host)
                                    ? 'Reddit'
                                    : isAnthroArtHost(host)
                                    ? 'anthro.art'
                                    : isSoFurryHost(host)
                                    ? 'SoFurry'
                                    : isWildDreamHost(host)
                                    ? 'WildDream'
                                    : isTailspaceHost(host)
                                    ? 'Tailspace'
                                    : isFurPicHost(host)
                                    ? 'FurPic'
                                    : isCustomHostGalleryHost(host)
                                    ? customHostDisplayName(host)
                                    : isFursuitDbHost(host)
                                    ? 'db.fursuit.me'
                                    : isPixivHost(host)
                                    ? 'Pixiv'
                                    : 'Bluesky'} has no wiki in the app: type a tag to read '
                                'its about from WikiFur or Wikipedia.'
                          : 'Type a tag to read its about — from the '
                                '$host wiki, not the general wikis.',
                    )
                  else if (_error != null)
                    IconMessage(
                      icon: const Icon(Icons.search_off),
                      title: Text(_error!),
                    )
                  else if (_result != null)
                    _WikiTagCard(article: _result!),
                  if (_savedWikis.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(context.tr('Saved'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    for (final FeedMark mark in _savedWikis)
                      FeedMarkCard(mark: mark),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One tag's about as the shared wiki Card: cover/hover from
/// the first example/recent post, clean excerpt, like and "+"
/// (Download stores the complete article for Saved).
class _WikiTagCard extends StatelessWidget {
  const _WikiTagCard({required this.article});

  final WikiArticle article;

  @override
  Widget build(BuildContext context) {
    return WikiArticleCard(
      title: article.title,
      wikiName: article.wikiName,
      url: article.articleUrl,
      summary: article.excerpt,
      imageUrl: article.headerImageUrl,
      sourceKind: article.sourceKind,
      sourceHost: article.sourceHost,
      tag: article.tag ?? article.title,
      examplePostIds: article.examplePostIds,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WikiReaderPage(article: article),
        ),
      ),
      contentSnapshotLoader: () async =>
          wikiArticleToStoredJson(await wikiArticleWithResolvedCover(article)),
    );
  }
}

class _SearchHint extends StatelessWidget {
  const _SearchHint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;

  final String title;

  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(fontSize: 20),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(body, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

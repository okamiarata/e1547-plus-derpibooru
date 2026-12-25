import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §719 (Okami 2026-12-19): Random works like the
/// MangaDex button (mangadex.org/title/random) — it
/// shows one manga at random, not a grid in random
/// order. Open goes to that manga's folder (volumes,
/// chapters); the shuffle button draws another.
/// Sources without a verified random route keep the
/// previous random-order grid, never a faked draw.
class MangaRandomPage extends StatefulWidget {
  const MangaRandomPage({super.key});

  @override
  State<MangaRandomPage> createState() => _MangaRandomPageState();
}

class _MangaRandomPageState extends State<MangaRandomPage> {
  Future<Post>? _post;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _post ??= _load();
  }

  Future<Post> _load() {
    final Client client = context.read<Client>();
    if (isNhentaiHost(client.identity.host)) {
      return client.posts.nhentaiRandomClient();
    }
    if (isMyGalleryHost(client.identity.host)) {
      return client.posts.myGalleryRandomClient();
    }
    return isToonkotsuHost(client.identity.host)
        ? client.posts.toonkotsuRandom()
        : client.posts.mangaDexRandom();
  }

  void _again() => setState(() => _post = _load());

  Future<void> _open(Post post) async {
    final Client client = context.read<Client>();
    final int? poolId = post.pools?.firstOrNull;
    if (poolId == null) {
      defaultPushPostDetail(context, post);
      return;
    }
    try {
      final Pool pool = await client.pools.get(id: poolId);
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => PoolPage(pool: pool)));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    if (!isMangaDexHost(client.identity.host) &&
        !isNhentaiHost(client.identity.host) &&
        !isMyGalleryHost(client.identity.host) &&
        !isToonkotsuHost(client.identity.host)) {
      return const PostsPage(params: PostParams(tags: 'order:random'));
    }
    return RouterDrawerEntry<MangaRandomPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Random')),
          actions: [
            IconButton(
              icon: const Icon(Icons.shuffle),
              tooltip: context.tr('Another random manga'),
              onPressed: _again,
            ),
          ],
        ),
        drawer: routerDrawerFor(context),
        body: FutureBuilder<Post>(
          future: _post,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${snapshot.error ?? context.tr('Nothing here yet.')}',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _again,
                        child: Text(context.tr('Try again')),
                      ),
                    ],
                  ),
                ),
              );
            }
            final Post post = snapshot.data!;
            final List<String> lines = post.description.split('\n');
            final String title = lines.first.trim();
            final String rest = lines.skip(1).join('\n').trim();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Center(
                  child: SizedBox(
                    width: 220,
                    height: 308,
                    child: MediaThumbImage(
                      url: post.preview ?? post.sample ?? '',
                      errorIcon: Icons.menu_book_outlined,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (rest.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(rest),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => _open(post),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(context.tr('Open')),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _again,
                  icon: const Icon(Icons.shuffle),
                  label: Text(context.tr('Another random manga')),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// §722/§858: History where the source has its own
/// (MangaDex local chapter history resolved through
/// the API, ToonKotsu /history).
class MangaHistoryPage extends StatefulWidget {
  const MangaHistoryPage({super.key});

  @override
  State<MangaHistoryPage> createState() => _MangaHistoryPageState();
}

class _MangaHistoryPageState extends State<MangaHistoryPage> {
  Future<List<Post>>? _posts;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _posts ??= context.read<Client>().posts.mangaHistory();
  }

  void _retry() {
    setState(() {
      _posts = context.read<Client>().posts.mangaHistory();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool mangaDex = isMangaDexHost(context.watch<Client>().identity.host);
    return RouterDrawerEntry<MangaHistoryPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(title: Text(context.tr('History'))),
        drawer: routerDrawerFor(context),
        body: FutureBuilder<List<Post>>(
          future: _posts,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${snapshot.error ?? context.tr('Nothing here yet.')}',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _retry,
                        child: Text(context.tr('Try again')),
                      ),
                    ],
                  ),
                ),
              );
            }
            final List<Post> posts = snapshot.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (mangaDex)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      context.tr(
                        'Chapters you read in FluffyHoofs, '
                        'newest first. MangaDex keeps '
                        'website history in that browser, '
                        'so it does not sync from the '
                        'account.',
                      ),
                    ),
                  ),
                Expanded(
                  child: TileLayout(
                    child: Builder(
                      builder: (context) => GridView.builder(
                        padding: const EdgeInsets.all(8),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: TileLayout.of(context).crossAxisCount,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: posts.length,
                        itemBuilder: (context, index) {
                          final Post post = posts[index];
                          // §858: chapter label + manga title,
                          // so two chapters of one manga are
                          // tellable apart in History.
                          final List<String> lines = post.description
                              .split('\n')
                              .map((line) => line.trim())
                              .where((line) => line.isNotEmpty)
                              .take(2)
                              .toList();
                          return InkWell(
                            onTap: () => defaultPushPostDetail(context, post),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: MediaThumbImage(
                                    url: post.preview ?? post.sample ?? '',
                                    errorIcon: Icons.menu_book_outlined,
                                  ),
                                ),
                                Text(
                                  lines.join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

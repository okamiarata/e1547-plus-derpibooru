import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:flutter/material.dart';

/// §714 (Okami 2026-12-19): Manga / Series Updates
/// is novedades — new chapters of followed manga.
/// Signed-in reads the MangaDex followed feed; guest
/// merges the local Library manga feeds. ToonKotsu
/// shows its local Library (no verified feed route).
class MangaFollowingPage extends StatefulWidget {
  const MangaFollowingPage({super.key});

  @override
  State<MangaFollowingPage> createState() => _MangaFollowingPageState();
}

class _MangaFollowingPageState extends State<MangaFollowingPage> {
  Future<List<Post>>? _posts;
  bool? _signedIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _posts ??= _load();
  }

  Future<List<Post>> _load() async {
    final Client client = context.read<Client>();
    final Settings settings = context.read<Settings>();
    if (isToonkotsuHost(client.identity.host)) {
      // §714 ToonKotsu Updates (/updates): newest
      // chapters of the local Library manga, merged.
      final List<Post> updates = [];
      for (final ToonkotsuLibraryRow row in toonkotsuLibraryRowsFor(
        ToonkotsuLibraryStatus.all,
        settings.toonkotsuLibraryLocalStatuses.value,
      ).take(20)) {
        final Post? manga = toonkotsuPostFromLibraryRow(row);
        if (manga == null) continue;
        try {
          final List<Post> chapters = await client.posts.page(
            page: 1,
            query: {'tags': 'pool:${toonkotsuPoolId(row.code)} order:pool'},
          );
          chapters.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          updates.addAll(chapters.take(3));
        } on Object {
          updates.add(manga);
        }
      }
      updates.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return updates.take(60).toList();
    }
    if (!isMangaDexHost(client.identity.host)) {
      // §1121: no verified updates feed for this
      // source; show its local Status manga, named as
      // such, never MangaDex followed chapters.
      return [
        for (final MangaLocalStatusRow row in mangaLocalStatusRowsFor(
          settings.mangaSourceLocalStatuses.value,
          host: client.identity.host,
        ))
          mangaLocalStatusPost(row),
      ];
    }
    // §789: a confirmed session whose access JWT aged
    // out is still the account, not guest — resolve
    // (renewing from the refresh token if needed)
    // before deciding.
    final String? bearer = await mangaDexResolveBearerToken(
      client.dio,
      client.identity.headers,
    );
    _signedIn = bearer != null;
    if (bearer == null) {
      return mangaDexLocalFollowingFeed(
        client.dio,
        localRows: settings.mangaLibraryLocalStatuses.value,
        preferredLanguage: mangaDexPreferred,
      );
    }
    final List<String> localRows = settings.mangaLibraryLocalStatuses.value;
    if (localRows.isNotEmpty) {
      settings.mangaLibraryLocalStatuses.value = await mangaDexSyncLocalLibrary(
        client.dio,
        localRows: localRows,
        bearerToken: bearer,
      );
    }
    return mangaDexFollowingFeed(
      client.dio,
      bearerToken: bearer,
      preferredLanguage: mangaDexPreferred,
    );
  }

  void _retry() => setState(() => _posts = _load());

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
    final bool mangaDex = isMangaDexHost(client.identity.host);
    final bool toonkotsu = isToonkotsuHost(client.identity.host);
    final bool guest =
        mangaDex &&
        !(_signedIn ??
            (mangaDexBearerToken(client.identity.headers) != null ||
                mangaDexRefreshToken(client.identity.headers) != null));
    return RouterDrawerEntry<MangaFollowingPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Updates')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.tr('Refresh'),
              onPressed: _retry,
            ),
          ],
        ),
        drawer: routerDrawerFor(context),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                context.tr(
                  toonkotsu
                      ? 'New chapters of your ToonKotsu Library manga.'
                      : mangaDex
                      ? guest
                            ? 'New chapters of your guest Library manga. Sign in to sync with your MangaDex account.'
                            : 'New chapters of the manga you follow on MangaDex.'
                      : 'Manga with a reading status in ${mangaSourceDisplayName(client.identity.host)} on this device. This source has no verified updates feed yet.',
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Post>>(
                future: _posts,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${snapshot.error}',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _retry,
                              child: Text(context.tr('Retry')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final List<Post> posts = snapshot.data ?? const [];
                  if (posts.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.tr(
                            mangaDex || toonkotsu
                                ? 'No novedades yet. Follow a manga or give it a reading status and its new chapters land here.'
                                : 'No ${mangaSourceDisplayName(client.identity.host)} manga with a reading status yet. Give one a status and it lands here; Bookmarks stay separate.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return TileLayout(
                    child: Builder(
                      builder: (context) => GridView.builder(
                        padding: const EdgeInsets.all(8),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: TileLayout.of(context).crossAxisCount,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: posts.length,
                        itemBuilder: (context, index) {
                          final Post post = posts[index];
                          final List<String> lines = post.description
                              .split('\n')
                              .where((line) => line.trim().isNotEmpty)
                              .toList();
                          return ElementTile(
                            cover: SizedBox.expand(
                              child: PostImageTile(
                                post: post,
                                fit: BoxFit.cover,
                                rectangular: true,
                                onTap: () => _open(post),
                              ),
                            ),
                            title: lines.firstOrNull ?? 'Chapter',
                            subtitle: [
                              if (lines.length > 1) lines[1],
                              post.createdAt.toIso8601String().split('T').first,
                            ].join(' · '),
                            sectionIcon: Icons.new_releases_outlined,
                            onTap: () => _open(post),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

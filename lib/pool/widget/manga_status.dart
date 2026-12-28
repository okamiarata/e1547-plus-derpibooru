import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:flutter/material.dart';

/// §714 (Okami 2026-12-19): Manga / Series Status is
/// the MangaDex Library — None, Reading, On Hold,
/// Dropped, Plan to read, Completed, Re-Reading —
/// never Bookmarks. Bookmarks keeps its own entry.
class MangaStatusPage extends StatefulWidget {
  const MangaStatusPage({super.key, this.initialToonkotsuStatus, this.title});

  /// §720: ToonKotsu Favourites opens this page on its
  /// Liked category (its Library likes), guest included.
  final ToonkotsuLibraryStatus? initialToonkotsuStatus;
  final String? title;

  @override
  State<MangaStatusPage> createState() => _MangaStatusPageState();
}

class _MangaStatusPageState extends State<MangaStatusPage> {
  MangaLibraryStatus _status = MangaLibraryStatus.reading;
  late ToonkotsuLibraryStatus _toonkotsuStatus =
      widget.initialToonkotsuStatus ?? ToonkotsuLibraryStatus.all;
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
      // §864 (HAR toonkotsu-status): signed in, the
      // account Library (tk:library doc) merges into
      // the local rows; guest/offline keep local.
      final String? accountRaw = customHostWebStorageSessionFromHeaders(
        client.identity.headers,
      )['tk:account'];
      final account = toonkotsuAccountFromStorage(accountRaw);
      if (account != null) {
        final List<String>? merged = await toonkotsuPullLibraryRows(
          client.dio,
          user: account.user,
          localRows: settings.toonkotsuLibraryLocalStatuses.value,
        );
        if (merged != null) {
          settings.toonkotsuLibraryLocalStatuses.value = merged;
        }
      }
      return [
        for (final ToonkotsuLibraryRow row in toonkotsuLibraryRowsFor(
          _toonkotsuStatus,
          settings.toonkotsuLibraryLocalStatuses.value,
        ))
          if (toonkotsuPostFromLibraryRow(row) case final Post post) post,
      ];
    }
    if (!isMangaDexHost(client.identity.host)) {
      // §1121: local status rows of the selected
      // source only; never MangaDex copy or sync.
      return [
        for (final MangaLocalStatusRow row in mangaLocalStatusRowsFor(
          settings.mangaSourceLocalStatuses.value,
          host: client.identity.host,
          status: _status,
        ))
          mangaLocalStatusPost(row),
      ];
    }
    // §789: confirmed session = account Library,
    // even when the access JWT aged out (renew from
    // the saved refresh token before calling guest).
    final String? bearer = await mangaDexResolveBearerToken(
      client.dio,
      client.identity.headers,
    );
    _signedIn = bearer != null;
    if (bearer == null) {
      // Guest usable: local Library, public covers.
      return mangaDexLocalLibraryPage(
        client.dio,
        status: _status,
        localRows: settings.mangaLibraryLocalStatuses.value,
        preferredLanguage: mangaDexPreferred,
      );
    }
    // On sign-in, guest-local choices upload first;
    // only failures stay local for the next try.
    final List<String> localRows = settings.mangaLibraryLocalStatuses.value;
    if (localRows.isNotEmpty) {
      settings.mangaLibraryLocalStatuses.value = await mangaDexSyncLocalLibrary(
        client.dio,
        localRows: localRows,
        bearerToken: bearer,
      );
    }
    return mangaDexLibraryPage(
      client.dio,
      status: _status,
      bearerToken: bearer,
      preferredLanguage: mangaDexPreferred,
    );
  }

  void _select(MangaLibraryStatus status) {
    if (status == _status) return;
    setState(() {
      _status = status;
      _posts = _load();
    });
  }

  void _selectToonkotsu(ToonkotsuLibraryStatus status) {
    if (status == _toonkotsuStatus) return;
    setState(() {
      _toonkotsuStatus = status;
      _posts = _load();
    });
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

  Future<void> _moveToonkotsu(Post post, ToonkotsuLibraryStatus status) async {
    setToonkotsuLibraryStatus(context, post: post, status: status);
    if (mounted) _retry();
  }

  Future<void> _move(Post post, MangaLibraryStatus status) async {
    final Client client = context.read<Client>();
    if (!isMangaDexHost(client.identity.host) &&
        !isToonkotsuHost(client.identity.host)) {
      setLocalMangaStatus(context, post: post, status: status);
      if (mounted) _retry();
      return;
    }
    final String? mangaId = mangaDexMangaIdForPost(post);
    if (mangaId == null) return;
    await setMangaLibraryStatus(context, mangaId: mangaId, status: status);
    if (mounted) _retry();
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final bool mangaDex = isMangaDexHost(client.identity.host);
    final bool toonkotsu = isToonkotsuHost(client.identity.host);
    return RouterDrawerEntry<MangaStatusPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr(widget.title ?? 'Status')),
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                context.tr(
                  toonkotsu
                      ? 'Your ToonKotsu Library on this device: All, Reading, Plan to read, Completed, Dropped and Liked.'
                      : mangaDex
                      ? !(_signedIn ??
                                (mangaDexBearerToken(client.identity.headers) !=
                                        null ||
                                    mangaDexRefreshToken(
                                          client.identity.headers,
                                        ) !=
                                        null))
                            ? 'Guest Library on this device. Sign in and it syncs to your MangaDex account.'
                            : 'Your MangaDex Library, by reading status.'
                      : 'Your ${mangaSourceDisplayName(client.identity.host)} reading status on this device. This source has no verified account Library sync, so nothing here is synced or faked.',
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: toonkotsu
                    ? [
                        for (final ToonkotsuLibraryStatus status
                            in ToonkotsuLibraryStatus.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(context.tr(status.label)),
                              selected: status == _toonkotsuStatus,
                              onSelected: (_) => _selectToonkotsu(status),
                            ),
                          ),
                      ]
                    : [
                        for (final MangaLibraryStatus status
                            in MangaLibraryStatus.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(context.tr(status.label)),
                              selected: status == _status,
                              onSelected: (_) => _select(status),
                            ),
                          ),
                      ],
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
                            toonkotsu
                                ? 'Nothing in ${_toonkotsuStatus.label} yet. Use Reading status in a manga menu.'
                                : mangaDex
                                ? 'Nothing in ${_status.label} yet.'
                                : 'Nothing in ${_status.label} yet for ${mangaSourceDisplayName(client.identity.host)}. Use Reading status in a manga menu.',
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
                          return ElementTile(
                            cover: SizedBox.expand(
                              child: PostImageTile(
                                post: post,
                                fit: BoxFit.cover,
                                rectangular: true,
                                onTap: () => _open(post),
                              ),
                            ),
                            title: post.description.split('\n').first,
                            subtitle: toonkotsu
                                ? _toonkotsuStatus.label
                                : _status.label,
                            sectionIcon: Icons.menu_book,
                            menuWidget: toonkotsu
                                ? PopupMenuButton<ToonkotsuLibraryStatus>(
                                    icon: const Icon(
                                      Icons.more_vert,
                                      color: Colors.white,
                                    ),
                                    tooltip: context.tr('Move to status'),
                                    onSelected: (status) =>
                                        _moveToonkotsu(post, status),
                                    itemBuilder: (context) => [
                                      for (final ToonkotsuLibraryStatus status
                                          in ToonkotsuLibraryStatus.values)
                                        PopupMenuItem(
                                          value: status,
                                          child: Text(context.tr(status.label)),
                                        ),
                                    ],
                                  )
                                : PopupMenuButton<MangaLibraryStatus>(
                                    icon: const Icon(
                                      Icons.more_vert,
                                      color: Colors.white,
                                    ),
                                    tooltip: context.tr('Move to status'),
                                    onSelected: (status) => _move(post, status),
                                    itemBuilder: (context) => [
                                      for (final MangaLibraryStatus status
                                          in MangaLibraryStatus.values)
                                        PopupMenuItem(
                                          value: status,
                                          child: Text(context.tr(status.label)),
                                        ),
                                    ],
                                  ),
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

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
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
    if (isHanimuHost(client.identity.host)) {
      return client.posts.hanimuRandomClient();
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
        !isHanimuHost(client.identity.host) &&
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

/// §1085 propuesta B: Continuar leyendo para todas las
/// fuentes Manga y pools/cómics. Marca local en este
/// dispositivo; tocar abre en la página exacta.
class ContinueReadingSection extends StatefulWidget {
  const ContinueReadingSection({super.key});
  @override
  State<ContinueReadingSection> createState() => _ContinueReadingSectionState();
}

class _ContinueReadingSectionState extends State<ContinueReadingSection> {
  List<ReadingProgressEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<ReadingProgressEntry> entries =
        await ReadingProgressStore.load();
    if (mounted) setState(() => _entries = entries);
  }

  Future<void> _open(
    ReadingProgressEntry entry, {
    bool fromStart = false,
  }) async {
    final Client client = context.read<Client>();
    if (entry.host.isNotEmpty && entry.host != client.identity.host) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Esta marca es de ${entry.host}; cambia a esa fuente para seguir.',
          ),
        ),
      );
      return;
    }
    try {
      if (entry.poolId != null) {
        final Pool pool = await client.pools.get(id: entry.poolId!);
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PoolPage(pool: pool, autoResumeReading: !fromStart),
          ),
        );
      } else if (entry.poolTag != null) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PhilomenaPoolPage(
              tag: entry.poolTag!,
              title: entry.title,
              autoResumeReading: !fromStart,
            ),
          ),
        );
      } else {
        final Post post = await client.posts.get(id: entry.pageId);
        if (!mounted) return;
        defaultPushPostDetail(context, post);
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    _load();
  }

  String _ago(DateTime time) {
    final Duration diff = DateTime.now().difference(time);
    if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'hace ${diff.inHours} h';
    return 'hace ${diff.inDays} d';
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    final List<ReadingProgressEntry> visible = [
      for (final ReadingProgressEntry e in _entries)
        if (!hideNsfw || !e.nsfw) e,
    ];
    if (visible.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: Text(context.tr('Continue reading')),
          subtitle: const Text('Solo en este dispositivo'),
          trailing: IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Limpiar historial de lectura',
            onPressed: () async {
              await ReadingProgressStore.clear();
              _load();
            },
          ),
        ),
        SizedBox(
          height: 190,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: visible.length,
            itemBuilder: (context, i) {
              final ReadingProgressEntry entry = visible[i];
              return SizedBox(
                width: 130,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _open(entry),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MediaThumbImage(
                            url: entry.cover ?? '',
                            errorIcon: Icons.menu_book_outlined,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.title.isEmpty ? entry.host : entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                entry.finished
                                    ? 'Terminado ✓ · ${_ago(entry.updatedAt)}'
                                    : '${entry.label} · ${_ago(entry.updatedAt)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              LinearProgressIndicator(
                                value: entry.percent,
                                minHeight: 3,
                              ),
                            ],
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert, size: 18),
                            onSelected: (value) async {
                              switch (value) {
                                case 'start':
                                  _open(entry, fromStart: true);
                                case 'finished':
                                  await ReadingProgressStore.markFinished(
                                    entry.key,
                                  );
                                  _load();
                                case 'remove':
                                  await ReadingProgressStore.remove(entry.key);
                                  _load();
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'start',
                                child: Text('Desde el inicio'),
                              ),
                              PopupMenuItem(
                                value: 'finished',
                                child: Text('Marcar terminado'),
                              ),
                              PopupMenuItem(
                                value: 'remove',
                                child: Text('Quitar del historial'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

/// §1461: cuerpo de Continue Reading / Readed en Manga:
/// rejilla de pools de la fuente activa según progreso
/// local; tocar abre el pool en la página exacta
/// (Readed relee desde donde quedó, aviso Releer §1396).
class MangaReadingPoolsView extends StatefulWidget {
  const MangaReadingPoolsView({super.key, required this.filter});

  final MangaReadingFilter filter;

  @override
  State<MangaReadingPoolsView> createState() => _MangaReadingPoolsViewState();
}

class _MangaReadingPoolsViewState extends State<MangaReadingPoolsView> {
  List<ReadingProgressEntry> _entries = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ReadingProgressStore.version.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ReadingProgressStore.version.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final List<ReadingProgressEntry> entries =
        await ReadingProgressStore.load();
    if (mounted) {
      setState(() {
        _entries = entries;
        _loaded = true;
      });
    }
  }

  Future<void> _open(ReadingProgressEntry entry) async {
    final Client client = context.read<Client>();
    try {
      if (entry.poolId != null) {
        final Pool pool = await client.pools.get(id: entry.poolId!);
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PoolPage(pool: pool, autoResumeReading: true),
          ),
        );
      } else if (entry.poolTag != null) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PhilomenaPoolPage(
              tag: entry.poolTag!,
              title: entry.title,
              autoResumeReading: true,
            ),
          ),
        );
      } else {
        final Post post = await client.posts.get(id: entry.pageId);
        if (!mounted) return;
        defaultPushPostDetail(context, post);
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    final List<ReadingProgressEntry> visible = mangaReadingEntries(
      _entries,
      widget.filter,
      host: client.identity.host,
      hideNsfw: hideNsfw,
    );
    if (!_loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.filter == MangaReadingFilter.readed
                ? 'Aún no terminas ningún pool de esta fuente.'
                : 'Aún no empiezas ningún pool de esta fuente.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = (constraints.maxWidth ~/ 180).clamp(2, 6);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.62,
          ),
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final ReadingProgressEntry entry = visible[i];
            final bool readed = entry.finishedFor(entry.total);
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _open(entry),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: MediaThumbImage(
                        url: entry.cover ?? '',
                        errorIcon: Icons.menu_book_outlined,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title.isEmpty ? entry.host : entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            readed ? 'Terminado ✓ · 100 %' : entry.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: entry.percent,
                            minHeight: 3,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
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
        body: Column(
          children: [
            const ContinueReadingSection(),
            Expanded(
              child: FutureBuilder<List<Post>>(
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
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: TileLayout.of(
                                      context,
                                    ).crossAxisCount,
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
                                  onTap: () =>
                                      defaultPushPostDetail(context, post),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        child: MediaThumbImage(
                                          url:
                                              post.preview ?? post.sample ?? '',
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
          ],
        ),
      ),
    );
  }
}

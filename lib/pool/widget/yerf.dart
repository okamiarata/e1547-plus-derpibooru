import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The Pools page for Yerf: the archive has no pools, so each
/// artist's posts are a synthetic pool (Okami, 2026-12-09).
/// Grid of artists (images are never a list) with search;
/// cover/count load lazily per visible tile from gallery
/// page 1 — the artist index serves neither, and reading
/// 600 galleries up front would hammer the archive.
class YerfPoolsPage extends StatefulWidget {
  const YerfPoolsPage({super.key});

  @override
  State<YerfPoolsPage> createState() => _YerfPoolsPageState();
}

class _YerfPoolsPageState extends State<YerfPoolsPage> {
  Client? _client;
  Future<List<YerfArtist>>? _future;
  CancelToken? _cancelToken;
  String _query = '';

  @override
  void dispose() {
    _cancelToken?.cancel('Yerf pools closed.');
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _cancelToken = CancelToken();
      _future = client.posts.yerfArtists(cancelToken: _cancelToken);
    }
  }

  void _reload() {
    final Client client = context.read<Client>();
    _cancelToken?.cancel('Reloading Yerf artists.');
    _cancelToken = CancelToken();
    setState(() {
      _future = client.posts.yerfArtists(cancelToken: _cancelToken);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: defaultActionListPadding,
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search artists',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<YerfArtist>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return IconMessage(
                  title: Text(
                    'Failed to load artists: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.warning_amber),
                  action: FilledButton(
                    onPressed: _reload,
                    child: const Text('Try again'),
                  ),
                );
              }
              final String query = _query.trim().toLowerCase();
              final List<YerfArtist> artists = [
                for (final YerfArtist artist
                    in snapshot.data ?? const <YerfArtist>[])
                  if (query.isEmpty ||
                      artist.name.toLowerCase().contains(query) ||
                      artist.slug.toLowerCase().contains(query))
                    artist,
              ];
              if (artists.isEmpty) {
                return const IconMessage(
                  title: Text('No artists match'),
                  icon: Icon(Icons.search_off),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    childAspectRatio: 0.72,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: artists.length,
                  itemBuilder: (context, index) =>
                      _YerfPoolTile(artist: artists[index]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Page-1 previews shared across tiles/rebuilds, by slug.
final Map<String, Future<YerfArtistPool>> _yerfPreviewCache = {};

class _YerfPoolTile extends StatelessWidget {
  const _YerfPoolTile({required this.artist});

  final YerfArtist artist;

  @override
  Widget build(BuildContext context) {
    final Client client = context.read<Client>();
    final YerfArtistPool pool = YerfArtistPool(
      slug: artist.slug,
      name: artist.name,
    );
    final Future<YerfArtistPool> preview = _yerfPreviewCache.putIfAbsent(
      artist.slug,
      () => client.posts.yerfArtistPoolPreview(pool: pool),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                preserveClientRoute(context, YerfArtistPoolPage(pool: pool)),
          ),
        ),
        child: FutureBuilder<YerfArtistPool>(
          future: preview,
          builder: (context, snapshot) {
            final YerfArtistPool? loaded = snapshot.data;
            final String? cover = loaded?.cover;
            final String label = loaded == null
                ? 'Artist pool'
                : loaded.count != null
                ? '${loaded.count} posts'
                : loaded.totalPages != null
                ? '${loaded.totalPages} pages of posts'
                : 'Artist pool';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: cover == null
                      ? const Center(child: Icon(Icons.auto_stories))
                      : Image.network(
                          cover,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          headers: mediaHttpHeaders(cover),
                          errorBuilder: (_, _, _) =>
                              const Center(child: Icon(Icons.auto_stories)),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          color: dimTextColor(context),
                        ),
                      ),
                    ],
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

/// Loads one Yerf artist pool for [YerfArtistPoolPage].
typedef YerfArtistPoolLoader =
    Future<({YerfArtistPool pool, List<Post> posts})> Function(
      YerfArtistPool pool,
      CancelToken cancelToken,
    );

/// One Yerf artist as a synthetic pool: all their posts in
/// served order, reader/grid toggle, swipe between pages,
/// selectable artist, About with local Subscribe + NSFW/AI
/// marks + Send to Comics.
class YerfArtistPoolPage extends StatefulWidget {
  const YerfArtistPoolPage({
    super.key,
    required this.pool,
    this.loader,
    this.loadTimeout = const Duration(seconds: 90),
  });

  final YerfArtistPool pool;
  final YerfArtistPoolLoader? loader;
  final Duration loadTimeout;

  @override
  State<YerfArtistPoolPage> createState() => _YerfArtistPoolPageState();
}

class _YerfArtistPoolPageState extends State<YerfArtistPoolPage> {
  late YerfArtistPool _pool = widget.pool;
  List<Post>? _posts;
  Object? _error;
  bool _reader = true;
  bool _started = false;
  CancelToken? _cancelToken;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('Artist pool reader closed.');
    super.dispose();
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    final CancelToken token = CancelToken();
    _cancelToken = token;
    setState(() {
      _posts = null;
      _error = null;
    });
    try {
      final YerfArtistPoolLoader loader =
          widget.loader ??
          (pool, cancelToken) => context.read<Client>().posts.yerfArtistPool(
            pool: pool,
            cancelToken: cancelToken,
          );
      final ({YerfArtistPool pool, List<Post> posts}) result =
          await loader(widget.pool, token).timeout(
            widget.loadTimeout,
            onTimeout: () {
              token.cancel('Artist pool load timed out.');
              throw TimeoutException(
                'Yerf did not answer within '
                '${widget.loadTimeout.inSeconds} seconds.',
              );
            },
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _pool = result.pool;
        _posts = result.posts;
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = error);
    }
  }

  void _openArtist() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => preserveClientRoute(
          context,
          PostsPage(params: PostParams(tags: 'user:${_pool.slug}')),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Post>? posts = _posts;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_pool.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: _pool.name,
              description: 'Posts by ${_pool.name} on Yerf.',
              shareUrl: _pool.url,
              poolKey: _pool.poolKey,
              artist: _pool.name,
              cover: _pool.cover ?? posts?.firstOrNull?.preview,
              count: posts?.length ?? _pool.count,
              pages: posts,
            ),
          ),
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Could not load this Yerf artist pool: $_error',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : posts == null
          ? const Center(child: HexagonalLoadingIndicator())
          : Column(
              children: [
                ListTile(
                  leading: _pool.cover == null
                      ? const Icon(Icons.auto_stories)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.network(
                            _pool.cover!,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            headers: mediaHttpHeaders(_pool.cover!),
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.auto_stories),
                          ),
                        ),
                  title: Text(_pool.name),
                  subtitle: Text('${posts.length} posts · Open artist'),
                  trailing: const Icon(Icons.arrow_right),
                  onTap: _openArtist,
                ),
                const Divider(height: 1),
                Expanded(
                  child: posts.isEmpty
                      ? const Center(child: Text('This artist has no posts.'))
                      : _reader
                      ? ListView.builder(
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
                            // Reader pages are large: sample/full, never the
                            // small gallery thumbnail stretched wide.
                            final String? url =
                                post.sample ?? post.file ?? post.preview;
                            return InkWell(
                              onTap: () => pushPostListDetailGallery(
                                context,
                                posts: posts,
                                initialIndex: i,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (url != null)
                                    MediaKindOverlay(
                                      kind: postMediaKind(post),
                                      prominentVideo: true,
                                      child: Image.network(
                                        url,
                                        fit: BoxFit.contain,
                                        headers: mediaHttpHeaders(url),
                                        errorBuilder: (_, _, _) => Icon(
                                          mediaKindIcon(postMediaKind(post)),
                                          size: 64,
                                        ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      mediaKindIcon(postMediaKind(post)),
                                      size: 64,
                                    ),
                                  if (post.description.trim().isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Text(
                                        post.description.split('\n').first,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                childAspectRatio: 0.72,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => pushPostListDetailGallery(
                                  context,
                                  posts: posts,
                                  initialIndex: i,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: MediaKindOverlay(
                                        kind: postMediaKind(post),
                                        child: post.preview == null
                                            ? Center(
                                                child: Icon(
                                                  mediaKindIcon(
                                                    postMediaKind(post),
                                                  ),
                                                ),
                                              )
                                            : Image.network(
                                                post.preview!,
                                                fit: BoxFit.cover,
                                                width: double.infinity,
                                                headers: mediaHttpHeaders(
                                                  post.preview!,
                                                ),
                                                errorBuilder: (_, _, _) =>
                                                    Center(
                                                      child: Icon(
                                                        mediaKindIcon(
                                                          postMediaKind(post),
                                                        ),
                                                      ),
                                                    ),
                                              ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text(
                                        post.description.split('\n').first,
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
                ),
              ],
            ),
    );
  }
}

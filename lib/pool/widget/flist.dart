import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

typedef FListPoolsLoader =
    Future<List<FListCharacterPool>> Function(CancelToken cancelToken);
typedef FListCharacterPoolLoader =
    Future<({FListCharacterPool pool, List<Post> posts})> Function(
      FListCharacterPool pool,
      CancelToken cancelToken,
    );

/// Pools page for F-List (Okami, 2026-12-11): F-List has
/// no pools, so the images linked to a character are that
/// character's pool — Nick's pool is Nick's images.
/// Bookmarked characters first, then the general browser's
/// characters; grid, never a list, avatar covers so each
/// pool visibly is its character.
class FListPoolsPage extends StatefulWidget {
  const FListPoolsPage({super.key, this.loader});

  final FListPoolsLoader? loader;

  @override
  State<FListPoolsPage> createState() => _FListPoolsPageState();
}

class _FListPoolsPageState extends State<FListPoolsPage> {
  Client? _client;
  Future<List<FListCharacterPool>>? _future;
  CancelToken? _cancelToken;
  String _query = '';

  @override
  void dispose() {
    _cancelToken?.cancel('F-List pools closed.');
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.loader != null) {
      if (_future == null) _load();
      return;
    }
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _load();
    }
  }

  void _load() {
    _cancelToken?.cancel('Reloading F-List pools.');
    final CancelToken token = CancelToken();
    _cancelToken = token;
    final FListPoolsLoader loader =
        widget.loader ??
        (cancelToken) =>
            context.read<Client>().posts.fListPools(cancelToken: cancelToken);
    setState(() {
      _future = loader(token);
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
              hintText: 'Search characters',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<FListCharacterPool>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return IconMessage(
                  title: Text(
                    'Failed to load F-List character pools: '
                    '${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.warning_amber),
                  action: FilledButton(
                    onPressed: _load,
                    child: const Text('Try again'),
                  ),
                );
              }
              final String query = _query.trim().toLowerCase();
              final List<FListCharacterPool> pools = [
                for (final FListCharacterPool pool
                    in snapshot.data ?? const <FListCharacterPool>[])
                  if (query.isEmpty || pool.name.toLowerCase().contains(query))
                    pool,
              ];
              if (pools.isEmpty) {
                return const IconMessage(
                  title: Text(
                    'No F-List character pools found yet. '
                    'Bookmarked characters and characters from '
                    'the image browser appear here.',
                    textAlign: TextAlign.center,
                  ),
                  icon: Icon(Icons.auto_stories),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _load(),
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    childAspectRatio: 0.72,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: pools.length,
                  itemBuilder: (context, index) =>
                      _FListPoolTile(pool: pools[index]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FListPoolTile extends StatelessWidget {
  const _FListPoolTile({required this.pool});

  final FListCharacterPool pool;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => preserveClientRoute(
              context,
              FListCharacterPoolPage(pool: pool),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Image.network(
                pool.avatar,
                fit: BoxFit.cover,
                width: double.infinity,
                headers: mediaHttpHeaders(pool.avatar),
                errorBuilder: (_, _, _) =>
                    const Center(child: Icon(Icons.auto_stories)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pool.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(
                    pool.count != null
                        ? '${pool.count} images'
                        : pool.bookmarked
                        ? 'Bookmarked character pool'
                        : 'Character pool',
                    style: TextStyle(
                      fontSize: 12,
                      color: dimTextColor(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One F-List character as a synthetic pool: every image
/// linked to the character, reader/grid toggle, selectable
/// character, About with local Subscribe + NSFW/AI marks +
/// Send to Comics.
class FListCharacterPoolPage extends StatefulWidget {
  const FListCharacterPoolPage({
    super.key,
    required this.pool,
    this.loader,
    this.loadTimeout = const Duration(seconds: 90),
  });

  final FListCharacterPool pool;
  final FListCharacterPoolLoader? loader;
  final Duration loadTimeout;

  @override
  State<FListCharacterPoolPage> createState() => _FListCharacterPoolPageState();
}

class _FListCharacterPoolPageState extends State<FListCharacterPoolPage> {
  late FListCharacterPool _pool = widget.pool;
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
    _cancelToken?.cancel('Character pool reader closed.');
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
      final FListCharacterPoolLoader loader =
          widget.loader ??
          (pool, cancelToken) => context
              .read<Client>()
              .posts
              .fListCharacterPool(pool: pool, cancelToken: cancelToken);
      final ({FListCharacterPool pool, List<Post> posts}) result =
          await loader(widget.pool, token).timeout(
            widget.loadTimeout,
            onTimeout: () {
              token.cancel('Character pool load timed out.');
              throw TimeoutException(
                'F-List did not answer within '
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

  void _openCharacter() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => preserveClientRoute(
          context,
          PostsPage(
            params: PostParams(tags: 'user:${_pool.name.replaceAll(' ', '_')}'),
          ),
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
              description: 'Images linked to ${_pool.name} on F-List.',
              shareUrl: _pool.url,
              poolKey: _pool.poolKey,
              artist: _pool.name,
              cover: _pool.cover,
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
                      'Could not load this character pool: $_error',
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
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.network(
                      _pool.avatar,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      headers: mediaHttpHeaders(_pool.avatar),
                      errorBuilder: (_, _, _) => const Icon(Icons.auto_stories),
                    ),
                  ),
                  title: Text(_pool.name),
                  subtitle: Text('${posts.length} images · Open character'),
                  trailing: const Icon(Icons.arrow_right),
                  onTap: _openCharacter,
                ),
                const Divider(height: 1),
                Expanded(
                  child: posts.isEmpty
                      ? const Center(
                          child: Text('This character has no images.'),
                        )
                      : _reader
                      ? ListView.builder(
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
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

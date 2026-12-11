import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Pixiv Pools: Collections are synthetic pools (Okami,
/// 2026-12-10). The Pools page is the Collections index
/// (`/collection`) read with the identity's session/guest
/// transport; each collection opens as a pool reader/grid.
class PixivCollectionsPage extends StatefulWidget {
  const PixivCollectionsPage({super.key});

  @override
  State<PixivCollectionsPage> createState() => _PixivCollectionsPageState();
}

class _PixivCollectionsPageState extends State<PixivCollectionsPage> {
  List<PixivCollectionEntry> _entries = const [];
  bool _loading = true;
  Object? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<PixivCollectionEntry> entries = await fetchPixivCollections(
        context.read<Client>().dio,
      );
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _entries.isEmpty) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_error != null && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Failed to load Pixiv Collections: $_error',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.72,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final PixivCollectionEntry entry = _entries[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => preserveClientRoute(
                  context,
                  PixivCollectionPoolPage(
                    collectionId: entry.id,
                    title: entry.title,
                    cover: entry.cover,
                  ),
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: entry.cover == null
                      ? const Center(child: Icon(Icons.collections_bookmark))
                      : Image.network(
                          entry.cover!,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          headers: mediaHttpHeaders(entry.cover!),
                          errorBuilder: (_, _, _) =>
                              const Center(child: Icon(Icons.broken_image)),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One Pixiv collection as a synthetic pool: works in the
/// collection's order, reader/grid toggle, About with local
/// Subscribe + NSFW/AI marks + Send to Comics (shared
/// synthetic-pool About), artist selectable to their uploads.
class PixivCollectionPoolPage extends StatefulWidget {
  const PixivCollectionPoolPage({
    super.key,
    required this.collectionId,
    this.title,
    this.cover,
  });

  final String collectionId;
  final String? title;
  final String? cover;

  @override
  State<PixivCollectionPoolPage> createState() =>
      _PixivCollectionPoolPageState();
}

class _PixivCollectionPoolPageState extends State<PixivCollectionPoolPage> {
  PixivCollection? _collection;
  bool _loading = true;
  Object? _error;
  bool _reader = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final PixivCollection collection = await fetchPixivCollection(
        context.read<Client>().dio,
        widget.collectionId,
      );
      if (!mounted) return;
      setState(() {
        _collection = collection;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PixivCollection? collection = _collection;
    final String title =
        collection?.title ?? widget.title ?? 'Pixiv collection';
    final List<Post> posts = collection?.posts ?? const [];
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: title,
              description: collection?.artistName ?? '',
              shareUrl: pixivCollectionUrl(widget.collectionId),
              poolKey: 'pixiv-collection:${widget.collectionId}',
              artist: collection?.artistName,
              cover: collection?.cover ?? widget.cover,
              count: posts.isEmpty ? null : posts.length,
              pages: posts.isEmpty ? null : posts,
            ),
          ),
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
          ),
          const ContextDrawerButton(),
        ],
      ),
      drawer: const RouterDrawer(),
      endDrawer: ContextDrawer(
        title: const Text('Pool'),
        children: [
          if (collection?.artistId != null)
            ListTile(
              leading: const Icon(Icons.person),
              title: Text(collection!.artistName ?? 'Artist'),
              subtitle: const Text('Artist uploads'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    PostsPage(
                      params: PostParams(tags: 'user:${collection.artistId}'),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: LimitedWidthLayout(
        child: _loading && posts.isEmpty
            ? const Center(child: HexagonalLoadingIndicator())
            : _error != null && posts.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Failed to load this collection: $_error',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              )
            : _reader
            ? ListView.builder(
                itemCount: posts.length,
                itemBuilder: (context, i) {
                  final String? url =
                      posts[i].sample ?? posts[i].file ?? posts[i].preview;
                  if (url == null) {
                    return ListTile(
                      leading: Icon(mediaKindIcon(postMediaKind(posts[i]))),
                      title: Text('Pixiv artwork ${posts[i].id}'),
                      onTap: () => pushPostListDetailGallery(
                        context,
                        posts: posts,
                        initialIndex: i,
                      ),
                    );
                  }
                  return InkWell(
                    onTap: () => pushPostListDetailGallery(
                      context,
                      posts: posts,
                      initialIndex: i,
                    ),
                    child: MediaKindOverlay(
                      kind: postMediaKind(posts[i]),
                      prominentVideo: true,
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        headers: mediaHttpHeaders(url),
                        errorBuilder: (_, _, _) => Icon(
                          mediaKindIcon(postMediaKind(posts[i])),
                          size: 64,
                        ),
                      ),
                    ),
                  );
                },
              )
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  childAspectRatio: 0.8,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: posts.length,
                itemBuilder: (context, i) => posts[i].preview == null
                    ? Card(child: Icon(mediaKindIcon(postMediaKind(posts[i]))))
                    : InkWell(
                        onTap: () => pushPostListDetailGallery(
                          context,
                          posts: posts,
                          initialIndex: i,
                        ),
                        child: MediaKindOverlay(
                          kind: postMediaKind(posts[i]),
                          child: Image.network(
                            posts[i].preview!,
                            fit: BoxFit.cover,
                            headers: mediaHttpHeaders(posts[i].preview!),
                            errorBuilder: (_, _, _) =>
                                Icon(mediaKindIcon(postMediaKind(posts[i]))),
                          ),
                        ),
                      ),
              ),
      ),
    );
  }
}

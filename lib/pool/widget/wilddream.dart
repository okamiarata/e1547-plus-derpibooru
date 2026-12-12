import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

typedef WildDreamPoolsLoader =
    Future<List<WildDreamComicFolder>> Function(CancelToken cancelToken);
typedef WildDreamFolderCoverLoader =
    Future<String?> Function(
      WildDreamComicFolder folder,
      CancelToken cancelToken,
    );

/// Pools page for WildDream: Collection (Comic) folders are
/// the site's pools (HAR 2026-12-11). Grid, never a list;
/// tapping a folder opens its pages as a gallery search
/// (`user:<name> folder:<id>`), artist name opens uploads.
class WildDreamPoolsPage extends StatefulWidget {
  const WildDreamPoolsPage({
    super.key,
    this.loader,
    this.coverLoader,
    this.initialQuery = '',
  });

  final String initialQuery;

  final WildDreamPoolsLoader? loader;
  final WildDreamFolderCoverLoader? coverLoader;

  @override
  State<WildDreamPoolsPage> createState() => _WildDreamPoolsPageState();
}

class _WildDreamPoolsPageState extends State<WildDreamPoolsPage> {
  Client? _client;
  Future<List<WildDreamComicFolder>>? _future;
  CancelToken? _cancelToken;
  late String _query = widget.initialQuery;
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );

  @override
  void dispose() {
    _controller.dispose();
    _cancelToken?.cancel('WildDream pools closed.');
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
    _cancelToken?.cancel('Reloading WildDream pools.');
    final CancelToken token = CancelToken();
    _cancelToken = token;
    final WildDreamPoolsLoader loader =
        widget.loader ??
        (cancelToken) => context.read<Client>().posts.wildDreamPools(
          cancelToken: cancelToken,
        );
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
            controller: _controller,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search comic folders',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<WildDreamComicFolder>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return IconMessage(
                  title: Text(
                    'Failed to load WildDream comic folders: '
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
              final List<WildDreamComicFolder> folders = [
                for (final WildDreamComicFolder folder
                    in snapshot.data ?? const <WildDreamComicFolder>[])
                  if (query.isEmpty ||
                      folder.name.toLowerCase().contains(query) ||
                      folder.username.toLowerCase().contains(query))
                    folder,
              ];
              if (folders.isEmpty) {
                return const IconMessage(
                  title: Text(
                    'No WildDream comic folders found yet. '
                    'Folders from the Comic index and your own '
                    'gallery appear here.',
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
                  itemCount: folders.length,
                  itemBuilder: (context, index) => _WildDreamFolderTile(
                    folder: folders[index],
                    coverLoader: widget.coverLoader,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

final Map<int, Future<String?>> _coverCache = {};

class _WildDreamFolderTile extends StatelessWidget {
  const _WildDreamFolderTile({required this.folder, this.coverLoader});

  final WildDreamComicFolder folder;
  final WildDreamFolderCoverLoader? coverLoader;

  @override
  Widget build(BuildContext context) {
    final Client? client = coverLoader == null ? context.read<Client>() : null;
    final Future<String?> cover = _coverCache.putIfAbsent(folder.id, () async {
      if (coverLoader != null) return coverLoader!(folder, CancelToken());
      final List<Post> pages = await client!.posts.page(
        page: 1,
        query: {'tags': folder.searchTags},
      );
      return pages.firstOrNull?.preview;
    });
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => preserveClientRoute(
              context,
              PostsPage(params: PostParams(tags: folder.searchTags)),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FutureBuilder<String?>(
                future: cover,
                builder: (context, snapshot) {
                  final String? url = snapshot.data;
                  if (url == null) {
                    return const Center(child: Icon(Icons.auto_stories));
                  }
                  return Image.network(
                    url,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    headers: mediaHttpHeaders(url),
                    errorBuilder: (_, _, _) =>
                        const Center(child: Icon(Icons.auto_stories)),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    folder.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => preserveClientRoute(
                          context,
                          PostsPage(
                            params: PostParams(tags: 'user:${folder.username}'),
                          ),
                        ),
                      ),
                    ),
                    child: Text(
                      folder.username,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.primary,
                      ),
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

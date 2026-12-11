import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Loads one page of the signed-in user's SoFurry likes.
typedef SoFurryPoolsPostsLoader =
    Future<List<Post>> Function(int page, CancelToken cancelToken);

/// Loads one SoFurry submission detail (folder detection).
typedef SoFurryPoolsDetailLoader =
    Future<Post> Function(int id, CancelToken cancelToken);

/// Loads the signed-in user's own SoFurry folders.
typedef SoFurryOwnFoldersLoader =
    Future<List<SoFurryFolder>> Function(CancelToken cancelToken);

class _SoFurryPoolScanPaused implements Exception {
  const _SoFurryPoolScanPaused();
}

/// The Pools page for a SoFurry identity: author folders are
/// synthetic pools (Okami, 2026-12-09). It lists every folder
/// pool it knows — the account's own folders (official API,
/// PAT/OAuth), pools already detected on post details and
/// likes/gallery rows, and pools found by scanning the user's
/// likes and gallery (detail detection, bounded slices like
/// FurAffinity). A pool detected in a detail (Okami,
/// 2026-12-11: "Carnal Beast" by undeadkitty13) must appear
/// here instead of a "No folders yet" that only counted the
/// account's own folders. "My likes" opens `fav:<handle>`.
class SoFurryFoldersPage extends StatefulWidget {
  const SoFurryFoldersPage({
    super.key,
    this.scanBudget = const Duration(seconds: 45),
    this.maxLikesPages = 2,
    this.username,
    this.likesLoader,
    this.galleryLoader,
    this.detailLoader,
    this.ownFoldersLoader,
  });

  /// How long one scan slice may run before pausing with a
  /// Continue scanning action.
  final Duration scanBudget;

  /// Likes pages scanned per complete scan (the own gallery
  /// first page is scanned after them).
  final int maxLikesPages;

  /// Injectable identity/loaders for tests; production reads
  /// through the signed-in SoFurry client.
  final String? username;
  final SoFurryPoolsPostsLoader? likesLoader;
  final SoFurryPoolsPostsLoader? galleryLoader;
  final SoFurryPoolsDetailLoader? detailLoader;
  final SoFurryOwnFoldersLoader? ownFoldersLoader;

  @override
  State<SoFurryFoldersPage> createState() => _SoFurryFoldersPageState();
}

class _SoFurryFoldersPageState extends State<SoFurryFoldersPage> {
  bool _started = false;
  String? _username;
  List<SoFurryFolder> _ownFolders = const [];
  List<SoFurryFolderPool> _detected = soFurryDetectedFolderPools();
  Object? _ownError;

  bool _scanning = false;
  bool _scanComplete = false;
  bool _paused = false;
  bool _stopped = false;
  Object? _scanError;
  int _scanned = 0;
  int _failed = 0;
  int _sourceIndex = 0;
  List<Post> _pending = const [];
  int _pendingIndex = 0;
  final Set<int> _detailFetched = {};

  CancelToken? _cancelToken;
  int _generation = 0;

  /// Scan sources in order: likes pages, then own gallery.
  List<({String label, int page, bool gallery})> get _sources => [
    for (int page = 1; page <= widget.maxLikesPages; page++)
      (label: 'likes', page: page, gallery: false),
    (label: 'gallery', page: 1, gallery: true),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loadOwnFolders();
    _startScan();
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('SoFurry pools page closed.');
    super.dispose();
  }

  Client? get _client =>
      widget.likesLoader == null ||
          widget.galleryLoader == null ||
          widget.detailLoader == null ||
          widget.ownFoldersLoader == null ||
          widget.username == null
      ? context.read<Client>()
      : null;

  String? _resolveUsername(Client? client) =>
      widget.username ??
      client?.soFurrySession.session?.username ??
      client?.identity.username;

  Future<void> _loadOwnFolders() async {
    final Client? client = _client;
    _username = _resolveUsername(client);
    if (_username == null) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final SoFurryOwnFoldersLoader loader =
          widget.ownFoldersLoader ??
          (cancelToken) async {
            if (client!.soFurrySession.session == null) {
              return const <SoFurryFolder>[];
            }
            return SoFurryApiClient(
              dio: client.dio,
              store: client.soFurrySession,
            ).ownFolders(cancelToken: cancelToken);
          };
      final List<SoFurryFolder> folders = await loader(CancelToken());
      if (!mounted) return;
      setState(() {
        _ownFolders = folders;
        _ownError = null;
        _detected = soFurryDetectedFolderPools();
      });
    } on Object catch (error) {
      // Own folders failing must not hide detected pools.
      if (!mounted) return;
      setState(() => _ownError = error);
    }
  }

  void _resetScan() {
    _scanned = 0;
    _failed = 0;
    _sourceIndex = 0;
    _pending = const [];
    _pendingIndex = 0;
    _detailFetched.clear();
    _scanComplete = false;
  }

  Future<void> _startScan({bool restart = false}) async {
    if (_scanning) return;
    if (restart) _resetScan();
    final Client? client = _client;
    _username = _resolveUsername(client);
    _detected = soFurryDetectedFolderPools();
    if (_username == null) {
      _scanComplete = true;
      if (mounted) setState(() {});
      return;
    }
    final SoFurryPoolsPostsLoader likesLoader =
        widget.likesLoader ??
        (page, cancelToken) =>
            client!.posts.favorites(page: page, cancelToken: cancelToken);
    final SoFurryPoolsPostsLoader galleryLoader =
        widget.galleryLoader ??
        (page, cancelToken) => client!.posts.page(
          page: page,
          query: {'tags': 'user:$_username'},
          cancelToken: cancelToken,
        );
    final SoFurryPoolsDetailLoader detailLoader =
        widget.detailLoader ??
        (id, cancelToken) =>
            client!.posts.get(id: id, cancelToken: cancelToken);
    final int generation = ++_generation;
    final CancelToken token = CancelToken();
    _cancelToken = token;
    setState(() {
      _scanning = true;
      _scanError = null;
      _paused = false;
      _stopped = false;
    });
    final DateTime deadline = DateTime.now().add(widget.scanBudget);
    bool stale() => generation != _generation;
    void checkBudget() {
      if (!DateTime.now().isBefore(deadline)) {
        throw const _SoFurryPoolScanPaused();
      }
    }

    try {
      while (!_scanComplete) {
        if (stale()) return;
        checkBudget();
        if (_pendingIndex >= _pending.length) {
          if (_sourceIndex >= _sources.length) {
            setState(() => _scanComplete = true);
            break;
          }
          final ({String label, int page, bool gallery}) source =
              _sources[_sourceIndex];
          final List<Post> posts =
              await (source.gallery
                      ? galleryLoader(source.page, token)
                      : likesLoader(source.page, token))
                  .timeout(const Duration(seconds: 20));
          if (stale()) return;
          setState(() {
            _pending = posts;
            _pendingIndex = 0;
            _sourceIndex++;
            _detected = soFurryDetectedFolderPools();
          });
          continue;
        }
        final Post post = _pending[_pendingIndex];
        // List rows and earlier details already register
        // their folders; only unknown posts need a detail.
        if (soFurryFoldersForPost(post.id).isNotEmpty ||
            _detailFetched.contains(post.id)) {
          setState(() {
            _scanned++;
            _pendingIndex++;
            _detected = soFurryDetectedFolderPools();
          });
          continue;
        }
        try {
          await detailLoader(
            post.id,
            token,
          ).timeout(const Duration(seconds: 20));
          _detailFetched.add(post.id);
        } on Object {
          if (stale()) return;
          _failed++;
        }
        if (stale()) return;
        setState(() {
          _scanned++;
          _pendingIndex++;
          _detected = soFurryDetectedFolderPools();
        });
      }
    } on _SoFurryPoolScanPaused {
      if (!stale()) _paused = true;
    } on Object catch (error) {
      if (!stale()) _scanError = error;
    } finally {
      if (generation == _generation && mounted) {
        setState(() {
          _scanning = false;
          _detected = soFurryDetectedFolderPools();
        });
      }
    }
  }

  void _stopScan() {
    _generation++;
    _cancelToken?.cancel('SoFurry pool scan stopped.');
    setState(() {
      _scanning = false;
      _stopped = true;
      _paused = false;
    });
  }

  Future<void> _refresh() async {
    _detected = soFurryDetectedFolderPools();
    await _loadOwnFolders();
    await _startScan(restart: true);
  }

  /// Own folders merged with detected pools, deduped.
  List<SoFurryFolderPool> get _pools {
    final String? username = _username;
    final Map<String, SoFurryFolderPool> byKey = {
      for (final SoFurryFolderPool pool in _detected) pool.poolKey: pool,
    };
    if (username != null) {
      for (final SoFurryFolder folder in _ownFolders) {
        final SoFurryFolderPool own = SoFurryFolderPool(
          id: folder.id,
          username: username,
          title: folder.name,
          url: soFurryFolderUrl(username, folder.id),
          count: folder.count,
        );
        final SoFurryFolderPool? known = byKey[own.poolKey];
        byKey[own.poolKey] = known == null
            ? own
            : known.copyWith(title: own.title, count: own.count ?? known.count);
      }
    }
    final List<SoFurryFolderPool> pools = byKey.values.toList()
      ..sort((a, b) {
        // Own folders first, then detected artist pools.
        final bool aOwn = a.username == username;
        final bool bOwn = b.username == username;
        if (aOwn != bOwn) return aOwn ? -1 : 1;
        final int byArtist = a.username.toLowerCase().compareTo(
          b.username.toLowerCase(),
        );
        return byArtist != 0
            ? byArtist
            : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return pools;
  }

  String get _statusText {
    final int found = _pools.length;
    final String pools = '$found pool${found == 1 ? '' : 's'} found';
    if (_scanning) {
      return 'Scanning your SoFurry likes and gallery… '
          '$_scanned scanned, $pools.';
    }
    if (_scanError != null) {
      return 'Failed to scan SoFurry likes/gallery: $_scanError'
          '${_scanned > 0 ? ' ($_scanned scanned, $pools so far.)' : ''}';
    }
    if (_paused) {
      return 'Scan paused so it does not load forever: '
          '$_scanned scanned, $pools so far. '
          'Continue scanning to check more.';
    }
    if (_stopped) {
      return 'Scan stopped: $_scanned scanned, $pools so far. '
          'Continue scanning to check more.';
    }
    if (_scanComplete && _username != null) {
      return 'Scan complete: $_scanned likes/gallery posts '
          'scanned, $pools.'
          '${_failed > 0 ? ' $_failed submissions could not be read.' : ''}';
    }
    return 'SoFurry folders are pools. Tap one to open its reader.';
  }

  void _openSearch(String tags) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PostsPage(params: PostParams(tags: tags)),
      ),
    );
  }

  void _openPool(SoFurryFolderPool pool) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            preserveClientRoute(context, SoFurryFolderPoolPage(folder: pool)),
      ),
    );
  }

  Widget _statusBar() {
    final List<Widget> actions = [
      if (_scanning)
        TextButton(onPressed: _stopScan, child: const Text('Stop'))
      else if (_scanError != null)
        TextButton(
          onPressed: () => _startScan(),
          child: const Text('Try again'),
        )
      else if (_paused || _stopped)
        TextButton(
          onPressed: () => _startScan(),
          child: const Text('Continue scanning'),
        )
      else if (_scanComplete && _username != null)
        TextButton(
          onPressed: () => _startScan(restart: true),
          child: const Text('Scan again'),
        ),
    ];
    return Padding(
      padding: defaultListPadding.copyWith(bottom: 4),
      child: Row(
        children: [
          if (_scanning) ...[
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              _statusText,
              style: TextStyle(fontSize: 12, color: dimTextColor(context)),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String? username = _username;
    final List<SoFurryFolderPool> pools = _pools;
    return Column(
      children: [
        _statusBar(),
        if (_ownError != null)
          Padding(
            padding: defaultListPadding.copyWith(bottom: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Your own folders could not be loaded: $_ownError',
                style: TextStyle(fontSize: 12, color: dimTextColor(context)),
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: defaultActionListPadding,
              children: [
                if (username == null)
                  const ListTile(
                    leading: Icon(Icons.folder_outlined),
                    title: Text('SoFurry folders are pools'),
                    subtitle: Text(
                      'Your folders need SoFurry sign-in (Personal '
                      'Access Token or OAuth) — connect your '
                      'account in Edit account. As a guest you can '
                      'still browse/search and open any author '
                      'with user:<handle>, their likes with '
                      'fav:<handle> and a folder with '
                      'folder:<handle>/<folder-id>. Pools '
                      'detected on posts you open appear below.',
                    ),
                  )
                else ...[
                  ListTile(
                    leading: const Icon(Icons.favorite),
                    title: const Text('My likes'),
                    subtitle: const Text('Submissions you liked'),
                    onTap: () => _openSearch('fav:$username'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: const Text('My gallery'),
                    subtitle: Text('user:$username'),
                    onTap: () => _openSearch('user:$username'),
                  ),
                ],
                const ListTile(
                  title: Text(
                    'Folders',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (pools.isEmpty)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(
                      _scanning
                          ? 'Scanning for folder pools…'
                          : _paused || _stopped
                          ? 'No folder pools found yet'
                          : _scanComplete && username != null
                          ? 'No folder pools found in your likes '
                                'or gallery yet'
                          : 'No folder pools detected yet',
                    ),
                    subtitle: Text(
                      _scanning
                          ? 'Pools appear here as they are found.'
                          : _paused || _stopped
                          ? 'Continue scanning to check more.'
                          : 'Open a post that belongs to a folder '
                                'and its pool appears here.',
                    ),
                  )
                else
                  for (final SoFurryFolderPool pool in pools)
                    ListTile(
                      leading: pool.cover == null
                          ? const Icon(Icons.folder_outlined)
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.network(
                                pool.cover!,
                                width: 56,
                                height: 56,
                                fit: BoxFit.cover,
                                headers: mediaHttpHeaders(pool.cover!),
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.folder_outlined),
                              ),
                            ),
                      title: Text(pool.title),
                      subtitle: Text(
                        [
                          'Folder pool',
                          pool.username,
                          if (pool.count != null)
                            '${pool.count} submission${pool.count == 1 ? '' : 's'}',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.arrow_right),
                      onTap: () => _openPool(pool),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Loads one SoFurry folder pool for [SoFurryFolderPoolPage].
typedef SoFurryFolderLoader =
    Future<({SoFurryFolderPool folder, List<Post> posts})> Function(
      SoFurryFolderPool folder,
      CancelToken cancelToken,
    );

/// A SoFurry author folder as a synthetic pool: pages in
/// chapter order, reader/grid toggle, swipe between pages,
/// selectable artist, About with local Subscribe + NSFW/AI
/// marks + Send to Comics.
class SoFurryFolderPoolPage extends StatefulWidget {
  const SoFurryFolderPoolPage({
    super.key,
    required this.folder,
    this.loader,
    this.loadTimeout = const Duration(seconds: 90),
  });

  final SoFurryFolderPool folder;
  final SoFurryFolderLoader? loader;
  final Duration loadTimeout;

  @override
  State<SoFurryFolderPoolPage> createState() => _SoFurryFolderPoolPageState();
}

class _SoFurryFolderPoolPageState extends State<SoFurryFolderPoolPage> {
  late SoFurryFolderPool _folder = widget.folder;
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
    _cancelToken?.cancel('Folder pool reader closed.');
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
      final SoFurryFolderLoader loader =
          widget.loader ??
          (folder, cancelToken) => context
              .read<Client>()
              .posts
              .soFurryFolderPool(folder: folder, cancelToken: cancelToken);
      final ({SoFurryFolderPool folder, List<Post> posts}) result =
          await loader(widget.folder, token).timeout(
            widget.loadTimeout,
            onTimeout: () {
              token.cancel('Folder pool load timed out.');
              throw TimeoutException(
                'SoFurry did not answer within '
                '${widget.loadTimeout.inSeconds} seconds.',
              );
            },
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _folder = result.folder;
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
          PostsPage(params: PostParams(tags: 'user:${_folder.username}')),
        ),
      ),
    );
  }

  Widget _header() {
    final String? cover = _folder.cover;
    return ListTile(
      leading: cover == null
          ? const Icon(Icons.folder_outlined)
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                cover,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                headers: mediaHttpHeaders(cover),
                errorBuilder: (_, _, _) => const Icon(Icons.folder_outlined),
              ),
            ),
      title: Text(_folder.title),
      subtitle: Text(
        [
          _folder.username,
          if (_posts != null) '${_posts!.length} pages',
          if (_folder.description.isNotEmpty) _folder.description,
        ].join(' · '),
      ),
      trailing: const Icon(Icons.arrow_right),
      onTap: _openArtist,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Post>? posts = _posts;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_folder.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: _folder.title,
              description: _folder.description,
              shareUrl: _folder.url,
              poolKey: _folder.poolKey,
              artist: _folder.username,
              cover: _folder.cover ?? posts?.firstOrNull?.preview,
              count: posts?.length ?? _folder.count,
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
                      'Could not load this SoFurry folder pool: '
                      '$_error',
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
                _header(),
                const Divider(height: 1),
                Expanded(
                  child: posts.isEmpty
                      ? const Center(child: Text('This folder is empty.'))
                      : _reader
                      ? ListView.builder(
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
                            final String? url = post.preview ?? post.sample;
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

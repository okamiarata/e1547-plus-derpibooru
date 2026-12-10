import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The Pools page for a SoFurry identity: author folders are
/// synthetic pools (Okami, 2026-12-09), so this page lists the
/// signed-in user's own folders (official API, PAT/OAuth) and
/// tapping one opens its pool reader/grid. "My likes" opens
/// `fav:<handle>`. As guest it says honestly how folders and
/// likes open by search instead.
class SoFurryFoldersPage extends StatefulWidget {
  const SoFurryFoldersPage({super.key});

  @override
  State<SoFurryFoldersPage> createState() => _SoFurryFoldersPageState();
}

class _SoFurryFoldersPageState extends State<SoFurryFoldersPage> {
  List<SoFurryFolder> _folders = const [];
  String? _username;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Client client = context.read<Client>();
      final SoFurrySession? session = client.soFurrySession.session;
      _username = session?.username ?? client.identity.username;
      if (session == null) {
        if (!mounted) return;
        setState(() {
          _folders = const [];
          _loading = false;
        });
        return;
      }
      final List<SoFurryFolder> folders = await SoFurryApiClient(
        dio: client.dio,
        store: client.soFurrySession,
      ).ownFolders();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _openSearch(String tags) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PostsPage(params: PostParams(tags: tags)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Object? error = _error;
    final String? username = _username;
    if (!_loading && username == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'SoFurry folders are pools in the app. Your folders need '
            'SoFurry sign-in (Personal Access Token or OAuth) — '
            'connect your account in Edit account. As a guest '
            'you can still browse/search and open any author '
            'with user:<handle>, '
            'their likes with fav:<handle> and a folder with '
            'folder:<handle>/<folder-id>.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: defaultListPadding.copyWith(bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'SoFurry folders are pools. Tap one to open '
              'its reader.',
              style: TextStyle(fontSize: 12, color: dimTextColor(context)),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && _folders.isEmpty
              ? IconMessage(
                  title: Text(
                    'Failed to load folders: $error',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.error_outline),
                  action: FilledButton(
                    onPressed: _load,
                    child: const Text('Try again'),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: defaultActionListPadding,
                    children: [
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
                      const ListTile(
                        title: Text(
                          'Folders',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_folders.isEmpty)
                        const ListTile(
                          leading: Icon(Icons.folder_outlined),
                          title: Text('No folders yet'),
                        )
                      else
                        for (final SoFurryFolder folder in _folders)
                          ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(folder.name),
                            subtitle: folder.count == null
                                ? null
                                : Text(
                                    folder.count == 1
                                        ? '1 submission'
                                        : '${folder.count} submissions',
                                  ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => preserveClientRoute(
                                  context,
                                  SoFurryFolderPoolPage(
                                    folder: SoFurryFolderPool(
                                      id: folder.id,
                                      username: username!,
                                      title: folder.name,
                                      url: soFurryFolderUrl(
                                        username,
                                        folder.id,
                                      ),
                                      count: folder.count,
                                    ),
                                  ),
                                ),
                              ),
                            ),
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

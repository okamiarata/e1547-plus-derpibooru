import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The Pools page for a DeviantArt identity: DeviantArt has no
/// pools, so this page lists the account's collections
/// (favourites folders) and gallery folders instead — the
/// counterpart of Bluesky custom feeds / Twitter lists.
///
/// Collections and folders need the OAuth sign-in; as guest the
/// page says so honestly and points at Edit account. Tapping a
/// folder opens it as a post grid (`collection:<folderid>` /
/// `galleryfolder:<folderid>` search), and "All favourites"
/// opens `fav:<username>`.
class DeviantArtCollectionsPage extends StatefulWidget {
  const DeviantArtCollectionsPage({super.key});

  @override
  State<DeviantArtCollectionsPage> createState() =>
      _DeviantArtCollectionsPageState();
}

class _DeviantArtCollectionsPageState extends State<DeviantArtCollectionsPage> {
  List<DeviantArtFolder> _collections = const [];
  List<DeviantArtFolder> _galleryFolders = const [];
  String? _username;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  DeviantArtApiClient get _api {
    final Client client = context.read<Client>();
    return DeviantArtApiClient(
      dio: client.dio,
      store: client.deviantArtSession,
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final DeviantArtApiClient api = _api;
      final DeviantArtSession? session = api.session;
      _username = session?.username;
      if (session == null) {
        if (!mounted) return;
        setState(() {
          _collections = const [];
          _galleryFolders = const [];
          _loading = false;
        });
        return;
      }
      final List<DeviantArtFolder> collections = await api.collectionFolders(
        username: session.username,
      );
      final List<DeviantArtFolder> galleryFolders = await api.galleryFolders(
        username: session.username,
      );
      if (!mounted) return;
      setState(() {
        _collections = collections;
        _galleryFolders = galleryFolders;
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
        builder: (_) => preserveClientRoute(
          context,
          PostsPage(params: PostParams(tags: tags)),
        ),
      ),
    );
  }

  Widget _folderTile(DeviantArtFolder folder, {required bool collection}) {
    final String? previewUrl = folder.previewUrl;
    return ListTile(
      leading: previewUrl == null
          ? Icon(collection ? Icons.favorite_border : Icons.folder_outlined)
          : MediaKindOverlay(
              kind: mediaKindForName(previewUrl),
              child: CachedNetworkImage(
                imageUrl: previewUrl,
                cacheManager: DefaultCacheManager(),
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => Icon(
                  collection ? Icons.favorite_border : Icons.folder_outlined,
                ),
              ),
            ),
      title: Text(folder.name),
      subtitle: Text(
        folder.size == 1 ? '1 deviation' : '${folder.size} deviations',
      ),
      onTap: () => _openSearch(
        collection
            ? 'user:$_username collection:${folder.folderId}'
            : 'user:$_username galleryfolder:${folder.folderId}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Object? error = _error;
    final String? username = _username;
    if (!_loading && username == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            context.tr(
              'DeviantArt has no pools in the app. Collections and favourites need DeviantArt OAuth sign-in — connect your account in Edit account. As a guest you can still browse galleries and search.',
            ),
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
              context.tr(
                'DeviantArt has no pools, so this page shows your collections and gallery folders instead. Tap one to open it.',
              ),
              style: TextStyle(fontSize: 12, color: dimTextColor(context)),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && _collections.isEmpty && _galleryFolders.isEmpty
              ? IconMessage(
                  title: Text(
                    'Failed to load collections: $error',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.error_outline),
                  action: FilledButton(
                    onPressed: _load,
                    child: Text(context.tr('Try again')),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: defaultActionListPadding,
                    children: [
                      ListTile(
                        title: Text(
                          context.tr('Collections'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.favorite),
                        title: Text(context.tr('All favourites')),
                        subtitle: Text(
                          context.tr(
                            'Every favourited deviation, all collections',
                          ),
                        ),
                        onTap: () => _openSearch('fav:$username'),
                      ),
                      if (_collections.isEmpty)
                        ListTile(
                          leading: Icon(Icons.favorite_border),
                          title: Text(context.tr('No collection folders yet')),
                        )
                      else
                        for (final DeviantArtFolder folder in _collections)
                          _folderTile(folder, collection: true),
                      ListTile(
                        title: Text(
                          context.tr('Gallery folders'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_galleryFolders.isEmpty)
                        ListTile(
                          leading: Icon(Icons.folder_outlined),
                          title: Text(context.tr('No gallery folders yet')),
                        )
                      else
                        for (final DeviantArtFolder folder in _galleryFolders)
                          _folderTile(folder, collection: false),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

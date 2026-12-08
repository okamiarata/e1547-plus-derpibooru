import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The Pools page for a SoFurry identity: SoFurry has no
/// pools, so this page lists the signed-in user's own folders
/// (official API, PAT/OAuth) instead. Tapping a folder opens
/// it as a post grid (`folder:<handle>/<folder-id>`); "My
/// likes" opens `fav:<handle>`. As guest it says honestly how
/// folders and likes open by search instead.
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
            'SoFurry has no pools in the app. Your folders need '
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
              'SoFurry has no pools, so this page shows your '
              'folders instead. Tap one to open it.',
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
                            onTap: () =>
                                _openSearch('folder:$username/${folder.id}'),
                          ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

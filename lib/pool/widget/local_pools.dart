import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §425: create a local pool from a Gallery multiple
/// selection. Asks for a title (description optional),
/// saves it locally only, then shows the created message
/// with a View action that opens the pool.
Future<LocalPool?> createLocalPoolFromSelection(
  BuildContext context, {
  required String host,
  required List<Post> posts,
  String initialTitle = '',
}) async {
  final NavigatorState navigator = Navigator.of(context);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final LocalPool? pool = await showCreateLocalPoolDialog(
    context,
    host: host,
    posts: posts,
    initialTitle: initialTitle,
  );
  if (pool == null) return null;
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: Text('Pool created: ${pool.title}'),
      action: SnackBarAction(
        label: context.tr('View'),
        onPressed: () => navigator.push(
          MaterialPageRoute(
            builder: (context) =>
                preserveClientRoute(context, LocalPoolPage(poolId: pool.id)),
          ),
        ),
      ),
    ),
  );
  return pool;
}

/// Title/description dialog for a new local pool.
Future<LocalPool?> showCreateLocalPoolDialog(
  BuildContext context, {
  required String host,
  required List<Post> posts,
  String initialTitle = '',
}) async {
  final TextEditingController title = TextEditingController(text: initialTitle);
  final TextEditingController description = TextEditingController();
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Create local pool')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${posts.length} selected posts, in selection order. '
            'Saved only in FluffyHoofs, under Pools · My Pools.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: title,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Pool title',
              hintText: context.tr('My pool'),
            ),
            onSubmitted: (_) => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: description,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.tr('Create pool')),
        ),
      ],
    ),
  );
  if (confirmed != true) return null;
  return LocalPools.instance.create(
    title: title.text,
    description: description.text,
    host: host,
    posts: posts,
  );
}

Future<void> _renameLocalPool(BuildContext context, LocalPool pool) async {
  final TextEditingController title = TextEditingController(text: pool.title);
  final TextEditingController description = TextEditingController(
    text: pool.description,
  );
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Edit local pool')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Pool title'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: description,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.tr('Save')),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await LocalPools.instance.rename(
      pool.id,
      title: title.text,
      description: description.text,
    );
  }
}

Future<bool> _deleteLocalPool(BuildContext context, LocalPool pool) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Delete local pool?')),
      content: Text(
        '“${pool.title}” is removed from My Pools. '
        'The posts stay on their source.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.tr('Delete')),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await LocalPools.instance.delete(pool.id);
  return true;
}

class _LocalPoolMenu extends StatelessWidget {
  _LocalPoolMenu({required this.pool, this.onDeleted});

  final LocalPool pool;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: context.tr('Pool options'),
      onSelected: (value) async {
        if (value == 'edit') {
          await _renameLocalPool(context, pool);
        } else if (value == 'delete') {
          if (await _deleteLocalPool(context, pool)) onDeleted?.call();
        } else if (value == 'share' || value == 'export') {
          // §495: local pools export whole too, pages and
          // images included, never a bare .txt.
          await shareOrExportPool(
            context,
            export: value == 'export',
            title: pool.title,
            description: pool.description,
            loadPages: () async => pool.posts,
          );
        }
      },
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
        PopupMenuItem(value: 'edit', child: Text(context.tr('Edit'))),
        PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
      ],
    );
  }
}

/// §425: Pools · My Pools — the local pools created from
/// Gallery selections, as a grid (never a list).
class MyLocalPoolsView extends StatefulWidget {
  const MyLocalPoolsView({super.key});

  @override
  State<MyLocalPoolsView> createState() => _MyLocalPoolsViewState();
}

class _MyLocalPoolsViewState extends State<MyLocalPoolsView> {
  @override
  void initState() {
    super.initState();
    LocalPools.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: LocalPools.instance.version,
      builder: (context, _, _) => ValueListenableBuilder<bool>(
        valueListenable: nsfwHiddenSwitch,
        builder: (context, nsfwHidden, _) {
          final List<LocalPool> pools = LocalPools.instance.all(
            nsfwHidden: nsfwHidden,
          );
          if (pools.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  context.tr(
                    'No local pools yet.\n\nIn Gallery, select several posts, tap + and choose Create local pool. It appears here, in Pools · My Pools.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: customGridDelegate(context),
            itemCount: pools.length,
            itemBuilder: (context, i) => _LocalPoolTile(pool: pools[i]),
          );
        },
      ),
    );
  }
}

class _LocalPoolTile extends StatelessWidget {
  const _LocalPoolTile({required this.pool});

  final LocalPool pool;

  @override
  Widget build(BuildContext context) {
    final Post? cover = pool.cover;
    final String? coverUrl = cover?.preview ?? cover?.sample;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                preserveClientRoute(context, LocalPoolPage(poolId: pool.id)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (coverUrl == null)
                    const Center(child: Icon(Icons.collections))
                  else
                    Image.network(
                      coverUrl,
                      fit: BoxFit.cover,
                      headers: mediaHttpHeaders(coverUrl),
                      errorBuilder: (context, error, stack) =>
                          const Center(child: Icon(Icons.collections)),
                    ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Material(
                      type: MaterialType.transparency,
                      child: _LocalPoolMenu(pool: pool),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pool.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${pool.posts.length} posts · ${pool.host}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

/// One local pool: its posts in pool order, with the same
/// grid/reading selector as source pools and comics.
class LocalPoolPage extends StatefulWidget {
  const LocalPoolPage({super.key, required this.poolId});

  final String poolId;

  @override
  State<LocalPoolPage> createState() => _LocalPoolPageState();
}

class _LocalPoolPageState extends State<LocalPoolPage> {
  ComicViewMode _mode = ComicViewMode.grid;

  @override
  void initState() {
    super.initState();
    LocalPools.instance.load();
    loadComicViewMode().then((mode) {
      if (mounted) setState(() => _mode = mode);
    });
  }

  void _setMode(ComicViewMode mode) {
    setState(() => _mode = mode);
    saveComicViewMode(mode);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: LocalPools.instance.version,
      builder: (context, _, _) => ValueListenableBuilder<bool>(
        valueListenable: nsfwHiddenSwitch,
        builder: (context, nsfwHidden, _) {
          final LocalPool? pool = LocalPools.instance.byId(widget.poolId);
          if (pool == null) {
            return Scaffold(
              appBar: DefaultAppBar(title: Text(context.tr('My Pools'))),
              body: Center(
                child: Text(context.tr('This local pool no longer exists.')),
              ),
            );
          }
          final List<Post> posts = pool.visiblePosts(nsfwHidden: nsfwHidden);
          return Scaffold(
            appBar: DefaultAppBar(
              title: Text(pool.title),
              actions: [
                ComicViewModeMenuButton(mode: _mode, onChanged: _setMode),
                _LocalPoolMenu(
                  pool: pool,
                  onDeleted: () => Navigator.of(context).maybePop(),
                ),
                const ContextDrawerButton(),
              ],
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Text(
                    [
                      '${posts.length} posts',
                      pool.host,
                      if (pool.description.isNotEmpty) pool.description,
                    ].join(' · '),
                  ),
                ),
                Expanded(
                  child: posts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              context.tr(
                                'Nothing to show here with the current NSFW switch.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : PoolPostsView(
                          posts: posts,
                          mode: _mode,
                          onTapPost: (i) => pushPostListDetailGallery(
                            context,
                            posts: posts,
                            initialIndex: i,
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

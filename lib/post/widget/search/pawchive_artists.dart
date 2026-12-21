import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

/// §871 Pawchive Artists (Okami 2026-12-21: «un boton
/// de Artists como el que esta en yerf, ya que tiene su
/// propia secciòn de creadores, su propio buscador de
/// creadores, y su propio like para creadores»).
///
/// Same shape as the Yerf artist index (contacts-style
/// rows, own search field, tap opens the creator's
/// posts), with Pawchive's own surfaces from the HARs:
/// the creators index (`/api/v1/creators`, filtered and
/// sorted client side like `/artists`), service filter
/// (Patreon / Pixiv Fanbox / SubscribeStar), site sort
/// orders (Popularity / Date Updated / Date Indexed /
/// Alphabetical / Service), random creator
/// (`/artists/random`) and the creator favourite write
/// (heart, signed in only; guest sees no fake like).
/// Rows are people, not images: circle icon + name,
/// never a thumbnail list.
class PawchiveArtistsPage extends StatefulWidget {
  const PawchiveArtistsPage({super.key, this.favoritesOnly = false});

  /// §877 Follows: only favourite creators from
  /// `/favorites`, same contacts rows and heart.
  final bool favoritesOnly;

  @override
  State<PawchiveArtistsPage> createState() => _PawchiveArtistsPageState();
}

class _PawchiveArtistsPageState extends State<PawchiveArtistsPage> {
  Client? _client;
  Future<List<PawchiveCreator>>? _future;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _service;
  PawchiveCreatorSort _sort = PawchiveCreatorSort.favorited;

  /// Heart state per creator key, seeded from
  /// `/favorites` when signed in (§877); guest sees no
  /// heart at all.
  final Map<String, bool> _liked = {};
  final Set<String> _busy = {};
  bool _randomBusy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _future = widget.favoritesOnly
          ? client.posts.pawchiveFavoriteCreators()
          : client.posts.pawchiveCreators();
      if (hasPawchiveSession(client.identity.headers)) {
        client.posts.pawchiveFavoriteCreatorKeys().then((keys) {
          if (!mounted) return;
          setState(() {
            for (final String key in keys) {
              _liked[key] = true;
            }
          });
        }, onError: (Object _) {});
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    final Client client = context.read<Client>();
    setState(() {
      _future = widget.favoritesOnly
          ? client.posts.pawchiveFavoriteCreators(refresh: true)
          : client.posts.pawchiveCreators(refresh: true);
    });
  }

  void _open(PawchiveCreator creator) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) =>
          PostsPage(params: PostParams(tags: creator.queryToken)),
    ),
  );

  Future<void> _random() async {
    if (_randomBusy) return;
    final Client client = context.read<Client>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _randomBusy = true);
    try {
      final String token = await client.posts.pawchiveRandomCreatorToken();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => PostsPage(params: PostParams(tags: token)),
        ),
      );
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _randomBusy = false);
    }
  }

  Future<void> _toggleLike(PawchiveCreator creator) async {
    final String key = '${creator.service}:${creator.creatorId}';
    if (_busy.contains(key)) return;
    final Client client = context.read<Client>();
    final messenger = ScaffoldMessenger.of(context);
    final bool next = !(_liked[key] ?? false);
    setState(() => _busy.add(key));
    try {
      pawchiveRegisterCreator(creator.service, creator.creatorId);
      await client.users.setArtistFollow(
        User(
          id: int.tryParse(creator.creatorId) ?? 0,
          name: creator.name,
          avatarId: null,
          avatarUrl: creator.iconUrl,
          about: null,
          stats: null,
        ),
        follow: next,
      );
      client.posts.pawchiveNoteCreatorFavorite(key, favorite: next);
      if (mounted) setState(() => _liked[key] = next);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  String _serviceLabel(String service) => switch (service) {
    'patreon' => 'Patreon',
    'fanbox' => 'Pixiv Fanbox',
    'subscribestar' => 'SubscribeStar',
    _ => service,
  };

  String _subtitle(PawchiveCreator creator) {
    final List<String> parts = [_serviceLabel(creator.service)];
    if (_sort == PawchiveCreatorSort.updated && creator.updated != null) {
      parts.add(
        'Updated ${creator.updated!.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}',
      );
    } else if (_sort == PawchiveCreatorSort.indexed &&
        creator.indexed != null) {
      parts.add(
        'Indexed ${creator.indexed!.toIso8601String().substring(0, 10)}',
      );
    } else if (creator.favorited > 0) {
      parts.add('${creator.favorited} favourites');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final bool signedIn = hasPawchiveSession(client.identity.headers);
    return RouterDrawerEntry<PawchiveArtistsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr(widget.favoritesOnly ? 'Follows' : 'Artists')),
          actions: [
            if (!widget.favoritesOnly)
              IconButton(
                icon: const Icon(Icons.shuffle),
                tooltip: context.tr('Random creator'),
                onPressed: _randomBusy ? null : _random,
              ),
            const ContextDrawerButton(),
          ],
        ),
        drawer: routerDrawerFor(context),
        body: Column(
          children: [
            Padding(
              padding: defaultActionListPadding,
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: context.tr('Search creators'),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _service,
                      decoration: InputDecoration(
                        labelText: context.tr('Service'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          child: Text(context.tr('All services')),
                        ),
                        const DropdownMenuItem(
                          value: 'patreon',
                          child: Text('Patreon'),
                        ),
                        const DropdownMenuItem(
                          value: 'fanbox',
                          child: Text('Pixiv Fanbox'),
                        ),
                        const DropdownMenuItem(
                          value: 'subscribestar',
                          child: Text('SubscribeStar'),
                        ),
                      ],
                      onChanged: (value) => setState(() => _service = value),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<PawchiveCreatorSort>(
                      initialValue: _sort,
                      decoration: InputDecoration(
                        labelText: context.tr('Sort'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: PawchiveCreatorSort.favorited,
                          child: Text(context.tr('Popularity')),
                        ),
                        DropdownMenuItem(
                          value: PawchiveCreatorSort.updated,
                          child: Text(context.tr('Date Updated')),
                        ),
                        DropdownMenuItem(
                          value: PawchiveCreatorSort.indexed,
                          child: Text(context.tr('Date Indexed')),
                        ),
                        DropdownMenuItem(
                          value: PawchiveCreatorSort.name,
                          child: Text(context.tr('Alphabetical Order')),
                        ),
                        DropdownMenuItem(
                          value: PawchiveCreatorSort.service,
                          child: Text(context.tr('Service')),
                        ),
                      ],
                      onChanged: (value) => setState(
                        () => _sort = value ?? PawchiveCreatorSort.favorited,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<PawchiveCreator>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: HexagonalLoadingIndicator());
                  }
                  if (snapshot.hasError) {
                    return IconMessage(
                      title: Text(
                        'Failed to load creators: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                      icon: const Icon(Icons.warning_amber),
                      action: FilledButton(
                        onPressed: _reload,
                        child: Text(context.tr('Try again')),
                      ),
                    );
                  }
                  final List<PawchiveCreator> creators = pawchiveFilterCreators(
                    snapshot.data ?? const [],
                    query: _query,
                    service: _service,
                    sort: _sort,
                  );
                  if (creators.isEmpty) {
                    return IconMessage(
                      title: Text(context.tr('No creators match')),
                      icon: const Icon(Icons.search_off),
                    );
                  }
                  // The index is ~100k creators; the list
                  // builds lazily and search narrows it.
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView.builder(
                      padding: defaultActionListPadding,
                      itemCount: creators.length,
                      itemBuilder: (context, index) {
                        final PawchiveCreator creator = creators[index];
                        final String key =
                            '${creator.service}:${creator.creatorId}';
                        final bool liked = _liked[key] ?? false;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: NetworkImage(creator.iconUrl),
                            onBackgroundImageError: (_, _) {},
                            child: const Icon(Icons.person),
                          ),
                          title: Text(
                            creator.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(_subtitle(creator)),
                          trailing: signedIn
                              ? IconButton(
                                  icon: Icon(
                                    liked
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    color: liked ? Colors.pinkAccent : null,
                                  ),
                                  tooltip: context.tr(
                                    liked
                                        ? 'Remove creator favourite'
                                        : 'Favourite creator',
                                  ),
                                  onPressed: _busy.contains(key)
                                      ? null
                                      : () => _toggleLike(creator),
                                )
                              : null,
                          onTap: () => _open(creator),
                        );
                      },
                    ),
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

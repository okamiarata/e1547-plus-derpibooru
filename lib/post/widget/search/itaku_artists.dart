import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

/// §1256 Itaku Artists (Okami 2026-12-30 19:26 CST,
/// https://itaku.ee/home/users: «Y recuerda que
/// itaku tambien tiene buscador de artistas, como
/// pawchive»).
///
/// Same shape as Pawchive/Yerf Artists: contacts
/// rows (circle avatar + name, never thumbnails),
/// own search field, tap opens the artist profile.
/// Browse reads the proven profiles list newest
/// first, paginated by scroll; typing filters the
/// loaded rows and submitting resolves the exact
/// username (partial-name server search is not
/// HAR-proven, no parameter invented). Signed in,
/// each row carries the real Itaku follow toggle;
/// guest sees no fake follow.
class ItakuArtistsPage extends StatefulWidget {
  const ItakuArtistsPage({super.key});

  @override
  State<ItakuArtistsPage> createState() => _ItakuArtistsPageState();
}

class _ItakuArtistsPageState extends State<ItakuArtistsPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ItakuFollow> _artists = [];
  final Map<String, bool> _following = {};
  final Set<String> _busy = {};
  String _query = '';
  int _page = 0;
  bool _hasNext = true;
  bool _loading = false;
  bool _started = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadMore();
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >
          _scrollController.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasNext) return;
    setState(() => _loading = true);
    try {
      final ItakuArtistsResult page = await context
          .read<Client>()
          .users
          .itakuArtistsBrowsePage(page: _page + 1);
      if (!mounted) return;
      setState(() {
        _page++;
        _hasNext = page.hasNext && page.artists.isNotEmpty;
        final Set<String> seen = {
          for (final ItakuFollow a in _artists) a.username.toLowerCase(),
        };
        for (final ItakuFollow artist in page.artists) {
          if (seen.add(artist.username.toLowerCase())) {
            _artists.add(artist);
            _following[artist.username] = artist.youFollow;
          }
        }
        _error = null;
      });
    } on Object catch (error) {
      if (mounted && _artists.isEmpty) {
        setState(() => _error = '$error');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _searchExact(String value) async {
    final String name = value.trim();
    if (name.isEmpty) return;
    final ItakuFollow? artist = await context
        .read<Client>()
        .users
        .itakuArtistSearch(name);
    if (!mounted) return;
    if (artist == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('No public Itaku artist with that username'),
          ),
        ),
      );
      return;
    }
    setState(() {
      _artists.removeWhere(
        (a) => a.username.toLowerCase() == artist.username.toLowerCase(),
      );
      _artists.insert(0, artist);
      _following[artist.username] = artist.youFollow;
    });
  }

  Future<void> _toggleFollow(ItakuFollow artist) async {
    if (_busy.contains(artist.username)) return;
    final bool next = !(_following[artist.username] ?? false);
    setState(() => _busy.add(artist.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: artist.username,
          avatarId: null,
          avatarUrl: artist.avatarUrl,
          about: null,
          stats: null,
        ),
        follow: next,
      );
      if (mounted) {
        setState(() => _following[artist.username] = next);
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(artist.username));
    }
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final bool signedIn = hasItakuSession(client.identity.headers);
    final List<ItakuFollow> artists = itakuFilterArtists(_artists, _query);
    return RouterDrawerEntry<ItakuArtistsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Artists')),
          actions: const [ContextDrawerButton()],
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
                  hintText: context.tr('Search artists'),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
                onSubmitted: _searchExact,
              ),
            ),
            Expanded(
              child: _error != null
                  ? IconMessage(
                      title: Text(
                        'Failed to load artists: $_error',
                        textAlign: TextAlign.center,
                      ),
                      icon: const Icon(Icons.warning_amber),
                      action: FilledButton(
                        onPressed: () {
                          setState(() => _error = null);
                          _loadMore();
                        },
                        child: Text(context.tr('Try again')),
                      ),
                    )
                  : _artists.isEmpty && _loading
                  ? const Center(child: HexagonalLoadingIndicator())
                  : artists.isEmpty
                  ? IconMessage(
                      title: Text(context.tr('No artists match')),
                      icon: const Icon(Icons.search_off),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: defaultActionListPadding,
                      itemCount: artists.length + (_loading ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= artists.length) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: HexagonalLoadingIndicator(),
                            ),
                          );
                        }
                        final ItakuFollow artist = artists[index];
                        final bool following =
                            _following[artist.username] ?? false;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: artist.avatarUrl == null
                                ? null
                                : NetworkImage(artist.avatarUrl!),
                            onBackgroundImageError: (_, _) {},
                            child: const Icon(Icons.person),
                          ),
                          title: Text(
                            artist.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('@${artist.username}'),
                          trailing: signedIn
                              ? TextButton(
                                  onPressed: _busy.contains(artist.username)
                                      ? null
                                      : () => _toggleFollow(artist),
                                  child: Text(
                                    context.tr(
                                      following ? 'Following' : 'Follow',
                                    ),
                                  ),
                                )
                              : null,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) =>
                                  UserLoadingPage.name(artist.username),
                            ),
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

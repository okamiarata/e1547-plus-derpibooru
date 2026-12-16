import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The Yerf artist index: every artist on the archive, with a
/// client-side search field. Tapping an artist opens their
/// gallery (`user:<slug>`).
///
/// A list of NAMES, not images: the rows read like the contact
/// list — a circle avatar with the artist's initials plus the
/// display name, no thumbnails (Yerf has no artist photos, and
/// images are never shown as a list). The gallery itself is the
/// existing grid flow. Pull to refresh reloads the index.
class YerfArtistsPage extends StatefulWidget {
  const YerfArtistsPage({super.key});

  @override
  State<YerfArtistsPage> createState() => _YerfArtistsPageState();
}

class _YerfArtistsPageState extends State<YerfArtistsPage> {
  Client? _client;
  Future<List<YerfArtist>>? _future;

  final TextEditingController _searchController = TextEditingController();

  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _future = client.posts.yerfArtists();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    final Client client = context.read<Client>();
    // Block body, not `setState(() => _future = ...)`: the arrow
    // form returns the assigned Future and trips Flutter's
    // setState assertion in debug mode.
    setState(() {
      _future = client.posts.yerfArtists();
    });
  }

  List<YerfArtist> _filtered(List<YerfArtist> artists) {
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) return artists;
    // The display name includes the alias in parentheses, so
    // "krazyklaws" matches "A. Ann Magnotte (KrazyKlaws)".
    return artists
        .where((artist) => artist.name.toLowerCase().contains(query))
        .toList();
  }

  void _open(YerfArtist artist) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) =>
          PostsPage(params: PostParams(tags: 'user:${artist.slug}')),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return RouterDrawerEntry<YerfArtistsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Artists')),
          actions: [ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: Column(
          children: [
            Padding(
              padding: defaultActionListPadding,
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: context.tr('Search artists'),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<YerfArtist>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: HexagonalLoadingIndicator());
                  }
                  if (snapshot.hasError) {
                    return IconMessage(
                      title: Text(
                        'Failed to load artists: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                      icon: const Icon(Icons.warning_amber),
                      action: FilledButton(
                        onPressed: _reload,
                        child: Text(context.tr('Try again')),
                      ),
                    );
                  }
                  final List<YerfArtist> artists = snapshot.data ?? const [];
                  if (artists.isEmpty) {
                    return IconMessage(
                      title: Text(context.tr('No artists listed')),
                      icon: Icon(Icons.people),
                    );
                  }
                  final List<YerfArtist> filtered = _filtered(artists);
                  if (filtered.isEmpty) {
                    return IconMessage(
                      title: Text('No artists match "$_query"'),
                      icon: const Icon(Icons.search_off),
                    );
                  }
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView.builder(
                      padding: defaultActionListPadding,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final YerfArtist artist = filtered[index];
                        return ListTile(
                          leading: _ArtistAvatar(name: artist.name),
                          title: Text(artist.name),
                          onTap: () => _open(artist),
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

/// The artist's avatar as a circle, like the contact list's
/// avatar placeholder (ContactAvatar): the artist's initials on
/// a tinted circle. Yerf has no artist photos, so there is no
/// image form — initials only, never a thumbnail.
///
/// A local copy of the contact avatar's initials style, not a
/// reuse: `ContactAvatar` needs a studio `Contact`, and the post
/// layer does not depend on the studio layer.
class _ArtistAvatar extends StatelessWidget {
  const _ArtistAvatar({required this.name});

  final String name;

  /// The initials: the first letters of the first two words,
  /// upper-cased — the same rule as `Contact.initials`.
  String get _initials {
    final List<String> words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first[0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    const double radius = 20;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.primaryContainer,
      ),
      clipBehavior: Clip.antiAlias,
      width: radius * 2,
      height: radius * 2,
      child: Center(
        child: Text(
          _initials,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).colorScheme.onPrimaryContainer,
            fontSize: radius * 0.8,
          ),
        ),
      ),
    );
  }
}

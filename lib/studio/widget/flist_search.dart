import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Search F-List characters and import the chosen profile
/// with the full F-List importer (preview first, like link
/// import). The query is passed to F-List unchanged, so the
/// syntax from the F-list Search Reference
/// (https://wiki.f-list.net/F-list_Search_Reference) applies.
/// Search uses the saved F-List website session when one is
/// connected (cookies only to f-list.net); public profile
/// import by link needs none.
Future<CharacterProfileSyncResult?> showFListSearchPage(BuildContext context) =>
    _showFListCharactersPage(context);

/// Recently created / recently updated F-List characters
/// (the site's character_browse.php feeds) and the
/// signed-in user's bookmarked characters (favorites, from
/// the dedicated bookmarks.php section), same contact rows
/// and full-profile import as search.
Future<CharacterProfileSyncResult?> showFListCharacterFeedPage(
  BuildContext context,
  FListCharacterFeed feed,
) => _showFListCharactersPage(context, feed: feed);

/// A user's characters (HAR flist-open-user 2026-12-10):
/// type a character name or paste a profile link and the
/// account's characters list as selectable/importable rows.
Future<CharacterProfileSyncResult?> showFListUserPage(BuildContext context) =>
    _showFListCharactersPage(context, userProfile: true);

/// Your/My Characters of the signed-in F-List account
/// (character_list.php), selectable/importable rows.
Future<CharacterProfileSyncResult?> showFListMyCharactersPage(
  BuildContext context,
) => _showFListCharactersPage(context, myCharacters: true);

/// §356: import from Favourites or Bookmarks, segmented.
/// Favourites are the F-List account's bookmarked
/// characters (getBookmarks.json, website session; on
/// F-List the heart is the bookmark). Bookmarks are the
/// local FluffyHoofs post bookmarks (§323) on f-list.net
/// — a different list, never merged with Favourites.
/// Both list contacts (avatar + name) and import the
/// full profile (with its linked pool) on tap.
enum FListImportTab { favourites, bookmarks }

Future<CharacterProfileSyncResult?> showFListFavouritesBookmarksPage(
  BuildContext context, {
  FListImportTab initialTab = FListImportTab.favourites,
}) => _showFListCharactersPage(context, importTab: initialTab);

/// §356: character names behind local F-List bookmarks:
/// profile link first, then uploader/artist, deduped.
List<FListSearchResult> fListLocalBookmarkCharacters(
  Iterable<LocalPostBookmark> records,
) {
  final Map<String, FListSearchResult> byName = {};
  for (final LocalPostBookmark record in records) {
    if (LocalPostBookmarks.normalizeHost(record.host) != 'f-list.net') {
      continue;
    }
    String? name = parseFListProfileLink(record.url);
    name ??= record.post.sources
        .map(parseFListProfileLink)
        .whereType<String>()
        .firstOrNull;
    name ??= record.artist;
    if (name == null || name.trim().isEmpty) continue;
    final String clean = name.trim();
    byName.putIfAbsent(
      clean.toLowerCase(),
      () => FListSearchResult(
        name: clean,
        avatarUrl: record.post.preview ?? record.post.sample,
        subtitle: 'Local bookmark · ${record.title}',
      ),
    );
  }
  return byName.values.toList();
}

Future<CharacterProfileSyncResult?> _showFListCharactersPage(
  BuildContext context, {
  FListCharacterFeed? feed,
  bool userProfile = false,
  bool myCharacters = false,
  FListImportTab? importTab,
}) async {
  // F-List characters are NSFW by definition: searching or
  // importing them with NSFW off asks first (activate/cancel).
  if (!await passNsfwGate(context)) return null;
  if (!context.mounted) return null;
  return Navigator.of(context).push<CharacterProfileSyncResult>(
    MaterialPageRoute(
      builder: (context) => FListSearchPage(
        feed: feed,
        userProfile: userProfile,
        myCharacters: myCharacters,
        importTab: importTab,
      ),
    ),
  );
}

class FListSearchPage extends StatefulWidget {
  const FListSearchPage({
    super.key,
    this.feed,
    this.userProfile = false,
    this.myCharacters = false,
    this.importTab,
    this.embedded = false,
    this.showImportTabs = true,
    this.onImported,
  });

  /// Null = character search; otherwise the created/updated
  /// character feed or bookmarks, loaded on open.
  final FListCharacterFeed? feed;

  /// True = open a user by character name/profile link and
  /// list that account's characters.
  final bool userProfile;

  /// True = Your/My Characters, loaded on open.
  final bool myCharacters;

  /// §356 segmented Favourites/Bookmarks import page.
  final FListImportTab? importTab;

  /// §385: body only, inside Fiction Gallery Favourites &
  /// Bookmarks (Characters tab); no own Scaffold/app bar.
  final bool embedded;

  /// §385: Fiction page owns the Favourites/Bookmarks
  /// segmented (identical copy of Feeds), so the panel
  /// hides its own and is keyed by tab instead.
  final bool showImportTabs;
  final void Function(CharacterProfileSyncResult result)? onImported;

  @override
  State<FListSearchPage> createState() => _FListSearchPageState();
}

class _FListSearchPageState extends State<FListSearchPage> {
  /// Automatic sign-in offered at most once per app run.
  static bool _autoSessionOffered = false;
  final TextEditingController _queryController = TextEditingController();
  List<FListSearchResult> _results = const [];
  String? _nextUrl;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  late FListImportTab? _tab = widget.importTab;

  @override
  void initState() {
    super.initState();
    if (widget.feed != null ||
        widget.myCharacters ||
        widget.importTab != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    final String query = _queryController.text.trim();
    // §578: Favourites/Bookmarks (Gallery Favourites
    // Characters) and My characters load without a query —
    // the empty-query guard is only for the manual search /
    // user lookup, it was blocking the favourites feed so
    // no characters ever appeared there.
    if (widget.feed == null &&
        _tab == null &&
        !widget.myCharacters &&
        query.isEmpty &&
        !more) {
      setState(
        () => _error = widget.userProfile
            ? 'Type a character name or paste a profile link first.'
            : 'Type a name or F-List search syntax first.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _results = const [];
        _nextUrl = null;
        _searched = false;
      }
    });
    try {
      final Identity? fListIdentity = await _fListIdentity();
      final FListSearchResultsPage page = _tab == FListImportTab.bookmarks
          ? FListSearchResultsPage(
              results: fListLocalBookmarkCharacters(await () async {
                await LocalPostBookmarks.instance.load();
                return LocalPostBookmarks.instance.all;
              }()),
            )
          : _tab == FListImportTab.favourites
          ? await fetchFListCharacterFeed(
              FListCharacterFeed.bookmarks,
              nextUrl: more ? _nextUrl : null,
              cookieHeader: customHostCookieHeader(fListIdentity?.headers),
              userAgent:
                  fListIdentity?.headers?[philomenaBrowserUserAgentHeader],
            )
          : widget.myCharacters
          ? FListSearchResultsPage(
              results: await fetchFListMyCharacters(
                cookieHeader: customHostCookieHeader(fListIdentity?.headers),
                userAgent:
                    fListIdentity?.headers?[philomenaBrowserUserAgentHeader],
              ),
            )
          : widget.userProfile
          ? FListSearchResultsPage(
              results: await fetchFListUserCharacters(
                query,
                cookieHeader: customHostCookieHeader(fListIdentity?.headers),
                userAgent:
                    fListIdentity?.headers?[philomenaBrowserUserAgentHeader],
              ),
            )
          : widget.feed == null
          ? await searchFListCharacters(
              query,
              nextUrl: more ? _nextUrl : null,
              cookieHeader: customHostCookieHeader(fListIdentity?.headers),
              userAgent:
                  fListIdentity?.headers?[philomenaBrowserUserAgentHeader],
            )
          : await fetchFListCharacterFeed(
              widget.feed!,
              nextUrl: more ? _nextUrl : null,
              cookieHeader: customHostCookieHeader(fListIdentity?.headers),
              userAgent:
                  fListIdentity?.headers?[philomenaBrowserUserAgentHeader],
            );
      if (!mounted) return;
      setState(() {
        _results = more ? [..._results, ...page.results] : page.results;
        _nextUrl = page.nextUrl;
        _searched = true;
      });
    } on CharacterProfileSyncException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
      if (!_autoSessionOffered && e.message.contains('website session')) {
        _autoSessionOffered = true;
        await _openSession();
      }
    } on Object {
      // Never surface a raw exception (cast, format, …) to
      // Okami; the parsers already name session problems.
      if (!mounted) return;
      setState(
        () => _error =
            'F-List answered with an unreadable response. '
            'Reconnect the F-List website session in '
            'Characters sources and try again.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Identity?> _fListIdentity() async {
    try {
      final List<Identity> identities = await context
          .read<IdentityClient>()
          .all();
      for (final Identity identity in identities) {
        if (isFListHost(identity.host) && hasFListSession(identity.headers)) {
          return identity;
        }
      }
      for (final Identity identity in identities) {
        if (isFListHost(identity.host)) return identity;
      }
    } on Object {
      // Guest search still tries.
    }
    return null;
  }

  Future<void> _openSession() async {
    final Identity? identity = await _fListIdentity();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => identity == null
            ? const IdentityPage(
                initialHost: 'f-list.net',
                activateOnCreate: false,
              )
            : hostSessionCapturePage(context, identity),
      ),
    );
  }

  Future<void> _import(FListSearchResult result) async {
    final CharacterProfileSyncResult? imported =
        await showCharacterProfileSyncDialog(
          context,
          initialLink: result.link,
          autoFetch: true,
        );
    if (imported == null || !mounted) return;
    if (widget.onImported != null) {
      widget.onImported!(imported);
    } else {
      Navigator.of(context).pop(imported);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = _pageBody(context);
    if (widget.embedded) return body;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            _tab != null
                ? 'Import from F-List'
                : widget.feed?.title ??
                      (widget.myCharacters
                          ? 'Your characters'
                          : widget.userProfile
                          ? 'F-List user'
                          : 'Search F-List'),
          ),
        ),
      ),
      drawer: routerDrawerFor(context),
      body: body,
    );
  }

  Widget _pageBody(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: context.read<Settings>().hideNsfwPublished,
      builder: (context, hideNsfw, _) {
        if (hideNsfw) {
          return Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                context.tr(
                  'F-List is an adult character directory and “Hide NSFW works” is on in Settings, so search is hidden. Turn it off to search.',
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return Column(
          children: [
            if (widget.feed == null && !widget.myCharacters && _tab == null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _queryController,
                      decoration: InputDecoration(
                        labelText: widget.userProfile
                            ? 'F-List user'
                            : 'Search F-List',
                        hintText: widget.userProfile
                            ? 'Character name or profile link'
                            : 'Name, or F-List search syntax',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      enabled: !_loading,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.userProfile
                          ? 'Opens that character profile and lists '
                                'the user\'s characters to import.'
                          : 'Your query is sent to F-List unchanged — '
                                'fields, operators and filters from the '
                                'F-list Search Reference apply. '
                                'https://wiki.f-list.net/F-list_Search_Reference',
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: _loading ? null : () => _search(),
                      icon: const Icon(Icons.search),
                      label: Text(
                        _loading
                            ? 'Loading…'
                            : widget.userProfile
                            ? 'Open user'
                            : 'Search',
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (_tab != null && widget.showImportTabs)
              Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<FListImportTab>(
                      segments: [
                        ButtonSegment(
                          value: FListImportTab.favourites,
                          icon: Icon(Icons.favorite),
                          label: Text(context.tr('Favourites')),
                        ),
                        ButtonSegment(
                          value: FListImportTab.bookmarks,
                          icon: Icon(Icons.bookmark),
                          label: Text(context.tr('Bookmarks')),
                        ),
                      ],
                      selected: {_tab!},
                      onSelectionChanged: _loading
                          ? null
                          : (selection) {
                              setState(() => _tab = selection.first);
                              _search();
                            },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _tab == FListImportTab.favourites
                          ? 'Characters bookmarked on your '
                                'F-List account (its heart). '
                                'Needs the website session.'
                          : 'Your local FluffyHoofs bookmarks '
                                'on f-list.net — separate from '
                                'F-List Favourites.',
                    ),
                  ],
                ),
              ),
            if ((widget.feed != null || widget.myCharacters || _tab != null) &&
                _error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(child: _body()),
          ],
        );
      },
    );
  }

  Widget _body() {
    if (_loading && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searched && _results.isEmpty && _error == null) {
      return Center(
        child: Text(
          _tab == FListImportTab.favourites
              ? 'No favourite characters on F-List.'
              : _tab == FListImportTab.bookmarks
              ? 'No local F-List bookmarks yet. Bookmark an '
                    'F-List post in Gallery first.'
              : widget.feed == FListCharacterFeed.bookmarks
              ? 'No bookmarked characters on F-List.'
              : widget.myCharacters
              ? 'No characters on your F-List account.'
              : widget.userProfile
              ? 'No characters on that user profile.'
              : 'No characters found on F-List.',
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          widget.feed == null
              ? widget.userProfile
                    ? 'Open a user by character name or profile link.'
                    : 'Search by name or F-List search syntax.'
              : 'Loading F-List characters…',
        ),
      );
    }
    // §580 Fiction Favourites Characters (and every
    // F-List character surface): post tiles in a grid —
    // avatar fills, name/subtitle on the translucent
    // strip, bubble icon, import in the strip — never
    // list rows, same design as the Characters section.
    return Column(
      children: [
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1 / 1.2,
            ),
            itemCount: _results.length,
            itemBuilder: (context, index) {
              final FListSearchResult result = _results[index];
              return ElementTile(
                cover: result.avatarUrl == null
                    ? ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Center(
                          child: Icon(Icons.person, size: 48),
                        ),
                      )
                    : Image.network(
                        result.avatarUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) => ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: const Center(
                            child: Icon(Icons.person, size: 48),
                          ),
                        ),
                      ),
                title: result.name,
                subtitle: result.subtitle ?? '',
                sectionIcon: Icons.pets,
                menuWidget: IconButton(
                  icon: const Icon(Icons.download, color: Colors.white),
                  tooltip: context.tr('Import'),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                  onPressed: () => _import(result),
                ),
                onTap: () => _import(result),
              );
            },
          ),
        ),
        if (_nextUrl != null)
          AutoLoadMoreFooter(
            onLoadMore: () => _search(more: true),
            loading: _loading,
            error: _error,
          ),
      ],
    );
  }
}

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Sources button for Characters mode (Okami, 2026-12-07):
/// tapping it shows ONLY this section's sources — fanfic
/// sources (Fimfiction, DeviantArt, SoFurry) and character
/// profile sources (F-List, D&D Beyond, Kiln) — never the whole
/// Gallery source list.
///
/// DeviantArt/SoFurry reuse the saved Gallery identities and
/// sessions; editing/adding here does not activate a Gallery
/// identity. Fimfiction needs no session (guest metadata,
/// tags, chapter text and search through the public pages),
/// so none is created. F-List reads public profiles by link;
class CharactersSourcesButton extends StatelessWidget {
  const CharactersSourcesButton({super.key});

  @override
  Widget build(BuildContext context) {
    // §458: same form as Gallery's source switcher —
    // icon + chevron in the full dropdown zone, never a
    // bare IconButton.
    return DropdownZoneButton(
      tooltip: context.tr('Characters sources'),
      onTap: () => showCharactersSourcesSheet(context),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.source, size: 26),
          SizedBox(width: 2),
          Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }
}

/// Administration pattern (Okami 2026-12-08): managing/adding
/// sources is a full-screen page with a close (X), while quick
/// selection of active sources is the compact sheet.
Future<void> showCharactersSourcesSheet(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => const _CharactersSourcesSheet(),
    ),
  );
}

class _CharactersSourcesSheet extends StatefulWidget {
  const _CharactersSourcesSheet();

  @override
  State<_CharactersSourcesSheet> createState() =>
      _CharactersSourcesSheetState();
}

class _CharactersSourcesSheetState extends State<_CharactersSourcesSheet> {
  late Future<List<Identity>> _identitiesFuture = _load();

  Future<List<Identity>> _load() async {
    try {
      return await context.read<IdentityClient>().all();
    } on Object {
      return const [];
    }
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _identitiesFuture = _load();
    });
  }

  Future<void> _editIdentity(Identity identity) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => IdentityPage(identity: identity)),
    );
    _refresh();
  }

  Future<void> _addIdentity(String host) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            IdentityPage(initialHost: host, activateOnCreate: false),
      ),
    );
    _refresh();
  }

  Widget _sourceTile({
    required String url,
    required String title,
    required String subtitle,
    Widget? trailing,
    bool selected = false,
  }) {
    return SourceMenuTile(
      leading: SiteFavicon(url: url, size: 32),
      title: title,
      subtitle: subtitle,
      // §619: same accent check as the mini menu.
      selected: selected,
      trailing: trailing,
    );
  }

  Widget _identitySource({
    required List<Identity> identities,
    required bool Function(String host) matches,
    required bool Function(Map<String, String>? headers) signedIn,
    required String url,
    required String title,
    required String host,
    required String guestNote,
    required String signedNote,
  }) {
    final List<Identity> candidates = identities
        .where((identity) => matches(identity.host))
        .toList();
    if (candidates.isEmpty) {
      return _sourceTile(
        url: url,
        title: title,
        subtitle: guestNote,
        trailing: TextButton(
          onPressed: () => _addIdentity(host),
          child: Text(context.tr('Add')),
        ),
      );
    }
    return Column(
      children: [
        for (final Identity identity in candidates)
          _sourceTile(
            url: url,
            title: title,
            selected:
                context.watch<IdentityClient?>()?.identity.id == identity.id,
            subtitle: signedIn(identity.headers)
                ? '$signedNote (${identity.usernameOrAnon})'
                : '$guestNote (${identity.usernameOrAnon})',
            trailing: TextButton(
              onPressed: () => _editIdentity(identity),
              child: Text(context.tr('Edit')),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          leading: PageCloseButton(),
          title: Text(context.tr('Characters sources')),
          showIdentitySwitcher: false,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const GlobalContentSwitches(showAi: false),
          const Divider(),
          const SourceMenuSection('Fanfics'),
          _sourceTile(
            url: 'https://www.fimfiction.net',
            title: 'Fimfiction',
            subtitle: context.tr(
              'Guest — metadata, tags, chapter text and search by public pages. No session needed.',
            ),
          ),
          _sourceTile(
            url: 'https://mlpfictions.com',
            title: 'MLP Fictions',
            subtitle: context.tr(
              'Guest static archive — import by link, then Download EPUB in the chapter selector.',
            ),
          ),
          _sourceTile(
            url: 'https://www.wilddream.net',
            title: 'WildDream',
            subtitle: context.tr(
              'Guest articles zone — import by article link; search when the site answers.',
            ),
          ),
          _sourceTile(
            url: 'https://www.wattpad.com',
            title: 'Wattpad',
            subtitle: context.tr(
              'Link import only (not in search); Update refreshes chapters.',
            ),
          ),
          _sourceTile(
            url: 'https://m.fanfiction.net',
            title: 'FanFiction.net',
            subtitle: context.tr(
              'Link import only (not in search), guest — chapters read one by one; Update refreshes.',
            ),
          ),
          _sourceTile(
            url: 'https://archiveofourown.org',
            title: 'Archive of Our Own',
            subtitle: context.tr(
              'Guest — import by work link and search public works; locked works cannot import.',
            ),
          ),
          _sourceTile(
            url: 'https://fse.anthro.fr',
            title: 'Furry Search Engine',
            subtitle: context.tr(
              'Guest full-text search over SoFurry stories; imports reuse your SoFurry session.',
            ),
          ),
          FutureBuilder<List<Identity>>(
            future: _identitiesFuture,
            builder: (context, snapshot) {
              final List<Identity> identities = snapshot.data ?? const [];
              return Column(
                children: [
                  _identitySource(
                    identities: identities,
                    matches: isDeviantArtHost,
                    signedIn: hasDeviantArtSession,
                    url: 'https://www.deviantart.com',
                    title: 'DeviantArt',
                    host: 'deviantart.com',
                    guestNote:
                        'Guest search/import metadata; sign in '
                        'once in Gallery for chapter text.',
                    signedNote:
                        'Signed in — reuses your Gallery session '
                        'for chapter text.',
                  ),
                  _identitySource(
                    identities: identities,
                    matches: isFurAffinityHost,
                    signedIn: hasFurAffinitySession,
                    url: 'https://www.furaffinity.net',
                    title: 'FurAffinity',
                    host: 'furaffinity.net',
                    guestNote:
                        'Sign in once in Gallery; fanfics reuse '
                        'that session for stories/search.',
                    signedNote:
                        'Signed in — reuses your Gallery session '
                        'for stories/search.',
                  ),
                  _identitySource(
                    identities: identities,
                    matches: isSoFurryHost,
                    signedIn: hasSoFurrySession,
                    url: 'https://sofurry.com',
                    title: 'SoFurry',
                    host: 'sofurry.com',
                    guestNote:
                        'Guest — Clean Writing only. Sign in '
                        'once in Gallery for Adult.',
                    signedNote:
                        'Signed in — reuses your Gallery session '
                        '(PAT/OAuth).',
                  ),
                ],
              );
            },
          ),
          const SourceMenuSection('Character profiles'),
          FutureBuilder<List<Identity>>(
            future: _identitiesFuture,
            builder: (context, snapshot) {
              final List<Identity> identities = snapshot.data ?? const [];
              final List<Identity> candidates = identities
                  .where((identity) => isFListHost(identity.host))
                  .toList();
              final bool connected = candidates.any(
                (identity) => hasFListSession(identity.headers),
              );
              // The F-List actions do not fit as a ListTile
              // trailing (Okami, 2026-12-11: Search/Created/
              // Updated/Bookmarks/User/My characters overflowed
              // and overlapped the icon). They get their own
              // full-width row under the tile, horizontally
              // scrollable with touch and mouse wheel like the
              // chip rows elsewhere.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sourceTile(
                    url: 'https://www.f-list.net',
                    title: 'F-List',
                    subtitle: connected
                        ? 'Website session connected — search, '
                              'created/updated feeds and bookmarks '
                              'use it; import by public profile '
                              'link too.'
                        : 'Import by public profile link works '
                              'guest; character search and '
                              'bookmarks may require the website '
                              'session.',
                  ),
                  HorizontalWheelScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () => showFListSearchPage(context),
                          child: Text(context.tr('Search')),
                        ),
                        TextButton(
                          onPressed: () => showFListCharacterFeedPage(
                            context,
                            FListCharacterFeed.created,
                          ),
                          child: Text(context.tr('Created')),
                        ),
                        TextButton(
                          onPressed: () => showFListCharacterFeedPage(
                            context,
                            FListCharacterFeed.updated,
                          ),
                          child: Text(context.tr('Updated')),
                        ),
                        TextButton(
                          onPressed: () =>
                              showFListFavouritesBookmarksPage(context),
                          child: Text(context.tr('Favourites')),
                        ),
                        TextButton(
                          onPressed: () => showFListFavouritesBookmarksPage(
                            context,
                            initialTab: FListImportTab.bookmarks,
                          ),
                          child: Text(context.tr('Bookmarks')),
                        ),
                        TextButton(
                          onPressed: () => showFListUserPage(context),
                          child: Text(context.tr('User')),
                        ),
                        TextButton(
                          onPressed: () => showFListMyCharactersPage(context),
                          child: Text(context.tr('My characters')),
                        ),
                        TextButton(
                          onPressed: () =>
                              showCharacterProfileSyncDialog(context),
                          child: Text(context.tr('Sync')),
                        ),
                        if (candidates.isEmpty)
                          TextButton(
                            onPressed: () => _addIdentity('f-list.net'),
                            child: Text(context.tr('Add')),
                          )
                        else
                          TextButton(
                            onPressed: () => _editIdentity(candidates.first),
                            child: Text(context.tr('Edit')),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          _sourceTile(
            url: 'https://www.dndbeyond.com',
            title: 'D&D Beyond',
            subtitle: context.tr(
              'Public character sheet by link — privacy must be Public, no login needed.',
            ),
            trailing: TextButton(
              onPressed: () => showCharacterProfileSyncDialog(
                context,
                initialSource: CharacterProfileSyncSource.dndBeyond,
              ),
              child: Text(context.tr('Sync')),
            ),
          ),
          _sourceTile(
            url: 'https://kilnrpg.com',
            title: context.tr('Kiln'),
            subtitle: context.tr(
              'Shared/public sheet by link — private characters need sharing first.',
            ),
            trailing: TextButton(
              onPressed: () => showCharacterProfileSyncDialog(
                context,
                initialSource: CharacterProfileSyncSource.kiln,
              ),
              child: Text(context.tr('Sync')),
            ),
          ),
          // §267: user-declared character JSON sources.
          FutureBuilder<void>(
            future: JsonSourceSpecs.instance.load(),
            builder: (context, snapshot) {
              final List<JsonSourceSpec> specs = JsonSourceSpecs.instance
                  .ofKind(JsonSourceKind.character);
              if (specs.isEmpty) return const SizedBox.shrink();
              return Column(
                children: [
                  const SourceMenuSection('JSON character sources'),
                  for (final JsonSourceSpec spec in specs)
                    _sourceTile(
                      url: 'https://${spec.host}',
                      title: spec.name,
                      subtitle: context.tr(
                        'Guest characters.json — search and import profiles.',
                      ),
                      trailing: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                JsonCharacterSourcePage(spec: spec),
                          ),
                        ),
                        child: Text(context.tr('Search')),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// §267: search/import page for one user-declared
/// characters.json source. Grid of profiles; tap imports.
class JsonCharacterSourcePage extends StatefulWidget {
  const JsonCharacterSourcePage({super.key, required this.spec});

  final JsonSourceSpec spec;

  @override
  State<JsonCharacterSourcePage> createState() =>
      _JsonCharacterSourcePageState();
}

class _JsonCharacterSourcePageState extends State<JsonCharacterSourcePage> {
  final TextEditingController _controller = TextEditingController();
  List<Map<String, Object?>> _items = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load(String query) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String body = await FeedClient().fetchText(widget.spec.jsonUrl);
      if (!mounted) return;
      setState(() {
        _items = jsonSourceItems(body, query: query);
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  Future<void> _import(Map<String, Object?> item) async {
    final Uri base = Uri.parse(widget.spec.jsonUrl);
    String abs(String value) =>
        value.isEmpty ? '' : base.resolve(value).toString();
    final String avatar = abs(
      jsonSourceText(item, const ['avatar', 'image', 'thumbnail']),
    );
    final List<String> images = switch (item['images']) {
      final List list => [
        for (final Object? e in list) abs('$e'),
      ].where((e) => e.isNotEmpty).toList(),
      _ => const <String>[],
    };
    final StudioCharacter character = StudioCharacter(
      name: jsonSourceText(item, const ['name', 'title']),
      species: jsonSourceText(item, const ['species']),
      description: jsonSourceDescriptionText(item, const [
        'description',
        'bio',
      ], base: widget.spec.jsonUrl),
      franchise: jsonSourceText(item, const ['franchise']).isEmpty
          ? null
          : jsonSourceText(item, const ['franchise']),
      images: [
        if (avatar.isNotEmpty) CharacterImage.url(avatar),
        for (final String image in images)
          if (image != avatar) CharacterImage.url(image),
      ],
      tags: jsonSourceTags(item),
      creatorArtist: jsonSourceText(item, const ['creator', 'author']),
      creatorArtistUrl: jsonSourceText(item, const ['creatorUrl']),
      isNsfw: item['nsfw'] == true || jsonSourceTags(item).contains('nsfw'),
    );
    await CharacterRepository(
      database: context.read<AppStorage>().sqlite,
    ).insert(character);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Imported ${character.name}')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(title: Text(widget.spec.name)),
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: 'Search name, species or tag',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: _load,
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.75,
              ),
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final Map<String, Object?> item = _items[index];
                final String avatar = jsonSourceText(item, const [
                  'avatar',
                  'image',
                  'thumbnail',
                ]);
                return InkWell(
                  onTap: () => _import(item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: avatar.isEmpty
                            ? const Icon(Icons.person_outline, size: 48)
                            : Image.network(
                                Uri.parse(
                                  widget.spec.jsonUrl,
                                ).resolve(avatar).toString(),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stack) =>
                                    const Icon(Icons.person_outline, size: 48),
                              ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        jsonSourceText(item, const ['name', 'title']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        jsonSourceText(item, const ['species']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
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

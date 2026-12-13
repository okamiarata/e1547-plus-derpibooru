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
    return IconButton(
      icon: const Icon(Icons.source),
      tooltip: 'Characters sources',
      onPressed: () => showCharactersSourcesSheet(context),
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
  }) {
    return SourceMenuTile(
      leading: SiteFavicon(url: url, size: 32),
      title: title,
      subtitle: subtitle,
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
          child: const Text('Add'),
        ),
      );
    }
    return Column(
      children: [
        for (final Identity identity in candidates)
          _sourceTile(
            url: url,
            title: title,
            subtitle: signedIn(identity.headers)
                ? '$signedNote (${identity.usernameOrAnon})'
                : '$guestNote (${identity.usernameOrAnon})',
            trailing: TextButton(
              onPressed: () => _editIdentity(identity),
              child: const Text('Edit'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(
          leading: PageCloseButton(),
          title: Text('Characters sources'),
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
            subtitle:
                'Guest — metadata, tags, chapter text and '
                'search by public pages. No session needed.',
          ),
          _sourceTile(
            url: 'https://mlpfictions.com',
            title: 'MLP Fictions',
            subtitle:
                'Guest static archive — import by link, '
                'then Download EPUB in the chapter selector.',
          ),
          _sourceTile(
            url: 'https://www.wilddream.net',
            title: 'WildDream',
            subtitle:
                'Guest articles zone — import by article '
                'link; search when the site answers.',
          ),
          _sourceTile(
            url: 'https://www.wattpad.com',
            title: 'Wattpad',
            subtitle:
                'Link import only (not in search); Update '
                'refreshes chapters.',
          ),
          _sourceTile(
            url: 'https://m.fanfiction.net',
            title: 'FanFiction.net',
            subtitle:
                'Link import only (not in search), guest — '
                'chapters read one by one; Update refreshes.',
          ),
          _sourceTile(
            url: 'https://archiveofourown.org',
            title: 'Archive of Our Own',
            subtitle:
                'Guest — import by work link and search '
                'public works; locked works cannot import.',
          ),
          _sourceTile(
            url: 'https://fse.anthro.fr',
            title: 'Furry Search Engine',
            subtitle:
                'Guest full-text search over SoFurry '
                'stories; imports reuse your SoFurry session.',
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
                          child: const Text('Search'),
                        ),
                        TextButton(
                          onPressed: () => showFListCharacterFeedPage(
                            context,
                            FListCharacterFeed.created,
                          ),
                          child: const Text('Created'),
                        ),
                        TextButton(
                          onPressed: () => showFListCharacterFeedPage(
                            context,
                            FListCharacterFeed.updated,
                          ),
                          child: const Text('Updated'),
                        ),
                        TextButton(
                          onPressed: () => showFListCharacterFeedPage(
                            context,
                            FListCharacterFeed.bookmarks,
                          ),
                          child: const Text('Bookmarks'),
                        ),
                        TextButton(
                          onPressed: () => showFListUserPage(context),
                          child: const Text('User'),
                        ),
                        TextButton(
                          onPressed: () => showFListMyCharactersPage(context),
                          child: const Text('My characters'),
                        ),
                        TextButton(
                          onPressed: () =>
                              showCharacterProfileSyncDialog(context),
                          child: const Text('Sync'),
                        ),
                        if (candidates.isEmpty)
                          TextButton(
                            onPressed: () => _addIdentity('f-list.net'),
                            child: const Text('Add'),
                          )
                        else
                          TextButton(
                            onPressed: () => _editIdentity(candidates.first),
                            child: const Text('Edit'),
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
            subtitle:
                'Public character sheet by link — privacy '
                'must be Public, no login needed.',
            trailing: TextButton(
              onPressed: () => showCharacterProfileSyncDialog(
                context,
                initialSource: CharacterProfileSyncSource.dndBeyond,
              ),
              child: const Text('Sync'),
            ),
          ),
          _sourceTile(
            url: 'https://kilnrpg.com',
            title: 'Kiln',
            subtitle:
                'Shared/public sheet by link — private '
                'characters need sharing first.',
            trailing: TextButton(
              onPressed: () => showCharacterProfileSyncDialog(
                context,
                initialSource: CharacterProfileSyncSource.kiln,
              ),
              child: const Text('Sync'),
            ),
          ),
        ],
      ),
    );
  }
}

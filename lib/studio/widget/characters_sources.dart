import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Sources button for Characters mode (Okami, 2026-12-07):
/// tapping it shows ONLY this section's sources — fanfic
/// sources (Fimfiction, DeviantArt, SoFurry) and character
/// profile sources (F-List, Wolfery) — never the whole
/// Gallery source list.
///
/// DeviantArt/SoFurry reuse the saved Gallery identities and
/// sessions; editing/adding here does not activate a Gallery
/// identity. Fimfiction needs no session (guest metadata,
/// tags, chapter text and search through the public pages),
/// so none is created. F-List reads public profiles by link;
/// Wolfery login is transient for your own characters.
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

Future<void> showCharactersSourcesSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => const _CharactersSourcesSheet(),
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
    return ListTile(
      leading: SiteFavicon(url: url, size: 28),
      title: Text(title),
      subtitle: Text(subtitle),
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
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Characters sources',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Fanfics',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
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
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Character profiles',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            _sourceTile(
              url: 'https://www.f-list.net',
              title: 'F-List',
              subtitle: 'Public profile by link — no login needed.',
              trailing: TextButton(
                onPressed: () => showCharacterProfileSyncDialog(context),
                child: const Text('Sync'),
              ),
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
            _sourceTile(
              url: 'https://wolfery.com',
              title: 'Wolfery',
              subtitle:
                  'Your own characters with login or bot token '
                  '(not stored).',
              trailing: TextButton(
                onPressed: () => showCharacterProfileSyncDialog(
                  context,
                  initialSource: CharacterProfileSyncSource.wolfery,
                ),
                child: const Text('Sync'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

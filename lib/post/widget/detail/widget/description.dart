import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

class DescriptionDisplay extends StatelessWidget {
  const DescriptionDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final String host = context.read<Client>().host;
    final bool readableText =
        post.ext == 'txt' &&
        (isFurAffinityHost(host) ||
            isDeviantArtHost(host) ||
            isPixivHost(host) ||
            isSoFurryHost(host)) &&
        post.sources.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (readableText) ...[
          _ReadableTextActions(sourceUrl: post.sources.first),
          const SizedBox(height: 8),
        ],
        if (isFListHost(host) && post.sources.isNotEmpty) ...[
          _ExportCharacterActions(
            profileUrl: post.sources.first,
            characterName: post.uploaderName ?? '',
          ),
          const SizedBox(height: 8),
          _FListBookmarkButton(profileUrl: post.sources.first),
          const SizedBox(height: 8),
        ],
        if (post.description.trim().isNotEmpty)
          _DescriptionCard(text: post.description),
        if (isFListHost(host) && post.sources.isNotEmpty)
          _FListCharacterDescription(
            profileUrl: post.sources.first,
            postDescription: post.description,
          ),
      ],
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const _DescriptionCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DTextFold(text: _deduped(text)),
                ),
              ),
            ),
          ],
        ),
        const Divider(),
      ],
    );
  }
}

/// Deferred F-List character description for a Gallery image:
/// the profile loads through the shared cached importer read
/// without blocking the image or Export character; failure or
/// an empty description simply shows nothing extra.
class _FListCharacterDescription extends StatefulWidget {
  const _FListCharacterDescription({
    required this.profileUrl,
    required this.postDescription,
  });

  final String profileUrl;
  final String postDescription;

  @override
  State<_FListCharacterDescription> createState() =>
      _FListCharacterDescriptionState();
}

class _FListCharacterDescriptionState
    extends State<_FListCharacterDescription> {
  late Future<CharacterProfileSyncResult?> _future = _load();

  Future<CharacterProfileSyncResult?> _load() {
    final Client client = context.read<Client>();
    return fetchFListCharacterProfileCached(
      widget.profileUrl,
      dio: client.dio,
      identityId: client.identity.id,
    );
  }

  @override
  void didUpdateWidget(_FListCharacterDescription oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profileUrl != oldWidget.profileUrl) _future = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CharacterProfileSyncResult?>(
      future: _future,
      builder: (context, snapshot) {
        final String description = snapshot.data?.description.trim() ?? '';
        if (description.isEmpty ||
            description.toLowerCase() ==
                widget.postDescription.trim().toLowerCase()) {
          return const SizedBox.shrink();
        }
        return _DescriptionCard(text: description);
      },
    );
  }
}

/// Favorite/Bookmark toggle for the F-List character who owns
/// this image. Initial state comes from the same cached
/// profile read as the description; tapping toggles through
/// the site's verified userTrack route with the original
/// session. Failure is an honest snackbar, never a fake state.
class _FListBookmarkButton extends StatefulWidget {
  const _FListBookmarkButton({required this.profileUrl});

  final String profileUrl;

  @override
  State<_FListBookmarkButton> createState() => _FListBookmarkButtonState();
}

class _FListBookmarkButtonState extends State<_FListBookmarkButton> {
  bool? _bookmarked;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  @override
  void didUpdateWidget(_FListBookmarkButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profileUrl != oldWidget.profileUrl) {
      _bookmarked = null;
      _loadState();
    }
  }

  Future<void> _loadState() async {
    final Client client = context.read<Client>();
    final CharacterProfileSyncResult? profile =
        await fetchFListCharacterProfileCached(
          widget.profileUrl,
          dio: client.dio,
          identityId: client.identity.id,
        );
    if (!mounted) return;
    setState(() => _bookmarked = profile?.isBookmarked);
  }

  Future<void> _toggle() async {
    final Client client = context.read<Client>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final bool next = await toggleFListBookmark(
        widget.profileUrl,
        dio: client.dio,
      );
      if (!mounted) return;
      setState(() => _bookmarked = next);
    } on Object catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            error is CharacterProfileSyncException
                ? error.message
                : 'F-List bookmark failed. Try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool bookmarked = _bookmarked ?? false;
    return FilledButton.tonalIcon(
      onPressed: _busy ? null : _toggle,
      icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border),
      label: Text(
        _busy
            ? 'Working…'
            : bookmarked
            ? 'Remove bookmark'
            : 'Bookmark character',
      ),
    );
  }
}

/// Read/import actions for a Gallery writing. Importing
/// shows a browser-download-style snackbar whose **Ver**
/// action opens the exact imported story; once this exact
/// writing is in Fanfics, an **Open** button under **Read**
/// opens that same story directly.
class _ReadableTextActions extends StatefulWidget {
  const _ReadableTextActions({required this.sourceUrl});

  final String sourceUrl;

  @override
  State<_ReadableTextActions> createState() => _ReadableTextActionsState();
}

class _ReadableTextActionsState extends State<_ReadableTextActions> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<CharacterStory?> _importedFuture = _loadImported();

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refreshImported);
  }

  @override
  void didUpdateWidget(_ReadableTextActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sourceUrl != oldWidget.sourceUrl) {
      _importedFuture = _loadImported();
    }
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refreshImported);
    super.dispose();
  }

  void _refreshImported() {
    if (!mounted) return;
    setState(() {
      _importedFuture = _loadImported();
    });
  }

  Future<CharacterStory?> _loadImported() async {
    final GalleryWritingImportIdentity? identity =
        galleryWritingImportIdentityForUrl(widget.sourceUrl);
    if (identity == null) return null;
    final CharacterStory? byExternal = await _repository.findStoryByExternal(
      identity.source,
      identity.externalId,
    );
    if (byExternal != null) return byExternal;
    final CharacterStory? bySourceUrl = await _repository.findStoryBySourceUrl(
      identity.source,
      identity.sourceUrl,
    );
    if (bySourceUrl != null) return bySourceUrl;
    // Older DeviantArt imports could store the canonical URL
    // itself as the external id.
    if (identity.externalId != identity.sourceUrl) {
      return _repository.findStoryByExternal(
        identity.source,
        identity.sourceUrl,
      );
    }
    return null;
  }

  void _openImported(NavigatorState navigator, int storyId) {
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (context) => StoryDetailPage(storyId: storyId),
        ),
      ),
    );
  }

  Future<void> _read() async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final int? storyId = await showFanficImportDialog(
      context,
      initialInput: widget.sourceUrl,
    );
    if (storyId == null || !mounted) return;
    _refreshImported();
    showFanficImportedSnackBar(
      messenger: messenger,
      navigator: navigator,
      storyId: storyId,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _read,
          icon: const Icon(Icons.menu_book),
          label: const Text('Read'),
        ),
        FutureBuilder<CharacterStory?>(
          future: _importedFuture,
          builder: (context, snapshot) {
            final int? storyId = snapshot.data?.id;
            if (storyId == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonalIcon(
                onPressed: () => _openImported(Navigator.of(context), storyId),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open'),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Export character action for an F-List Gallery image,
/// analogous to Read for writings: imports the image's
/// character through the full F-List profile importer
/// (preview first). Once that character is in Characters, an
/// **Open** button under it opens the imported character.
class _ExportCharacterActions extends StatefulWidget {
  const _ExportCharacterActions({
    required this.profileUrl,
    required this.characterName,
  });

  final String profileUrl;
  final String characterName;

  @override
  State<_ExportCharacterActions> createState() =>
      _ExportCharacterActionsState();
}

class _ExportCharacterActionsState extends State<_ExportCharacterActions> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<StudioCharacter?> _importedFuture = _loadImported();

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refreshImported);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refreshImported);
    super.dispose();
  }

  void _refreshImported() {
    if (!mounted) return;
    setState(() {
      _importedFuture = _loadImported();
    });
  }

  Future<StudioCharacter?> _loadImported() async {
    final String name = widget.characterName.trim().toLowerCase();
    if (name.isEmpty) return null;
    for (final StudioCharacter character in await _repository.all()) {
      if (character.profileSource == 'f-list.net' &&
          character.name.trim().toLowerCase() == name) {
        return character;
      }
    }
    return null;
  }

  Future<void> _export() async {
    final CharacterProfileSyncResult? imported =
        await showCharacterProfileSyncDialog(
          context,
          initialLink: widget.profileUrl,
          autoFetch: true,
        );
    if (imported == null || !mounted) return;
    _refreshImported();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _export,
          icon: const Icon(Icons.person_add),
          label: const Text('Export character'),
        ),
        FutureBuilder<StudioCharacter?>(
          future: _importedFuture,
          builder: (context, snapshot) {
            final int? characterId = snapshot.data?.id;
            if (characterId == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) =>
                        CharacterDetailPage(characterId: characterId),
                  ),
                ),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open'),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Drops repeated title/paragraph blocks (text posts often
/// carry title + body twice in the description).
String _deduped(String text) {
  final Set<String> seen = {};
  final List<String> kept = [];
  for (final String block in text.split(RegExp(r'\n\s*\n'))) {
    final String trimmed = block.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) kept.add(trimmed);
  }
  return kept.join('\n\n');
}

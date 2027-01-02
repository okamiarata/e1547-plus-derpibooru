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
    final bool synthetic = MultimediaDetailScope.isSynthetic(context);
    final String host = synthetic ? '' : context.read<Client>().host;
    final bool readableText =
        post.ext == 'txt' &&
        (isFurAffinityHost(host) ||
            isDeviantArtHost(host) ||
            isPixivHost(host) ||
            isSoFurryHost(host)) &&
        post.sources.isNotEmpty;
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    // §426: synthetic Multimedia detail is already in
    // Multimedia — no Save/Listen/Watch duplicate, and no
    // Gallery-source actions (readable text, F-List).
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!synthetic && creator == null && readableText) ...[
          _ReadableTextActions(sourceUrl: post.sources.first),
          const SizedBox(height: 8),
        ],
        // §409 Creator: Edit sits exactly where Gallery puts
        // Save to Multimedia; the media itself already plays
        // at the top, so there is no separate Play button.
        if (creator != null) ...[
          FilledButton.icon(
            onPressed: creator.onEdit,
            icon: const Icon(Icons.edit),
            label: Text(context.tr('Edit')),
          ),
          const SizedBox(height: 8),
        ] else if (!synthetic &&
            (post.type == PostType.audio || post.type == PostType.video)) ...[
          // §401: Gallery video/song gets a visible Save to
          // Multimedia button, like Export character.
          _SaveToMultimediaActions(post: post, host: host),
          const SizedBox(height: 8),
        ],
        if (!synthetic &&
            creator == null &&
            isFListHost(host) &&
            post.sources.isNotEmpty) ...[
          _ExportCharacterActions(
            profileUrl: post.sources.first,
            characterName: post.uploaderName ?? '',
          ),
          const SizedBox(height: 8),
        ],
        // §436: synthetic radio detail follows the live
        // ICY song info while it stays open.
        if (synthetic) _RadioNowPlayingCard(post: post),
        if (post.description.trim().isNotEmpty)
          _DescriptionCard(text: post.description),
        if (!synthetic && isFListHost(host) && post.sources.isNotEmpty)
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
          label: Text(context.tr('Read')),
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
                label: Text(context.tr('Open')),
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
          label: Text(context.tr('Export character')),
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
                label: Text(context.tr('Open')),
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

/// §401 Save to Multimedia for a Gallery audio/video post,
/// analogous to Export character: saves into Multimedia
/// Music/Video (folder choice via the shared Add to
/// Playlist sheet); once saved, Open jumps to that section.
class _SaveToMultimediaActions extends StatefulWidget {
  const _SaveToMultimediaActions({required this.post, required this.host});

  final Post post;
  final String host;

  @override
  State<_SaveToMultimediaActions> createState() =>
      _SaveToMultimediaActionsState();
}

class _SaveToMultimediaActionsState extends State<_SaveToMultimediaActions> {
  late final PlaylistRepository _repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late Future<bool> _savedFuture = _loadSaved();

  @override
  void initState() {
    super.initState();
    PlaylistRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    PlaylistRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() => _savedFuture = _loadSaved());
  }

  Future<bool> _loadSaved() async {
    final String host = Uri.tryParse(widget.host)?.host ?? widget.host;
    for (final PlaylistItem item in await _repository.allItems()) {
      if (item.sourcePostId == widget.post.id &&
          (item.sourceHost == host || item.sourceHost == widget.host)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    final Post post = widget.post;
    final String host = Uri.tryParse(widget.host)?.host ?? widget.host;
    final bool added = await showAddToPlaylist(
      context,
      item: PlaylistItem(
        title: manualTitleFromDescription(
          post.description,
          host: host,
          postId: post.id,
        ),
        mediaKind: post.type == PostType.video
            ? PlaylistMediaKind.video
            : PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.gallery,
        artist: (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
        sourceHost: host,
        sourcePostId: post.id,
        url: postPageUrl(post: post, host: host),
        filePath: post.file ?? '',
        thumbnailUrl: post.preview ?? post.sample ?? '',
        nsfw: post.rating != Rating.s,
      ),
    );
    if (added && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Saved to Multimedia'))),
      );
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool video = widget.post.type == PostType.video;
    // §422: already in Multimedia, the button is Listen/
    // Watch on Multimedia — no Save again.
    return FutureBuilder<bool>(
      future: _savedFuture,
      builder: (context, snapshot) {
        if (snapshot.data == true) {
          return FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => PlaylistPage(
                  title: video ? 'Video' : 'Music',
                  initialSection: video
                      ? PlaylistSection.video
                      : PlaylistSection.audio,
                ),
              ),
            ),
            icon: Icon(video ? Icons.play_circle_outline : Icons.music_note),
            label: Text(video ? 'Watch on Multimedia' : 'Listen on Multimedia'),
          );
        }
        return FilledButton.icon(
          onPressed: _save,
          icon: Icon(
            video ? Icons.video_library_outlined : Icons.library_music,
          ),
          label: Text(context.tr('Save to Multimedia')),
        );
      },
    );
  }
}

/// §436: live `Artist - Song` of the radio stream this
/// synthetic detail belongs to, updating as the station
/// changes track. Hidden when another item plays or the
/// station sends no ICY title.
class _RadioNowPlayingCard extends StatelessWidget {
  const _RadioNowPlayingCard({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistPlayback.of(context),
      builder: (context, _) {
        final PlaylistPlayback playback = PlaylistPlayback.of(context);
        final String? song = playback.nowPlaying;
        final PlaylistItem? item = playback.item;
        if (song == null || item == null || !item.isRadio) {
          return const SizedBox.shrink();
        }
        final bool mine =
            post.file == item.playableUrl ||
            post.sources.contains(item.url) ||
            post.sources.contains(item.playableUrl);
        if (!mine) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            // §1432: song art when the station publishes
            // it, else the source icon — never the bare
            // generic radio glyph.
            leading: item.thumbnailUrl.startsWith('http')
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.network(
                      item.thumbnailUrl,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => SiteFavicon(
                        url: item.url.isNotEmpty ? item.url : item.playableUrl,
                        size: 44,
                        networkFallback: true,
                      ),
                    ),
                  )
                : SiteFavicon(
                    url: item.url.isNotEmpty ? item.url : item.playableUrl,
                    size: 44,
                    networkFallback: true,
                  ),
            title: Text(song),
            subtitle: Text('Now playing · ${item.title}'),
          ),
        );
      },
    );
  }
}

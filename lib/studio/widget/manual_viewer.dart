import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The manual-data viewer (round 25): opening a manually added
/// work shows the gallery viewer shape, but with the MANUAL data
/// instead of source data — title, tags as chips, description,
/// depicted characters as circular profile images with name +
/// franchise below, manual links as openable rows — plus an Edit
/// button and the same delete as the tile menu.
///
/// Which entries land here (see [ManualPublishedTile]): local-file
/// entries always; URL entries whose manual data should win
/// (tags / description / publication links / requester recorded);
/// URL entries that resolve to a source post and carry no manual
/// metadata still open the normal gallery post detail.
class ManualWorkViewerPage extends StatefulWidget {
  const ManualWorkViewerPage({
    super.key,
    required this.entry,
    required this.repository,
    this.linkResolver,
  });

  final ManualPublishedWork entry;

  final StudioRepository repository;

  /// The cached link resolver, injected by tests; the shared
  /// [resolvePublicationLink] is used when none is given.
  final PublicationLinkResolver? linkResolver;

  @override
  State<ManualWorkViewerPage> createState() => _ManualWorkViewerPageState();
}

class _ManualWorkViewerPageState extends State<ManualWorkViewerPage> {
  late ManualPublishedWork _entry = widget.entry;

  late Future<List<DepictedCharacter>> _charactersFuture = _loadCharacters();

  Future<List<DepictedCharacter>> _loadCharacters() {
    final int? id = _entry.id;
    if (id == null) return Future.value(const []);
    return widget.repository.depictedCharactersForManual(id);
  }

  Future<String?> _requesterName() async {
    final int? contactId = _entry.requesterContactId;
    if (contactId == null) return _entry.requesterName;
    final Contact? contact = await ContactRepository(
      database: context.read<AppStorage>().sqlite,
    ).get(contactId);
    return contact?.name ?? _entry.requesterName;
  }

  Future<void> _reload() async {
    final ManualPublishedWork? fresh = _entry.id == null
        ? null
        : await widget.repository.getManualPublished(_entry.id!);
    if (!mounted) return;
    setState(() {
      if (fresh != null) _entry = fresh;
      _charactersFuture = _loadCharacters();
    });
  }

  Future<void> _edit() async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ManualWorkEditorPage(
          repository: widget.repository,
          comicLinkOptions: creatorComicLinkCallbacks(
            widget.repository,
          ).options,
          onComicLinkSaved: creatorComicLinkCallbacks(widget.repository).apply,
          existing: _entry,
          linkResolver: widget.linkResolver,
        ),
      ),
    );
    if (saved == true) await _reload();
  }

  Future<void> _confirmDelete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Delete this entry?')),
        content: Text(
          _entry.isLocalFile
              ? '"${_entry.title}" and its local file will be deleted.'
              : '"${_entry.title}" will be removed from this page.',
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
    if (confirmed == true && _entry.id != null) {
      await widget.repository.deleteManualPublished(_entry.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ManualPublishedWork entry = _entry;
    final Widget image;
    if (entry.cover != null) {
      image = CoverImage(image: entry.cover!, interactive: false);
    } else if (entry.localFile != null && entry.contentType == 'image') {
      image = FutureBuilder<File?>(
        future: widget.repository.localManualFile(entry.localFile!),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return const _ViewerPlaceholder(icon: Icons.broken_image);
          }
          return InteractiveViewer(
            child: Image.file(
              file,
              errorBuilder: (context, _, _) =>
                  const _ViewerPlaceholder(icon: Icons.broken_image),
            ),
          );
        },
      );
    } else if (entry.thumbnailUrl != null) {
      image = InteractiveViewer(
        child: Image.network(
          entry.thumbnailUrl!,
          headers: mediaHttpHeaders(entry.thumbnailUrl!),
          errorBuilder: (context, _, _) =>
              const _ViewerPlaceholder(icon: Icons.broken_image),
        ),
      );
    } else if (entry.url.isNotEmpty && isDirectImageUrl(entry.url)) {
      image = InteractiveViewer(
        child: Image.network(
          entry.url,
          headers: mediaHttpHeaders(entry.url),
          errorBuilder: (context, _, _) =>
              const _ViewerPlaceholder(icon: Icons.broken_image),
        ),
      );
    } else if (youtubeThumbnailUrl(entry.url) != null) {
      image = Image.network(
        youtubeThumbnailUrl(entry.url)!,
        errorBuilder: (context, _, _) =>
            const _ViewerPlaceholder(icon: Icons.video_library),
      );
    } else {
      image = _ViewerPlaceholder(
        icon: switch (entry.contentType) {
          'music' => Icons.music_note,
          'video' => Icons.video_library,
          'writing' => Icons.menu_book,
          _ => Icons.image,
        },
      );
    }
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(entry.title.isEmpty ? 'Untitled' : entry.title),
        showIdentitySwitcher: false,
        actions: [
          // §495: Share/Export the complete manual element
          // (local file as-is, tags, published links).
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: context.tr('Share'),
            onPressed: () => shareOrExportManualWork(
              context,
              entry,
              repository: widget.repository,
              export: false,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: context.tr('Export'),
            onPressed: () => shareOrExportManualWork(
              context,
              entry,
              repository: widget.repository,
              export: true,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: context.tr('Edit'),
            onPressed: _edit,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: context.tr('Delete'),
            onPressed: _confirmDelete,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        // A SingleChildScrollView, not a ListView: the bottom
        // Edit / Delete buttons must be built even below the
        // fold (a lazy ListView never builds them).
        builder: (context) => SingleChildScrollView(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: image,
                ),
              ),
              if (entry.contentType != 'image') ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    if (entry.localFile != null) {
                      final File? file = await widget.repository
                          .localManualFile(entry.localFile!);
                      if (file == null || !context.mounted) return;
                      await openMediaViewer(
                        context,
                        file: file,
                        title: entry.title,
                      );
                    } else if (entry.url.isNotEmpty) {
                      if (parseCharacterPublicationLink(entry.url) != null) {
                        await openInlineLink(context, entry.url);
                      } else if (entry.contentType == 'writing') {
                        await openInlineLink(context, entry.url);
                      } else {
                        await openMediaViewer(
                          context,
                          videoUrl: entry.contentType == 'video'
                              ? entry.url
                              : null,
                          audioUrl: entry.contentType == 'music'
                              ? entry.url
                              : null,
                          posterUrl: entry.cover?.kind == 'url'
                              ? entry.cover!.value
                              : youtubeThumbnailUrl(entry.url),
                          title: entry.title,
                        );
                      }
                    }
                  },
                  icon: Icon(
                    entry.contentType == 'writing'
                        ? Icons.menu_book
                        : Icons.play_arrow,
                  ),
                  label: Text(entry.contentType == 'writing' ? 'Read' : 'Play'),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                entry.title.isEmpty ? 'Untitled' : entry.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                [
                  entry.kind.label,
                  if (entry.contentType != 'image')
                    entry.contentType[0].toUpperCase() +
                        entry.contentType.substring(1),
                  if (entry.medium != null) entry.medium!.label,
                  if (entry.uploadDate != null)
                    formatManualUploadDate(entry.uploadDate!),
                  if (entry.nsfw) 'NSFW',
                ].join(' • '),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (entry.tags.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final String tag in entry.tags) Chip(label: Text(tag)),
                  ],
                ),
              ],
              if (entry.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(entry.description),
              ],
              FutureBuilder<String?>(
                future: _requesterName(),
                builder: (context, snapshot) {
                  final String? name = snapshot.data;
                  if (name == null || name.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Requested by $name'),
                  );
                },
              ),
              FutureBuilder<List<DepictedCharacter>>(
                future: _charactersFuture,
                builder: (context, snapshot) {
                  final List<DepictedCharacter> characters =
                      snapshot.data ?? const [];
                  if (characters.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 24),
                      Text(
                        context.tr('Depicted characters'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.8,
                            ),
                        itemCount: characters.length,
                        itemBuilder: (context, index) {
                          final DepictedCharacter character = characters[index];
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DepictedCharacterAvatar(
                                repository: widget.repository,
                                character: character,
                                radius: 36,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                character.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                character.franchise.isEmpty
                                    ? character.kind.label
                                    : character.franchise,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
              if (entry.url.isNotEmpty ||
                  entry.publicationLinks.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  context.tr('Published at'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (entry.url.isNotEmpty)
                  _ManualLinkRow(
                    url: entry.url,
                    label: context.tr('Original post'),
                    linkResolver: widget.linkResolver,
                  ),
                for (final String url in entry.publicationLinks)
                  if (url != entry.url)
                    _ManualLinkRow(url: url, linkResolver: widget.linkResolver),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit),
                      label: Text(context.tr('Edit')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _confirmDelete,
                      icon: const Icon(Icons.delete),
                      label: Text(context.tr('Delete')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewerPlaceholder extends StatelessWidget {
  const _ViewerPlaceholder({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: Icon(icon, size: 48)),
    );
  }
}

/// One manual publication link as an openable row: the resolved
/// post's cover thumbnail plus the link; tap opens the gallery
/// post detail when the link resolves (the shared
/// [resolvePublicationLink], like the References links), and
/// falls back to the browser otherwise. A link that cannot
/// resolve shows its error instead of a dead row.
class _ManualLinkRow extends StatefulWidget {
  const _ManualLinkRow({required this.url, this.label, this.linkResolver});

  final String url;

  final String? label;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_ManualLinkRow> createState() => _ManualLinkRowState();
}

class _ManualLinkRowState extends State<_ManualLinkRow> {
  late Future<PublicationLinkResolution> _resolution;

  @override
  void initState() {
    super.initState();
    // Assigned here, not as a field initializer: _resolve reads
    // the context, which is not set until the state is mounted.
    _resolution = _resolve();
  }

  /// Resolves the link through the shared resolver (or the
  /// injected one, in tests), with the stored FurAffinity
  /// session cookies when the link is on FurAffinity — the same
  /// cookie handling the tile's resolution uses.
  Future<PublicationLinkResolution> _resolve() async {
    final String? cookie;
    try {
      cookie = isFurAffinityHost(Uri.parse(widget.url).host)
          ? await furAffinitySessionCookie(context)
          : null;
    } on Object {
      return widget.linkResolver?.resolve(widget.url) ??
          resolvePublicationLink(widget.url);
    }
    return widget.linkResolver?.resolve(
          widget.url,
          furAffinityCookie: cookie,
        ) ??
        resolvePublicationLink(widget.url, furAffinityCookie: cookie);
  }

  Future<void> _open(PublicationLinkResolution resolution) async {
    switch (resolution) {
      case PublicationLinkResolved(:final post):
        if (mounted) pushResolvedPostDetail(context, post);
      case PublicationLinkFailed():
      case PublicationLinkUnsupported():
        await openInlineLink(context, widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PublicationLinkResolution>(
      future: _resolution,
      builder: (context, snapshot) {
        final PublicationLinkResolution? resolution = snapshot.data;
        final String? thumbnail = resolution is PublicationLinkResolved
            ? publicationPostCoverUrl(resolution.post)
            : null;
        final String? error = resolution is PublicationLinkFailed
            ? resolution.message
            : resolution is PublicationLinkUnsupported
            ? 'This link cannot be opened in the gallery — '
                  'tap to open it in the browser.'
            : null;
        return ListTile(
          leading: thumbnail == null
              ? const Icon(Icons.link)
              : Image.network(
                  thumbnail,
                  headers: mediaHttpHeaders(thumbnail),
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (context, _, _) => const Icon(Icons.link),
                ),
          title: Text(
            widget.label ?? widget.url,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: error == null
              ? (widget.label == null
                    ? null
                    : Text(
                        widget.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ))
              : Text(error, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: snapshot.connectionState == ConnectionState.waiting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.open_in_new),
          contentPadding: EdgeInsets.zero,
          onTap: () {
            if (resolution != null) {
              _open(resolution);
            } else {
              openInlineLink(context, widget.url);
            }
          },
        );
      },
    );
  }
}

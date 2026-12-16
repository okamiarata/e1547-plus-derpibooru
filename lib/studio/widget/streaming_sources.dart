import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

/// §427: Streaming/Multimedia sources live behind the
/// sources button at the top, opening the same bottom
/// sheet as Feeds/Gallery — never as chips inside the
/// section. Own servers, external official embeds, adult
/// alternatives, Custom/Dev sources and Gallery accounts
/// (existing sessions reused, scoped Music/Video/New/
/// Timeline/Favourites). NSFW sources hide while NSFW is
/// off. Credentials are local only and never exported;
/// secret URLs play transiently, never persist.
/// §427/§428: the sources button at the top of every
/// Multimedia surface — sections and Multimedia Home
/// alike — opening the bottom sheet below. One shared
/// button so Home never drifts from the sections.
class MultimediaSourcesButton extends StatelessWidget {
  const MultimediaSourcesButton({super.key, this.category});

  /// §431: inside a Multimedia section only that
  /// section's sources show (Music in Music, Video in
  /// Video, …); Multimedia Home passes null and shows
  /// every compatible source.
  final MultimediaSourceCategory? category;

  @override
  Widget build(BuildContext context) {
    return DropdownZoneButton(
      tooltip: 'Sources',
      onTap: () => showMultimediaSourcesSheet(context, category: category),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.source_outlined, size: 26),
          SizedBox(width: 2),
          Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }
}

Future<void> showMultimediaSourcesSheet(
  BuildContext context, {
  MultimediaSourceCategory? category,
}) async {
  final _SourcesPick? pick = await showModalBottomSheet<_SourcesPick>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _MultimediaSourcesSheet(category: category),
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case _PickStreaming(:final StreamingSource source):
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StreamingSourceBrowsePage(source: source),
        ),
      );
    case _PickGallery(:final Identity identity, :final category):
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MultimediaGallerySourcePage(
            identity: identity,
            category: category,
          ),
        ),
      );
    case _PickPersonal(:final category):
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaylistPage(
            title: category == MultimediaSourceCategory.music
                ? 'Music'
                : 'Video',
            initialSection: category == MultimediaSourceCategory.music
                ? PlaylistSection.audio
                : PlaylistSection.video,
          ),
        ),
      );
  }
}

sealed class _SourcesPick {
  const _SourcesPick();
}

class _PickStreaming extends _SourcesPick {
  const _PickStreaming(this.source);
  final StreamingSource source;
}

class _PickGallery extends _SourcesPick {
  const _PickGallery(this.identity, this.category);
  final Identity identity;
  final MultimediaSourceCategory category;
}

class _PickPersonal extends _SourcesPick {
  const _PickPersonal(this.category);
  final MultimediaSourceCategory category;
}

class _MultimediaSourcesSheet extends StatefulWidget {
  const _MultimediaSourcesSheet({this.category});

  final MultimediaSourceCategory? category;

  @override
  State<_MultimediaSourcesSheet> createState() =>
      _MultimediaSourcesSheetState();
}

class _MultimediaSourcesSheetState extends State<_MultimediaSourcesSheet> {
  bool _managing = false;
  bool _adding = false;
  bool _galleryExpanded = false;
  late final AppDatabase _sqlite = context.read<AppStorage>().sqlite;
  late final StreamingSourcesRepository _repository =
      StreamingSourcesRepository(database: _sqlite);
  late Future<(List<StreamingSource>, List<Identity>, Set<String>)> _future =
      _load();

  Future<(List<StreamingSource>, List<Identity>, Set<String>)> _load() async {
    final List<StreamingSource> sources = await _repository.all();
    final List<Identity> identities = await IdentityRepository(_sqlite).all();
    final Set<String> active = await MultimediaGalleryActivations().all();
    return (sources, identities, active);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _addSource() async {
    final bool added = await showAddStreamingSourceDialog(
      context,
      _repository,
      category: widget.category,
    );
    if (added && mounted) _reload();
  }

  /// §431: Gallery accounts are Music/Video sources
  /// only — in Music just the ones with music, in Video
  /// the ones with video, never in Radio/Podcasts/
  /// Streaming. Home shows every compatible account.
  bool _galleryMatchesSection(Identity identity) {
    final ({bool music, bool video})? capabilities =
        sourceAudioVideoCapabilities(identity.host, headers: identity.headers);
    if (capabilities == null) return false;
    return switch (widget.category) {
      null => true,
      MultimediaSourceCategory.music => capabilities.music,
      MultimediaSourceCategory.video => capabilities.video,
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    return FutureBuilder<(List<StreamingSource>, List<Identity>, Set<String>)>(
      future: _future,
      builder: (context, snapshot) {
        // §431: a section only lists its own sources;
        // Home (category null) lists every compatible one.
        final List<StreamingSource> sources = [
          for (final StreamingSource source in snapshot.data?.$1 ?? const [])
            if ((!hideNsfw || !source.nsfw) &&
                (widget.category == null || source.category == widget.category))
              source,
        ];
        // §430: Multimedia only lists Gallery accounts
        // whose source can actually hold audio/video —
        // E-Hentai/ExHentai, Tailspace, F-List, BOOTH and
        // Custom/Dev galleries never appear here.
        final Set<String> active = snapshot.data?.$3 ?? const {};
        bool activated(Identity identity) {
          if (widget.category != null) {
            return active.contains(
              MultimediaGalleryActivations.key(identity.id, widget.category!),
            );
          }
          return active.contains(
                MultimediaGalleryActivations.key(
                  identity.id,
                  MultimediaSourceCategory.music,
                ),
              ) ||
              active.contains(
                MultimediaGalleryActivations.key(
                  identity.id,
                  MultimediaSourceCategory.video,
                ),
              );
        }

        final List<Identity> allGallery = [
          for (final Identity identity in snapshot.data?.$2 ?? const [])
            if ((identity.username ?? '').isNotEmpty &&
                _galleryMatchesSection(identity))
              identity,
        ];
        final List<Identity> gallery = [
          for (final Identity identity in allGallery)
            if (activated(identity)) identity,
        ];
        return SourceMenuSheet(
          title: widget.category == null
              ? 'Sources'
              : '${widget.category!.label} sources',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                widget.category == null
                    ? 'My servers, external embeds, adult alternatives, '
                          'Custom/Dev and your Gallery accounts.'
                    : '${widget.category!.label} sources only.',
              ),
            ),
            if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: HexagonalLoadingIndicator()),
              )
            else ...[
              if (sources.isEmpty && gallery.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    widget.category == null
                        ? 'No sources yet. Add one below.'
                        : 'No ${widget.category!.label} sources yet. '
                              'Add one below.',
                  ),
                ),
              if (widget.category == MultimediaSourceCategory.music ||
                  widget.category == MultimediaSourceCategory.video)
                SourceMenuTile(
                  leading: const Icon(Icons.folder_outlined, size: 32),
                  title: 'Personal',
                  subtitle:
                      'Added by hand, file, link or imported from Gallery',
                  onTap: _managing
                      ? null
                      : () => Navigator.of(
                          context,
                        ).pop(_PickPersonal(widget.category!)),
                ),
              // §429: source categories with the same
              // headings as Gallery sources; every row
              // carries its type label underneath in the
              // accent colour, like Gallery's class label.
              for (final MultimediaSourceCategory category
                  in MultimediaSourceCategory.values)
                if (sources.any((source) => source.category == category)) ...[
                  SourceMenuSection(category.label),
                  for (final StreamingSource source in sources.where(
                    (source) => source.category == category,
                  ))
                    SourceMenuTile(
                      leading: SiteFavicon(url: source.baseUrl, size: 32),
                      title: source.name,
                      subtitleWidget: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            [
                              linkToDisplay(source.baseUrl),
                              if (source.username.isNotEmpty) source.username,
                              if (source.nsfw) 'NSFW',
                            ].where((part) => part.isNotEmpty).join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            category.sourceLabel,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                        ],
                      ),
                      trailing: _managing && source.id != null
                          ? IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Remove source',
                              onPressed: () async {
                                await _repository.delete(source.id!);
                                if (mounted) _reload();
                              },
                            )
                          : null,
                      onTap: _managing
                          ? null
                          : () => Navigator.of(
                              context,
                            ).pop(_PickStreaming(source)),
                    ),
                ],
              // Gallery accounts keep their Gallery
              // categories (Furry/Brony/…); in Multimedia
              // they are music/video sources.
              for (final MapEntry(key: category, value: hosts)
                  in groupIdentitiesByCategory(gallery).entries) ...[
                SourceMenuSection('Gallery • ${category.label}'),
                for (final Identity identity in [
                  for (final group in hosts.values) ...group,
                ])
                  SourceMenuTile(
                    leading: IdentityStatusBadgeForIdentity(
                      identity: identity,
                      child: IdentityAvatar(identity, radius: 16),
                    ),
                    title: identity.usernameOrAnon,
                    subtitleWidget: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SiteFavicon(url: identity.host, size: 16),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                linkToDisplay(identity.host),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (identitySourceKind(identity)
                                case final kind?) ...[
                              const SizedBox(width: 6),
                              DevSourceLabel(kind: kind),
                            ],
                          ],
                        ),
                        // §430: Music and Video are separate
                        // labels, never one combined label.
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final String label in [
                              ...sourceMultimediaLabels(
                                identity.host,
                                headers: identity.headers,
                              ),
                              sourceDefaultClassLabel(identity.host),
                            ]) ...[
                              Text(
                                label,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ],
                    ),
                    onTap: _managing
                        ? null
                        : () => Navigator.of(context).pop(
                            _PickGallery(
                              identity,
                              widget.category ??
                                  (active.contains(
                                        MultimediaGalleryActivations.key(
                                          identity.id,
                                          MultimediaSourceCategory.music,
                                        ),
                                      )
                                      ? MultimediaSourceCategory.music
                                      : MultimediaSourceCategory.video),
                            ),
                          ),
                  ),
              ],
            ],
            const Divider(),
            SourceMenuTile(
              leading: const Icon(Icons.add, size: 32),
              title: 'Add Sources',
              subtitle: widget.category == null
                  ? 'Music, radio, podcast, video or streaming'
                  : 'Add a ${widget.category!.sourceLabel.toLowerCase()}',
              trailing: Icon(
                _adding ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              ),
              onTap: () => setState(() => _adding = !_adding),
            ),
            if (_adding) ...[
              SourceMenuTile(
                leading: const Icon(Icons.add_circle_outline, size: 32),
                title: 'Add source',
                subtitle: 'Preset, server, channel or page',
                onTap: _addSource,
              ),
              if (widget.category == null ||
                  widget.category == MultimediaSourceCategory.music ||
                  widget.category == MultimediaSourceCategory.video) ...[
                SourceMenuTile(
                  leading: const Icon(Icons.photo_library_outlined, size: 32),
                  title: 'Add from gallery accounts',
                  subtitle: 'Activate Gallery sources for Multimedia',
                  trailing: Icon(
                    _galleryExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                  ),
                  onTap: () =>
                      setState(() => _galleryExpanded = !_galleryExpanded),
                ),
                if (_galleryExpanded)
                  for (final Identity identity in allGallery)
                    Builder(
                      builder: (context) {
                        final capabilities = sourceAudioVideoCapabilities(
                          identity.host,
                          headers: identity.headers,
                        )!;
                        final List<MultimediaSourceCategory> categories = [
                          if (widget.category != null)
                            widget.category!
                          else ...[
                            if (capabilities.music)
                              MultimediaSourceCategory.music,
                            if (capabilities.video)
                              MultimediaSourceCategory.video,
                          ],
                        ];
                        return SourceMenuTile(
                          leading: IdentityAvatar(identity, radius: 16),
                          title: identity.usernameOrAnon,
                          subtitle:
                              '${linkToDisplay(identity.host)} • ${sourceMultimediaLabels(identity.host, headers: identity.headers).join(' • ')}',
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final category in categories) ...[
                                if (widget.category == null)
                                  Text(category.label),
                                Switch(
                                  value: active.contains(
                                    MultimediaGalleryActivations.key(
                                      identity.id,
                                      category,
                                    ),
                                  ),
                                  onChanged: (value) async {
                                    await MultimediaGalleryActivations()
                                        .setActive(
                                          identity.id,
                                          category,
                                          value,
                                        );
                                    if (mounted) _reload();
                                  },
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
              ],
            ],
            SourceMenuTile(
              leading: Icon(
                _managing ? Icons.check : Icons.tune_outlined,
                size: 32,
              ),
              title: _managing ? 'Done' : 'Manage sources',
              subtitle: _managing
                  ? 'Finish removing sources'
                  : 'Remove added streaming sources',
              onTap: () => setState(() => _managing = !_managing),
            ),
          ],
        );
      },
    );
  }
}

/// §427: Add-source dialog shared by the sources sheet.
Future<bool> showAddStreamingSourceDialog(
  BuildContext context,
  StreamingSourcesRepository repository, {
  MultimediaSourceCategory? category,
}) async {
  // §431: adding from a section only offers that
  // section's source types; Home offers every type.
  final List<StreamingPreset> presets = [
    for (final StreamingPreset item in streamingPresets)
      if (category == null || item.category == category) item,
  ];
  StreamingPreset preset = presets.first;
  String auth = preset.authOptions.first;
  bool nsfw = preset.nsfw;
  final TextEditingController name = TextEditingController();
  final TextEditingController base = TextEditingController();
  final TextEditingController user = TextEditingController();
  final TextEditingController secret = TextEditingController();
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Add streaming source'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<StreamingPreset>(
                initialValue: preset,
                decoration: const InputDecoration(labelText: 'Source'),
                items: [
                  for (final StreamingPreset item in presets)
                    DropdownMenuItem(
                      value: item,
                      child: Text('${item.category.label} • ${item.name}'),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setDialogState(() {
                    preset = value;
                    auth = value.authOptions.first;
                    nsfw = value.nsfw;
                    // §436: ready-made stations prefill
                    // their official stream URL.
                    if (value.defaultUrl.isNotEmpty) {
                      base.text = value.defaultUrl;
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              Text(preset.note),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Name (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: base,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: switch (preset.kind) {
                    StreamingSourceKind.podcastSearch ||
                    StreamingSourceKind.gpodder ||
                    StreamingSourceKind.podcastIndex => 'Podcast search terms',
                    StreamingSourceKind.ampache ||
                    StreamingSourceKind.subsonic ||
                    StreamingSourceKind.navidrome => 'Server URL',
                    StreamingSourceKind.jellyfin => 'Server URL',
                    StreamingSourceKind.nextcloud =>
                      'WebDAV URL (…/remote.php/dav/files/<user>/)',
                    StreamingSourceKind.ftp => 'FTP URL (ftp://host/path)',
                    _ => 'Channel / page / server URL',
                  },
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: auth,
                decoration: const InputDecoration(labelText: 'Auth'),
                items: [
                  for (final String option in preset.authOptions)
                    DropdownMenuItem(value: option, child: Text(option)),
                ],
                onChanged: (value) =>
                    setDialogState(() => auth = value ?? auth),
              ),
              if (auth != 'none') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: user,
                  decoration: InputDecoration(
                    labelText: preset.kind == StreamingSourceKind.jellyfin
                        ? 'User ID'
                        : 'Username',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: secret,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API key / token / app password',
                    helperText:
                        'Stored only on this device; never exported. '
                        'Use an app password where offered.',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('NSFW source'),
                subtitle: const Text('Hidden while NSFW is off'),
                value: nsfw,
                onChanged: (value) => setDialogState(() => nsfw = value),
              ),
              const Text(
                'Official API/embed/page only. Login, paywall and '
                'DRM stay with the service; nothing is bypassed.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Add source'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || base.text.trim().isEmpty) return false;
  await repository.add(
    StreamingSource(
      name: name.text.trim().isEmpty ? preset.name : name.text.trim(),
      kind: preset.kind,
      baseUrl: base.text.trim(),
      username: user.text.trim(),
      secret: secret.text.trim(),
      authKind: auth,
      nsfw: nsfw,
      categoryOverride: category ?? preset.category,
    ),
  );
  return true;
}

class StreamingSourceBrowsePage extends StatefulWidget {
  const StreamingSourceBrowsePage({super.key, required this.source, this.path});

  final StreamingSource source;
  final String? path;

  @override
  State<StreamingSourceBrowsePage> createState() =>
      _StreamingSourceBrowsePageState();
}

class _StreamingSourceBrowsePageState extends State<StreamingSourceBrowsePage> {
  late final Future<List<StreamingEntry>> _future = browseStreamingSource(
    widget.source,
    path: widget.path,
  );

  Future<void> _play(StreamingEntry entry) async {
    if (entry.isFolder) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              StreamingSourceBrowsePage(source: widget.source, path: entry.url),
        ),
      );
      return;
    }
    final PlaylistItem item = PlaylistItem(
      title: entry.title,
      mediaKind: entry.mediaKind,
      sourceKind: entry.playlistSourceKind,
      artist: widget.source.name,
      sourceHost: Uri.tryParse(widget.source.baseUrl)?.host ?? '',
      url: entry.url,
      thumbnailUrl: entry.secretUrl ? '' : entry.thumbnailUrl,
      nsfw: entry.nsfw,
      tags: [
        switch (entry.playlistSourceKind) {
          PlaylistSourceKind.podcast => 'podcast',
          PlaylistSourceKind.radio => 'radio',
          _ => 'streaming',
        },
      ],
    );
    if (playlistItemDirectlyPlayable(item)) {
      await playPlaylistQueueItem(context, item);
    } else {
      launch(entry.url);
    }
  }

  Future<void> _save(StreamingEntry entry, {required bool watchLater}) async {
    if (entry.secretUrl) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This URL carries your credential, so it plays here '
            'but is never saved or exported.',
          ),
        ),
      );
      return;
    }
    await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).addItem(
      PlaylistItem(
        title: entry.title,
        mediaKind: entry.mediaKind,
        sourceKind: entry.playlistSourceKind,
        artist: widget.source.name,
        url: streamingResolvedUrl(entry.url),
        thumbnailUrl: entry.thumbnailUrl,
        nsfw: entry.nsfw,
        watchLater: watchLater,
        tags: [
          switch (entry.playlistSourceKind) {
            PlaylistSourceKind.podcast => 'podcast',
            PlaylistSourceKind.radio => 'radio',
            _ => 'streaming',
          },
        ],
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          watchLater ? 'Added to Watch Later' : 'Added to Playlist',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    return Scaffold(
      appBar: AppBar(title: Text(widget.source.name)),
      drawer: const RouterDrawer(),
      body: FutureBuilder<List<StreamingEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not browse ${widget.source.name}. Check the '
                  'server, auth and connection.\n\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final List<StreamingEntry> entries = [
            for (final StreamingEntry entry in snapshot.data!)
              if (!hideNsfw || !entry.nsfw) entry,
          ];
          if (entries.isEmpty) {
            return const Center(child: Text('Nothing here yet.'));
          }
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              childAspectRatio: 0.78,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final StreamingEntry entry = entries[index];
              return Card(
                child: InkWell(
                  onTap: () => _play(entry),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              entry.isFolder
                                  ? Icons.folder
                                  : entry.playlistSourceKind ==
                                        PlaylistSourceKind.podcast
                                  ? Icons.podcasts_outlined
                                  : entry.mediaKind == PlaylistMediaKind.audio
                                  ? Icons.music_note
                                  : Icons.live_tv,
                            ),
                            const Spacer(),
                            if (!entry.isFolder)
                              PopupMenuButton<String>(
                                onSelected: (action) => switch (action) {
                                  'share' => Share.content(
                                    context,
                                    title: entry.title,
                                    url: entry.secretUrl ? null : entry.url,
                                  ),
                                  'export' => Share.content(
                                    context,
                                    export: true,
                                    title: entry.title,
                                    url: entry.secretUrl ? null : entry.url,
                                  ),
                                  'playlist' => _save(entry, watchLater: false),
                                  'watchLater' => _save(
                                    entry,
                                    watchLater: true,
                                  ),
                                  _ => _play(entry),
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'play',
                                    child: Text('Play'),
                                  ),
                                  PopupMenuItem(
                                    value: 'playlist',
                                    child: Text('Add to Playlist'),
                                  ),
                                  PopupMenuItem(
                                    value: 'watchLater',
                                    child: Text('Watch Later'),
                                  ),
                                  PopupMenuItem(
                                    value: 'share',
                                    child: Text('Share'),
                                  ),
                                  PopupMenuItem(
                                    value: 'export',
                                    child: Text('Export'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          entry.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Spacer(),
                        Text(
                          entry.isFolder
                              ? 'Folder'
                              : entry.playlistSourceKind ==
                                    PlaylistSourceKind.podcast
                              ? 'Podcast'
                              : entry.mediaKind == PlaylistMediaKind.audio
                              ? 'Music'
                              : 'Video / Streaming',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

enum MultimediaGalleryMode {
  newPosts,
  hot,
  follows,
  subscriptions,
  favourites,
  bookmarks,
}

/// §442: one activated Gallery account inside Music or
/// Video. Results are that source's Gallery results,
/// filtered to this Multimedia section only.
class MultimediaGallerySourcePage extends StatefulWidget {
  const MultimediaGallerySourcePage({
    super.key,
    required this.identity,
    required this.category,
  });

  final Identity identity;
  final MultimediaSourceCategory category;

  @override
  State<MultimediaGallerySourcePage> createState() =>
      _MultimediaGallerySourcePageState();
}

class _MultimediaGallerySourcePageState
    extends State<MultimediaGallerySourcePage> {
  MultimediaGalleryMode _mode = MultimediaGalleryMode.newPosts;
  List<Post> _posts = const [];
  Object? _error;
  bool _loading = true;
  bool _loadingMore = false;
  int _page = 1;
  bool _hasMore = false;

  late final NewSubmissionsSource _source = NewSubmissionsSource(
    storage: context.read<AppStorage>(),
    subscriptions: TagSubscriptionRepository(
      database: context.read<AppStorage>().sqlite,
    ),
    identities: IdentityRepository(context.read<AppStorage>().sqlite),
  );

  bool get _music => widget.category == MultimediaSourceCategory.music;

  @override
  void initState() {
    super.initState();
    LocalPostBookmarks.instance.load();
    _load(reset: true);
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  List<Post> _filter(Iterable<Post> posts) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    final List<Post> visible = [
      for (final Post post in posts)
        if ((_music
                ? post.type == PostType.audio
                : post.type == PostType.video) &&
            !postIsProhibited(host: widget.identity.host, post: post) &&
            (!hideNsfw || post.rating == Rating.s))
          post,
    ];
    if (_mode == MultimediaGalleryMode.hot) {
      visible.sort((a, b) => b.score.compareTo(a.score));
    }
    return visible;
  }

  Future<List<Post>> _fetch(int page) async {
    switch (_mode) {
      case MultimediaGalleryMode.newPosts:
        return _source.fetchIdentityTags(
          identity: widget.identity,
          tags: '',
          page: page,
        );
      case MultimediaGalleryMode.hot:
        return _source.fetchIdentityTags(
          identity: widget.identity,
          tags: 'order:score',
          page: page,
        );
      case MultimediaGalleryMode.follows:
        return _source.fetchIdentityFollows(
          identity: widget.identity,
          page: page,
        );
      case MultimediaGalleryMode.subscriptions:
        final NewSubmissionsLoad load = await _source.fetchPage(
          page,
          onlyIdentityId: widget.identity.id,
          includeIdentity: (identity) => identity.id == widget.identity.id,
        );
        if (load.errors.isNotEmpty && load.posts.isEmpty) {
          throw StateError(load.errors.values.first);
        }
        return [for (final item in load.posts) item.post];
      case MultimediaGalleryMode.favourites:
        final NewSubmissionsLoad load = await _source.fetchFavouritesPage(
          page,
          includeIdentity: (identity) => identity.id == widget.identity.id,
        );
        if (load.errors.isNotEmpty && load.posts.isEmpty) {
          throw StateError(load.errors.values.first);
        }
        return [for (final item in load.posts) item.post];
      case MultimediaGalleryMode.bookmarks:
        LocalPostBookmarks.instance.load();
        return [
          for (final record in LocalPostBookmarks.instance.records(
            host: widget.identity.host,
            nsfwHidden: nsfwHiddenSwitch.value,
          ))
            record.post,
        ];
    }
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _posts = const [];
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final int page = reset ? 1 : _page + 1;
      final List<Post> fetched = await _fetch(page);
      if (!mounted) return;
      final Set<int> seen = {for (final post in _posts) post.id};
      setState(() {
        _posts = _filter([
          if (!reset) ..._posts,
          for (final post in fetched)
            if (seen.add(post.id)) post,
        ]);
        _page = page;
        _hasMore =
            _mode != MultimediaGalleryMode.bookmarks && fetched.isNotEmpty;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _setMode(MultimediaGalleryMode mode) {
    if (_mode == mode) return;
    setState(() => _mode = mode);
    _load(reset: true);
  }

  Widget _dropdown({
    required String label,
    required IconData icon,
    required bool selected,
    required List<MultimediaGalleryMode> modes,
    required List<String> labels,
  }) {
    return PopupMenuButton<MultimediaGalleryMode>(
      initialValue: _mode,
      onSelected: _setMode,
      itemBuilder: (context) => [
        for (int i = 0; i < modes.length; i++)
          PopupMenuItem(value: modes[i], child: Text(labels[i])),
      ],
      child: Chip(
        avatar: Icon(icon, size: 18),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text(label), const Icon(Icons.arrow_drop_down, size: 18)],
        ),
        backgroundColor: selected
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool followsVisible = followedSectionForHost(
      widget.identity.host,
    ).visible;
    final String newLabel = _mode == MultimediaGalleryMode.hot ? 'Hot' : 'New';
    final String favLabel = _mode == MultimediaGalleryMode.bookmarks
        ? 'Bookmarks'
        : 'Favourites';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${linkToDisplay(widget.identity.host)} • ${widget.category.label}',
        ),
      ),
      drawer: const RouterDrawer(),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                _dropdown(
                  label: newLabel,
                  icon: Icons.fiber_new,
                  selected:
                      _mode == MultimediaGalleryMode.newPosts ||
                      _mode == MultimediaGalleryMode.hot,
                  modes: const [
                    MultimediaGalleryMode.newPosts,
                    MultimediaGalleryMode.hot,
                  ],
                  labels: const ['New', 'Hot'],
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  avatar: const Icon(Icons.people_outline, size: 18),
                  label: const Text('Follows'),
                  selected: _mode == MultimediaGalleryMode.follows,
                  onSelected: followsVisible
                      ? (_) => _setMode(MultimediaGalleryMode.follows)
                      : null,
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  avatar: const Icon(Icons.subscriptions_outlined, size: 18),
                  label: const Text('Subscriptions'),
                  selected: _mode == MultimediaGalleryMode.subscriptions,
                  onSelected: (_) =>
                      _setMode(MultimediaGalleryMode.subscriptions),
                ),
                const SizedBox(width: 8),
                _dropdown(
                  label: favLabel,
                  icon: Icons.favorite_border,
                  selected:
                      _mode == MultimediaGalleryMode.favourites ||
                      _mode == MultimediaGalleryMode.bookmarks,
                  modes: const [
                    MultimediaGalleryMode.favourites,
                    MultimediaGalleryMode.bookmarks,
                  ],
                  labels: const ['Favourites', 'Bookmarks'],
                ),
              ],
            ),
          ),
          if (!followsVisible)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'This Gallery source has no artist follows; '
                'Subscriptions is its local equivalent.',
              ),
            ),
          Expanded(
            child: _loading && _posts.isEmpty
                ? const Center(child: HexagonalLoadingIndicator())
                : _error != null && _posts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Could not load this source.\n\n$_error'),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => _load(reset: true),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _posts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No ${_music ? 'music' : 'video'} here yet.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: customGridDelegate(
                      context,
                      aspectRatio: 0.78,
                      spacing: 10,
                    ),
                    itemCount: _posts.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _posts.length) {
                        return Center(
                          child: FilledButton(
                            onPressed: _loadingMore
                                ? null
                                : () => _load(reset: false),
                            child: Text(
                              _loadingMore ? 'Loading…' : 'Load more',
                            ),
                          ),
                        );
                      }
                      final Post post = _posts[index];
                      final String? cover =
                          post.preview ?? post.sample ?? post.file;
                      return ElementTile(
                        cover: cover == null || cover.isEmpty
                            ? const ColoredBox(
                                color: Colors.black26,
                                child: Center(
                                  child: Icon(Icons.music_note, size: 42),
                                ),
                              )
                            : Image.network(
                                cover,
                                fit: BoxFit.cover,
                                headers: mediaHttpHeaders(
                                  cover,
                                  referer: widget.identity.host,
                                ),
                                errorBuilder: (_, _, _) => const ColoredBox(
                                  color: Colors.black26,
                                  child: Center(
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                              ),
                        title: post.description.trim().isEmpty
                            ? 'Post ${post.id}'
                            : post.description.trim().split('\n').first,
                        subtitle: post.uploaderName ?? '',
                        sectionIcon: _music
                            ? Icons.music_note
                            : Icons.play_circle_outline,
                        onTap: () => pushResolvedPostDetail(context, post),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

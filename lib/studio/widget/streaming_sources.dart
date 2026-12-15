import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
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
  const MultimediaSourcesButton({super.key});

  @override
  Widget build(BuildContext context) {
    return DropdownZoneButton(
      tooltip: 'Sources',
      onTap: () => showMultimediaSourcesSheet(context),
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

Future<void> showMultimediaSourcesSheet(BuildContext context) async {
  final _SourcesPick? pick = await showModalBottomSheet<_SourcesPick>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _MultimediaSourcesSheet(),
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case _PickStreaming(:final StreamingSource source):
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StreamingSourceBrowsePage(source: source),
        ),
      );
    case _PickGallery(:final Identity identity):
      final String? action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SourceMenuSheet(
          title: '${linkToDisplay(identity.host)} • ${identity.username}',
          children: [
            SourceMenuTile(
              leading: const Icon(Icons.favorite, size: 32),
              title: 'Music / Video Favourites',
              onTap: () => Navigator.of(sheetContext).pop('favourites'),
            ),
            SourceMenuTile(
              leading: const Icon(Icons.new_releases_outlined, size: 32),
              title: 'Music / Video New Submissions',
              onTap: () => Navigator.of(sheetContext).pop('new'),
            ),
            SourceMenuTile(
              leading: const Icon(Icons.timeline, size: 32),
              title: 'Music / Video Timeline',
              onTap: () => Navigator.of(sheetContext).pop('timeline'),
            ),
          ],
        ),
      );
      if (action == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => switch (action) {
            'new' => NewSubmissionsPage(
              multimediaNewSubmissions: true,
              scopedIdentityId: identity.id,
            ),
            'timeline' => NewSubmissionsPage(
              multimediaTimeline: true,
              scopedIdentityId: identity.id,
            ),
            _ => NewSubmissionsPage(
              multimediaFavourites: true,
              scopedIdentityId: identity.id,
            ),
          },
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
  const _PickGallery(this.identity);
  final Identity identity;
}

class _MultimediaSourcesSheet extends StatefulWidget {
  const _MultimediaSourcesSheet();

  @override
  State<_MultimediaSourcesSheet> createState() =>
      _MultimediaSourcesSheetState();
}

class _MultimediaSourcesSheetState extends State<_MultimediaSourcesSheet> {
  bool _managing = false;
  late final AppDatabase _sqlite = context.read<AppStorage>().sqlite;
  late final StreamingSourcesRepository _repository =
      StreamingSourcesRepository(database: _sqlite);
  late Future<(List<StreamingSource>, List<Identity>)> _future = _load();

  Future<(List<StreamingSource>, List<Identity>)> _load() async {
    final List<StreamingSource> sources = await _repository.all();
    final List<Identity> identities = await IdentityRepository(_sqlite).all();
    return (sources, identities);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _addSource() async {
    final bool added = await showAddStreamingSourceDialog(context, _repository);
    if (added && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    return FutureBuilder<(List<StreamingSource>, List<Identity>)>(
      future: _future,
      builder: (context, snapshot) {
        final List<StreamingSource> sources = [
          for (final StreamingSource source in snapshot.data?.$1 ?? const [])
            if (!hideNsfw || !source.nsfw) source,
        ];
        final List<Identity> gallery = [
          for (final Identity identity in snapshot.data?.$2 ?? const [])
            if ((identity.username ?? '').isNotEmpty) identity,
        ];
        return SourceMenuSheet(
          title: 'Sources',
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'My servers, external embeds, adult alternatives, '
                'Custom/Dev and your Gallery accounts.',
              ),
            ),
            if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: HexagonalLoadingIndicator()),
              )
            else ...[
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
                        Text(
                          'Music / Video source • '
                          '${sourceDefaultClassLabel(identity.host)}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ],
                    ),
                    onTap: _managing
                        ? null
                        : () =>
                              Navigator.of(context).pop(_PickGallery(identity)),
                  ),
              ],
            ],
            const Divider(),
            SourceMenuTile(
              leading: const Icon(Icons.add, size: 32),
              title: 'Add source',
              subtitle: 'Music, radio, podcast, video or streaming',
              onTap: _addSource,
            ),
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
  StreamingSourcesRepository repository,
) async {
  StreamingPreset preset = streamingPresets.first;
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
                  for (final StreamingPreset item in streamingPresets)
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
        entry.playlistSourceKind == PlaylistSourceKind.podcast
            ? 'podcast'
            : 'streaming',
      ],
    );
    if (playlistItemDirectlyPlayable(item)) {
      await playPlaylistQueueItem(context, item);
    } else {
      await launch(entry.url);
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
          entry.playlistSourceKind == PlaylistSourceKind.podcast
              ? 'podcast'
              : 'streaming',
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

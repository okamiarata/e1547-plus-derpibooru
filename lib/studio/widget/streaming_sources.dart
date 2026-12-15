import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §370 Streaming sources panel: own servers, external
/// official embeds, adult alternatives, Custom/Dev sources
/// and Gallery accounts (existing sessions reused, scoped
/// Music/Video/New/Timeline/Favourites). NSFW sources hide
/// while NSFW is off. Credentials are local only and never
/// exported; secret URLs play transiently, never persist.
class StreamingSourcesPanel extends StatefulWidget {
  const StreamingSourcesPanel({super.key});

  @override
  State<StreamingSourcesPanel> createState() => _StreamingSourcesPanelState();
}

class _StreamingSourcesPanelState extends State<StreamingSourcesPanel> {
  bool _managing = false;
  late final StreamingSourcesRepository _repository =
      StreamingSourcesRepository(database: context.read<AppStorage>().sqlite);
  late Future<(List<StreamingSource>, List<Identity>)> _future = _load();

  Future<(List<StreamingSource>, List<Identity>)> _load() async {
    final List<StreamingSource> sources = await _repository.all();
    final List<Identity> identities = await IdentityRepository(
      context.read<AppStorage>().sqlite,
    ).all();
    return (sources, identities);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _addSource() async {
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
                        child: Text('${item.group} • ${item.name}'),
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
    if (ok != true || base.text.trim().isEmpty || !mounted) return;
    await _repository.add(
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
    _reload();
  }

  void _openGallery(Identity identity, String action) {
    final NewSubmissionsPage page = switch (action) {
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
    };
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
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
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Sources',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addSource,
                    icon: const Icon(Icons.add),
                    label: const Text('Add source'),
                  ),
                  // §400: manage (remove) added sources only
                  // in manage mode; tapping a source chooses it.
                  TextButton.icon(
                    onPressed: () => setState(() => _managing = !_managing),
                    icon: Icon(_managing ? Icons.check : Icons.tune_outlined),
                    label: Text(_managing ? 'Done' : 'Manage sources'),
                  ),
                ],
              ),
              const Text(
                'My servers, external embeds, adult alternatives, '
                'Custom/Dev and your Gallery accounts.',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final StreamingSource source in sources)
                    InputChip(
                      avatar: Icon(
                        source.isOwnServer ? Icons.dns_outlined : Icons.live_tv,
                        size: 18,
                      ),
                      label: Text(
                        '${source.name}'
                        '${source.nsfw ? ' • NSFW' : ''}',
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              StreamingSourceBrowsePage(source: source),
                        ),
                      ),
                      onDeleted: !_managing || source.id == null
                          ? null
                          : () async {
                              await _repository.delete(source.id!);
                              _reload();
                            },
                    ),
                  for (final Identity identity in gallery)
                    PopupMenuButton<String>(
                      tooltip: 'Gallery audio/video',
                      onSelected: (action) => _openGallery(identity, action),
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'favourites',
                          child: Text('Music / Video Favourites'),
                        ),
                        PopupMenuItem(
                          value: 'new',
                          child: Text('Music / Video New Submissions'),
                        ),
                        PopupMenuItem(
                          value: 'timeline',
                          child: Text('Music / Video Timeline'),
                        ),
                      ],
                      child: Chip(
                        avatar: const Icon(Icons.photo_library, size: 18),
                        label: Text(
                          '${linkToDisplay(identity.host)} • '
                          '${identity.username}',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// §400: Sources page reachable from every Multimedia
/// section: Add source, Manage sources, and choose among
/// the added streaming/Gallery sources.
class MultimediaSourcesPage extends StatelessWidget {
  const MultimediaSourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: const Text('Sources')),
      ),
      drawer: const RouterDrawer(),
      body: const SingleChildScrollView(child: StreamingSourcesPanel()),
    );
  }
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
      sourceKind: PlaylistSourceKind.streaming,
      artist: widget.source.name,
      sourceHost: Uri.tryParse(widget.source.baseUrl)?.host ?? '',
      url: entry.url,
      thumbnailUrl: entry.secretUrl ? '' : entry.thumbnailUrl,
      nsfw: entry.nsfw,
      tags: const ['streaming'],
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
        sourceKind: PlaylistSourceKind.streaming,
        artist: widget.source.name,
        url: streamingResolvedUrl(entry.url),
        thumbnailUrl: entry.thumbnailUrl,
        nsfw: entry.nsfw,
        watchLater: watchLater,
        tags: const ['streaming'],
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
            return const Center(child: Text('No music or video here.'));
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

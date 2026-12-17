import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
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
  const MultimediaSourcesButton({
    super.key,
    this.category,
    this.identity,
    this.replaceCurrent = false,
    this.personal = false,
  });

  /// §628: Multimedia Home and the personal sections
  /// are always the personal/manual source — never a
  /// Gallery account (the hidden WildDream state).
  /// Gallery accounts only appear as Music/Video sources
  /// once opened in their section.
  final bool personal;

  /// §622: the source already open on this page, so the
  /// button shows that source (not the ambient Gallery
  /// account) and picking another replaces this page.
  final Identity? identity;
  final bool replaceCurrent;

  /// §431: inside a Multimedia section only that
  /// section's sources show (Music in Music, Video in
  /// Video, …); Multimedia Home passes null and shows
  /// every compatible source.
  final MultimediaSourceCategory? category;

  @override
  Widget build(BuildContext context) {
    // §458: like Gallery's source switcher (Okami): the
    // active source's favicon with its status dot and a
    // chevron, label on wide layouts — never a generic
    // outlined icon. When the active Gallery source cannot
    // answer this section, the section icon stands in,
    // like Feeds' Journals/Stories buttons.
    // §628: only an opened Gallery source page passes
    // its identity; Home/personal/streaming never borrow
    // the panel's Gallery account as their source.
    final Identity? identity = personal ? null : this.identity;
    final ({bool music, bool video})? caps = identity == null
        ? null
        : sourceAudioVideoCapabilities(
            identity.host,
            headers: identity.headers,
          );
    final bool identityFits =
        caps != null &&
        (category == null ||
            (category == MultimediaSourceCategory.music
                ? caps.music
                : category == MultimediaSourceCategory.video
                ? caps.video
                : false));
    final bool showLabel =
        Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width >= 600;
    return DropdownZoneButton(
      tooltip: context.tr('Sources'),
      onTap: () => showMultimediaSourcesSheet(
        context,
        category: category,
        replaceCurrent: replaceCurrent,
        currentIdentity: identity,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (personal)
            const Icon(Icons.folder_outlined, size: 26)
          else if (identityFits)
            IdentityStatusBadgeForIdentity(
              identity: identity!,
              child: SiteFavicon(url: identity.host, size: 26),
            )
          else
            Icon(switch (category) {
              MultimediaSourceCategory.music => Icons.music_note,
              MultimediaSourceCategory.video => Icons.video_library_outlined,
              MultimediaSourceCategory.radio => Icons.radio,
              MultimediaSourceCategory.podcast => Icons.podcasts,
              _ => Icons.source,
            }, size: 26),
          if (showLabel && (personal || identityFits)) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(
                personal
                    ? context.tr('Personal')
                    : identitySwitcherLabel(identity!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          const SizedBox(width: 2),
          const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }
}

Future<void> showMultimediaSourcesSheet(
  BuildContext context, {
  MultimediaSourceCategory? category,
  bool replaceCurrent = false,
  Identity? currentIdentity,
}) async {
  final _SourcesPick? pick = await showModalBottomSheet<_SourcesPick>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _MultimediaSourcesSheet(
      category: category,
      currentIdentity: currentIdentity,
    ),
  );
  if (pick == null || !context.mounted) return;
  // §622: from inside an opened source, picking another
  // source replaces that page instead of stacking source
  // pages the back button has to unwind one by one.
  Future<void> open(Widget page) {
    final MaterialPageRoute<void> route = MaterialPageRoute(
      builder: (_) => page,
    );
    return replaceCurrent
        ? Navigator.of(context).pushReplacement(route)
        : Navigator.of(context).push(route);
  }

  switch (pick) {
    case _PickStreaming(:final StreamingSource source):
      await open(StreamingSourceBrowsePage(source: source));
    case _PickGallery(:final Identity identity, :final category):
      // §627/§628: Multimedia Music/Video keep their own
      // source state per panel/tab; picking one never
      // overwrites the Gallery account (WildDream stays
      // Gallery's, SoFurry is Music's).
      await open(
        MultimediaGallerySourcePage(identity: identity, category: category),
      );
    case _PickPersonal(:final category):
      // §628: Personal on Home is already Home's source.
      if (category == null) return;
      await open(
        PlaylistPage(
          title: category == MultimediaSourceCategory.music ? 'Music' : 'Video',
          initialSection: category == MultimediaSourceCategory.music
              ? PlaylistSection.audio
              : PlaylistSection.video,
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
  final MultimediaSourceCategory? category;
}

/// §463: while the Add-from-gallery-accounts switch list
/// is open, the activated Gallery accounts are not also
/// listed above it — the same avatar twice, and activating
/// a switch grew the top list and displaced the switch
/// rows under the finger (Okami, 2026-12-15). Collapsing
/// Add Sources brings the activated list back.
bool multimediaShowActivatedGallery({
  required bool adding,
  required bool galleryExpanded,
}) => !(adding && galleryExpanded);

class _MultimediaSourcesSheet extends StatefulWidget {
  const _MultimediaSourcesSheet({this.category, this.currentIdentity});

  final MultimediaSourceCategory? category;

  /// §627: the Gallery source open in this section, for
  /// the check — never the Gallery-mode account.
  final Identity? currentIdentity;

  @override
  State<_MultimediaSourcesSheet> createState() =>
      _MultimediaSourcesSheetState();
}

class _MultimediaSourcesSheetState extends State<_MultimediaSourcesSheet> {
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

  // §464: the NSFW filter applies live — toggling the
  // switch while this sheet (or the page under it) is open
  // refilters at once instead of waiting for a reopen.
  void _nsfwChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    nsfwHiddenSwitch.addListener(_nsfwChanged);
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_nsfwChanged);
    super.dispose();
  }

  Future<void> _addSource() async {
    final bool added = await showAddMultimediaSourceSheet(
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

        // §462: anonymous/API-key Gallery identities count
        // too — e621/e926 may carry no username, and their
        // avatar showed in Manage accounts while the Add
        // list and its switch never offered them (Okami).
        final List<Identity> allGallery = [
          for (final Identity identity in snapshot.data?.$2 ?? const [])
            if (_galleryMatchesSection(identity)) identity,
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
              if (!_adding && sources.isEmpty && gallery.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    widget.category == null
                        ? 'No sources yet. Add one below.'
                        : 'No ${widget.category!.label} sources yet. '
                              'Add one below.',
                  ),
                ),
              if (widget.category == null ||
                  widget.category == MultimediaSourceCategory.music ||
                  widget.category == MultimediaSourceCategory.video)
                SourceMenuTile(
                  // §628: Home's source is Personal.
                  selected: widget.category == null,
                  leading: const Icon(Icons.folder_outlined, size: 32),
                  title: 'Personal',
                  subtitle: context.tr(
                    'Added by hand, file, link or imported from Gallery',
                  ),
                  onTap: () =>
                      Navigator.of(context).pop(_PickPersonal(widget.category)),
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
                      onTap: () =>
                          Navigator.of(context).pop(_PickStreaming(source)),
                    ),
                ],
              // Gallery accounts keep their Gallery
              // categories (Furry/Brony/…); in Multimedia
              // they are music/video sources. §463: hidden
              // while the switch list below is open, so an
              // activated account never shows its avatar
              // twice or displaces the switches.
              if (multimediaShowActivatedGallery(
                adding: _adding,
                galleryExpanded: _galleryExpanded,
              ))
                for (final MapEntry(key: category, value: hosts)
                    in groupIdentitiesByCategory(gallery).entries) ...[
                  SourceMenuSection('Gallery • ${category.label}'),
                  for (final Identity identity in [
                    for (final group in hosts.values) ...group,
                  ])
                    SourceMenuTile(
                      // §619: chosen Gallery account gets
                      // the same accent check as the mini menu.
                      // §628: no Gallery check on Home —
                      // Home is Personal, Gallery lives in
                      // Music/Video.
                      selected:
                          widget.category != null &&
                          widget.currentIdentity?.id == identity.id,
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
                      onTap: () async {
                        // §628: from Home, a Gallery source
                        // opens in its section; with both
                        // Music and Video, choose which.
                        // §628: SoFurry, FurAffinity,
                        // Inkbunny and any future source
                        // with both Music and Video asks
                        // which section, from Home.
                        final capabilities = sourceAudioVideoCapabilities(
                          identity.host,
                          headers: identity.headers,
                        );
                        final bool musicActive =
                            capabilities?.music ??
                            active.contains(
                              MultimediaGalleryActivations.key(
                                identity.id,
                                MultimediaSourceCategory.music,
                              ),
                            );
                        final bool videoActive =
                            capabilities?.video ??
                            active.contains(
                              MultimediaGalleryActivations.key(
                                identity.id,
                                MultimediaSourceCategory.video,
                              ),
                            );
                        MultimediaSourceCategory? chosen = widget.category;
                        if (chosen == null && musicActive && videoActive) {
                          chosen =
                              await showModalBottomSheet<
                                MultimediaSourceCategory
                              >(
                                context: context,
                                showDragHandle: true,
                                builder: (context) => SourceMenuSheet(
                                  title: identity.usernameOrAnon,
                                  children: [
                                    SourceMenuTile(
                                      leading: const Icon(
                                        Icons.music_note,
                                        size: 32,
                                      ),
                                      title: 'Music',
                                      subtitle: linkToDisplay(identity.host),
                                      onTap: () => Navigator.of(
                                        context,
                                      ).pop(MultimediaSourceCategory.music),
                                    ),
                                    SourceMenuTile(
                                      leading: const Icon(
                                        Icons.video_library_outlined,
                                        size: 32,
                                      ),
                                      title: 'Video',
                                      subtitle: linkToDisplay(identity.host),
                                      onTap: () => Navigator.of(
                                        context,
                                      ).pop(MultimediaSourceCategory.video),
                                    ),
                                  ],
                                ),
                              );
                          if (chosen == null || !context.mounted) return;
                        }
                        chosen ??= musicActive
                            ? MultimediaSourceCategory.music
                            : MultimediaSourceCategory.video;
                        if (widget.category == null) {
                          await MultimediaGalleryActivations().setActive(
                            identity.id,
                            chosen,
                            true,
                          );
                          if (!context.mounted) return;
                        }
                        Navigator.of(
                          context,
                        ).pop(_PickGallery(identity, chosen));
                      },
                    ),
                ],
            ],
            const Divider(),
            SourceMenuTile(
              leading: const Icon(Icons.add, size: 32),
              title: context.tr('Add Sources'),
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
                title: context.tr('Add source'),
                subtitle: context.tr('Preset, server, channel or page'),
                onTap: _addSource,
              ),
              if (widget.category == null ||
                  widget.category == MultimediaSourceCategory.music ||
                  widget.category == MultimediaSourceCategory.video) ...[
                SourceMenuTile(
                  leading: const Icon(Icons.photo_library_outlined, size: 32),
                  title: context.tr('Add from gallery accounts'),
                  subtitle: context.tr(
                    'Activate Gallery sources for Multimedia',
                  ),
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
            // §475: Manage sources is an administrator page
            // like Gallery's Manage accounts, not a delete
            // toggle inside the sheet.
            SourceMenuTile(
              leading: const Icon(Icons.tune_outlined, size: 32),
              title: context.tr('Manage sources'),
              subtitle: context.tr('Edit, remove and activate sources'),
              onTap: () {
                final NavigatorState navigator = Navigator.of(context);
                navigator.pop();
                navigator.push(
                  MaterialPageRoute(
                    builder: (context) => const MultimediaSourcesAdminPage(),
                  ),
                );
              },
            ),
            // §463: below the whole list, last tile.
            // §460: Manage Gallery Accounts from Multimedia too
            // (Okami: it did not open there). Capture the
            // navigator before popping the sheet, then push
            // the accounts page on it.
            SourceMenuTile(
              leading: const Icon(Icons.manage_accounts, size: 32),
              title: context.tr('Manage Gallery Accounts'),
              subtitle: context.tr('Gallery accounts and sessions'),
              onTap: () {
                final NavigatorState navigator = Navigator.of(context);
                navigator.pop();
                navigator.push(
                  MaterialPageRoute(
                    builder: (context) => const IdentitiesPage(),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// §475: Manage sources as an administrator page, like
/// Gallery's Manage accounts: every Multimedia source by
/// category with favicon, host and type label, a ⋮ menu to
/// edit/remove, Add source, and the Gallery accounts with
/// their Music/Video activation switches.
class MultimediaSourcesAdminPage extends StatefulWidget {
  const MultimediaSourcesAdminPage({super.key});

  @override
  State<MultimediaSourcesAdminPage> createState() =>
      _MultimediaSourcesAdminPageState();
}

class _MultimediaSourcesAdminPageState
    extends State<MultimediaSourcesAdminPage> {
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

  void _reload() => setState(() {
    _future = _load();
  });

  Future<void> _edit(StreamingSource source) async {
    final TextEditingController name = TextEditingController(text: source.name);
    final TextEditingController base = TextEditingController(
      text: source.baseUrl,
    );
    final TextEditingController user = TextEditingController(
      text: source.username,
    );
    bool nsfw = source.nsfw;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.tr('Edit source')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: base,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: user,
                  decoration: const InputDecoration(
                    labelText: 'Username (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('NSFW source')),
                  value: nsfw,
                  onChanged: (value) => setDialogState(() => nsfw = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _repository.update(
      StreamingSource(
        id: source.id,
        name: name.text.trim().isEmpty ? source.name : name.text.trim(),
        kind: source.kind,
        baseUrl: base.text.trim(),
        username: user.text.trim(),
        secret: source.secret,
        authKind: source.authKind,
        nsfw: nsfw,
        categoryOverride: source.categoryOverride,
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Manage sources'))),
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await showAddMultimediaSourceSheet(context, _repository) &&
              mounted) {
            _reload();
          }
        },
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add source')),
      ),
      body: FutureBuilder<(List<StreamingSource>, List<Identity>, Set<String>)>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final (sources, identities, active) = snapshot.data!;
          final List<Identity> gallery = [
            for (final Identity identity in identities)
              if (sourceAudioVideoCapabilities(
                    identity.host,
                    headers: identity.headers,
                  ) !=
                  null)
                identity,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final MultimediaSourceCategory category
                  in MultimediaSourceCategory.values)
                if (sources.any((s) => s.category == category)) ...[
                  SourceMenuSection(category.label),
                  for (final StreamingSource source in sources.where(
                    (s) => s.category == category,
                  ))
                    ListTile(
                      leading: SiteFavicon(url: source.baseUrl, size: 32),
                      title: Text(source.name),
                      subtitle: Column(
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
                      onTap: () => _edit(source),
                      trailing: PopupMenuButton<VoidCallback>(
                        icon: const Icon(Icons.more_vert),
                        onSelected: (value) => value(),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: () => _edit(source),
                            child: ListTile(
                              leading: Icon(Icons.edit_outlined),
                              title: Text(context.tr('Edit')),
                            ),
                          ),
                          PopupMenuItem(
                            value: () async {
                              if (source.id != null) {
                                await _repository.delete(source.id!);
                                if (mounted) _reload();
                              }
                            },
                            child: ListTile(
                              leading: Icon(Icons.delete_outline),
                              title: Text(context.tr('Remove source')),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              if (sources.isEmpty)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(context.tr('No sources yet. Add one below.')),
                ),
              if (gallery.isNotEmpty) ...[
                const SourceMenuSection('Gallery accounts'),
                for (final Identity identity in gallery)
                  Builder(
                    builder: (context) {
                      final capabilities = sourceAudioVideoCapabilities(
                        identity.host,
                        headers: identity.headers,
                      )!;
                      return ListTile(
                        leading: IdentityAvatar(identity, radius: 16),
                        title: Text(identity.usernameOrAnon),
                        subtitle: Text(
                          '${linkToDisplay(identity.host)} • '
                          '${sourceMultimediaLabels(identity.host, headers: identity.headers).join(' • ')}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final MultimediaSourceCategory category in [
                              if (capabilities.music)
                                MultimediaSourceCategory.music,
                              if (capabilities.video)
                                MultimediaSourceCategory.video,
                            ]) ...[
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
                                      .setActive(identity.id, category, value);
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
              const Divider(),
              ListTile(
                leading: const Icon(Icons.manage_accounts, size: 32),
                title: Text(context.tr('Manage Gallery Accounts')),
                subtitle: Text(context.tr('Gallery accounts and sessions')),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const IdentitiesPage(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// §427: Add-source dialog shared by the sources sheet.
/// §476: Add source in Multimedia with the Gallery design:
/// a source window grouped by category (favicon, name,
/// note and type label), Custom Host / Dev Tools at the
/// bottom below a divider, like Gallery's Add source.
/// Picking one continues to its form.
Future<bool> showAddMultimediaSourceSheet(
  BuildContext context,
  StreamingSourcesRepository repository, {
  MultimediaSourceCategory? category,
}) async {
  final bool hideNsfw = nsfwHiddenSwitch.value;
  bool visible(StreamingPreset preset) =>
      (category == null || preset.category == category) &&
      (!preset.nsfw || !hideNsfw);
  final List<StreamingPreset> presets = [
    for (final StreamingPreset preset in streamingPresets)
      if (visible(preset) &&
          preset.kind != StreamingSourceKind.custom &&
          preset.kind != StreamingSourceKind.dev)
        preset,
  ];
  final List<StreamingPreset> custom = [
    for (final StreamingPreset preset in streamingPresets)
      if (preset.kind == StreamingSourceKind.custom ||
          preset.kind == StreamingSourceKind.dev)
        preset,
  ];
  final StreamingPreset? picked = await showModalBottomSheet<StreamingPreset>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SourceMenuSheet(
      title: context.tr('Add source'),
      children: [
        for (final MultimediaSourceCategory section
            in MultimediaSourceCategory.values)
          if (presets.any((preset) => preset.category == section)) ...[
            SourceMenuSection(section.label),
            for (final StreamingPreset preset in presets.where(
              (preset) => preset.category == section,
            ))
              SourceMenuTile(
                leading: SiteFavicon(
                  url: preset.defaultUrl.isNotEmpty
                      ? preset.defaultUrl
                      : 'https://${preset.name.toLowerCase().replaceAll(' ', '')}.com',
                  size: 32,
                ),
                title: preset.name,
                subtitleWidget: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      preset.note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      section.sourceLabel,
                      style: Theme.of(sheetContext).textTheme.labelSmall
                          ?.copyWith(
                            color: Theme.of(sheetContext).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
                onTap: () => Navigator.of(sheetContext).pop(preset),
              ),
          ],
        const Divider(),
        const SourceMenuSection('Custom / Dev Tools'),
        for (final StreamingPreset preset in custom)
          SourceMenuTile(
            leading: Icon(
              preset.kind == StreamingSourceKind.custom
                  ? Icons.language
                  : Icons.code,
              size: 32,
            ),
            title: preset.name,
            subtitle: preset.note,
            onTap: () => Navigator.of(sheetContext).pop(preset),
          ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return false;
  return showAddStreamingSourceDialog(
    context,
    repository,
    category: category,
    initialPreset: picked,
  );
}

Future<bool> showAddStreamingSourceDialog(
  BuildContext context,
  StreamingSourcesRepository repository, {
  MultimediaSourceCategory? category,
  StreamingPreset? initialPreset,
}) async {
  // §431: adding from a section only offers that
  // section's source types; Home offers every type.
  final List<StreamingPreset> presets = [
    for (final StreamingPreset item in streamingPresets)
      if (category == null ||
          item.category == category ||
          item == initialPreset)
        item,
  ];
  StreamingPreset preset = initialPreset ?? presets.first;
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
        title: Text(context.tr('Add streaming source')),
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
                    StreamingSourceKind.anivexa => 'Anivexa instance URL',
                    StreamingSourceKind.lustpress =>
                      'Lustpress instance URL (#search terms)',
                    StreamingSourceKind.animeav1 => 'Search terms or latest',
                    StreamingSourceKind.youtube =>
                      'Channel/playlist URL or search terms (API key)',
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
              if (auth != 'none' ||
                  preset.kind == StreamingSourceKind.anivexa ||
                  preset.kind == StreamingSourceKind.lustpress) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: user,
                  decoration: InputDecoration(
                    labelText: switch (preset.kind) {
                      StreamingSourceKind.jellyfin => 'User ID',
                      StreamingSourceKind.anivexa => 'AniList ID',
                      StreamingSourceKind.lustpress => 'Site',
                      _ => 'Username',
                    },
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (auth != 'none') ...[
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
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('NSFW source')),
                subtitle: Text(context.tr('Hidden while NSFW is off')),
                value: nsfw,
                onChanged: (value) => setDialogState(() => nsfw = value),
              ),
              Text(
                context.tr(
                  'Official API/embed/page only. Login, paywall and DRM stay with the service; nothing is bypassed.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Add source')),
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
  late Future<List<StreamingEntry>> _future = browseStreamingSource(
    widget.source,
    path: widget.path,
  );

  void _retry() {
    setState(() {
      _future = browseStreamingSource(widget.source, path: widget.path);
    });
  }

  // §464: NSFW filter applies live here too.
  void _nsfwChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    nsfwHiddenSwitch.addListener(_nsfwChanged);
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_nsfwChanged);
    super.dispose();
  }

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
        SnackBar(
          content: Text(
            context.tr(
              'This URL carries your credential, so it plays here but is never saved or exported.',
            ),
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
      appBar: AppBar(
        title: Text(widget.source.name),
        actions: [
          // §622: change source from inside the opened
          // source, filtered to its section, visible
          // even when the load fails.
          MultimediaSourcesButton(
            category: widget.source.category,
            replaceCurrent: true,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      body: FutureBuilder<List<StreamingEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SessionErrorCard(
                  title: 'Could not browse ${widget.source.name}',
                  message:
                      'Check the server, auth and connection.\n\n'
                      '${friendlySourceError('${snapshot.error}')}',
                  onRetry: _retry,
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
            return Center(child: Text(context.tr('Nothing here yet.')));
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
                                  // §495: body/subtitle/tags from
                                  // the source too; a secret URL
                                  // and its thumbnail still never
                                  // travel.
                                  'share' => Share.chooseDocument(
                                    context,
                                    title: entry.title,
                                    subtitle: widget.source.name,
                                    body: entry.exportBody(
                                      source: widget.source,
                                    ),
                                    tags: [entry.playlistSourceKind.name],
                                    url: entry.secretUrl ? null : entry.url,
                                    imageUrls:
                                        entry.secretUrl ||
                                            entry.thumbnailUrl.isEmpty
                                        ? const []
                                        : [entry.thumbnailUrl],
                                  ),
                                  'export' => Share.chooseDocument(
                                    context,
                                    export: true,
                                    title: entry.title,
                                    subtitle: widget.source.name,
                                    body: entry.exportBody(
                                      source: widget.source,
                                    ),
                                    tags: [entry.playlistSourceKind.name],
                                    url: entry.secretUrl ? null : entry.url,
                                    imageUrls:
                                        entry.secretUrl ||
                                            entry.thumbnailUrl.isEmpty
                                        ? const []
                                        : [entry.thumbnailUrl],
                                  ),
                                  'playlist' => _save(entry, watchLater: false),
                                  'watchLater' => _save(
                                    entry,
                                    watchLater: true,
                                  ),
                                  _ => _play(entry),
                                },
                                itemBuilder: (context) => [
                                  PopupMenuItem(
                                    value: 'play',
                                    child: Text(context.tr('Play')),
                                  ),
                                  PopupMenuItem(
                                    value: 'playlist',
                                    child: Text(context.tr('Add to Playlist')),
                                  ),
                                  PopupMenuItem(
                                    value: 'watchLater',
                                    child: Text(context.tr('Watch Later')),
                                  ),
                                  PopupMenuItem(
                                    value: 'share',
                                    child: Text(context.tr('Share')),
                                  ),
                                  PopupMenuItem(
                                    value: 'export',
                                    child: Text(context.tr('Export')),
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

/// §464: one Multimedia Gallery post against the section
/// type, the hard prohibition and the NSFW switch (only
/// safe posts survive NSFW-off).
bool multimediaGalleryPostVisible(
  Post post, {
  required bool music,
  required bool hideNsfw,
  required String host,
}) =>
    // §553: contentType so GIF/ugoira count as Video.
    (music
        ? post.contentType == GalleryContentType.music
        : post.contentType == GalleryContentType.video) &&
    !postIsProhibited(host: host, post: post) &&
    (!hideNsfw || post.rating == Rating.s);

/// §442/§463: the New/Hot, Follows, Subscriptions and
/// Favourites/Bookmarks row of one Gallery source inside
/// Multimedia. Capabilities the source does not have are
/// omitted entirely — never a greyed-out button and never
/// an explanatory banner above the grid. Local Bookmarks
/// stand alone when the source has no Favourites.
class MultimediaGalleryModeBar extends StatelessWidget {
  const MultimediaGalleryModeBar({
    super.key,
    required this.identity,
    required this.mode,
    required this.onModeChanged,
  });

  final Identity identity;
  final MultimediaGalleryMode mode;
  final ValueChanged<MultimediaGalleryMode> onModeChanged;

  Widget _dropdown(
    BuildContext context, {
    required String label,
    required IconData icon,
    required bool selected,
    required List<MultimediaGalleryMode> modes,
    required List<String> labels,
  }) {
    return PopupMenuButton<MultimediaGalleryMode>(
      initialValue: mode,
      onSelected: onModeChanged,
      itemBuilder: (context) => [
        for (int i = 0; i < modes.length; i++)
          PopupMenuItem(value: modes[i], child: Text(labels[i])),
      ],
      child: Chip(
        labelPadding: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        label: Row(
          // §466: full-width top row, content centered.
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
        backgroundColor: selected
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ({bool follows, bool favourites}) capabilities =
        multimediaGallerySourceCapabilities(
          identity.host,
          headers: identity.headers,
        );
    final String newLabel = mode == MultimediaGalleryMode.hot ? 'Hot' : 'New';
    final String favLabel =
        !capabilities.favourites || mode == MultimediaGalleryMode.bookmarks
        ? 'Bookmarks'
        : 'Favourites';
    // §466: the top buttons span the full width, each
    // taking an equal share (Okami, 2026-12-15).
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: _dropdown(
              context,
              label: newLabel,
              icon: Icons.fiber_new,
              selected:
                  mode == MultimediaGalleryMode.newPosts ||
                  mode == MultimediaGalleryMode.hot,
              modes: const [
                MultimediaGalleryMode.newPosts,
                MultimediaGalleryMode.hot,
              ],
              labels: const ['New', 'Hot'],
            ),
          ),
          if (capabilities.follows) ...[
            const SizedBox(width: 8),
            Expanded(
              child: CenteredChoiceChip(
                expand: true,
                icon: Icons.people_outline,
                label: context.tr('Follows'),
                selected: mode == MultimediaGalleryMode.follows,
                onSelected: (_) => onModeChanged(MultimediaGalleryMode.follows),
              ),
            ),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: CenteredChoiceChip(
              expand: true,
              icon: Icons.subscriptions_outlined,
              label: context.tr('Subscriptions'),
              selected: mode == MultimediaGalleryMode.subscriptions,
              onSelected: (_) =>
                  onModeChanged(MultimediaGalleryMode.subscriptions),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: capabilities.favourites
                ? _dropdown(
                    context,
                    label: favLabel,
                    icon: Icons.favorite_border,
                    selected:
                        mode == MultimediaGalleryMode.favourites ||
                        mode == MultimediaGalleryMode.bookmarks,
                    modes: const [
                      MultimediaGalleryMode.favourites,
                      MultimediaGalleryMode.bookmarks,
                    ],
                    labels: const ['Favourites', 'Bookmarks'],
                  )
                : CenteredChoiceChip(
                    expand: true,
                    icon: Icons.bookmark_border,
                    label: context.tr('Bookmarks'),
                    selected: mode == MultimediaGalleryMode.bookmarks,
                    onSelected: (_) =>
                        onModeChanged(MultimediaGalleryMode.bookmarks),
                  ),
          ),
        ],
      ),
    );
  }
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

  // §465/§627: the account this page shows is the picked
  // source, immutable for the page's life. It used to
  // follow later global Gallery account changes, so a
  // split/tab/last-used change could retarget this
  // page's posts, detail and Follow to another account.
  // Changing source goes through the Sources button
  // (§622), which replaces the page.
  Identity get _identity => widget.identity;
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
    // §464: toggling NSFW refilters this page live and
    // reloads so the server query matches; without the
    // listener the already-loaded explicit grid stayed
    // (Okami: "Filtro NSFW Multimedia no funciona").
    nsfwHiddenSwitch.addListener(_nsfwChanged);
    // §465: menu marks this account, not the Gallery one.
    _load(reset: true);
  }

  /// §465: detail like/bookmark act on THIS source's
  /// account (Bluesky), never the ambient Gallery client
  /// (FurAffinity).
  Client? _detailClient() {
    final Client? active = context.read<Client?>();
    if (active?.identity.id == _identity.id) return active;
    try {
      return context.read<ClientFactory>().create(
        ClientConfig(
          identity: _identity,
          traits: context.read<TraitsClient>().notifier,
          storage: context.read<AppStorage>(),
        ),
      );
    } on Object {
      return active;
    }
  }

  void _nsfwChanged() {
    if (!mounted) return;
    // Hide at once, before the reload lands.
    setState(() {
      _posts = _filter(_posts);
    });
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_nsfwChanged);
    _source.dispose();
    super.dispose();
  }

  List<Post> _filter(Iterable<Post> posts) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    final List<Post> visible = [
      for (final Post post in posts)
        if (multimediaGalleryPostVisible(
          post,
          music: _music,
          hideNsfw: hideNsfw,
          host: _identity.host,
        ))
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
        // §456/§457: ask the source for this section's
        // type server-side; unfiltered newest + local
        // filter showed Inkbunny/SoFurry Music empty.
        return _source.fetchIdentityTags(
          identity: _identity,
          tags: multimediaGalleryTypeQuery(_identity.host, music: _music),
          page: page,
        );
      case MultimediaGalleryMode.hot:
        final String typeQuery = multimediaGalleryTypeQuery(
          _identity.host,
          music: _music,
        );
        return _source.fetchIdentityTags(
          identity: _identity,
          tags: typeQuery.isEmpty ? 'order:score' : '$typeQuery order:score',
          page: page,
        );
      case MultimediaGalleryMode.follows:
        return _source.fetchIdentityFollows(
          identity: _identity,
          page: page,
          tagsSuffix: multimediaGalleryTypeQuery(_identity.host, music: _music),
        );
      case MultimediaGalleryMode.subscriptions:
        final NewSubmissionsLoad load = await _source.fetchPage(
          page,
          onlyIdentityId: _identity.id,
          includeIdentity: (identity) => identity.id == _identity.id,
          // §552/§553: subscriptions asked with this
          // section's type query, not filtered locally.
          multimediaMedia: true,
          multimediaMusicOnly: _music,
        );
        if (load.errors.isNotEmpty && load.posts.isEmpty) {
          throw StateError(load.errors.values.first);
        }
        return [for (final item in load.posts) item.post];
      case MultimediaGalleryMode.favourites:
        final NewSubmissionsLoad load = await _source.fetchFavouritesPage(
          page,
          includeIdentity: (identity) => identity.id == _identity.id,
          multimediaMedia: true,
          multimediaMusicOnly: _music,
        );
        if (load.errors.isNotEmpty && load.posts.isEmpty) {
          throw StateError(load.errors.values.first);
        }
        return [for (final item in load.posts) item.post];
      case MultimediaGalleryMode.bookmarks:
        LocalPostBookmarks.instance.load();
        return [
          for (final record in LocalPostBookmarks.instance.records(
            host: _identity.host,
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
      setState(() {
        _loadingMore = true;
        _error = null;
      });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${linkToDisplay(_identity.host)} • ${widget.category.label}',
        ),
        actions: [
          // §622: change source from inside the opened
          // source (Okami: FurAffinity Music open, no way
          // to switch), same Sources sheet as
          // Feeds/Gallery — never chips — filtered to
          // this section and visible on load failure too.
          MultimediaSourcesButton(
            category: widget.category,
            identity: _identity,
            replaceCurrent: true,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          MultimediaGalleryModeBar(
            identity: _identity,
            mode: _mode,
            onModeChanged: _setMode,
          ),
          // §621: a later page failing (session/browser
          // check) keeps the loaded grid and still offers
          // Retry + Sign in for this exact account.
          if (_error != null && _posts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SessionErrorCard(
                title:
                    'Could not load more from '
                    '${linkToDisplay(_identity.host)}',
                message: friendlySourceError('$_error'),
                onRetry: () => _load(reset: false),
                onSignIn: sessionErrorNeedsSignIn('$_error')
                    ? () async {
                        await openIdentitySignIn(context, _identity);
                        if (mounted) await _load(reset: true);
                      }
                    : null,
              ),
            ),
          Expanded(
            child: _loading && _posts.isEmpty
                ? const Center(child: HexagonalLoadingIndicator())
                : _error != null && _posts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      // §621: grey alert (§618) with Retry
                      // and the direct Website-session
                      // Sign in for THIS exact account side
                      // by side; returning reloads Music.
                      // A failed browser check never deletes
                      // the stored clearance — it is only
                      // replaced when the user confirms the
                      // fresh session capture.
                      child: SessionErrorCard(
                        title:
                            'Could not load '
                            '${linkToDisplay(_identity.host)}',
                        message: friendlySourceError('$_error'),
                        onRetry: () => _load(reset: true),
                        onSignIn: sessionErrorNeedsSignIn('$_error')
                            ? () async {
                                await openIdentitySignIn(context, _identity);
                                if (mounted) {
                                  await _load(reset: true);
                                }
                              }
                            : null,
                      ),
                    ),
                  )
                : _posts.isEmpty && _hasMore
                ? Center(
                    child: AutoLoadMoreFooter(
                      onLoadMore: () => _load(reset: false),
                      loading: _loadingMore,
                      error: _error,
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
                        // §451: auto-load on scroll, no button.
                        return Center(
                          child: AutoLoadMoreFooter(
                            onLoadMore: () => _load(reset: false),
                            loading: _loadingMore,
                            error: _error,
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
                                  referer: _identity.host,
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
                        // §467: swipe to the previous/next post
                        // of this source list, like Gallery,
                        // keeping this source's client (§465).
                        onTap: () {
                          // §627: capture this page's exact
                          // account once; detail, queue
                          // paging and like all stay on it.
                          final Client? exactClient = _detailClient();
                          pushPostListDetailGallery(
                            context,
                            posts: _posts,
                            initialIndex: index,
                            clientOverride: exactClient,
                            // §624: bar next/back stay in this
                            // source/section/mode context and
                            // page it at the loaded end; like
                            // syncs with this exact account.
                            queueLoader: () async {
                              if (!mounted || !_hasMore) return const [];
                              final Set<int> before = {
                                for (final Post post in _posts) post.id,
                              };
                              await _load(reset: false);
                              return [
                                for (final Post post in _posts)
                                  if (!before.contains(post.id)) post,
                              ];
                            },
                            queueOnToggleLike: (item, liked) async {
                              final Client? client = exactClient;
                              if (client == null || item.sourcePostId == null) {
                                return;
                              }
                              await client.posts.setFavorite(
                                item.sourcePostId!,
                                liked: liked,
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

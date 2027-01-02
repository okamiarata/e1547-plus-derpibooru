import 'dart:async';
import 'dart:convert';
import 'dart:io' show Cookie;

import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart' show Logger;
import 'package:e1547/post/data/hanimu.dart' show hanimuSessionAuthenticated;
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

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
    this.currentSource,
    this.allowedCategories,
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

  /// §674: the multimedia account open on this page, for
  /// the check in the sheet; Personal is checked instead
  /// on the personal section/Home (the default).
  final StreamingSource? currentSource;

  /// §431: inside a Multimedia section only that
  /// section's sources show (Music in Music, Video in
  /// Video, …); Multimedia Home passes null and shows
  /// every compatible source.
  final MultimediaSourceCategory? category;

  /// §707: mode-level source separation on Home/marks.
  final List<MultimediaSourceCategory>? allowedCategories;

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
        currentPersonal: personal,
        currentSource: currentSource,
        allowedCategories: allowedCategories,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // §676: the active multimedia account marks the
          // sources button itself — its favicon in an
          // accent ring (Twitch selected showed only the
          // generic live_tv icon, Okami tablet).
          if (currentSource != null)
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
              ),
              child: SiteFavicon(
                url: currentSource!.baseUrl,
                size: 22,
                networkFallback: true,
              ),
            )
          else if (personal)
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
              MultimediaSourceCategory.streaming => Icons.live_tv,
              _ => Icons.source,
            }, size: 26),
          if (showLabel &&
              (personal || identityFits || currentSource != null)) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(
                currentSource != null
                    // §1075: source · user, like Gallery.
                    ? streamingSourceSwitcherLabel(currentSource!)
                    : personal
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
  bool currentPersonal = false,
  StreamingSource? currentSource,
  List<MultimediaSourceCategory>? allowedCategories,
}) async {
  final _SourcesPick? pick = await showModalBottomSheet<_SourcesPick>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _MultimediaSourcesSheet(
      category: category,
      currentIdentity: currentIdentity,
      currentPersonal: currentPersonal,
      currentSource: currentSource,
      allowedCategories: allowedCategories,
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
    case _PickStreaming(:final StreamingSource source, :final bool hideLive):
      await open(StreamingSourceBrowsePage(source: source, hideLive: hideLive));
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
      // §665: Personal is the base folder of every
      // section, Streaming included — source results
      // only land there when sent explicitly.
      await open(
        PlaylistPage(
          title: category.label,
          initialSection: switch (category) {
            MultimediaSourceCategory.music => PlaylistSection.audio,
            MultimediaSourceCategory.video => PlaylistSection.video,
            MultimediaSourceCategory.radio => PlaylistSection.radio,
            MultimediaSourceCategory.podcast => PlaylistSection.podcast,
            MultimediaSourceCategory.streaming => PlaylistSection.streaming,
          },
        ),
      );
  }
}

sealed class _SourcesPick {
  const _SourcesPick();
}

class _PickStreaming extends _SourcesPick {
  const _PickStreaming(this.source, {this.hideLive = false});
  final StreamingSource source;
  final bool hideLive;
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

/// §674: pinned Multimedia sources as At a glance
/// shortcut cards — on Multimedia Home (every category)
/// and inside their own section (only that category).
/// Tap opens that account in its section; pin/unpin from
/// the sources sheet, persisted in Settings.
class PinnedMultimediaSources extends StatelessWidget {
  const PinnedMultimediaSources({
    super.key,
    this.category,
    this.allowedCategories,
  });

  final MultimediaSourceCategory? category;
  final List<MultimediaSourceCategory>? allowedCategories;

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.pinnedMultimediaSources,
      builder: (context, pins, _) {
        if (pins.isEmpty) return const SizedBox.shrink();
        return FutureBuilder<List<StreamingSource>>(
          future: StreamingSourcesRepository(
            database: context.read<AppStorage>().sqlite,
          ).all(),
          builder: (context, snapshot) {
            final bool hideNsfw = nsfwHiddenSwitch.value;
            final List<StreamingSource> pinned = [
              for (final String id in pins)
                for (final StreamingSource source
                    in snapshot.data ?? const <StreamingSource>[])
                  if (source.id.toString() == id.split('|').first &&
                      (category == null || source.category == category) &&
                      multimediaCategoryAllowed(
                        source.category,
                        allowedCategories,
                      ) &&
                      (!hideNsfw || !source.nsfw))
                    source,
            ];
            if (pinned.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HomeSectionHeader(
                  icon: Icons.push_pin_outlined,
                  title: context.tr('Pinned'),
                ),
                const SizedBox(height: 8),
                HomeCountGrid(
                  cards: [
                    for (final StreamingSource source in pinned)
                      HomeCountCard(
                        icon: switch (source.category) {
                          MultimediaSourceCategory.music => Icons.music_note,
                          MultimediaSourceCategory.radio => Icons.radio,
                          MultimediaSourceCategory.podcast =>
                            Icons.podcasts_outlined,
                          MultimediaSourceCategory.video =>
                            Icons.play_circle_outline,
                          MultimediaSourceCategory.streaming => Icons.live_tv,
                        },
                        label: source.name,
                        subtitle: source.category.label,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                StreamingSourceBrowsePage(source: source),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            );
          },
        );
      },
    );
  }
}

/// §674: menu shortcut target — loads the pinned
/// account and opens it in Streaming/its section.
class PinnedMultimediaSourcePage extends StatelessWidget {
  const PinnedMultimediaSourcePage({super.key, required this.sourceId});

  final int sourceId;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<StreamingSource>>(
      future: StreamingSourcesRepository(
        database: context.read<AppStorage>().sqlite,
      ).all(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }
        final StreamingSource? source = snapshot.data!
            .where((source) => source.id == sourceId)
            .firstOrNull;
        if (source == null) {
          return Scaffold(
            appBar: AppBar(title: Text(context.tr('Pinned'))),
            body: Center(
              child: Text(context.tr('That pinned source was removed.')),
            ),
          );
        }
        return StreamingSourceBrowsePage(source: source);
      },
    );
  }
}

class _MultimediaSourcesSheet extends StatefulWidget {
  const _MultimediaSourcesSheet({
    this.category,
    this.currentIdentity,
    this.currentPersonal = false,
    this.currentSource,
    this.allowedCategories,
  });

  final MultimediaSourceCategory? category;
  final List<MultimediaSourceCategory>? allowedCategories;

  /// §627: the Gallery source open in this section, for
  /// the check — never the Gallery-mode account.
  final Identity? currentIdentity;

  /// §674: Personal is the default source of every
  /// section (Streaming included) and carries the check
  /// until another account of that section is opened.
  final bool currentPersonal;
  final StreamingSource? currentSource;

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
    final List<Identity> identities = dedupeRule34Identities(
      await IdentityRepository(_sqlite).all(),
    );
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
      allowedCategories: widget.allowedCategories,
    );
    if (added && mounted) _reload();
  }

  /// §431: Gallery accounts are Music/Video sources
  /// only — in Music just the ones with music, in Video
  /// the ones with video, never in Radio/Podcasts/
  /// Streaming. Home shows every compatible account.
  bool _galleryMatchesSection(Identity identity) {
    if (widget.allowedCategories != null &&
        !widget.allowedCategories!.contains(MultimediaSourceCategory.music) &&
        !widget.allowedCategories!.contains(MultimediaSourceCategory.video)) {
      return false;
    }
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
        final Settings settings = context.watch<Settings>();
        final List<StreamingSource> sources =
            [
              for (final StreamingSource source
                  in snapshot.data?.$1 ?? const [])
                if ((!hideNsfw || !source.nsfw) &&
                    (widget.category == null ||
                        source.category == widget.category) &&
                    multimediaCategoryAllowed(
                      source.category,
                      widget.allowedCategories,
                    ))
                  source,
            ]..sort((a, b) {
              // §674: pinned accounts first, like Gallery.
              final bool pa = settings.isMultimediaSourcePinned(a.id);
              final bool pb = settings.isMultimediaSourcePinned(b.id);
              return pa == pb ? 0 : (pa ? -1 : 1);
            });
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
        // §674: the exact Gallery sources-menu widget
        // (GallerySourcesSheet), not a lookalike — only
        // Personal + this section's accounts and the
        // Add/Manage labels change. A section lists only
        // its own sources: in Streaming no
        // Music/Video/Radio/Podcast, no Gallery accounts.
        final bool expandableAdd =
            (widget.category == null &&
                (widget.allowedCategories == null ||
                    widget.allowedCategories!.contains(
                      MultimediaSourceCategory.music,
                    ))) ||
            widget.category == MultimediaSourceCategory.music ||
            widget.category == MultimediaSourceCategory.video;
        return GallerySourcesSheet(
          body: [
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
              // §665: Personal shows in every Multimedia
              // section, exactly like Music/Video.
              // §724: Streaming is a full mode like
              // Gallery/Manga and has no Personal source.
              if (multimediaSheetShowsPersonal(
                widget.category,
                widget.allowedCategories,
              ))
                SourceMenuTile(
                  // §628/§674: Personal is the default
                  // source of Multimedia Home and sections.
                  selected: widget.currentPersonal || widget.category == null,
                  leading: const Icon(Icons.folder_outlined, size: 32),
                  title: context.tr('Personal'),
                  subtitle: context.tr(
                    'Added by hand, file, link or sent from a source',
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
                      selected:
                          widget.currentSource?.id != null &&
                          widget.currentSource!.id == source.id,
                      leading: SiteFavicon(
                        url: source.baseUrl,
                        size: 32,
                        networkFallback: true,
                      ),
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
                      trailing: source.id == null
                          ? null
                          : IconButton(
                              icon: Icon(
                                settings.isMultimediaSourcePinned(source.id)
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                              ),
                              tooltip:
                                  settings.isMultimediaSourcePinned(source.id)
                                  ? context.tr('Unpin')
                                  : context.tr('Pin at top'),
                              onPressed: () =>
                                  settings.toggleMultimediaSourcePinned(
                                    source.id!,
                                    name: source.name,
                                    category: source.category.name,
                                  ),
                            ),
                      onTap: () => Navigator.of(context).pop(
                        _PickStreaming(
                          source,
                          hideLive:
                              widget.category == MultimediaSourceCategory.video,
                        ),
                      ),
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
          ],
          addLabel:
              widget.category?.addLabel ??
              (widget.allowedCategories?.length == 1
                  ? widget.allowedCategories!.first.addLabel
                  : 'Add Sources'),
          addTrailing: expandableAdd
              ? Icon(
                  _adding ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                )
              : null,
          onAdd: expandableAdd
              ? () => setState(() => _adding = !_adding)
              : _addSource,
          afterAdd: [
            if (_adding) ...[
              SourceMenuTile(
                leading: const Icon(Icons.add_circle_outline, size: 32),
                title: context.tr(widget.category?.addOneLabel ?? 'Add source'),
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
          ],
          // §674: exact per-section label (Manage
          // streaming sources in Streaming).
          manageLabel:
              widget.category?.manageLabel ??
              (widget.allowedCategories?.length == 1
                  ? widget.allowedCategories!.first.manageLabel
                  : 'Manage multimedia accounts'),
          onManage: () {
            final NavigatorState navigator = Navigator.of(context);
            navigator.pop();
            navigator.push(
              MaterialPageRoute(
                builder: (context) => MultimediaSourcesAdminPage(
                  category: widget.category,
                  allowedCategories: widget.allowedCategories,
                ),
              ),
            );
          },
          extraActions: [
            // §463/§674: Manage Gallery Accounts stays on
            // Multimedia Home; a section sheet ends with
            // only its Add/Manage tiles.
            if (widget.category == null &&
                (widget.allowedCategories == null ||
                    widget.allowedCategories!.contains(
                      MultimediaSourceCategory.music,
                    )))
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

/// §677/§732: Edit one multimedia account on the
/// Gallery Edit account page design (name, site/server
/// URL, username where the source has one, NSFW, and
/// its session section) — shared by Manage and by the
/// browse error card, where a 404 own-server address
/// offers Edit account instead of only Retry. The
/// secret is never shown here; sign-in stays its own
/// page, reached from the session section like
/// Gallery. Own-server URLs normalize on save so a
/// typed server address becomes its API root.
Future<StreamingSource?> showEditStreamingSourcePage(
  BuildContext context,
  StreamingSource source,
) async {
  final TextEditingController name = TextEditingController(text: source.name);
  final TextEditingController base = TextEditingController(
    text: source.baseUrl,
  );
  final TextEditingController user = TextEditingController(
    text: source.username,
  );
  bool nsfw = source.nsfw;
  // Signing in from the session section updates the
  // saved secret/authKind; Save must keep that, never
  // overwrite it with the pre-sign-in copy.
  StreamingSource current = source;
  final bool? ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (context) => StatefulBuilder(
        builder: (context, setPageState) => AccountPageShell(
          title: 'Edit account',
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SiteFavicon(
                url: current.baseUrl,
                size: 32,
                networkFallback: true,
              ),
              title: Text(current.name),
              subtitle: Text(
                '${linkToDisplay(current.baseUrl)} • '
                '${current.category.sourceLabel}',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: base,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.language),
                labelText: current.kind == StreamingSourceKind.nextcloud
                    ? 'Nextcloud server URL'
                    : current.isOwnServer
                    ? 'Server URL'
                    : 'Site',
                helperText: current.kind == StreamingSourceKind.nextcloud
                    ? 'e.g. https://cloud.example.com — remote.php/dav/files/<user>/ '
                          'is added automatically; a full WebDAV URL also works.'
                    : 'The site is where this source lives.',
                border: const OutlineInputBorder(),
              ),
            ),
            // §831 (Okami 2026-12-20 16:19-16:20 CST):
            // Edit carries Gallery's Sign in / Guest
            // selector — a guest source can switch to
            // Sign in here (its real flow), and a
            // signed-in one back to Guest (disconnect,
            // source/bookmarks stay).
            if (streamingSourceCanSignIn(current)) ...[
              const SizedBox(height: 16),
              AuthModeSelector(
                withAuth: current.isSignedIn,
                showGuest: streamingPreset(
                  current.kind,
                ).authOptions.contains('none'),
                showSignIn: true,
                onChanged: (value) async {
                  if (value) {
                    if (current.isSignedIn) return;
                    final StreamingSource? signed =
                        await showStreamingSignInPage(context, current);
                    if (signed != null && context.mounted) {
                      setPageState(() => current = signed);
                    }
                  } else if (current.isSignedIn) {
                    final StreamingSource disconnected =
                        disconnectedStreamingSource(current);
                    await StreamingSourcesRepository(
                      database: context.read<AppStorage>().sqlite,
                    ).updateSecret(disconnected);
                    if (context.mounted) {
                      setPageState(() => current = disconnected);
                    }
                  }
                },
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
            ),
            // §700: no Username field where the source
            // has no username to type (YouTube = Google
            // account via OAuth/web, Anikoto = website
            // session); a saved value is kept untouched.
            if (streamingKindUsesUsername(current.kind)) ...[
              const SizedBox(height: 12),
              TextField(
                controller: user,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.person_outline),
                  labelText: 'Username (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('NSFW source')),
              subtitle: Text(context.tr('Hidden while NSFW is off')),
              value: nsfw,
              onChanged: (value) => setPageState(() => nsfw = value),
            ),
            const SizedBox(height: 16),
            // Session section, like Gallery's below the
            // form: real state only, adapted to the auth
            // this source actually has — no invented
            // API-key/token field for website-session or
            // guest sources.
            Text(
              '${current.name} ${context.tr('session')}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  current.isSignedIn && !streamingSourceGuestOnly(current)
                      ? Icons.check_circle
                      : Icons.account_circle_outlined,
                  color:
                      current.isSignedIn && !streamingSourceGuestOnly(current)
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr(
                      current.isSignedIn &&
                              !streamingSourceGuestOnly(current) &&
                              current.username.trim().isNotEmpty
                          ? 'Signed in as ${current.username.trim()}'
                          : streamingSessionLabel(current),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                streamingSourceGuestOnly(current)
                    ? 'Guest only: this source has no sign-in, '
                          'website session or API key in the app. '
                          'Guest browsing is the complete setup; '
                          'save works with Bookmarks.'
                    : current.isOwnServer
                    ? 'Your own server/instance: username plus API '
                          'key, token or app password, stored only '
                          'on this device.'
                    : current.authKind == 'web'
                    ? 'Website session: sign-in stays on its own '
                          'website inside FluffyHoofs; this source '
                          'has no API key to paste.'
                    : current.authKind == 'oauth'
                    ? 'OAuth sign-in inside FluffyHoofs; your '
                          'password is never typed in the app.'
                    : current.authKind == 'api-key' || current.authKind == 'pat'
                    ? 'Paste the token or API key for this '
                          'account. It is stored only on this device.'
                    // §741: a saved guest Twitch (or any
                    // account-required source) migrates to
                    // Sign in required — never deleted,
                    // bookmarks stay.
                    : streamingSignInKind(current) ==
                          StreamingSignInKind.accountRequired
                    ? 'This source requires sign-in; there is '
                          'no guest mode. Your saved source and '
                          'local bookmarks stay.'
                    : 'Guest/page access works without a key. '
                          'Sign in only where this source really '
                          'has an account.',
              ),
            ),
            // §732: Gallery's session buttons by state —
            // Sign in / Reconnect / Disconnect, working
            // through this source's real flow (embedded
            // website session with manual checkmark,
            // OAuth, own-server credential); guest-only
            // sources honestly show none.
            for (final StreamingSessionAction action in streamingSessionActions(
              current,
            )) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  if (action == StreamingSessionAction.disconnect) {
                    final StreamingSource disconnected =
                        disconnectedStreamingSource(current);
                    await StreamingSourcesRepository(
                      database: context.read<AppStorage>().sqlite,
                    ).updateSecret(disconnected);
                    if (context.mounted) {
                      setPageState(() => current = disconnected);
                    }
                    return;
                  }
                  final StreamingSource? signed = await showStreamingSignInPage(
                    context,
                    current,
                  );
                  if (signed != null && context.mounted) {
                    setPageState(() => current = signed);
                  }
                },
                child: Text(
                  context.tr(switch (action) {
                    StreamingSessionAction.signIn =>
                      current.authKind == 'web'
                          ? 'Sign in on the website'
                          : 'Sign in',
                    StreamingSessionAction.reconnect =>
                      current.authKind == 'web'
                          ? 'Reconnect website session'
                          : 'Reconnect',
                    StreamingSessionAction.disconnect =>
                      current.authKind == 'web'
                          ? 'Disconnect website session'
                          : 'Disconnect',
                  }),
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(context.tr('Save')),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  final bool guestOnly = streamingSourceGuestOnly(current);
  final StreamingSource edited = StreamingSource(
    id: current.id,
    name: name.text.trim().isEmpty ? current.name : name.text.trim(),
    kind: current.kind,
    baseUrl: base.text.trim(),
    username: guestOnly ? '' : user.text.trim(),
    secret: guestOnly ? '' : current.secret,
    authKind: guestOnly ? 'none' : current.authKind,
    nsfw: nsfw,
    categoryOverride: current.categoryOverride,
  );
  final StreamingSource normalized = normalizedOwnServerSource(edited);
  final StreamingSourcesRepository repository = StreamingSourcesRepository(
    database: context.read<AppStorage>().sqlite,
  );
  await repository.update(normalized);
  if (guestOnly) await repository.updateSecret(normalized);
  return normalized;
}

/// §475: Manage sources as an administrator page, like
/// Gallery's Manage accounts: every Multimedia source by
/// category with favicon, host and type label, a ⋮ menu to
/// edit/remove, Add source, and the Gallery accounts with
/// their Music/Video activation switches.
class MultimediaSourcesAdminPage extends StatefulWidget {
  const MultimediaSourcesAdminPage({
    super.key,
    this.category,
    this.allowedCategories,
  });

  final List<MultimediaSourceCategory>? allowedCategories;

  /// §674: opened from a section, manage only that
  /// section's sources (Manage streaming sources in
  /// Streaming); Home passes null and manages all.
  final MultimediaSourceCategory? category;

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
    final List<Identity> identities = dedupeRule34Identities(
      await IdentityRepository(_sqlite).all(),
    );
    final Set<String> active = await MultimediaGalleryActivations().all();
    return (sources, identities, active);
  }

  void _reload() => setState(() {
    _future = _load();
  });

  Future<void> _edit(StreamingSource source) async {
    final StreamingSource? edited = await showEditStreamingSourcePage(
      context,
      source,
    );
    if (edited != null && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr(
            widget.category?.manageLabel ?? 'Manage multimedia accounts',
          ),
        ),
      ),
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await showAddMultimediaSourceSheet(
                context,
                _repository,
                category: widget.category,
                allowedCategories: widget.allowedCategories,
              ) &&
              mounted) {
            _reload();
          }
        },
        icon: const Icon(Icons.add),
        label: Text(
          context.tr(widget.category?.addOneLabel ?? 'Add multimedia account'),
        ),
      ),
      body: FutureBuilder<(List<StreamingSource>, List<Identity>, Set<String>)>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final (allSources, identities, active) = snapshot.data!;
          // §674: a section manages only its own sources.
          final List<StreamingSource> sources = [
            for (final StreamingSource source in allSources)
              if ((widget.category == null ||
                      source.category == widget.category) &&
                  multimediaCategoryAllowed(
                    source.category,
                    widget.allowedCategories,
                  ))
                source,
          ];
          final List<Identity> gallery = [
            for (final Identity identity in identities)
              if ((widget.allowedCategories == null ||
                      widget.allowedCategories!.contains(
                        MultimediaSourceCategory.music,
                      )) &&
                  (widget.category == null ||
                      widget.category == MultimediaSourceCategory.music ||
                      widget.category == MultimediaSourceCategory.video) &&
                  sourceAudioVideoCapabilities(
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
                      leading: SiteFavicon(
                        url: source.baseUrl,
                        size: 32,
                        networkFallback: true,
                      ),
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
                            '${category.sourceLabel} • '
                            '${context.tr(streamingSessionLabel(source))}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              StreamingSourceBrowsePage(source: source),
                        ),
                      ),
                      trailing: PopupMenuButton<VoidCallback>(
                        icon: const Icon(Icons.more_vert),
                        onSelected: (value) => value(),
                        itemBuilder: (context) => [
                          if (streamingSourceCanSignIn(source))
                            PopupMenuItem(
                              value: () async {
                                final StreamingSource? signed =
                                    await showStreamingSignInPage(
                                      context,
                                      source,
                                    );
                                if (signed != null && mounted) _reload();
                              },
                              child: ListTile(
                                leading: const Icon(Icons.login_outlined),
                                title: Text(context.tr('Sign in')),
                              ),
                            ),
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
                              title: Text(context.tr('Remove account')),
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
                              if (capabilities.music &&
                                  (widget.category == null ||
                                      widget.category ==
                                          MultimediaSourceCategory.music))
                                MultimediaSourceCategory.music,
                              if (capabilities.video &&
                                  (widget.category == null ||
                                      widget.category ==
                                          MultimediaSourceCategory.video))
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
              if (widget.category == null) ...[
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
  List<MultimediaSourceCategory>? allowedCategories,
  bool streamingVideoOnly = false,
  bool streamingMusicOnly = false,
  bool streamingPodcastOnly = false,
}) async {
  final bool hideNsfw = nsfwHiddenSwitch.value;
  bool visible(StreamingPreset preset) =>
      (category == null || preset.category == category) &&
      multimediaCategoryAllowed(preset.category, allowedCategories) &&
      (!streamingVideoOnly || preset.videoCompatibleStreaming) &&
      (!streamingMusicOnly || preset.musicCompatibleStreaming) &&
      (!streamingPodcastOnly || preset.podcastCompatibleStreaming) &&
      (!preset.nsfw || !hideNsfw) &&
      !tiktokVideoPresetRemoved(preset) &&
      !tiktokLivePresetRemoved(preset) &&
      !animeOnsenPresetRemoved(preset);
  final List<StreamingPreset> presets = [
    for (final StreamingPreset preset in streamingPresets)
      if (visible(preset) &&
          preset.kind != StreamingSourceKind.custom &&
          preset.kind != StreamingSourceKind.dev)
        preset,
  ];
  // §674: Custom/Dev are Streaming-category presets, so
  // they only appear in Streaming (and Home), never in
  // Music/Video/Radio/Podcast Add lists.
  final List<StreamingPreset> custom = [
    for (final StreamingPreset preset in streamingPresets)
      if ((preset.kind == StreamingSourceKind.custom ||
              preset.kind == StreamingSourceKind.dev) &&
          (category == null || preset.category == category) &&
          multimediaCategoryAllowed(preset.category, allowedCategories) &&
          (!preset.nsfw || !hideNsfw))
        preset,
  ];
  final StreamingPreset? picked = await showModalBottomSheet<StreamingPreset>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SourceMenuSheet(
      title: context.tr(
        category?.addLabel ??
            (allowedCategories?.length == 1
                ? allowedCategories!.first.addLabel
                : 'Add source'),
      ),
      children: [
        // §674: same preset-list design as Gallery Add
        // source — grouped sections (My servers / External
        // / Anime / Adult) with only this section's
        // presets; Home groups by Multimedia category.
        for (final String section
            in category == null
                ? [
                    for (final MultimediaSourceCategory c
                        in MultimediaSourceCategory.values)
                      if (presets.any((preset) => preset.category == c))
                        c.label,
                  ]
                : presets.map((preset) => preset.group).toSet())
          if (presets.any(
            (preset) => category == null
                ? preset.category.label == section
                : preset.group == section,
          )) ...[
            SourceMenuSection(context.tr(section)),
            for (final StreamingPreset preset in presets.where(
              (preset) => category == null
                  ? preset.category.label == section
                  : preset.group == section,
            ))
              SourceMenuTile(
                leading: SiteFavicon(
                  // §690: a prefilled search term is not a
                  // host — placeholder instead of the
                  // RangeError tile.
                  url: preset.faviconUrl,
                  size: 32,
                  networkFallback: true,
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
                      preset.category.sourceLabel,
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
        if (custom.isNotEmpty) const Divider(),
        if (custom.isNotEmpty)
          SourceMenuSection(context.tr('Custom / Dev Tools')),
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

/// §674: picking a preset opens the same Add account
/// design as Gallery (IdentityPage shell: close bar,
/// centered title, 520 column, Guest/Sign in selector —
/// the shared [AuthModeSelector] — and the
/// Browse anonymously / Log in button). Only verified
/// auth for that preset is offered: guest, website
/// session, OAuth, API key or own-server token; no
/// invented API field (Hanime/PawPalz pattern).
Future<bool> showAddStreamingSourceDialog(
  BuildContext context,
  StreamingSourcesRepository repository, {
  MultimediaSourceCategory? category,
  StreamingPreset? initialPreset,
}) async {
  final List<StreamingPreset> presets = [
    for (final StreamingPreset item in streamingPresets)
      if ((category == null ||
              item.category == category ||
              item == initialPreset) &&
          !tiktokVideoPresetRemoved(item) &&
          !tiktokLivePresetRemoved(item) &&
          !animeOnsenPresetRemoved(item))
        item,
  ];
  final StreamingSource? added = await Navigator.of(context)
      .push<StreamingSource>(
        MaterialPageRoute(
          builder: (context) => _AddMultimediaAccountPage(
            presets: presets,
            initialPreset: initialPreset ?? presets.first,
            category: category,
          ),
        ),
      );
  if (added == null) return false;
  await repository.add(added);
  return true;
}

class _AddMultimediaAccountPage extends StatefulWidget {
  const _AddMultimediaAccountPage({
    required this.presets,
    required this.initialPreset,
    this.category,
  });

  final List<StreamingPreset> presets;
  final StreamingPreset initialPreset;
  final MultimediaSourceCategory? category;

  @override
  State<_AddMultimediaAccountPage> createState() =>
      _AddMultimediaAccountPageState();
}

class _AddMultimediaAccountPageState extends State<_AddMultimediaAccountPage> {
  late StreamingPreset _preset = widget.initialPreset;
  late bool _withAuth = !_preset.authOptions.contains('none');
  late String _auth = _preset.authOptions.firstWhere(
    (option) => option != 'none',
    orElse: () => 'none',
  );
  late bool _nsfw = _preset.nsfw;
  bool _creator = false;
  // §677: own-server validation failure stays on the
  // form (wrong URL/app password), never a saved
  // account that only fails later with a raw 404.
  String? _error;
  bool _validating = false;
  // §699: captured website-session cookie header,
  // filled by the embedded sign-in, saved on submit.
  String _webCookie = '';
  final TextEditingController _name = TextEditingController();
  final TextEditingController _base = TextEditingController();
  final TextEditingController _user = TextEditingController();
  final TextEditingController _secret = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (_preset.defaultUrl.isNotEmpty) _base.text = _preset.defaultUrl;
  }

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _user.dispose();
    _secret.dispose();
    super.dispose();
  }

  void _pickPreset(StreamingPreset value) {
    setState(() {
      _preset = value;
      _withAuth = !value.authOptions.contains('none');
      _auth = value.authOptions.firstWhere(
        (option) => option != 'none',
        orElse: () => 'none',
      );
      _nsfw = value.nsfw;
      _creator = false;
      if (value.defaultUrl.isNotEmpty) _base.text = value.defaultUrl;
    });
  }

  String _authLabel(String option) => switch (option) {
    'oauth' => 'OAuth',
    'password' => 'Username and password',
    'api-key' => 'API key',
    'pat' => 'Server token / app password',
    'web' => 'Website session',
    _ => option,
  };

  /// §674: Add a creator — a channel/playlist URL or a
  /// bare username resolves to the origin channel page.
  String _creatorUrl() {
    final String raw = _base.text.trim();
    if (raw.contains('://') || raw.contains('.')) return raw;
    final String user = raw.replaceFirst('@', '');
    return switch (_preset.kind) {
      StreamingSourceKind.twitch => 'https://www.twitch.tv/$user',
      StreamingSourceKind.picarto => 'https://picarto.tv/$user',
      StreamingSourceKind.kick => 'https://kick.com/$user',
      StreamingSourceKind.youtube => 'https://www.youtube.com/@$user',
      _ => raw,
    };
  }

  Future<void> _submit() async {
    if (_base.text.trim().isEmpty || _validating) return;
    StreamingSource candidate = StreamingSource(
      name: _name.text.trim().isEmpty ? _preset.name : _name.text.trim(),
      kind: _preset.kind,
      baseUrl: _creator ? _creatorUrl() : _base.text.trim(),
      username: _creator
          ? _base.text.trim().replaceFirst('@', '')
          : _withAuth
          ? _user.text.trim()
          : '',
      secret:
          _withAuth &&
              (_auth == 'api-key' ||
                  _auth == 'pat' ||
                  _auth == 'oauth' ||
                  _auth == 'password')
          ? _secret.text.trim()
          : '',
      authKind: _creator || !_withAuth ? 'none' : _auth,
      nsfw: _nsfw,
      categoryOverride: widget.category ?? _preset.category,
    );
    // §677: own servers normalize the typed address
    // (Nextcloud server URL → remote.php/dav/files/
    // <user>/, Jellyfin /web dropped, …) and validate
    // the sign-in before the account is saved. Komga
    // keeps its Gallery normalization.
    if (!_creator && _preset.name == 'Komga') {
      final String? komga = normalizeKomgaServerUrl(candidate.baseUrl);
      if (komga == null) {
        setState(() => _error = komgaServerUrlError(candidate.baseUrl));
        return;
      }
      candidate = candidate.copyWith(baseUrl: komga);
    }
    if (!_creator && streamingKindIsOwnServerUrl(_preset.kind)) {
      candidate = normalizedOwnServerSource(candidate);
      if (_withAuth) {
        setState(() {
          _validating = true;
          _error = null;
        });
        try {
          candidate = await validateOwnServerSignIn(candidate);
        } on StateError catch (e) {
          if (mounted) {
            setState(() {
              _validating = false;
              _error = e.message;
            });
          }
          return;
        }
        if (!mounted) return;
        setState(() => _validating = false);
      }
    }
    if (mounted) Navigator.of(context).pop(candidate);
  }

  @override
  Widget build(BuildContext context) {
    final List<String> signInOptions = [
      for (final String option in _preset.authOptions)
        if (option != 'none') option,
    ];
    // §732: same account-page shell as Edit/Sign in
    // and Gallery's IdentityPage — one design/process.
    return AccountPageShell(
      title: 'Add account',
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: SiteFavicon(
            url: _preset.faviconUrl,
            size: 32,
            networkFallback: true,
          ),
          title: Text(_preset.name),
          subtitle: Text(_preset.note),
        ),
        if (widget.presets.length > 1)
          DropdownButtonFormField<StreamingPreset>(
            isExpanded: true,
            initialValue: _preset,
            decoration: const InputDecoration(labelText: 'Source'),
            items: [
              for (final StreamingPreset item in widget.presets)
                DropdownMenuItem(
                  value: item,
                  child: Text('${item.category.label} • ${item.name}'),
                ),
            ],
            onChanged: (value) {
              if (value != null) _pickPreset(value);
            },
          ),
        const SizedBox(height: 16),
        AuthModeSelector(
          withAuth: _withAuth,
          showGuest: _preset.authOptions.contains('none'),
          showSignIn: signInOptions.isNotEmpty,
          onChanged: (value) => setState(() {
            _withAuth = value;
            _creator = false;
          }),
          // §674: third path only where the
          // Streaming preset really takes a
          // channel/playlist creator.
          extraSegmentLabel: _preset.allowsCreator ? 'Add a creator' : null,
          extraSelected: _creator,
          onExtraTap: () => setState(() => _creator = true),
        ),
        if (!_creator && _withAuth && signInOptions.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _auth,
            decoration: const InputDecoration(labelText: 'Sign in with'),
            items: [
              for (final String option in signInOptions)
                DropdownMenuItem(
                  value: option,
                  child: Text(context.tr(_authLabel(option))),
                ),
            ],
            onChanged: (value) => setState(() => _auth = value ?? _auth),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _base,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: _creator
                ? 'Channel / playlist URL or username'
                : switch (_preset.kind) {
                    StreamingSourceKind.podcastSearch ||
                    StreamingSourceKind.gpodder ||
                    StreamingSourceKind.podcastIndex => 'Podcast search terms',
                    StreamingSourceKind.ampache ||
                    StreamingSourceKind.subsonic ||
                    StreamingSourceKind.navidrome ||
                    StreamingSourceKind.jellyfin => 'Server URL',
                    StreamingSourceKind.nextcloud => 'Nextcloud server URL',
                    StreamingSourceKind.ftp => 'FTP URL (ftp://host/path)',
                    StreamingSourceKind.anivexa => 'Anivexa instance URL',
                    StreamingSourceKind.lustpress =>
                      'Lustpress instance URL (#search terms)',
                    StreamingSourceKind.anikoto => 'Anikoto home/search URL',
                    StreamingSourceKind.animeonsen => 'AnimeOnsen URL',
                    StreamingSourceKind.anipm => 'AniPM URL',
                    StreamingSourceKind.animeav1 => 'Search terms or latest',
                    StreamingSourceKind.youtube =>
                      'Channel/playlist URL or search terms (API key)',
                    _ => 'Channel / page / server URL',
                  },
            helperText: _preset.kind == StreamingSourceKind.nextcloud
                ? 'e.g. https://cloud.example.com — remote.php/dav/files/<user>/ '
                      'is added automatically; a full WebDAV URL also works.'
                : null,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'Name (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        if (!_creator &&
            (_withAuth ||
                _preset.kind == StreamingSourceKind.anivexa ||
                _preset.kind == StreamingSourceKind.lustpress)) ...[
          // §700: YouTube/Anikoto/web sources
          // have no username to type (Google
          // account / website session instead).
          if (streamingKindUsesUsername(_preset.kind)) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _user,
              decoration: InputDecoration(
                labelText: switch (_preset.kind) {
                  StreamingSourceKind.jellyfin => 'Username',
                  StreamingSourceKind.anivexa => 'AniList ID',
                  StreamingSourceKind.lustpress => 'Site',
                  _ => 'Username',
                },
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (_withAuth &&
              (_auth == 'api-key' ||
                  _auth == 'pat' ||
                  _auth == 'oauth' ||
                  _auth == 'password')) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _secret,
              obscureText: true,
              decoration: InputDecoration(
                labelText: _auth == 'password'
                    ? 'Password'
                    : 'API key / token / app password',
                helperText: _auth == 'password'
                    ? 'Your server account password; exchanged '
                          'for a session token, stored only on '
                          'this device.'
                    : 'Stored only on this device; never exported. '
                          'Use an app password where offered.',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          if (_withAuth && _auth == 'web') ...[
            const SizedBox(height: 12),
            Text(
              context.tr(
                'Sign-in stays on its own website; this source has no API key to paste.',
              ),
            ),
            // §699: no direct username+password
            // here, so the embedded website
            // session is offered at Add too,
            // manual checkmark, never auto-saved.
            if (!_preset.name.contains('self-hosted') &&
                streamingWebSessionTarget(
                      StreamingSource(
                        name: _preset.name,
                        kind: _preset.kind,
                        baseUrl: _base.text.trim().isEmpty
                            ? _preset.defaultUrl
                            : _base.text.trim(),
                      ),
                    ) !=
                    null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                // §831: desktop opens the native
                // browser-window capture (WebView2/
                // WebKitGTK, like Gallery); the button
                // is never disabled for being desktop.
                onPressed: () async {
                  final target = streamingWebSessionTarget(
                    StreamingSource(
                      name: _preset.name,
                      kind: _preset.kind,
                      baseUrl: _base.text.trim().isEmpty
                          ? _preset.defaultUrl
                          : _base.text.trim(),
                    ),
                  )!;
                  final String? cookie = await Navigator.of(context)
                      .push<String>(
                        MaterialPageRoute(
                          builder: (_) => streamingWebSessionCapturePage(
                            name: target.name,
                            url: target.url,
                            extraOrigins: switch (_preset.kind) {
                              StreamingSourceKind.kick => const [
                                'https://web.kick.com/',
                              ],
                              StreamingSourceKind.youtube => const [
                                'https://m.youtube.com/',
                                'https://www.youtube.com/',
                              ],
                              // §757: Bilibili session
                              // cookies live on
                              // .bilibili.com; read the
                              // mobile/space origins too.
                              StreamingSourceKind.bilibili => const [
                                'https://www.bilibili.com/',
                                'https://m.bilibili.com/',
                                'https://space.bilibili.com/',
                              ],
                              // §760: Picarto session
                              // cookies may sit on the
                              // api/oauth origins too.
                              StreamingSourceKind.picarto => const [
                                'https://api.picarto.tv/',
                                'https://oauth.picarto.tv/',
                              ],
                              StreamingSourceKind.animeonsen => const [
                                'https://api.animeonsen.xyz/',
                                'https://search.animeonsen.xyz/',
                              ],
                              _ => const [],
                            },
                            kickCookies:
                                _preset.kind == StreamingSourceKind.kick,
                          ),
                        ),
                      );
                  if (cookie != null && mounted) {
                    setState(() => _webCookie = cookie);
                  }
                },
                icon: const Icon(Icons.lock_outline),
                label: Text(
                  context.tr(
                    _webCookie.isEmpty
                        ? 'Sign in on the website inside FluffyHoofs'
                        : 'Website session captured — tap Log in to save',
                  ),
                ),
              ),
            ],
          ],
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('NSFW source')),
          subtitle: Text(context.tr('Hidden while NSFW is off')),
          value: _nsfw,
          onChanged: (value) => setState(() => _nsfw = value),
        ),
        Text(
          context.tr(
            'Official API/embed/page only. Login, paywall and DRM stay with the service; nothing is bypassed.',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            context.tr(_error!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: _validating ? null : _submit,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(context.tr(_withAuth ? 'Log in' : 'Browse anonymously')),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward, size: 18),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// §665: session state of one multimedia account, like
/// Gallery's account status — signed in, guest, or
/// sign-in required. Never shows the secret itself.
String streamingSessionLabel(StreamingSource source) {
  if (streamingSourceGuestOnly(source)) return 'Guest';
  if (source.isSignedIn) return 'Signed in';
  return switch (streamingSignInKind(source)) {
    StreamingSignInKind.guestOptional => 'Guest',
    StreamingSignInKind.ownServer => 'Server sign-in needed',
    StreamingSignInKind.accountRequired => 'Sign in required',
  };
}

/// §665: Manage multimedia account sign-in, mirroring
/// Gallery's account sign-in inside Multimedia: open the
/// service's own authorize/login page, then confirm
/// manually with the checkmark/Save — never auto-saved,
/// never auto-closed. Tokens/keys stay on this device.
Future<StreamingSource?> showStreamingSignInPage(
  BuildContext context,
  StreamingSource source,
) async {
  // §1045: guest-only never opens a sign-in page, even
  // from a stale entry point or saved credential.
  if (!streamingSourceCanSignIn(source)) return null;
  final TextEditingController user = TextEditingController(
    text: source.username,
  );
  final TextEditingController secret = TextEditingController();
  // §676: sign-in opens in the app's embedded WebView
  // (Gallery OAuth page), never launch()/external
  // browser chooser. Real PKCE + state per attempt.
  final pkce = streamingOAuthPkce();
  final Uri? authorizeUri = streamingOAuthAuthorizeUri(
    source.kind,
    codeChallenge: pkce.challenge,
    state: pkce.state,
  );
  String? embeddedStatus;
  // §755: the validated own-server source (Jellyfin
  // user id + token resolved from password/API key)
  // is what gets saved, not the raw typed credential.
  StreamingSource? validatedOwn;
  final String note = switch (source.kind) {
    StreamingSourceKind.kick =>
      'Kick has a real website session: sign in on '
          'kick.com inside FluffyHoofs and confirm with '
          'the checkmark — Follows and follow/unfollow '
          'then use that session. An API/OAuth token '
          'pasted below also works for browsing; the '
          'OAuth callback is still pending.',
    StreamingSourceKind.youtube =>
      'YouTube has no username to type: sign in with '
          'your Google account (email) on the website '
          'inside FluffyHoofs, or paste your own YouTube '
          'Data API key for search. Guest RSS/embed works '
          'without a key; OAuth uses the youtube.readonly '
          'scope.',
    StreamingSourceKind.anikoto =>
      'Anikoto sign-in is its website session: sign in '
          'on anikoto.cz inside FluffyHoofs and confirm '
          'with the checkmark — your Watch List and '
          'Continue Watching then sync in Library. No '
          'username or API key to type; guest browse '
          'stays available.',
    StreamingSourceKind.picarto =>
      'Public channels load as guest. Sign in with the '
          'Picarto OAuth client (PKCE) for your account.',
    StreamingSourceKind.twitch =>
      'Twitch requires sign-in; there is no guest mode. '
          'It does not use your password here: sign in '
          'inside FluffyHoofs and the app captures the '
          'OAuth token and your numeric user ID '
          'automatically (your login name alone cannot '
          'load Follows). Nothing is saved until you '
          'tap Save sign-in.',
    StreamingSourceKind.nextcloud =>
      'Your Nextcloud server URL plus username and app '
          'password (Settings → Security in Nextcloud; '
          'your account password works where the server '
          'allows WebDAV password login). The WebDAV '
          'path remote.php/dav/files/<user>/ is built '
          'automatically; the full WebDAV URL from '
          'Files settings also works. Stored only on '
          'this device.',
    _ =>
      source.isOwnServer
          ? 'Your own server/instance: username plus API '
                'key, token or app password, stored only '
                'on this device.'
          : source.authKind == 'web' || source.authKind == 'none'
          ? 'Guest/page access works without a key. '
                'This source has no API key to paste; '
                'sign-in stays on its own website.'
          : 'Paste the token or API key for this account. '
                'It is stored only on this device.',
  };
  // §732: Sign in is a page on the Gallery account
  // design, not a dialog — same shell as Add/Edit.
  final bool? ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AccountPageShell(
          title: 'Sign in',
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SiteFavicon(
                url: source.baseUrl,
                size: 32,
                networkFallback: true,
              ),
              title: Text(source.name),
              subtitle: Text(linkToDisplay(source.baseUrl)),
            ),
            const SizedBox(height: 12),
            Text(context.tr(note)),
            if (authorizeUri != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final Uri? callback = await showOAuthWebView(
                    context,
                    title: '${context.tr('Sign in')} • ${source.name}',
                    authorizeUri: authorizeUri,
                    isCallback: (uri) =>
                        streamingOAuthIsCallback(source.kind, uri),
                  );
                  if (callback == null) return;
                  final credential = streamingOAuthCredentialFromCallback(
                    callback,
                  );
                  setDialogState(() {
                    if (credential.token != null) {
                      // Filled, not saved: Save sign-in
                      // (checkmark) below is the confirm.
                      secret.text = credential.token!;
                      embeddedStatus =
                          'Sign-in detected inside FluffyHoofs. '
                          'Tap Save sign-in to confirm; nothing '
                          'is saved yet.';
                    } else if (credential.code != null) {
                      embeddedStatus =
                          'Picarto sent you back inside '
                          'FluffyHoofs, but its token exchange '
                          'is not verified yet. Paste a fixed '
                          'token from oauth.picarto.tv below, '
                          'or keep browsing as guest.';
                    } else {
                      embeddedStatus =
                          credential.error ??
                          'Sign-in did not return a token. '
                              'Try again inside FluffyHoofs, or '
                              'paste a token below.';
                    }
                  });
                },
                icon: const Icon(Icons.lock_outline),
                label: Text(context.tr('Sign in inside FluffyHoofs')),
              ),
            ],
            // §699: every source without direct
            // username+password sign-in offers the
            // embedded website session here, not only
            // Kick (§698).
            if (streamingWebSessionTarget(source) case final target?) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                // §831: desktop opens the native
                // browser-window capture (WebView2/
                // WebKitGTK, like Gallery); the button
                // is never disabled for being desktop.
                onPressed: () async {
                  final String? cookieHeader = await Navigator.of(context)
                      .push<String>(
                        MaterialPageRoute(
                          builder: (_) => streamingWebSessionCapturePage(
                            name: target.name,
                            url: target.url,
                            extraOrigins: switch (source.kind) {
                              StreamingSourceKind.kick => const [
                                'https://web.kick.com/',
                              ],
                              StreamingSourceKind.youtube => const [
                                'https://m.youtube.com/',
                                'https://www.youtube.com/',
                              ],
                              // §757: Bilibili session
                              // cookies live on
                              // .bilibili.com; read the
                              // mobile/space origins too.
                              StreamingSourceKind.bilibili => const [
                                'https://www.bilibili.com/',
                                'https://m.bilibili.com/',
                                'https://space.bilibili.com/',
                              ],
                              // §760: Picarto session
                              // cookies may sit on the
                              // api/oauth origins too.
                              StreamingSourceKind.picarto => const [
                                'https://api.picarto.tv/',
                                'https://oauth.picarto.tv/',
                              ],
                              StreamingSourceKind.animeonsen => const [
                                'https://api.animeonsen.xyz/',
                                'https://search.animeonsen.xyz/',
                              ],
                              _ => const [],
                            },
                            kickCookies:
                                source.kind == StreamingSourceKind.kick,
                          ),
                        ),
                      );
                  if (cookieHeader == null) return;
                  setDialogState(() {
                    // Filled, not saved: Save sign-in
                    // below validates + confirms.
                    secret.text = cookieHeader;
                    embeddedStatus =
                        'Website session detected inside '
                        'FluffyHoofs. Tap Save sign-in to '
                        'confirm; nothing is saved yet.';
                  });
                },
                icon: const Icon(Icons.lock_outline),
                label: Text(
                  context.tr('Sign in on the website inside FluffyHoofs'),
                ),
              ),
            ],
            if (embeddedStatus != null) ...[
              const SizedBox(height: 12),
              Text(context.tr(embeddedStatus!)),
            ],
            // §700: no Username field where none exists
            // (YouTube Google account, Anikoto website
            // session, other web/OAuth sources).
            if (streamingKindUsesUsername(source.kind)) ...[
              const SizedBox(height: 12),
              TextField(
                controller: user,
                decoration: InputDecoration(
                  labelText: source.kind == StreamingSourceKind.twitch
                      ? 'Twitch user ID'
                      : 'Username (optional)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            // §673: no secret field for web/none sources.
            // §677: own servers always take their
            // credential here, even when the account was
            // added as website session (Nextcloud app
            // password is the real WebDAV sign-in).
            // §700: a website-session cookie is captured
            // above, never typed/pasted as an API key;
            // the secret field stays for token/key kinds
            // and own servers. A captured cookie still
            // fills [secret] behind the scenes to save.
            if (source.isOwnServer ||
                (streamingWebSessionTarget(source) == null &&
                    source.authKind != 'web' &&
                    source.authKind != 'none')) ...[
              const SizedBox(height: 12),
              TextField(
                controller: secret,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'API key / token / app password',
                  helperText: 'Stored only on this device; never exported.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                // §676: Twitch validates before saving —
                // empty/pasted-password token never becomes
                // "Signed in"; user ID resolves from Helix.
                if (source.kind == StreamingSourceKind.twitch &&
                    !secret.text.trim().contains('=')) {
                  if (secret.text.trim().isEmpty) {
                    setDialogState(
                      () => embeddedStatus =
                          'No token yet. Tap "Sign in inside '
                          'FluffyHoofs" first — Twitch sign-in '
                          'is an OAuth token, not your '
                          'password, and the user ID fills in '
                          'automatically.',
                    );
                    return;
                  }
                  try {
                    final twitchUser = await twitchValidateToken(secret.text);
                    user.text = twitchUser.id;
                  } on StateError catch (e) {
                    // §728/§729: a rejected session leaves
                    // no half state behind.
                    secret.clear();
                    setDialogState(() => embeddedStatus = e.message);
                    return;
                  }
                }
                // §698: a captured Kick web session validates
                // against kick.com before it becomes Signed in.
                if (source.kind == StreamingSourceKind.kick &&
                    secret.text.trim().contains('=')) {
                  try {
                    await kickValidateWebSession(
                      source.copyWith(secret: secret.text.trim()),
                    );
                  } on StateError catch (e) {
                    // §728/§729: a rejected session leaves
                    // no half state behind.
                    secret.clear();
                    setDialogState(() => embeddedStatus = e.message);
                    return;
                  }
                }
                // §700: a captured Anikoto web session
                // validates against its user panel before
                // it becomes Signed in / Library syncs.
                if (source.kind == StreamingSourceKind.anikoto &&
                    secret.text.trim().contains('=')) {
                  try {
                    await anikotoValidateWebSession(
                      source.copyWith(secret: secret.text.trim()),
                    );
                  } on StateError catch (e) {
                    setDialogState(() => embeddedStatus = e.message);
                    return;
                  }
                }
                // §677: own-server sign-in validates against
                // the server before saving — a wrong URL or
                // app password never becomes "Signed in".
                if (streamingKindIsOwnServerUrl(source.kind)) {
                  try {
                    validatedOwn = await validateOwnServerSignIn(
                      source.copyWith(
                        username: user.text.trim(),
                        secret: secret.text.trim(),
                      ),
                    );
                  } on StateError catch (e) {
                    setDialogState(() => embeddedStatus = e.message);
                    return;
                  }
                }
                if (context.mounted) Navigator.of(context).pop(true);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.check, size: 18),
                    const SizedBox(width: 8),
                    Text(context.tr('Save sign-in')),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  if ((source.isOwnServer ||
          (source.authKind != 'web' &&
              source.authKind != 'none' &&
              streamingWebSessionTarget(source) == null)) &&
      secret.text.trim().isEmpty) {
    return null;
  }
  final StreamingSource signed = normalizedOwnServerSource(
    (validatedOwn ?? source).copyWith(
      username: validatedOwn?.username ?? user.text.trim(),
      secret: validatedOwn?.secret ?? secret.text.trim(),
      authKind: switch (source.kind) {
        // §699: a captured cookie header is a website
        // session on every kind, never a token/key.
        _ when secret.text.trim().contains('=') => 'web',
        StreamingSourceKind.picarto || StreamingSourceKind.twitch => 'oauth',
        StreamingSourceKind.youtube => 'api-key',
        // §677: an own-server credential is a PAT/app
        // password even if added as website session.
        _ =>
          source.isOwnServer || source.authKind == 'none'
              ? 'pat'
              : source.authKind,
      },
    ),
  );
  final StreamingSourcesRepository repository = StreamingSourcesRepository(
    database: context.read<AppStorage>().sqlite,
  );
  // §677: persist the normalized server URL too.
  await repository.update(signed);
  await repository.updateSecret(signed);
  return signed;
}

/// §671: Multimedia source search query — the section
/// type filter plus the user's tags/terms, asked of the
/// same source account (Bluesky Video searching "furry"
/// stays Bluesky Video, never Gallery or another panel).
String multimediaSearchTags(String typeQuery, String query) =>
    [typeQuery.trim(), query.trim()].where((part) => part.isNotEmpty).join(' ');

/// §699: website-session capture for any Multimedia
/// source whose sign-in is not a direct username+
/// password typed in the app (Okami rule). Sign in on
/// the site itself in the embedded WebView; the
/// checkmark stays opaque until a candidate session
/// cookie exists and only the manual tap returns the
/// cookie header to the caller (which confirms before
/// saving). Never auto-saves, never auto-closes.
class StreamingWebSessionPage extends StatefulWidget {
  const StreamingWebSessionPage({
    super.key,
    required this.name,
    required this.url,
    this.extraOrigins = const [],
    this.kickCookies = false,
  });

  final String name;
  final String url;
  final List<String> extraOrigins;
  final bool kickCookies;

  @override
  State<StreamingWebSessionPage> createState() =>
      _StreamingWebSessionPageState();
}

class _StreamingWebSessionPageState extends State<StreamingWebSessionPage> {
  late final WebViewController _controller = _createController();
  String? _cookieHeader;
  bool _checking = false;
  bool _pageFinished = false;
  bool _sawExternalAuth = false;
  int _processingPolls = 0;
  bool _stuckProcessing = false;
  Timer? _readinessPoll;
  // §896: Gallery §253 blank-page guard, ported —
  // progress, main-frame error and blank polls, so a
  // black SPA sign-in (AniPM, phone + PC) recovers
  // once and then banners honestly, never silent.
  int _loadProgress = 0;
  String? _loadError;
  int _blankPolls = 0;
  bool _blankRecoveryTried = false;

  WebViewController _createController() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // §745 (Okami 2026-12-19 22:48 CST: HentaiLa
      // Google sign-in stuck on «Procesando...»): the
      // Streaming capture must run the same process as
      // Gallery (§732) — real browser UA and third-party
      // cookies for the cross-site auth handler
      // (Google/Supabase/Firebase), or the callback
      // never completes and the check never lights.
      // §783: capture under the same browser agent the
      // browse fetch sends, so a cf_clearance issued
      // here stays valid there (it is UA-bound).
      ..setUserAgent(adultSiteUserAgent)
      ..setBackgroundColor(Theme.of(context).colorScheme.surface)
      ..setNavigationDelegate(
        NavigationDelegate(
          // §703: same host guard as Gallery captures —
          // popup ads never replace the sign-in page.
          onNavigationRequest: (request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            final String navHost = uri.host.toLowerCase();
            // §1445: Poniverse OAuth round-trip for
            // Pony.fm (HAR ponyfm-login).
            if (navHost == 'poniverse.net' ||
                navHost.endsWith('.poniverse.net') ||
                navHost == 'accounts.google.com' ||
                navHost == 'appleid.apple.com' ||
                navHost.endsWith('.supabase.co') ||
                navHost.endsWith('.firebaseapp.com') ||
                (navHost.endsWith('.google.com') &&
                    uri.path.contains('/oauth'))) {
              _sawExternalAuth = true;
            }
            return captureHostNavigationAllowed(widget.url, uri)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onProgress: (int progress) {
            if (mounted) setState(() => _loadProgress = progress);
          },
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame ?? true) {
              if (mounted) {
                setState(
                  () => _loadError =
                      'The sign-in page could not load '
                      '(${error.description}). Check the '
                      'connection and tap Reload.',
                );
              }
            }
          },
          onPageStarted: (_) {
            _pageFinished = false;
            if (mounted && _loadError != null) {
              setState(() => _loadError = null);
            }
          },
          onPageFinished: (_) {
            _pageFinished = true;
            if (mounted) setState(() => _loadProgress = 100);
            unawaited(_refresh());
          },
        ),
      );
    final Object platform = controller.platform;
    if (platform is AndroidWebViewController) {
      unawaited(
        AndroidWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
        ).setAcceptThirdPartyCookies(platform, true).catchError((Object _) {}),
      );
    }
    unawaited(_clearThenLoad(controller));
    return controller;
  }

  /// §896: the Gallery capture drops stale Cloudflare
  /// transport cookies before loading (a stale
  /// cf_clearance challenge-loops the login page);
  /// session cookies stay. Bounded, never blocks.
  Future<void> _clearThenLoad(WebViewController controller) async {
    try {
      await clearCloudflareCookiesForHost(
        Uri.tryParse(widget.url)?.host ?? '',
      ).timeout(const Duration(seconds: 5));
    } on Object {
      // Load with whatever cookies exist.
    }
    if (!mounted) return;
    await controller.loadRequest(Uri.parse(widget.url));
  }

  /// §896: one automatic blank recovery (drop the
  /// origin's service worker/app-shell cache, reload
  /// once), then an honest banner with Reload.
  Future<void> _recoverBlankPage() async {
    try {
      await _controller.runJavaScriptReturningResult(
        streamingCaptureRecoveryScript,
      );
    } on Object {
      // Reload anyway; the banner is the next step.
    }
    if (mounted) {
      await _controller.loadRequest(Uri.parse(widget.url));
    }
  }

  @override
  void initState() {
    super.initState();
    // §710: session detection polls like the Gallery
    // capture (Okami 2026-12-18 23:53 CST) — cookies
    // and signed-in markers can settle after
    // onPageFinished, so the bubble must light
    // without a manual refresh.
    _readinessPoll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refresh()),
    );
  }

  @override
  void dispose() {
    _readinessPoll?.cancel();
    super.dispose();
  }

  // §892: origin order decides duplicate cookie
  // names (first wins, §808); an identity-provider
  // target (YouTube via accounts.google.com) must
  // not outrank the session origins.
  List<String> get _origins => streamingCaptureOrigins(
    url: widget.url,
    extraOrigins: widget.extraOrigins,
  );

  bool? _lastDetectReady;

  Future<void> _refresh() async {
    // §1084: Haven's home (ads, hero video) can keep
    // loading subresources after sign-in, and SPA
    // navigation may never fire onPageFinished; its
    // proof (cms user-status + §897 DOM) vetoes
    // guest/login itself, like §1039-§1041.
    final bool haven =
        (Uri.tryParse(widget.url)?.host ?? '') == 'hentaihaven.xxx';
    if (_checking || (!_pageFinished && !haven)) return;
    _checking = true;
    try {
      // §1137: adblock in-page popunders on every poll.
      // §1184: scroll unlock, fixed-height login pages.
      try {
        await _controller.runJavaScript(captureAdblockScript(widget.url));
        await _controller.runJavaScript(captureScrollUnlockScript);
      } on Object {
        // A failed injection proves nothing extra.
      }
      final WebviewCookieManager manager = WebviewCookieManager();
      // §808: first origin (the sign-in host) wins
      // duplicate names — a subdomain's cf_clearance
      // must not overwrite the main host's.
      final List<Map<String, String>> perOrigin = [];
      for (final String url in _origins) {
        final Map<String, String> origin = {};
        try {
          for (final Cookie cookie in await manager.getCookies(url)) {
            if (cookie.value.isNotEmpty) {
              origin[cookie.name] = cookie.value;
            }
          }
        } on Object {
          // A failed read just skips this origin.
        }
        perOrigin.add(origin);
      }
      final Map<String, String> cookies = mergeStreamingCaptureCookies(
        perOrigin,
      );
      // §710: same signed-in proof as Gallery — a
      // candidate cookie alone (guests get those too)
      // never lights the bubble; the loaded page must
      // prove the login, or Web Storage must carry a
      // plausible session token.
      ({String pageHtml, Map<String, String> webStorage}) probe = (
        pageHtml: '',
        webStorage: const {},
      );
      String? pageUrl;
      try {
        pageUrl = await _controller.currentUrl();
        final Object result = await _controller.runJavaScriptReturningResult(
          customHostCaptureProbeScript,
        );
        // Android bridges the JSON string quoted.
        Object? decoded = result;
        if (decoded is String && decoded.trim().startsWith('"')) {
          try {
            decoded = jsonDecode(decoded);
          } on Object {
            // Keep the raw string; the parser copes.
          }
        }
        probe = parseCustomHostCaptureProbe(decoded);
      } on Object {
        // A failed probe proves nothing extra.
      }
      // §896: blank-page guard — a finished page with
      // near-empty probe text for several polls never
      // mounted (AniPM black sign-in). Recover once
      // (service worker/app-shell drop + reload), then
      // banner with Reload instead of silent black.
      // §900: blank is measured *visible* — AniPM's
      // SSR shell carries clipped SEO text and every
      // nav href, so probe text stayed long over a
      // black page and the guard never fired.
      bool pageBlank = streamingCapturePageBlank(probe.pageHtml);
      try {
        final Object visibleResult = await _controller
            .runJavaScriptReturningResult(streamingCaptureVisibleProbeScript);
        final visible = parseStreamingCaptureVisibleProbe(visibleResult);
        if (visible != null) {
          pageBlank = streamingCaptureVisibleBlank(visible);
        }
      } on Object {
        // Keep the §896 text verdict.
      }
      if (pageBlank) {
        _blankPolls++;
        if (!_blankRecoveryTried &&
            _blankPolls >= streamingCaptureBlankRecoveryPolls) {
          _blankRecoveryTried = true;
          _blankPolls = 0;
          unawaited(_recoverBlankPage());
        } else if (_blankPolls >= streamingCaptureBlankBannerPolls &&
            mounted &&
            _loadError == null) {
          setState(
            () => _loadError =
                'The sign-in page stayed blank. Tap '
                'Reload to try again; nothing was saved.',
          );
        }
      } else {
        _blankPolls = 0;
        if (mounted && _loadError != null) {
          setState(() => _loadError = null);
        }
      }
      final Map<String, String> proofCookies = {
        ...cookies,
        // Kick's session cookie names sit outside the
        // generic candidate pattern (§698).
        if (widget.kickCookies && cookies.keys.any(kickSessionCookieName))
          'session': 'kick',
      };
      bool ready = customHostCaptureSessionReady(
        cookies: proofCookies,
        pageHtml: probe.pageHtml,
        pageUrl: pageUrl,
        webStorage: probe.webStorage,
        host: Uri.tryParse(widget.url)?.host,
        returnedFromExternalAuth: _sawExternalAuth,
      );
      // §710 Hentai Haven (Okami 2026-12-18 23:58 CST:
      // palomita opaca): the SPA page carries no logout/
      // account marker the generic proof recognises, so
      // validate against the site's own HAR endpoint
      // cms.hentaihaven.xxx/api/v1/user-status with the
      // captured cookies — isAuthenticated is the proof.
      // Guest cookies answer false and stay opaque.
      if (!ready &&
          (Uri.tryParse(widget.url)?.host ?? '') == 'hentaihaven.xxx' &&
          cookies.isNotEmpty) {
        // §1084: first ask cms from inside this very
        // capture page (live signed-in cookies); the
        // hidden-WebView leg is the fallback.
        try {
          final Object result = await _controller.runJavaScriptReturningResult(
            hentaiHavenUserStatusProbeScript,
          );
          final String text = result.toString().trim();
          ready =
              text == 'signed' ||
              text == '"signed"' ||
              hentaiHavenUserStatusSignedIn(text);
        } on Object {
          // Fall through to the Dio/hidden legs.
        }
        if (!ready) {
          ready = await hentaiHavenSessionAuthenticated(cookies);
        }
      }
      // §728 Anikoto (Okami 2026-12-19 20:07 CST: the
      // check lit as guest): only its user-panel
      // endpoint proves the session; guest cookies and
      // hidden member hrefs never light the bubble.
      if (!ready &&
          isAnikotoHost(Uri.tryParse(widget.url)?.host ?? '') &&
          cookies.isNotEmpty) {
        ready = await anikotoSessionAuthenticated(cookies);
      }
      // §728 Kick (Okami 2026-12-19 20:10 CST): only
      // its session route proves sign-in.
      if (!ready &&
          (Uri.tryParse(widget.url)?.host ?? '').endsWith('kick.com') &&
          cookies.isNotEmpty) {
        ready = await kickSessionAuthenticated(cookies);
      }
      // §896: AniPM proof is /api/auth/me, never the
      // generic marker scan (guest stayed guest).
      if (!ready &&
          (Uri.tryParse(widget.url)?.host ?? '').endsWith('anipm.pk') &&
          cookies.isNotEmpty) {
        ready = await aniPmSessionAuthenticated(cookies);
      }
      // §1097: Hanimu proof is its /api/me library
      // naming the user, never guest cookies.
      if (!ready &&
          ((Uri.tryParse(widget.url)?.host ?? '') == 'hanimu.tv' ||
              (Uri.tryParse(widget.url)?.host ?? '').endsWith('.hanimu.tv')) &&
          cookies.isNotEmpty) {
        ready = await hanimuSessionAuthenticated(cookies);
      }
      // §745: a callback page stuck on
      // «Procesando...»/Processing after external auth
      // must never hang silently — surface Reload /
      // back-to-sign-in with the honest alternative.
      final String probeLower = probe.pageHtml.toLowerCase();
      final bool processing =
          !ready &&
          (_sawExternalAuth ||
              probeLower.contains('no está disponible') ||
              probeLower.contains("isn't available") ||
              probeLower.contains('not available')) &&
          (probeLower.contains('procesando') ||
              probeLower.contains('processing') ||
              probeLower.contains('no está disponible') ||
              probeLower.contains("isn't available") ||
              probeLower.contains('not available'));
      _processingPolls = processing ? _processingPolls + 1 : 0;
      // §1084: named detection leg on mobile too
      // (§969 desktop / §1037 Gallery twins), no
      // values, so an opaque check names its host.
      if (_lastDetectReady != ready) {
        _lastDetectReady = ready;
        Logger('SessionDetect').info(
          'SessionDetect leg '
          'host=${Uri.tryParse(widget.url)?.host ?? ''} '
          'outcome=${ready ? 'ready' : 'waiting'}',
        );
      }
      if (mounted) {
        setState(() {
          _stuckProcessing = _processingPolls >= 3;
          _cookieHeader = ready
              ? ((Uri.tryParse(widget.url)?.host ?? '').endsWith(
                          'animeonsen.xyz',
                        ) ||
                        // §899: Picarto's ptvintern API
                        // authenticates with the same Web
                        // Storage Bearer (HAR preflights),
                        // not the cookie alone.
                        (Uri.tryParse(widget.url)?.host ?? '').endsWith(
                          'picarto.tv',
                        ))
                    // §805: keep the Web Storage Bearer
                    // token beside the cookies; browse
                    // sends it as Authorization.
                    ? animeOnsenWebSessionSecret(
                        cookies.entries
                            .map((e) => '${e.key}=${e.value}')
                            .join('; '),
                        probe.webStorage,
                      )
                    : cookies.entries
                          .map((e) => '${e.key}=${e.value}')
                          .join('; ')
              : null;
        });
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool ready = _cookieHeader != null;
    return Scaffold(
      appBar: AppBar(
        title: Text('${context.tr('Sign in')} • ${widget.name}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.tr('Refresh'),
            onPressed: () => unawaited(_refresh()),
          ),
        ],
      ),
      // §710: confirm bubble at the bottom, opaque
      // until the session is detected, exactly like
      // the Gallery capture — never a small top
      // checkmark, never auto-save/close.
      floatingActionButtonLocation: Handedness.of(
        context,
      ).floatingActionButtonLocation,
      floatingActionButton: PlaybackFabPadding(
        child: Opacity(
          opacity: ready ? 1 : 0.35,
          child: FloatingActionButton(
            tooltip: context.tr('Save sign-in'),
            onPressed: ready
                ? () => Navigator.of(context).pop(_cookieHeader)
                : null,
            child: const Icon(Icons.check),
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              context.tr(
                ready
                    ? 'Website session detected. Tap the checkmark '
                          'bubble below to confirm; nothing is saved yet.'
                    : 'Sign in on the website here. The checkmark '
                          'bubble below lights when your session is '
                          'detected; nothing is saved until you tap it.',
              ),
            ),
          ),
          if (_stuckProcessing && !ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(
                      'The site is stuck processing the external '
                      'sign-in. Reload, or go back and sign in '
                      'with the site username/password if it '
                      'offers one — Google sometimes blocks '
                      'embedded browsers. For YouTube, the '
                      'API key sign-in in Edit account is the '
                      'working alternative.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          _processingPolls = 0;
                          setState(() => _stuckProcessing = false);
                          unawaited(_controller.reload());
                        },
                        child: Text(context.tr('Reload')),
                      ),
                      OutlinedButton(
                        onPressed: () {
                          _processingPolls = 0;
                          setState(() => _stuckProcessing = false);
                          unawaited(
                            _controller.loadRequest(Uri.parse(widget.url)),
                          );
                        },
                        child: Text(context.tr('Back to sign-in')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          // §896: §253 blank guard surfaces — progress
          // while loading, honest error + Reload when
          // the page fails or stays black.
          if (_loadProgress < 100)
            LinearProgressIndicator(value: _loadProgress / 100),
          if (_loadError != null && !ready)
            MaterialBanner(
              content: Text(context.tr(_loadError!)),
              actions: [
                TextButton(
                  onPressed: () {
                    _blankPolls = 0;
                    _blankRecoveryTried = false;
                    setState(() => _loadError = null);
                    unawaited(_recoverBlankPage());
                  },
                  child: Text(context.tr('Reload')),
                ),
              ],
            ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}

/// §831 (Okami 2026-12-20 16:18 CST, desktop): the
/// website-session button was disabled on desktop
/// ("paste a token instead") even though Gallery
/// already captures there through a native browser
/// window. Streaming/Manga sign-in uses that same
/// window now; mobile keeps the embedded WebView.
/// Confirm stays opaque until the same session proof
/// as mobile passes, and only the tap returns the
/// cookie header — never auto-saved.
Widget streamingWebSessionCapturePage({
  required String name,
  required String url,
  List<String> extraOrigins = const [],
  bool kickCookies = false,
}) => philomenaDesktopWebView
    ? StreamingDesktopWebSessionPage(
        name: name,
        url: url,
        extraOrigins: extraOrigins,
        kickCookies: kickCookies,
      )
    : StreamingWebSessionPage(
        name: name,
        url: url,
        extraOrigins: extraOrigins,
        kickCookies: kickCookies,
      );

/// §831: cookie header (plus AnimeOnsen Bearer, §805;
/// §899 Picarto Bearer the same way) a capture
/// returns, shared by mobile/desktop shape.
String streamingCaptureSecret({
  required Map<String, String> cookies,
  required String host,
  Map<String, String> webStorage = const {},
}) {
  final String header = cookies.entries
      .map((e) => '${e.key}=${e.value}')
      .join('; ');
  return host.endsWith('animeonsen.xyz') || host.endsWith('picarto.tv')
      ? animeOnsenWebSessionSecret(header, webStorage)
      : header;
}

class StreamingDesktopWebSessionPage extends StatefulWidget {
  const StreamingDesktopWebSessionPage({
    super.key,
    required this.name,
    required this.url,
    this.extraOrigins = const [],
    this.kickCookies = false,
  });

  final String name;
  final String url;
  final List<String> extraOrigins;
  final bool kickCookies;

  @override
  State<StreamingDesktopWebSessionPage> createState() =>
      _StreamingDesktopWebSessionPageState();
}

class _StreamingDesktopWebSessionPageState
    extends State<StreamingDesktopWebSessionPage> {
  final InlineDesktopWebViewController _webview =
      InlineDesktopWebViewController();
  Timer? _poll;
  bool _done = false;
  bool _checking = false;
  String? _error;
  String? _cookieHeader;
  // §896: blank sign-in page guard (AniPM black
  // on PC too) — recover once, then banner honestly
  // in the app page instead of a silent grey page.
  int _blankPolls = 0;
  bool _blankRecoveryTried = false;
  String? _blankError;

  // §845: external identity-provider round-trip made
  // (Google/Apple/…); the return proof needs it, as
  // mobile already passes (§745) and Gallery desktop
  // now does.
  bool _sawExternalAuth = false;
  bool? _lastDetectReady;

  String get _host => Uri.tryParse(widget.url)?.host ?? '';

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refresh()),
    );
  }

  bool _allowNavigation(Uri uri) {
    if (captureExternalAuthHost(widget.url, uri)) {
      _sawExternalAuth = true;
    }
    return captureHostNavigationAllowed(widget.url, uri);
  }

  Future<void> _reloadSignIn() async {
    _blankPolls = 0;
    _blankRecoveryTried = false;
    setState(() {
      _error = null;
      _blankError = null;
    });
    await _webview.launch(widget.url);
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final InlineDesktopWebViewController webview = _webview;
    if (!webview.isReady || _done || _checking) return;
    _checking = true;
    try {
      // §845: never probe the provider's own page
      // (Google «Redirigiendo»/chooser); mark the
      // round-trip and wait for the return.
      final String? currentUrl = webview.url;
      final Uri? currentUri = Uri.tryParse(currentUrl ?? '');
      if (currentUri != null &&
          captureExternalAuthHost(widget.url, currentUri)) {
        _sawExternalAuth = true;
        return;
      }
      // §1137: adblock in-page popunders on every poll.
      // §1184: scroll unlock, fixed-height login pages.
      try {
        await webview.evaluateJavaScript(captureAdblockScript(widget.url));
        await webview.evaluateJavaScript(captureScrollUnlockScript);
      } on Object {
        // A failed injection proves nothing extra.
      }
      final List<WebviewCookie> all = await webview.cookiesFor([
        widget.url,
        ...widget.extraOrigins,
        ...streamingCaptureOrigins(
          url: widget.url,
          extraOrigins: widget.extraOrigins,
        ),
        if (currentUrl != null) currentUrl,
      ]);
      // §808: main host wins duplicate names; §892:
      // an identity-provider target (YouTube via
      // accounts.google.com) yields to the session
      // origins, same order as mobile capture.
      final List<String> originHosts = {
        for (final String origin in streamingCaptureOrigins(
          url: widget.url,
          extraOrigins: widget.extraOrigins,
        ))
          Uri.tryParse(origin)?.host ?? origin,
      }.toList();
      final List<Map<String, String>> perOrigin = [
        for (final String originHost in originHosts)
          selectDesktopSessionCookies(all, identityHost: originHost),
      ];
      final Map<String, String> cookies = mergeStreamingCaptureCookies(
        perOrigin,
      );
      ({String pageHtml, Map<String, String> webStorage}) probe = (
        pageHtml: '',
        webStorage: const {},
      );
      try {
        final Object? result = await webview.evaluateJavaScript(
          customHostCaptureProbeScript,
        );
        if (result != null) {
          probe = parseCustomHostCaptureProbe(
            result is String ? decodeJavaScriptString(result) : result,
          );
        }
      } on Object {
        // A failed probe proves nothing extra.
      }
      final String? pageUrl = webview.url;
      // §896: blank-page guard, same polls as mobile.
      // §900: visible blank, not probe text (AniPM's
      // SSR shell defeats the text measure).
      bool pageBlank = streamingCapturePageBlank(probe.pageHtml);
      try {
        final Object? visibleResult = await webview.evaluateJavaScript(
          streamingCaptureVisibleProbeScript,
        );
        if (visibleResult != null) {
          final visible = parseStreamingCaptureVisibleProbe(
            visibleResult is String
                ? decodeJavaScriptString(visibleResult)
                : visibleResult,
          );
          if (visible != null) {
            pageBlank = streamingCaptureVisibleBlank(visible);
          }
        }
      } on Object {
        // Keep the §896 text verdict.
      }
      if (pageBlank) {
        _blankPolls++;
        if (!_blankRecoveryTried &&
            _blankPolls >= streamingCaptureBlankRecoveryPolls) {
          _blankRecoveryTried = true;
          _blankPolls = 0;
          try {
            await webview.evaluateJavaScript(streamingCaptureRecoveryScript);
          } on Object {
            // Relaunch anyway; the banner is next.
          }
          await webview.launch(widget.url);
        } else if (_blankPolls >= streamingCaptureBlankBannerPolls &&
            mounted &&
            _blankError == null) {
          setState(
            () => _blankError =
                'The sign-in page stayed blank. Tap '
                'Reload sign-in page '
                'to try again; nothing was saved.',
          );
        }
      } else {
        _blankPolls = 0;
        if (mounted && _blankError != null) {
          setState(() => _blankError = null);
        }
      }
      final Map<String, String> proofCookies = {
        ...cookies,
        if (widget.kickCookies && cookies.keys.any(kickSessionCookieName))
          'session': 'kick',
      };
      bool ready = customHostCaptureSessionReady(
        cookies: proofCookies,
        pageHtml: probe.pageHtml,
        pageUrl: pageUrl,
        webStorage: probe.webStorage,
        host: _host,
        returnedFromExternalAuth: _sawExternalAuth,
      );
      if (!ready && _host == 'hentaihaven.xxx' && cookies.isNotEmpty) {
        // §1084: cms from inside the capture page
        // first, hidden leg as fallback (mobile twin).
        try {
          final Object? result = await webview.evaluateJavaScript(
            hentaiHavenUserStatusProbeScript,
          );
          final String text = result is String
              ? (decodeJavaScriptString(result) ?? '')
              : '${result ?? ''}';
          ready =
              text.trim() == 'signed' || hentaiHavenUserStatusSignedIn(text);
        } on Object {
          // Fall through to the Dio/hidden legs.
        }
        if (!ready) {
          ready = await hentaiHavenSessionAuthenticated(cookies);
        }
      }
      if (!ready && isAnikotoHost(_host) && cookies.isNotEmpty) {
        ready = await anikotoSessionAuthenticated(cookies);
      }
      if (!ready && _host.endsWith('kick.com') && cookies.isNotEmpty) {
        ready = await kickSessionAuthenticated(cookies);
      }
      if (!ready && _host.endsWith('anipm.pk') && cookies.isNotEmpty) {
        ready = await aniPmSessionAuthenticated(cookies);
      }
      // §1097: Hanimu proof is its /api/me library
      // naming the user (mobile twin).
      if (!ready &&
          (_host == 'hanimu.tv' || _host.endsWith('.hanimu.tv')) &&
          cookies.isNotEmpty) {
        ready = await hanimuSessionAuthenticated(cookies);
      }
      if (mounted) {
        setState(
          () => _cookieHeader = ready
              ? streamingCaptureSecret(
                  cookies: cookies,
                  host: _host,
                  webStorage: probe.webStorage,
                )
              : null,
        );
      }
      // §969: named detection leg, no values.
      if (_lastDetectReady != ready) {
        _lastDetectReady = ready;
        Logger('SessionDetect').info(
          'SessionDetect leg host=$_host outcome=${ready ? 'ready' : 'waiting'}',
        );
      }
    } on Object {
      // Inline page disposed between calls; dispose deals with it.
    } finally {
      _checking = false;
    }
  }

  Future<void> _close() async {
    _poll?.cancel();
    _webview.dispose();
  }

  @override
  void dispose() {
    _done = true;
    unawaited(_close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool ready = _cookieHeader != null;
    return Scaffold(
      appBar: AppBar(title: Text('${context.tr('Sign in')} • ${widget.name}')),
      floatingActionButtonLocation: Handedness.of(
        context,
      ).floatingActionButtonLocation,
      floatingActionButton: PlaybackFabPadding(
        child: Opacity(
          opacity: ready ? 1 : 0.35,
          child: FloatingActionButton(
            tooltip: context.tr('Save sign-in'),
            onPressed: ready
                ? () async {
                    _done = true;
                    final String secret = _cookieHeader!;
                    await _close();
                    if (mounted) Navigator.of(context).pop(secret);
                  }
                : null,
            child: const Icon(Icons.check),
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr(
                ready
                    ? 'Website session detected. Tap the '
                          'checkmark bubble below to confirm; '
                          'nothing is saved yet.'
                    : 'Sign in on the website here. The '
                          'checkmark bubble below lights when '
                          'your session is detected; nothing '
                          'is saved until you tap it.',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_blankError != null && !ready) ...[
              const SizedBox(height: 8),
              Text(context.tr(_blankError!)),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InlineDesktopWebView(
                  initialUrl: widget.url,
                  controller: _webview,
                  shouldAllowNavigation: _allowNavigation,
                  onCreated: () => unawaited(_refresh()),
                  onLoadError: (url, message) {
                    if (!mounted || _done) return;
                    setState(
                      () => _error =
                          'The sign-in page could not load '
                          '($message). Reload it below; '
                          'nothing was saved.',
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => unawaited(_reloadSignIn()),
              child: Text(context.tr('Reload sign-in page')),
            ),
          ],
        ),
      ),
    );
  }
}

/// §698 Kick capture, now the generic §699 page with
/// Kick's origins/cookie names.
class KickWebSessionPage extends StatelessWidget {
  const KickWebSessionPage({super.key});

  @override
  Widget build(BuildContext context) => streamingWebSessionCapturePage(
    name: 'Kick',
    url: 'https://kick.com/',
    extraOrigins: ['https://web.kick.com/'],
    kickCookies: true,
  );
}

/// §699: the website sign-in page for a Multimedia
/// source, or null when that source signs in directly
/// (own server credential) or has no account sign-in.
({String name, String url})? streamingWebSessionTarget(StreamingSource source) {
  if (streamingSourceGuestOnly(source)) return null;
  if (source.isOwnServer) return null;
  final StreamingPreset preset = streamingPreset(source.kind);
  if (!streamingPresetOffersWebSession(preset) &&
      source.kind != StreamingSourceKind.custom &&
      source.kind != StreamingSourceKind.dev) {
    return null;
  }
  // §753 (Okami 2026-12-19 23:18 CST): YouTube sign-in
  // opened "Esta página no está disponible" — the
  // capture loaded the source base URL instead of
  // Google's login. Same Gallery process (§732/§745):
  // accounts.google.com with continue to the defined
  // m.youtube.com home (§721).
  if (source.kind == StreamingSourceKind.youtube) {
    return (
      name: source.name,
      url:
          'https://accounts.google.com/ServiceLogin'
          '?service=youtube&continue='
          '${Uri.encodeComponent('https://m.youtube.com/')}',
    );
  }
  final String base = source.baseUrl.trim();
  final Uri? uri = Uri.tryParse(base);
  final String url = (uri != null && uri.host.isNotEmpty)
      ? base
      : preset.defaultUrl;
  if (Uri.tryParse(url)?.host.isEmpty ?? true) return null;
  return (name: source.name, url: url);
}

/// §671: the search field opened by the magnifier next
/// to the sources button in Music/Video/Streaming.
/// Same shape everywhere; clear returns to New.
class MultimediaSearchBar extends StatelessWidget {
  const MultimediaSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: context.tr(hint),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            icon: const Icon(Icons.close),
            tooltip: context.tr('Clear search'),
            onPressed: onClear,
          ),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onSubmitted: onSubmitted,
      ),
    );
  }
}

/// §709 (Okami 2026-12-18): search is the yellow
/// bubble at the bottom, like Gallery — no magnifier
/// on top (corrects §698). Filled while a search is
/// active in this section/source; tapping toggles the
/// same search field/prompt as before.
class MultimediaSearchFab extends StatelessWidget {
  const MultimediaSearchFab({
    super.key,
    required this.active,
    required this.onPressed,
  });

  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'multimedia-search-fab',
      tooltip: context.tr('Search this source'),
      onPressed: onPressed,
      child: Icon(active ? Icons.search : Icons.search_outlined),
    );
  }
}

/// §677: Streaming video cards are rectangular 16:9
/// Feed cards — tablet 3 columns (4 was too many),
/// phone responsive (1 portrait, 2 landscape/small
/// tablet). Card height = 16:9 preview + author/action
/// rows, so the preview never squashes.
({int columns, double aspectRatio}) streamingCardGridLayout(
  double width, {
  int chosenColumns = 0,
}) {
  final int columns = chosenColumns > 0
      ? chosenColumns
      : width >= 900
      ? 3
      : width >= 560
      ? 2
      : 1;
  final double columnWidth = (width - 24 - (columns - 1) * 10) / columns;
  final double cardHeight = columnWidth * 9 / 16 + 118;
  return (columns: columns, aspectRatio: columnWidth / cardHeight);
}

/// §710: one icon per §708 menu section, shared by
/// the side-menu destinations (the chips above the
/// listing are gone — Okami 2026-12-18 23:50 CST).
IconData streamingMenuIcon(StreamingBrowseMode? mode) => switch (mode) {
  null => Icons.search,
  StreamingBrowseMode.newStreams => Icons.home,
  StreamingBrowseMode.popular => Icons.whatshot,
  StreamingBrowseMode.recommended => Icons.recommend_outlined,
  StreamingBrowseMode.random => Icons.shuffle,
  StreamingBrowseMode.categories => Icons.category_outlined,
  StreamingBrowseMode.genres => Icons.theater_comedy,
  StreamingBrowseMode.r34 => Icons.tag,
  StreamingBrowseMode.subscriptions => Icons.subscriptions_outlined,
  StreamingBrowseMode.follows => Icons.people_outline,
  StreamingBrowseMode.myCategories => Icons.folder_special_outlined,
  StreamingBrowseMode.clips => Icons.content_cut_outlined,
  StreamingBrowseMode.favourites => Icons.favorite_border,
  StreamingBrowseMode.status => Icons.playlist_play,
  StreamingBrowseMode.playlists => Icons.queue_music_outlined,
  StreamingBrowseMode.weekly => Icons.calendar_view_week_outlined,
  StreamingBrowseMode.watch2gether => Icons.groups_outlined,
  StreamingBrowseMode.profile => Icons.person_outline,
  StreamingBrowseMode.library => Icons.video_library_outlined,
  StreamingBrowseMode.bookmarks => Icons.bookmark_border,
  StreamingBrowseMode.watchLater => Icons.watch_later_outlined,
  StreamingBrowseMode.history => Icons.history,
  StreamingBrowseMode.events => Icons.event_outlined,
};

/// §710: a side-menu Streaming section. Loads the
/// last opened Streaming source (the one whose
/// family shaped the menu) and opens it straight on
/// that section — never a chip row.
/// §724 (Okami 2026-12-19 20:04 CST): Streaming is a
/// full mode like Gallery/Manga, with no Personal
/// source — entering the mode (Home) opens the last
/// selected source's Home. With no source added, an
/// honest Streaming empty state offers Add/Manage
/// streaming sources, never Multimedia/music copy.
class StreamingSectionPage extends StatefulWidget {
  const StreamingSectionPage({
    super.key,
    required this.mode,
    this.searchOpen = false,
    this.initialSearchQuery = '',
    this.sourceId,
  });

  final StreamingBrowseMode mode;
  final bool searchOpen;

  /// §1080: query + source chosen on the browser-style
  /// new tab; without [sourceId] the remembered Home
  /// source opens, as before.
  final String initialSearchQuery;
  final int? sourceId;

  @override
  State<StreamingSectionPage> createState() => _StreamingSectionPageState();
}

class _StreamingSectionPageState extends State<StreamingSectionPage> {
  late final StreamingSourcesRepository _repository =
      StreamingSourcesRepository(database: context.read<AppStorage>().sqlite);
  late Future<List<StreamingSource>> _future = _repository.all();

  void _reload() {
    if (mounted) {
      setState(() {
        _future = _repository.all();
      });
    }
  }

  Future<void> _addSource() async {
    final bool added = await showAddMultimediaSourceSheet(
      context,
      _repository,
      category: MultimediaSourceCategory.streaming,
      allowedCategories: streamingModeCategories,
    );
    if (added) _reload();
  }

  Future<void> _manageSources() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const MultimediaSourcesAdminPage(
          category: MultimediaSourceCategory.streaming,
          allowedCategories: streamingModeCategories,
        ),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return FutureBuilder<List<StreamingSource>>(
      future: _future,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }
        final StreamingSource? source =
            (widget.sourceId == null
                ? null
                : snapshot.data!
                      .where((s) => s.id == widget.sourceId)
                      .firstOrNull) ??
            streamingHomeSource(
              snapshot.data!,
              settings.activeStreamingSource.value,
              hideNsfw: settings.hideNsfwPublished.value,
            );
        if (source == null) {
          return Scaffold(
            appBar: AppBar(
              title: Text(context.tr('Streaming')),
              actions: const [
                MultimediaSourcesButton(
                  category: MultimediaSourceCategory.streaming,
                ),
              ],
            ),
            drawer: routerDrawerFor(context),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.live_tv, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      context.tr('No Streaming source yet'),
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr(
                        'Add a Streaming source and its Home '
                        'opens here, like Gallery and Manga.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _addSource,
                      icon: const Icon(Icons.add),
                      label: Text(
                        context.tr(MultimediaSourceCategory.streaming.addLabel),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _manageSources,
                      icon: const Icon(Icons.manage_accounts_outlined),
                      label: Text(
                        context.tr(
                          MultimediaSourceCategory.streaming.manageLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return StreamingSourceBrowsePage(
          source: source,
          initialMode: widget.mode,
          initialSearchOpen: widget.searchOpen,
          initialSearchQuery: widget.initialSearchQuery,
        );
      },
    );
  }
}

class StreamingSourceBrowsePage extends StatefulWidget {
  const StreamingSourceBrowsePage({
    super.key,
    required this.source,
    this.path,
    this.hideLive = false,
    this.channel,
    this.folderLevel = StreamingFolderLevel.series,
    this.title,
    this.initialMode = StreamingBrowseMode.newStreams,
    this.initialSearchOpen = false,
    this.initialSearchQuery = '',
  });

  /// §1080: query typed on the browser-style new tab.
  final String initialSearchQuery;

  final StreamingSource source;
  final String? path;

  /// §705: anime/hentai nesting level of this page —
  /// series cover folders, then season folders, then
  /// episode cards (manga §703 pattern). Other kinds
  /// ignore it.
  final StreamingFolderLevel folderLevel;

  /// Folder name (series/season/file folder) for the
  /// app bar; the source name stays the subtitle row's
  /// session label context.
  final String? title;

  /// §698: channel profile (artist tap): this channel's
  /// live stream + VODs/clips in its own source, never a
  /// Gallery tag search.
  final String? channel;

  /// §674: opened from Video — lives are Streaming-only.
  final bool hideLive;

  /// §710: section the side menu opened this source
  /// on (Home/Hot/Following/...), and whether Search
  /// arrives with its bar open.
  final StreamingBrowseMode initialMode;
  final bool initialSearchOpen;

  @override
  State<StreamingSourceBrowsePage> createState() =>
      _StreamingSourceBrowsePageState();
}

class _StreamingSourceBrowsePageState extends State<StreamingSourceBrowsePage> {
  // §665: the opened multimedia account, like a Gallery
  // account page inside Multimedia. Signing in swaps
  // this copy only; Gallery state never moves.
  late StreamingSource _source = widget.source;
  late StreamingBrowseMode _mode = widget.initialMode;
  // §671: search state belongs to this page (mode +
  // source + panel); another tab/panel keeps its own.
  late bool _searchOpen =
      widget.initialSearchOpen ||
      widget.initialSearchQuery.trim().isNotEmpty ||
      widget.initialMode == StreamingBrowseMode.genres;
  // §701: file-source search scope — current folder
  // by default, All folders when toggled.
  bool _searchAllFolders = false;
  late String _searchQuery = widget.initialSearchQuery.trim();
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialSearchQuery,
  );
  // §671 Gallery parity: sort order for this page only.
  bool _sortByTitle = false;
  // §721: top variant buttons (AniPM Anime/Episodes,
  // TikTok Friends/Favourites tabs, Twitch Videos/Clips).
  String _definedVariant = '';
  // §866: Picarto Home filter toggles (HAR
  // filter_params gaming/multistream/commissions;
  // Contenido adulto rides the app NSFW switch).
  final Set<String> _picartoFilters = {};
  // §1456: heart state this page confirmed, over the
  // entry's own reported state (Pony.fm is_favourited)
  // and the saved liked list.
  final Map<String, bool> _likeOverrides = {};
  // §1457: Pony.fm top tab (Songs/Albums/Playlists/
  // Artists/Favoritos) above the listing.
  late String _ponyFmTab = widget.initialMode == StreamingBrowseMode.favourites
      ? 'favourites'
      : 'songs';

  bool _entryLiked(StreamingEntry entry, List<String> liked) =>
      _likeOverrides[_likeKey(entry)] ??
      (liked.contains(_likeKey(entry)) || entry.liked);

  String get _sectionVariant =>
      _source.kind == StreamingSourceKind.picarto &&
          _mode == StreamingBrowseMode.newStreams
      ? _picartoFilters.join(',')
      : _definedVariant;
  late Future<List<StreamingEntry>> _future = _load();

  // §804: HentaiLa catalogue pagination — scrolling
  // near the end asks the next page of the same
  // listing (genre folder, Home/Hot, search) and
  // appends it; extras belong to one _future, so a
  // mode/search reload never mixes listings.
  int _cataloguePage = 1;
  bool _catalogueLoadingMore = false;
  bool _catalogueExhausted = false;
  List<StreamingEntry> _catalogueExtras = const [];
  Future<List<StreamingEntry>>? _catalogueExtrasFor;

  Map<String, String>? get _catalogueQuery =>
      _source.kind == StreamingSourceKind.hentaila &&
          widget.folderLevel == StreamingFolderLevel.series &&
          widget.channel == null
      ? hentaiLaCatalogueQueryFor(
          mode: _mode,
          path: widget.path,
          searchQuery: _searchQuery,
        )
      : null;

  // §835 (Okami 2026-12-20 22:26 CST: Hentai Haven
  // Home «se corta, no me deja seguir scrolleando»):
  // the same scroll pagination for Hentai Haven
  // listings (Home/Hot, genre, R34 term, search),
  // its /page/<n>/ form.
  String? get _hentaiHavenListingUrl =>
      _source.kind == StreamingSourceKind.hentaiHaven &&
          widget.folderLevel == StreamingFolderLevel.series &&
          widget.channel == null
      ? hentaiHavenListingUrlFor(
          source: _source,
          mode: _mode,
          path: widget.path,
          searchQuery: _searchQuery,
        )
      : null;

  // §854-§857: HAR sources paginate on scroll too
  // (Bilibili fresh_idx/offset/cursor, YouTube
  // continuation, TikTok cursor/pullType, Live
  // max_time) through the same defined-section call.
  // §1120: an opened HentaiDB Categories folder
  // (fluffy-hentaidb://categories/anime|r34|3d) or
  // its Home/Hot paginates on scroll; without this
  // the first page was the whole folder and scrolling
  // stopped loading new cards (Okami 2026-12-27
  // 18:11 CST, worst in R34).
  String? get _hentaiDbCategoryKind {
    if (_source.kind != StreamingSourceKind.hentaiDb) return null;
    final Uri? uri = widget.path == null ? null : Uri.tryParse(widget.path!);
    if (uri == null || uri.scheme != 'fluffy-hentaidb') return null;
    final String? kind = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .lastOrNull;
    return const {'anime', 'r34', '3d'}.contains(kind) ? kind : null;
  }

  bool get _hentaiDbPaginates =>
      _source.kind == StreamingSourceKind.hentaiDb &&
      widget.channel == null &&
      _searchQuery.trim().isEmpty &&
      (_hentaiDbCategoryKind != null ||
          (widget.path == null &&
              (_mode == StreamingBrowseMode.newStreams ||
                  _mode == StreamingBrowseMode.popular)));

  bool get _harSourcePaginates =>
      _hentaiDbPaginates ||
      ((_source.kind == StreamingSourceKind.bilibili ||
                  _source.kind == StreamingSourceKind.youtube ||
                  _source.kind == StreamingSourceKind.tiktok ||
                  // §865-§866: Picarto explore paginates
                  // page=<n> (Home/Following/Clips).
                  (_source.kind == StreamingSourceKind.picarto &&
                      _definedVariant != 'manageFollows') ||
                  // §868: AnimeOnsen Home index paginates
                  // start/limit=30 on scroll.
                  (_source.kind == StreamingSourceKind.animeonsen &&
                      _mode == StreamingBrowseMode.newStreams) ||
                  // §1099: Hanimu Home/Hot paginate the
                  // catalogue by offset on scroll; without
                  // this the grouped first page (60 episodes
                  // collapsing to a handful of series) was
                  // the whole Home — cut short (Okami
                  // 2026-12-27 02:13 CST).
                  (_source.kind == StreamingSourceKind.hanimu &&
                      (_mode == StreamingBrowseMode.newStreams ||
                          _mode == StreamingBrowseMode.popular)) ||
                  // §1422: Pony.fm Home/Hot paginate
                  // ?page=<n> (HAR page 2).
                  (_source.kind == StreamingSourceKind.ponyFm &&
                      // §1457: only Songs paginates; Albums/
                      // Playlists/Artists/Favoritos tabs must
                      // never append Home songs on scroll.
                      _ponyFmTab == 'songs' &&
                      (_mode == StreamingBrowseMode.newStreams ||
                          _mode == StreamingBrowseMode.popular))) ||
              // §859: Anikoto rooms paginate ?page=<n>.
              (_source.kind == StreamingSourceKind.anikoto &&
                  _mode == StreamingBrowseMode.watch2gether)) &&
          widget.channel == null &&
          widget.path == null &&
          _searchQuery.trim().isEmpty &&
          const {
            StreamingBrowseMode.newStreams,
            StreamingBrowseMode.popular,
            StreamingBrowseMode.follows,
            StreamingBrowseMode.favourites,
            StreamingBrowseMode.watchLater,
            StreamingBrowseMode.playlists,
            StreamingBrowseMode.history,
            StreamingBrowseMode.profile,
            StreamingBrowseMode.categories,
            StreamingBrowseMode.events,
            StreamingBrowseMode.watch2gether,
            StreamingBrowseMode.clips,
          }.contains(_mode);

  Future<void> _loadMoreCatalogue() async {
    final Map<String, String>? query = _catalogueQuery;
    final String? listingUrl = _hentaiHavenListingUrl;
    if ((query == null && listingUrl == null && !_harSourcePaginates) ||
        _catalogueLoadingMore ||
        _catalogueExhausted) {
      return;
    }
    final Future<List<StreamingEntry>> forFuture = _future;
    if (_catalogueExtrasFor != forFuture) {
      _catalogueExtrasFor = forFuture;
      _catalogueExtras = const [];
      _cataloguePage = 1;
      _catalogueExhausted = false;
    }
    _catalogueLoadingMore = true;
    try {
      final int next = _cataloguePage + 1;
      final List<StreamingEntry> raw = query != null
          ? await browseHentaiLaCataloguePage(_source, query: query, page: next)
          : listingUrl != null
          ? await browseHentaiHavenListingPage(
              _source,
              listingUrl: listingUrl,
              page: next,
            )
          : _hentaiDbPaginates
          ? await browseHentaiDbListingPage(
              _source,
              path: widget.path,
              popular: _mode == StreamingBrowseMode.popular,
              page: next,
            )
          : await browseStreamingDefinedSection(
              _source,
              _mode,
              nsfwAllowed: !nsfwHiddenSwitch.value,
              variant: _sectionVariant,
              page: next,
            );
      if (!mounted || _catalogueExtrasFor != _future) return;
      final List<StreamingEntry> folders = await _folderLevelEntries(raw);
      if (!mounted || _catalogueExtrasFor != _future) return;
      // §835: duplicates against the first page count
      // too — a listing that answers page 1 forever
      // must stop asking, not scroll endlessly.
      List<StreamingEntry> initial = const [];
      try {
        initial = await forFuture;
      } on Object {
        initial = const [];
      }
      if (!mounted || _catalogueExtrasFor != _future) return;
      final Set<String> seen = {
        for (final StreamingEntry e in initial) e.url,
        for (final StreamingEntry e in _catalogueExtras) e.url,
      };
      final List<StreamingEntry> fresh = [
        for (final StreamingEntry e in folders)
          if (seen.add(e.url)) e,
      ];
      setState(() {
        _cataloguePage = next;
        _catalogueExtras = [..._catalogueExtras, ...fresh];
        // A short/empty page ends the listing; a full
        // page of duplicates means it looped.
        _catalogueExhausted = raw.isEmpty || fresh.isEmpty;
      });
    } on Object {
      // Keep what is loaded; scrolling again retries.
      if (mounted) setState(() => _catalogueExhausted = false);
    } finally {
      _catalogueLoadingMore = false;
    }
  }

  /// §705: raw listing transformed to this page's
  /// folder level for anime/hentai kinds.
  Future<List<StreamingEntry>> _load() async {
    final List<StreamingEntry> raw = await _loadRaw();
    return _folderLevelEntries(raw);
  }

  Future<List<StreamingEntry>> _loadRaw() async {
    if (widget.channel != null) {
      return browseStreamingChannel(_source, widget.channel!);
    }
    if ((widget.path ?? '').startsWith('fluffy-playlist://')) {
      final String name = Uri.decodeQueryComponent(
        widget.path!.substring('fluffy-playlist://'.length),
      );
      final List<PlaylistItem> items = await PlaylistRepository(
        database: context.read<AppStorage>().sqlite,
      ).allItems();
      return [
        for (final PlaylistItem item in items)
          if (item.isStreaming && item.tags.contains('playlist:$name'))
            StreamingEntry(
              title: item.title,
              url: item.url,
              mediaKind: item.mediaKind,
              thumbnailUrl: item.thumbnailUrl,
              nsfw: item.nsfw,
            ),
      ];
    }
    // §778: a Mis Listas / Status list folder filters
    // the local saved entries, guest included.
    if ((widget.path ?? '').startsWith('fluffy-status://')) {
      return _statusEntries();
    }
    // §855: YouTube Watch Later signed in is the
    // account VLWL playlist (HAR), not only local
    // copies; guest keeps the local section.
    if (_mode == StreamingBrowseMode.watchLater &&
        _source.kind == StreamingSourceKind.youtube &&
        _source.isSignedIn) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
      );
    }
    if (_mode == StreamingBrowseMode.bookmarks ||
        _mode == StreamingBrowseMode.watchLater) {
      return _personalEntries(
        watchLater: _mode == StreamingBrowseMode.watchLater,
      );
    }
    // §756: a TikTok Live category folder opens its
    // real subcategory tree / lives, not the generic
    // single-entry browse.
    if (_source.kind == StreamingSourceKind.tiktok &&
        tiktokIsLive(_source) &&
        (widget.path ?? '').contains('tiktok.com/live/')) {
      return browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.categories,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        urlOverride: widget.path,
      );
    }
    // §801 (Okami 2026-12-20: «Todas las categorias en
    // picarto dan el mismo resultado»): an opened Picarto
    // category folder carries category_name; it must list
    // that category's lives, not the unfiltered Home list
    // the generic folder browse returned.
    if (_source.kind == StreamingSourceKind.picarto &&
        (widget.path ?? '').contains('category_name=')) {
      return browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.categories,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        urlOverride: widget.path,
      );
    }
    // §792/§796: an opened Bilibili category or
    // favourite folder lists its videos via the JSON
    // API, not the generic single-entry browse.
    if (_source.kind == StreamingSourceKind.bilibili &&
        ((widget.path ?? '').contains('bilibili.com/c/') ||
            (widget.path ?? '').contains('favlist'))) {
      return browseStreamingDefinedSection(
        _source,
        (widget.path ?? '').contains('favlist')
            ? StreamingBrowseMode.playlists
            : StreamingBrowseMode.categories,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        urlOverride: widget.path,
      );
    }
    // §795/§796: Bilibili Favourites/Profile are the
    // account's, signed in — not empty local / one
    // generic card. Playlists merge in _playlistEntries.
    if (_source.kind == StreamingSourceKind.bilibili &&
        _source.isSignedIn &&
        (_mode == StreamingBrowseMode.favourites ||
            _mode == StreamingBrowseMode.profile)) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
      );
    }
    // §1457: Pony.fm top tabs load their own HAR
    // section (Albums/Playlists/Artists folders,
    // Favoritos account list); Songs keeps Home/Hot.
    if (_source.kind == StreamingSourceKind.ponyFm &&
        widget.path == null &&
        widget.channel == null &&
        _searchQuery.trim().isEmpty &&
        _ponyFmTab != 'songs') {
      return browsePonyFmTab(_source, _ponyFmTab);
    }
    // §1097: Hanimu Favourites is the account liked
    // list (guest gets the sign-in + Bookmarks
    // notice, never local likes in disguise) and
    // Profile is /api/me with its counts; both read
    // the defined section instead of the local/
    // generic-card fallbacks below.
    if ((_source.kind == StreamingSourceKind.hanimu ||
            // §1422: Pony.fm Favourites/Profile are the
            // account's; guest gets the sign-in notice.
            _source.kind == StreamingSourceKind.ponyFm) &&
        (_mode == StreamingBrowseMode.favourites ||
            _mode == StreamingBrowseMode.profile) &&
        widget.path == null &&
        _searchQuery.trim().isEmpty) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
      );
    }
    // §721 defined sections (Okami 2026-12-19).
    // §856: TikTok Favourites tabs have HAR routes
    // now (repost/collect/favorite item_list).
    if (_mode == StreamingBrowseMode.favourites &&
        _source.kind == StreamingSourceKind.tiktok &&
        !tiktokIsLive(_source)) {
      if (!_source.isSignedIn) {
        return Future.error(
          StateError(
            'TikTok Favourites (Compartidos / Favoritos / '
            'Me gusta) needs your website session. Sign '
            'in on TikTok inside FluffyHoofs.',
          ),
        );
      }
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        variant: _definedVariant,
      );
    }
    // §781: Playlists merges local + account lists
    // (see _playlistEntries), never account-only.
    if ((_mode == StreamingBrowseMode.favourites ||
            _mode == StreamingBrowseMode.status) &&
        _source.isSignedIn &&
        streamingDefinedSectionUrl(_source, _mode) != null &&
        _source.kind != StreamingSourceKind.anipm) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        variant: _definedVariant,
      );
    }
    // §842 (Okami 2026-12-21 09:01–09:02 CST):
    // searching inside Categories / My Categories
    // shows categories filtered by the term/tag,
    // never streams. Local My Categories (Picarto /
    // TikTok) filter their personal folders here.
    if ((_mode == StreamingBrowseMode.categories ||
            _mode == StreamingBrowseMode.myCategories) &&
        _searchQuery.trim().isNotEmpty &&
        widget.path == null) {
      final bool my =
          _mode == StreamingBrowseMode.myCategories ||
          _definedVariant == 'myCategories';
      if (my &&
          (_source.kind == StreamingSourceKind.picarto ||
              _source.kind == StreamingSourceKind.tiktok)) {
        final List<StreamingEntry> personal = await _universalSectionEntries();
        return [
          for (final StreamingEntry e in _categoryFolders(personal))
            if (streamingCategoryMatchesQuery(e, _searchQuery)) e,
        ];
      }
      return searchStreamingCategories(_source, _searchQuery, myCategories: my);
    }
    // §749: My Categories is a top button inside
    // Categories now (legacy drawer mode still works).
    if ((_mode == StreamingBrowseMode.categories &&
            _definedVariant == 'myCategories') ||
        _mode == StreamingBrowseMode.myCategories) {
      if (_source.kind == StreamingSourceKind.picarto ||
          _source.kind == StreamingSourceKind.tiktok) {
        // Local My Categories (no follow-categories
        // route on the source): personal copies grouped.
        final List<StreamingEntry> personal = await _universalSectionEntries();
        return _categoryFolders(personal);
      }
      return browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.myCategories,
        nsfwAllowed: !nsfwHiddenSwitch.value,
      );
    }
    if (_mode != StreamingBrowseMode.bookmarks &&
        _mode != StreamingBrowseMode.watchLater &&
        _mode != StreamingBrowseMode.subscriptions &&
        _mode != StreamingBrowseMode.favourites &&
        _mode != StreamingBrowseMode.status &&
        _mode != StreamingBrowseMode.playlists &&
        _mode != StreamingBrowseMode.profile &&
        _mode != StreamingBrowseMode.genres &&
        streamingMenuFor(_source).any((item) => item.mode == _mode) &&
        _searchQuery.trim().isEmpty &&
        widget.path == null) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
        variant: _sectionVariant,
        urlOverride: switch ((_source.kind, _definedVariant)) {
          (StreamingSourceKind.anipm, 'episodes') => 'https://anipm.pk/latest',
          (StreamingSourceKind.tiktok, 'friends') =>
            'https://www.tiktok.com/friends',
          _ => null,
        },
      );
    }
    // §706 universal anime/hentai sections, local and
    // honest: Favourites = liked personal copies +
    // liked home series; Status = personal copies
    // tagged status:*; Playlists = personal copies
    // (Hanime playlist:<id> search opens a real one).
    if (_mode == StreamingBrowseMode.favourites ||
        _mode == StreamingBrowseMode.status ||
        _mode == StreamingBrowseMode.playlists ||
        _mode == StreamingBrowseMode.subscriptions) {
      return _universalSectionEntries();
    }
    // §708 menu sections. Verified/local only:
    // Categories/My Categories group the real listing
    // (or local copies) by their category; Clips keeps
    // clip entries of the listing; Random shuffles the
    // home listing; Recommended is the home feed;
    // R34 searches Hentai Haven for r34; Profile is
    // the signed-in account (or sign-in). Weekly,
    // Watch2gether and Hot without a verified popular
    // route stay honest pending-HAR states.
    if (_mode == StreamingBrowseMode.popular &&
        !streamingKindHasPopularRoute(_source.kind)) {
      const String section = 'Hot';
      return Future.error(
        StateError(
          '$section on ${_source.name} needs a verified '
          'route first (a sanitized HAR of that section). '
          'Nothing is faked meanwhile.',
        ),
      );
    }
    if (_mode == StreamingBrowseMode.follows && !_source.isSignedIn) {
      return Future.error(
        StateError(
          'Sign in on ${_source.name} to see Following. '
          'Subscriptions keeps your local creators '
          'without an account.',
        ),
      );
    }
    // §855/§856: YouTube/TikTok Profile signed in is
    // the account section (feed/you, own @), never
    // only the generic account card.
    if (_mode == StreamingBrowseMode.profile &&
        _source.isSignedIn &&
        (_source.kind == StreamingSourceKind.youtube ||
            _source.kind == StreamingSourceKind.tiktok)) {
      return browseStreamingDefinedSection(
        _source,
        _mode,
        nsfwAllowed: !nsfwHiddenSwitch.value,
      );
    }
    if (_mode == StreamingBrowseMode.profile) {
      return Future.value([
        StreamingEntry(
          title: _source.username.trim().isEmpty
              ? _source.name
              : _source.username.trim(),
          url: _source.baseUrl,
          author: _source.name,
          category: streamingSessionLabel(_source),
          needsSignIn: !_source.isSignedIn,
          nsfw: _source.nsfw,
        ),
      ]);
    }
    // §797: searching inside Twitch Videos/Clips
    // filters by tag/category in that section, never
    // the general channel Search.
    if (_source.kind == StreamingSourceKind.twitch &&
        _mode == StreamingBrowseMode.clips &&
        _searchQuery.trim().isNotEmpty) {
      return searchTwitchVideosClips(
        _source,
        _searchQuery,
        videos: _definedVariant == 'videos',
      );
    }
    if (_mode == StreamingBrowseMode.categories ||
        _mode == StreamingBrowseMode.myCategories ||
        _mode == StreamingBrowseMode.clips ||
        _mode == StreamingBrowseMode.random ||
        _mode == StreamingBrowseMode.recommended ||
        _mode == StreamingBrowseMode.r34) {
      return _menuSectionEntries();
    }
    if (_usesSeriesFolders &&
        widget.folderLevel != StreamingFolderLevel.series &&
        _searchQuery.trim().isEmpty) {
      return _seriesEpisodesRaw();
    }
    if (_searchQuery.trim().isNotEmpty &&
        (_mode == StreamingBrowseMode.newStreams ||
            _mode == StreamingBrowseMode.genres ||
            _mode == StreamingBrowseMode.popular)) {
      return searchStreamingSource(
        _source,
        _searchQuery,
        // §748: AniPM Episodes variant searches episodes.
        path:
            _source.kind == StreamingSourceKind.anipm &&
                _definedVariant == 'episodes'
            ? 'episodes'
            : _searchAllFolders
            ? null
            : widget.path,
      );
    }
    return browseStreamingSource(
      _source,
      path: switch (_mode) {
        StreamingBrowseMode.follows => 'follows',
        StreamingBrowseMode.library => 'library',
        StreamingBrowseMode.popular => 'popular',
        _ => widget.path,
      },
    );
  }

  bool get _usesSeriesFolders =>
      streamingKindUsesSeriesFolders(_source.kind) &&
      widget.channel == null &&
      _mode != StreamingBrowseMode.bookmarks &&
      _mode != StreamingBrowseMode.watchLater &&
      // §859-§861: rooms and Weekly cards are already
      // their own entries, never regrouped as series.
      _mode != StreamingBrowseMode.watch2gether &&
      _mode != StreamingBrowseMode.weekly;

  String get _groupOrigin => _searchQuery.trim().isNotEmpty
      ? 'search'
      : _mode == StreamingBrowseMode.follows
      ? 'follows'
      : _mode == StreamingBrowseMode.popular
      ? 'popular'
      : 'home';

  /// §705: series → seasons → episodes. Level 1 groups
  /// flat episodes (hentai listings, anime latest
  /// episodes) into series cover folders; a series page
  /// groups its episodes into season folders; a season
  /// page lists that season's episode cards. Anivexa is
  /// one anime by AniList ID, so its home is seasons.
  Future<List<StreamingEntry>> _folderLevelEntries(
    List<StreamingEntry> raw,
  ) async {
    // §748: Profile is the account card, never a
    // series folder ("okamiarata, 1 episode", Okami
    // 2026-12-19 23:04 CST); guest asks sign-in.
    if (!_usesSeriesFolders || _mode == StreamingBrowseMode.profile) {
      return raw;
    }
    // §782: an opened Hanime category lists its real
    // videos, never grouped into a «Season 1» folder.
    if (_source.kind == StreamingSourceKind.hanime &&
        streamingIsCategoryFolderUrl(widget.path ?? '')) {
      return raw;
    }
    // §1108: HentaiDB Categories paints its three kind
    // folders as they arrive, and an opened kind lists
    // only that kind — Anime H series folders open
    // their episodes (§1071), R34/3D cards play direct,
    // never regrouped into a title group whose origin
    // was the mixed Home.
    if (_source.kind == StreamingSourceKind.hentaiDb &&
        (_mode == StreamingBrowseMode.categories ||
            (widget.path ?? '').startsWith('fluffy-hentaidb://categories/'))) {
      return raw;
    }
    final bool searching = _searchQuery.trim().isNotEmpty;
    // §1097/§1100: Hanimu listings already arrive
    // grouped by the catalogue client — series cover
    // folders plus standalone episodes (series: null,
    // e.g. «Aoi Kokuhaku» inside a Categories tag).
    // Regrouping here turned a standalone episode into
    // a title group folder whose origin was recorded
    // as Home, so opening it regrouped the Home listing
    // and errored «answered without episodes for this
    // series in that listing» (Okami 2026-12-27 02:16
    // CST). A series-level or searching Hanimu listing
    // paints as it arrived: folders open their series,
    // standalone episodes play. Random/Favourites/
    // History and an opened account/public playlist are
    // specific episodes, listed flat for the same
    // reason — grouping would hide which episode was
    // liked/watched/saved.
    if (_source.kind == StreamingSourceKind.hanimu &&
        (widget.folderLevel == StreamingFolderLevel.series ||
            searching ||
            _mode == StreamingBrowseMode.random ||
            _mode == StreamingBrowseMode.favourites ||
            _mode == StreamingBrowseMode.history ||
            (widget.path ?? '').startsWith('fluffy-hanimu://playlist/') ||
            (widget.path ?? '').startsWith(
              'fluffy-hanimu://public-playlist',
            ))) {
      return raw;
    }
    if (widget.folderLevel == StreamingFolderLevel.series || searching) {
      if (_source.kind == StreamingSourceKind.anivexa && !searching) {
        return streamingSeasonFolders(
          raw,
          pathFor: (label) => streamingGroupPath(
            origin: 'anivexa',
            key: _source.username.trim(),
            season: label,
          ),
        );
      }
      return streamingSeriesFolders(
        raw,
        kind: _source.kind,
        internalPathFor: (key) => streamingGroupPath(
          origin: _groupOrigin,
          key: key,
          query: _searchQuery.trim(),
        ),
      );
    }
    // Seasons/episodes: raw is this series' episodes
    // (fetched by _loadRaw from the series page or by
    // regrouping the origin listing).
    final String path = widget.path ?? '';
    final String season = streamingIsGroupPath(path)
        ? streamingGroupPathParams(path)['season'] ?? ''
        : Uri.tryParse(path)?.fragment.startsWith('fluffy-season=') ?? false
        ? Uri.decodeQueryComponent(
            Uri.parse(path).fragment.substring('fluffy-season='.length),
          )
        : '';
    if (widget.folderLevel == StreamingFolderLevel.episodes) {
      return streamingEpisodesInSeason(raw, season);
    }
    return streamingSeasonFolders(
      raw,
      pathFor: (label) => streamingIsGroupPath(path)
          ? streamingGroupPath(
              origin: streamingGroupPathParams(path)['origin'] ?? 'home',
              key: streamingGroupPathParams(path)['key'] ?? '',
              query: streamingGroupPathParams(path)['query'] ?? '',
              season: label,
            )
          : '$path#fluffy-season=${Uri.encodeQueryComponent(label)}',
    );
  }

  /// §705: raw episodes behind a season/episode page —
  /// the series page itself for anime, or the origin
  /// listing regrouped by series key for hentai.
  Future<List<StreamingEntry>> _seriesEpisodesRaw() async {
    final String path = widget.path ?? '';
    if (_source.kind == StreamingSourceKind.anivexa) {
      return browseStreamingSource(_source);
    }
    if (streamingIsGroupPath(path)) {
      final Map<String, String> params = streamingGroupPathParams(path);
      final String key = params['key'] ?? '';
      // §745/§746: HentaiLa resolves its episodes from
      // the series media page, never by regrouping a
      // listing that may not contain it anymore — and
      // without refetching that origin listing first:
      // Search already plays (Okami 2026-12-19 22:52
      // CST), so Home/Categories must reach the same
      // resolution even if the origin listing fails.
      if (_source.kind == StreamingSourceKind.hentaila) {
        return fetchHentaiLaSeriesEpisodes(_source, key);
      }
      // §1100: a Hanimu title group folder can only be
      // a leftover from before listings passed through
      // (or a Status row saved from one). Resolve it
      // through the catalogue search for that title —
      // a standalone episode answers flat, a series
      // answers its folder, whose episodes load from
      // the series route — never by regrouping Home.
      if (_source.kind == StreamingSourceKind.hanimu) {
        final List<StreamingEntry> found = await searchStreamingSource(
          _source,
          key,
        );
        final List<StreamingEntry> episodes = [
          for (final StreamingEntry entry in found)
            if (!entry.isFolder && streamingSeriesKey(entry) == key) entry,
        ];
        if (episodes.isNotEmpty) return episodes;
        for (final StreamingEntry entry in found) {
          if (entry.isFolder &&
              entry.url.startsWith('fluffy-hanimu://series/') &&
              streamingSeriesKey(entry) == key) {
            return browseStreamingSource(_source, path: entry.url);
          }
        }
        throw StateError(
          'Hanimu answered without episodes for this '
          'series. Search the series name to regroup it.',
        );
      }
      final List<StreamingEntry> listing = switch (params['origin']) {
        'search' => await searchStreamingSource(_source, params['query'] ?? ''),
        'follows' => await browseStreamingSource(_source, path: 'follows'),
        'popular' => await browseStreamingSource(_source, path: 'popular'),
        _ => await browseStreamingSource(_source),
      };
      final List<StreamingEntry> episodes = [
        for (final StreamingEntry entry in listing)
          if (!entry.isFolder && streamingSeriesKey(entry) == key) entry,
      ];
      if (episodes.isEmpty) {
        throw StateError(
          '${_source.name} answered without episodes for '
          'this series in that listing. Search the series '
          'name to regroup it.',
        );
      }
      return episodes;
    }
    // Anime series page; strip the season fragment.
    final String seriesPath = path.split('#').first;
    return browseStreamingSource(_source, path: seriesPath);
  }

  /// §665: Bookmarks/Watch Later are the personal copies
  /// sent from this account — local, honest, and empty
  /// until something is sent to the personal folder.
  Future<List<StreamingEntry>> _personalEntries({
    required bool watchLater,
  }) async {
    final List<PlaylistItem> items = await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).allItems();
    final String host = Uri.tryParse(_source.baseUrl)?.host ?? '';
    return [
      for (final PlaylistItem item in items)
        if (item.isStreaming &&
            item.watchLater == watchLater &&
            // §824: Bookmarks lists bookmark saves only,
            // never every personal copy.
            (watchLater || item.tags.contains('bookmark')) &&
            (host.isEmpty || item.sourceHost == host) &&
            playlistItemMatches(item, _searchQuery))
          StreamingEntry(
            title: item.title,
            url: item.url,
            mediaKind: item.mediaKind,
            thumbnailUrl: item.thumbnailUrl,
            nsfw: item.nsfw,
            category:
                item.tags
                    .where((tag) => tag.startsWith('status:'))
                    .map(
                      (tag) =>
                          StreamingWatchStatus.values
                              .where((status) => status.tag == tag)
                              .map((status) => status.label)
                              .firstOrNull ??
                          '',
                    )
                    .firstOrNull ??
                '',
          ),
    ];
  }

  /// §778 (Okami 2026-12-20 00:56 CST: HentaiLa guest
  /// «No hay nada en playlists»): the highlighted
  /// section is Status / Mis Listas — HentaiLa has no
  /// Playlist — and it was a bare empty state because
  /// no menu ever offered setting a status. Status now
  /// always shows its local lists (Todo / Viendo / Por
  /// Ver / Completado / Pausado / Descartado on
  /// HentaiLa) with counts, plus everything saved;
  /// opening a list filters it. Saved entries rebuild
  /// from the status rows too, so a status kept only
  /// there still shows.
  Future<List<StreamingEntry>> _statusEntries() async {
    final List<PlaylistItem> items = await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).allItems();
    final Settings settings = context.read<Settings>();
    final String host = Uri.tryParse(_source.baseUrl)?.host ?? '';
    final Map<String, (StreamingEntry, StreamingWatchStatus)> saved = {};
    StreamingWatchStatus? statusOf(String tag) {
      for (final StreamingWatchStatus status in StreamingWatchStatus.values) {
        if (status.tag == tag) return status;
      }
      return null;
    }

    for (final PlaylistItem item in items) {
      if (!item.isStreaming ||
          (host.isNotEmpty && item.sourceHost != host) ||
          !playlistItemMatches(item, _searchQuery)) {
        continue;
      }
      final StreamingWatchStatus? status = item.tags
          .map(statusOf)
          .whereType<StreamingWatchStatus>()
          .firstOrNull;
      if (status == null) continue;
      saved[item.url] = (
        StreamingEntry(
          title: item.title,
          url: item.url,
          mediaKind: item.mediaKind,
          thumbnailUrl: item.thumbnailUrl,
          nsfw: item.nsfw,
          author: _source.name,
          category: status.label,
        ),
        status,
      );
    }
    for (final String row in settings.seriesWatchStatuses.value) {
      final List<String> parts = row.split('|');
      if (parts.length < 3 || (host.isNotEmpty && parts[1] != host)) {
        continue;
      }
      final StreamingWatchStatus? status = StreamingWatchStatus.values
          .where((value) => value.name == parts[0])
          .firstOrNull;
      final String url = parts.sublist(2).join('|');
      if (status == null || url.isEmpty || saved.containsKey(url)) continue;
      final String key = streamingGroupPathParams(url)['key'] ?? '';
      final Uri? uri = Uri.tryParse(url);
      final String slug =
          uri?.pathSegments
              .where((segment) => segment.isNotEmpty)
              .lastOrNull
              ?.replaceAll('-', ' ')
              .trim() ??
          '';
      final String title = key.isNotEmpty
          ? key
          : slug.isEmpty
          ? _source.name
          : slug;
      if (_searchQuery.trim().isNotEmpty &&
          !title.toLowerCase().contains(_searchQuery.trim().toLowerCase())) {
        continue;
      }
      saved[url] = (
        StreamingEntry(
          title: title,
          url: url,
          nsfw: _source.nsfw,
          author: _source.name,
          category: status.label,
        ),
        status,
      );
    }
    final Map<StreamingWatchStatus, int> counts = {};
    for (final (_, StreamingWatchStatus status) in saved.values) {
      counts[status] = (counts[status] ?? 0) + 1;
    }
    final String path = widget.path ?? '';
    if (path.startsWith('fluffy-status://')) {
      final String wanted = path.substring('fluffy-status://'.length);
      return [
        for (final (StreamingEntry entry, StreamingWatchStatus status)
            in saved.values)
          if (wanted == 'all' || status.name == wanted) entry,
      ];
    }
    return [
      ...streamingStatusFolders(_source, counts: counts),
      for (final (StreamingEntry entry, _) in saved.values) entry,
    ];
  }

  /// §781 (Okami 2026-12-20 01:01 CST): playlists can
  /// be created new locally on every anime/hentai
  /// source and sync with the account where the source
  /// has them. Signed in on a source with a defined
  /// account route (Hentai Haven lists, YouTube
  /// library), account lists merge beside the local
  /// folders; an account failure keeps the local lists
  /// visible instead of erroring the whole section.
  /// AniPM folders have no verified read route yet, so
  /// its playlists stay local — never faked as synced.
  Future<List<StreamingEntry>> _playlistEntries(
    List<StreamingEntry> personal,
  ) async {
    final Settings settings = context.read<Settings>();
    final List<StreamingEntry> local = streamingLocalPlaylistFolders(
      settings.streamingLocalPlaylists.value,
      _source,
    );
    List<StreamingEntry> account = const [];
    if (_source.isSignedIn &&
        streamingDefinedSectionUrl(_source, StreamingBrowseMode.playlists) !=
            null &&
        _source.kind != StreamingSourceKind.anipm) {
      try {
        account = await browseStreamingDefinedSection(
          _source,
          StreamingBrowseMode.playlists,
          nsfwAllowed: !nsfwHiddenSwitch.value,
        );
      } on Object {
        account = const [];
      }
    }
    return [...streamingMergePlaylistFolders(local, account), ...personal];
  }

  Future<List<StreamingEntry>> _universalSectionEntries() async {
    final List<PlaylistItem> items = await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).allItems();
    final String host = Uri.tryParse(_source.baseUrl)?.host ?? '';
    final Settings settings = context.read<Settings>();
    final List<StreamingEntry> personal = [
      for (final PlaylistItem item in items)
        if (item.isStreaming &&
            (host.isEmpty || item.sourceHost == host) &&
            // §824: bookmark saves stay in Bookmarks,
            // out of Playlist, unless also filed into a
            // named playlist.
            (_mode != StreamingBrowseMode.playlists ||
                !streamingItemIsBookmarkOnly(item.tags)) &&
            playlistItemMatches(item, _searchQuery))
          StreamingEntry(
            title: item.title,
            url: item.url,
            mediaKind: item.mediaKind,
            thumbnailUrl: item.thumbnailUrl,
            nsfw: item.nsfw,
            category: switch (_mode) {
              StreamingBrowseMode.status =>
                item.tags
                        .where((tag) => tag.startsWith('status:'))
                        .map(
                          (tag) =>
                              StreamingWatchStatus.values
                                  .where((status) => status.tag == tag)
                                  .map((status) => status.label)
                                  .firstOrNull ??
                              '',
                        )
                        .firstOrNull ??
                    '',
              // §749: local My Categories groups personal
              // copies by their saved category tag, never
              // repeats Following.
              _ =>
                item.tags
                        .where(
                          (tag) => !tag.contains(':') && tag.trim().isNotEmpty,
                        )
                        .firstOrNull ??
                    '',
            },
          ),
    ];
    if (_mode == StreamingBrowseMode.status) {
      return _statusEntries();
    }
    if (_mode == StreamingBrowseMode.playlists) {
      return _playlistEntries(personal);
    }
    return switch (_mode) {
      // §748: Playlist shows local folders (guest too)
      // plus personal copies; create via app-bar +.
      // §781: handled by _playlistEntries above.
      StreamingBrowseMode.playlists => personal,
      StreamingBrowseMode.subscriptions => personal,
      // Favourites: liked personal copies plus liked
      // series from the current home listing.
      _ => () async {
        final Set<String> liked = settings.likedStreamingEntries.value.toSet();
        final Map<String, StreamingEntry> byUrl = {
          for (final StreamingEntry entry in personal)
            if (liked.contains(_likeKey(entry))) entry.url: entry,
        };
        try {
          for (final StreamingEntry entry in await browseStreamingSource(
            _source,
          )) {
            if (liked.contains(_likeKey(entry))) {
              byUrl.putIfAbsent(entry.url, () => entry);
            }
          }
        } on Object {
          // Local favourites still show offline.
        }
        // §748 (Okami 2026-12-19 23:02 CST: AniPM guest
        // Favourites empty despite hearts): a liked
        // entry from Search/Categories is not in the
        // home listing, so it never showed. Liked keys
        // are URLs — rebuild those entries directly;
        // guest likes are local and visible without a
        // session, syncing up on sign-in where defined.
        for (final String key in liked) {
          final Uri? uri = Uri.tryParse(key);
          if (uri == null || uri.host.isEmpty) continue;
          if (host.isNotEmpty &&
              uri.host != host &&
              !uri.host.endsWith('.$host') &&
              !host.endsWith('.${uri.host}')) {
            continue;
          }
          byUrl.putIfAbsent(
            key,
            () => StreamingEntry(
              title: () {
                final String slug =
                    uri.pathSegments
                        .where((segment) => segment.isNotEmpty)
                        .lastOrNull
                        ?.replaceAll('-', ' ')
                        .trim() ??
                    '';
                return slug.isEmpty ? _source.name : slug;
              }(),
              url: key,
              isFolder: streamingIsCategoryFolderUrl(key)
                  ? false
                  : !key.contains('?ep=') && !key.contains('/episode-'),
              author: _source.name,
              nsfw: _source.nsfw,
            ),
          );
        }
        return byUrl.values.toList();
      }(),
    };
  }

  /// §708: Categories / My Categories / Clips /
  /// Random / Recommended / R34 from the real home
  /// listing (My Categories from local copies).
  Future<List<StreamingEntry>> _menuSectionEntries() async {
    if (_mode == StreamingBrowseMode.r34) {
      // §835 (Okami 2026-12-20 22:31 CST: «R34 no
      // carga bien sus secciones»): R34 is its defined
      // section (Categories/Tags/Top artists + root
      // videos), never a text search for «r34» that
      // answered the latest listing.
      return browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.r34,
        nsfwAllowed: true,
      );
    }
    if (_mode == StreamingBrowseMode.myCategories) {
      final List<StreamingEntry> personal = await _universalSectionEntries();
      return _categoryFolders(personal);
    }
    final List<StreamingEntry> home = await browseStreamingSource(_source);
    if (_mode == StreamingBrowseMode.categories) {
      // §711: listing metadata first; when it carries
      // none (Hanime/Haven/Anikoto home cards), the
      // source's own published category links — never
      // "Nothing here yet" while Home has entries.
      final List<StreamingEntry> folders = _categoryFolders(home);
      if (folders.isNotEmpty) return folders;
      try {
        final List<StreamingEntry> linked = await fetchStreamingCategoryFolders(
          _source,
        );
        if (linked.isNotEmpty) return linked;
      } on Object {
        // Fall through to the honest empty state.
      }
      return folders;
    }
    return switch (_mode) {
      StreamingBrowseMode.categories => _categoryFolders(home),
      StreamingBrowseMode.clips => [
        for (final StreamingEntry entry in home)
          if (entry.url.toLowerCase().contains('/clip') ||
              entry.category.toLowerCase().contains('clip'))
            entry,
      ],
      StreamingBrowseMode.random => (List<StreamingEntry>.of(home)..shuffle()),
      _ => home,
    };
  }

  List<StreamingEntry> _categoryFolders(List<StreamingEntry> entries) =>
      streamingCategoryFolders(
        entries,
        sourceName: _source.name,
        nsfw: _source.nsfw,
      );

  /// §706: set local watch status from a series
  /// folder; a personal copy keeps its metadata so
  /// the Status section works offline. Never synced
  /// to the source (no verified write route).
  Future<void> _setStatus(
    StreamingEntry entry,
    StreamingWatchStatus status,
  ) async {
    // §778: a series group folder files by its group
    // path (reopening regroups its episodes); season /
    // category / list folders never take a status.
    if (!streamingEntryCanSetStatus(entry, _source.kind)) return;
    final Settings settings = context.read<Settings>();
    final String host = Uri.tryParse(_source.baseUrl)?.host ?? '';
    settings.seriesWatchStatuses.value = streamingStatusRowsWith(
      settings.seriesWatchStatuses.value,
      status,
      host: host,
      url: entry.url,
    );
    final PlaylistItem? item = streamingPersonalItem(
      StreamingEntry(
        title: entry.title,
        url: entry.url,
        thumbnailUrl: entry.thumbnailUrl,
        nsfw: entry.nsfw,
        author: entry.author,
      ),
      source: _source,
      extraTags: [status.tag],
    );
    if (item != null) {
      await PlaylistRepository(
        database: context.read<AppStorage>().sqlite,
      ).addItem(item);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr('${status.label} (saved locally in FluffyHoofs)'),
        ),
      ),
    );
    if (_mode == StreamingBrowseMode.status) _retry();
  }

  void _retry() {
    setState(() {
      _future = _load();
    });
  }

  // §671: submit searches this account in New; clear
  // empties the query and returns to New results.
  void _submitSearch(String value) {
    setState(() {
      _searchQuery = value.trim();
      // §828/§842: Twitch Videos/Clips and Categories
      // search stay in their section (tag/category
      // filtering), never the general stream search.
      _mode = streamingSearchModeAfterSubmit(_source.kind, _mode);
      _future = _load();
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _searchOpen = false;
      _mode = streamingSearchModeAfterSubmit(_source.kind, _mode);
      _future = _load();
    });
  }

  Future<void> _signIn() async {
    final StreamingSource? signed = await showStreamingSignInPage(
      context,
      _source,
    );
    if (signed == null || !mounted) return;
    setState(() {
      _source = signed;
      _future = _load();
    });
  }

  // §677: a 404/wrong own-server address offers Edit
  // account for this exact source, then reloads with the
  // corrected (normalized) URL.
  Future<void> _editAccount() async {
    final StreamingSource? edited = await showEditStreamingSourcePage(
      context,
      _source,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _source = edited;
      _future = _load();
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
    // §710: this source shapes the side menu until
    // another Streaming source opens.
    if (_source.category == MultimediaSourceCategory.streaming) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final Settings settings = context.read<Settings>();
        final String row = streamingActiveSourceRow(_source);
        if (settings.activeStreamingSource.value != row) {
          settings.activeStreamingSource.value = row;
        }
      });
    }
    // §706/§710: Genres opens the verified genre/tag
    // search prefilled, now from the side menu.
    if (_mode == StreamingBrowseMode.genres) {
      _searchController.text =
          streamingGenreSearchPrefix(_source.kind) ?? 'genre:';
    }
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_nsfwChanged);
    _searchController.dispose();
    super.dispose();
  }

  /// §730: app placeholder for a card without a real
  /// preview — channel avatar cover when there is one,
  /// kind icon otherwise; never site placeholder text.
  Widget _cardPlaceholder(StreamingEntry entry) {
    if (entry.avatarUrl.isNotEmpty && !entry.secretUrl) {
      return Image.network(
        entry.avatarUrl,
        fit: BoxFit.cover,
        // §1120: same media headers as every other
        // surface (§1106 HentaiDB Referer + browser
        // UA, guest only, no cookie); bare requests
        // walled and painted the placeholder.
        headers: mediaHttpHeaders(entry.avatarUrl),
        errorBuilder: (_, _, _) => Center(
          child: Icon(entry.isFolder ? Icons.folder : Icons.live_tv, size: 40),
        ),
      );
    }
    return Center(
      child: Icon(
        entry.isFolder
            ? Icons.folder
            : entry.playlistSourceKind == PlaylistSourceKind.podcast
            ? Icons.podcasts_outlined
            : entry.mediaKind == PlaylistMediaKind.audio
            ? Icons.music_note
            : Icons.live_tv,
        size: 40,
      ),
    );
  }

  /// §1458: one visible entry as a bar/queue item, so
  /// the tapped song and its queue siblings are built
  /// identically (like state, tags, host).
  PlaylistItem _playlistItemForEntry(StreamingEntry entry, String playUrl) {
    return PlaylistItem(
      title: entry.title,
      mediaKind: entry.mediaKind,
      sourceKind: entry.playlistSourceKind,
      artist: entry.author.isNotEmpty ? entry.author : _source.name,
      sourceHost: Uri.tryParse(_source.baseUrl)?.host ?? '',
      url: playUrl,
      thumbnailUrl: entry.secretUrl ? '' : entry.thumbnailUrl,
      nsfw: entry.nsfw,
      liked:
          streamingHeartVisible(_source, entry) &&
          _entryLiked(
            entry,
            context.read<Settings>().likedStreamingEntries.value,
          ),
      tags: [
        switch (entry.playlistSourceKind) {
          PlaylistSourceKind.podcast => 'podcast',
          PlaylistSourceKind.radio => 'radio',
          _ => 'streaming',
        },
        if (entry.isLive) 'live',
        ...entry.tags,
      ],
      description: entry.description,
    );
  }

  Future<void> _play(
    StreamingEntry entry, {
    List<StreamingEntry> visible = const [],
  }) async {
    // §708: a category folder searches that category
    // in this same source.
    if (entry.url.startsWith('fluffy-category://')) {
      final String category = Uri.decodeQueryComponent(
        entry.url.substring('fluffy-category://'.length),
      );
      _searchController.text = category;
      setState(() {
        _searchOpen = true;
        _searchQuery = category;
        _mode = StreamingBrowseMode.newStreams;
        _future = _load();
      });
      return;
    }
    if (entry.isFolder) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StreamingSourceBrowsePage(
            source: _source,
            path: entry.url,
            title: entry.title,
            initialMode: entry.url.startsWith('fluffy-status://')
                ? StreamingBrowseMode.status
                : StreamingBrowseMode.newStreams,
            // §705: series folder → seasons, season
            // folder → episode cards.
            // §748: a category folder opens its series
            // listing, not a series' seasons.
            folderLevel:
                entry.url.startsWith('fluffy-status://') ||
                    streamingIsCategoryFolderUrl(entry.url)
                ? StreamingFolderLevel.series
                : streamingNextFolderLevel(
                    _source.kind,
                    widget.folderLevel,
                    isGroupFolder: entry.isGroupFolder,
                  ),
          ),
        ),
      );
      return;
    }
    // §677: guest Twitch directory asks to sign in;
    // a Twitch channel plays via the official embed.
    if (entry.needsSignIn) {
      await _signIn();
      return;
    }
    // §677: a Picarto live resolves to its HLS before
    // the player sees it (guest or signed in); the
    // channel page is never handed over as media. If
    // resolution fails honestly, the official popout
    // embed opens embedded instead.
    String playUrl = entry.url;
    if (_source.kind == StreamingSourceKind.picarto && entry.isLive) {
      final String? channel = picartoChannelFromUrl(entry.url);
      if (channel != null) {
        try {
          playUrl = await resolvePicartoLiveUrl(channel, token: _source.secret);
        } on StateError catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(context.tr(e.message))));
          playUrl =
              'https://picarto.tv/streampopout/'
              '${Uri.encodeComponent(channel)}/public';
        }
      }
    }
    if (_source.kind == StreamingSourceKind.twitch) {
      // §698: VOD/clip from a channel profile embeds as
      // video/clip, never as the channel live.
      playUrl =
          twitchVodClipEmbedUrl(entry.url) ??
          (twitchChannelFromUrl(entry.url) == null
              ? playUrl
              : twitchEmbedUrl(twitchChannelFromUrl(entry.url)!));
    }
    if (_source.kind == StreamingSourceKind.animeav1 &&
        entry.url.contains('/ver/')) {
      try {
        playUrl = await resolveAnimeAv1EpisodeUrl(entry.url);
      } on StateError catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.message)));
        }
        playUrl = entry.url;
      }
    }
    if (_source.kind == StreamingSourceKind.kick) {
      final String? channel = kickChannelFromUrl(entry.url);
      if (channel != null) playUrl = kickEmbedUrl(channel);
    }
    // §902 (Okami 2026-12-21 23:58 CST: «tiktok
    // reproduce audio sin que nada este abierto»):
    // a TikTok video opens its official player/v1
    // embed (detail WebView on mobile, §852 player
    // window on desktop, bar session ends with the
    // detail) — the watch page itself was handed to
    // mpv as a web stream and kept sounding on Home.
    // A live keeps its live page, embed HTML too.
    if (_source.kind == StreamingSourceKind.tiktok) {
      playUrl = tiktokOfficialEmbedUrl(entry.url) ?? playUrl;
    }
    // §1097: a Hanimu entry already carries the
    // official embed URL (/embed/<slug>?controls=0);
    // it is never rewritten to an episode page here.
    if (!mounted) return;
    final PlaylistItem item = _playlistItemForEntry(entry, playUrl);
    // §1458 (Okami 2027-01-02 10:14 CST): opening a song
    // from its list queues the visible list, so the bar
    // auto-advances to the next song when it finishes
    // (loop modes excepted). Before this the item opened
    // alone and playback just stopped at the end.
    final ({List<PlaylistItem> queue, int index}) built =
        entry.isLive || entry.isFolder
        ? (queue: const <PlaylistItem>[], index: -1)
        : visiblePlaybackQueue([
            for (final StreamingEntry sibling in visible)
              if (!sibling.isFolder && !sibling.isLive && !sibling.needsSignIn)
                _playlistItemForEntry(sibling, sibling.url),
          ], item);
    // §674: same Gallery viewer/detail/controls as
    // every Multimedia item — never a separate Streaming
    // interface and never a bare external launch.
    // §698: the bar heart writes back through the same
    // origin like as the card, never a bar-only heart.
    await openPlaylistItem(
      context,
      item,
      queue: built.queue,
      queueIndex: built.index,
      // §800: no local like in the bar either; without an
      // account-synced like the bar heart hides.
      // §1456: Pony.fm songs carry the heart guest too;
      // tapping signs in first, then writes (no local).
      // §1458: after auto-advance the bar heart belongs
      // to the song now playing, resolved from the
      // visible list by its URL — never the first tap.
      onToggleLike: streamingHeartVisible(_source, entry)
          ? (playing, liked) => _setStreamingLike(
              visible.firstWhere(
                (sibling) => sibling.url == playing.playableUrl,
                orElse: () => entry,
              ),
              liked,
            )
          : null,
      hideLike: !streamingHeartVisible(_source, entry),
      // §698: artist row/tag in the detail opens this
      // channel's profile in its own source.
      onOpenArtist: _channelOf(entry) == null
          ? null
          : () => _openChannel(entry),
    );
  }

  /// §698: channel handle of a live/VOD entry, for the
  /// artist profile route. Null where the source has no
  /// channel profile to open.
  String? _channelOf(StreamingEntry entry) {
    final String? channel = switch (_source.kind) {
      StreamingSourceKind.twitch =>
        twitchChannelFromUrl(entry.url) ??
            (entry.creatorId.trim().isNotEmpty
                ? entry.creatorId.trim()
                : entry.author.trim()),
      StreamingSourceKind.kick =>
        kickChannelFromUrl(entry.url) ??
            (entry.creatorId.trim().isNotEmpty
                ? entry.creatorId.trim()
                : entry.author.trim()),
      StreamingSourceKind.picarto =>
        picartoChannelFromUrl(entry.url) ??
            (entry.creatorId.trim().isNotEmpty
                ? entry.creatorId.trim()
                : entry.author.trim()),
      _ => null,
    };
    return channel == null || channel.isEmpty ? null : channel;
  }

  Future<void> _openChannel(StreamingEntry entry) async {
    final String? channel = _channelOf(entry);
    if (channel == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            StreamingSourceBrowsePage(source: _source, channel: channel),
      ),
    );
  }

  /// §860: join an AniPM room by its code (or a pasted
  /// room link); the room page joins/syncs itself.
  Future<void> _joinAniPmRoomByCode() async {
    final TextEditingController controller = TextEditingController();
    final String? input = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Join by code')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.tr('Room code or link'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Join')),
          ),
        ],
      ),
    );
    if (input == null || input.isEmpty || !mounted) return;
    final String? code = aniPmWatchRoomCodeFromInput(input);
    if (code == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('That is not an AniPM room code or link.')),
        ),
      );
      return;
    }
    await _play(
      StreamingEntry(
        title: '${context.tr('Watch Together')} · $code',
        url: aniPmWatchRoomUrl(code),
        author: 'AniPM',
      ),
    );
  }

  /// §859/§860: create a Watch2gether room from a
  /// series/episode card. Anikoto opens its create
  /// page (host panel in the room); AniPM posts the
  /// room API and opens the new room.
  bool _canCreateWatchRoom(StreamingEntry entry) =>
      (_source.kind == StreamingSourceKind.anikoto &&
          anikotoWatchRoomCreateUrl(entry.url) != null) ||
      (_source.kind == StreamingSourceKind.anipm &&
          entry.originId.trim().isNotEmpty &&
          entry.url.contains('anipm.pk/anime/'));

  Future<void> _createWatchRoom(StreamingEntry entry) async {
    if (_source.kind == StreamingSourceKind.anikoto) {
      final String? createUrl = anikotoWatchRoomCreateUrl(entry.url);
      if (createUrl == null) return;
      if (!anikotoHasWebSession(_source)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Anikoto Watch2gether needs sign-in to '
                'create a room. Sign in inside '
                'FluffyHoofs first.',
              ),
            ),
          ),
        );
        return;
      }
      await _play(
        StreamingEntry(
          title: entry.title,
          url: createUrl,
          author: entry.author,
          thumbnailUrl: entry.thumbnailUrl,
          nsfw: entry.nsfw,
        ),
      );
      return;
    }
    final int episode =
        int.tryParse(
          RegExp(
                r'[Ee]pisode[- ](\d+)',
              ).firstMatch('${entry.title} ${entry.url}')?.group(1) ??
              '',
        ) ??
        1;
    final String? lang = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Create room')),
        content: Text('${entry.title}\n${context.tr('Public room on AniPM')}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('dub'),
            child: const Text('Dub'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('sub'),
            child: const Text('Sub'),
          ),
        ],
      ),
    );
    if (lang == null || !mounted) return;
    try {
      final String roomUrl = await createAniPmWatchRoom(
        _source,
        seriesId: entry.originId.trim(),
        episode: episode,
        lang: lang,
      );
      if (!mounted) return;
      await _play(
        StreamingEntry(
          title: entry.title,
          url: roomUrl,
          author: entry.author,
          thumbnailUrl: entry.thumbnailUrl,
          nsfw: entry.nsfw,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlySourceError('$error'))));
    }
  }

  Future<void> _save(
    StreamingEntry entry, {
    required bool watchLater,
    bool bookmark = false,
  }) async {
    // §705: a season/internal group folder is navigation
    // only; its in-app group path is never saved.
    // §779: a series group folder does save as a local
    // Bookmark (reopening regroups its episodes);
    // season/category/list folders still never do.
    if (entry.isGroupFolder &&
        !streamingEntryCanSetStatus(entry, _source.kind)) {
      return;
    }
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
    // §665: explicit send to the personal folder only;
    // browsing a source never mixes results into it.
    // §700: an anime series folder bookmarks as its
    // watch page (opens embedded / episode list),
    // never silently nothing.
    final PlaylistItem? item = streamingPersonalItem(
      entry.isFolder
          ? StreamingEntry(
              title: entry.title,
              url: entry.url,
              thumbnailUrl: entry.thumbnailUrl,
              nsfw: entry.nsfw,
              author: entry.author,
              category: entry.category,
            )
          : entry,
      source: _source,
      watchLater: watchLater,
      extraTags: [if (bookmark) 'bookmark'],
    );
    if (item == null) return;
    await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).addItem(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          watchLater
              ? context.tr('Added to Watch Later')
              : bookmark
              ? context.tr('Added to Bookmarks')
              : context.tr('Sent to personal folder'),
        ),
      ),
    );
  }

  /// §748: create a local playlist folder (guest
  /// included); AniPM folders sync on sign-in where
  /// defined, never faked meanwhile.
  Future<String?> _createLocalPlaylist({bool preferAccount = true}) async {
    final TextEditingController controller = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('New folder')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: context.tr('Name')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Create')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return null;
    // §1097: creating from Playlist on a signed-in
    // Hanimu account creates it on the account (POST
    // /api/playlists, confirmed 201); a refusal is
    // shown, never a local list dressed as account.
    // From Add-to-playlist it stays local, because
    // filing the entry into the account list is not
    // wired there yet.
    if (preferAccount &&
        _source.kind == StreamingSourceKind.hanimu &&
        _source.isSignedIn) {
      try {
        await hanimuCreatePlaylist(cookie: _source.secret, name: name);
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$e')));
        }
        return null;
      }
      if (!mounted) return null;
      setState(() => _future = _load());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Playlist created on Hanimu'))),
      );
      return name.replaceAll('|', ' ');
    }
    final Settings settings = context.read<Settings>();
    final String host = Uri.tryParse(_source.baseUrl)?.host ?? '';
    final String row = '$host|${name.replaceAll('|', ' ')}';
    if (!settings.streamingLocalPlaylists.value.contains(row)) {
      settings.streamingLocalPlaylists.value = [
        ...settings.streamingLocalPlaylists.value,
        row,
      ];
    }
    setState(() => _future = _load());
    // §781: creating on the account needs a verified
    // write route (HAR) on Hentai Haven/AniPM; until
    // then the new list is local and says so, while
    // account lists themselves sync in beside it.
    if (_source.isSignedIn && streamingPlaylistsSyncWithAccount(_source.kind)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Playlist created locally; account playlists '
              'sync in beside it',
            ),
          ),
        ),
      );
    }
    return name.replaceAll('|', ' ');
  }

  /// §748: add an entry (from Status/Watchlist or any
  /// card) to a local playlist folder.
  Future<void> _addToLocalPlaylist(StreamingEntry entry) async {
    final Settings settings = context.read<Settings>();
    final List<StreamingEntry> folders = streamingLocalPlaylistFolders(
      settings.streamingLocalPlaylists.value,
      _source,
    );
    if (folders.isEmpty) {
      await _createLocalPlaylist(preferAccount: false);
      if (!mounted) return;
      return _addToLocalPlaylist(entry);
    }
    String? chosen = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Add to playlist')),
        children: [
          for (final StreamingEntry folder in folders)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(folder.title),
              child: Text(folder.title),
            ),
          // §781: create a new playlist right here,
          // even when some already exist.
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('\u0000new'),
            child: Text(context.tr('New playlist…')),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen == '\u0000new') {
      chosen = await _createLocalPlaylist(preferAccount: false);
      if (chosen == null || !mounted) return;
    }
    // §781: a series folder files by its group path,
    // like Status; navigation folders never do.
    final PlaylistItem? item = streamingPersonalItem(
      entry.isGroupFolder
          ? StreamingEntry(
              title: entry.title,
              url: entry.url,
              thumbnailUrl: entry.thumbnailUrl,
              nsfw: entry.nsfw,
              author: entry.author,
            )
          : entry,
      source: _source,
      watchLater: false,
    );
    if (item == null) return;
    await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).addItem(item.copyWith(tags: [...item.tags, 'playlist:$chosen']));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('Added to playlist'))));
  }

  String _likeKey(StreamingEntry entry) =>
      streamingSanitizedUrl(streamingResolvedUrl(entry.url));

  /// §698: one origin like write shared by the card
  /// heart and the playback-bar heart, so both always
  /// agree. Throws on an origin failure; the bar
  /// reverts its heart and the card shows the error.
  Future<void> _setStreamingLike(StreamingEntry entry, bool liked) async {
    final Settings settings = context.read<Settings>();
    final String key = _likeKey(entry);
    final bool current = _entryLiked(
      entry,
      settings.likedStreamingEntries.value,
    );
    if (current == liked) return;
    // §1456: guest Pony.fm heart signs in first (real
    // Poniverse round-trip §1445), then the toggle
    // below writes; cancelling leaves no local like.
    if (_source.kind == StreamingSourceKind.ponyFm && !_source.isSignedIn) {
      await _signIn();
      if (!mounted || !_source.isSignedIn) {
        throw StateError(
          'Pony.fm favourites need your website session; '
          'sign in in Edit account. Bookmarks saves '
          'locally meanwhile.',
        );
      }
    }
    if (_source.kind == StreamingSourceKind.hentaiHaven && _source.isSignedIn) {
      await hentaiHavenSetAction(
        _source,
        id: entry.originId,
        term: false,
        like: liked,
      );
    }
    if (_source.kind == StreamingSourceKind.bilibili && _source.isSignedIn) {
      // §830: heart sends the video to the account
      // favlist; un-heart removes it from that folder.
      await bilibiliSetFavourite(_source, entry, favourite: liked);
    }
    if (_source.kind == StreamingSourceKind.youtube && _source.isSignedIn) {
      // §855: heart = Innertube like/like (HAR).
      await youTubeSetLike(_source, entry, liked: liked);
    }
    if (_source.kind == StreamingSourceKind.tiktok &&
        !tiktokIsLive(_source) &&
        _source.isSignedIn) {
      // §856: heart = digg + collect (HARs).
      await tiktokSetLike(_source, entry, liked: liked);
    }
    if (_source.kind == StreamingSourceKind.hanime && _source.isSignedIn) {
      // §1003: heart = liked_videos_reaction on
      // the account (HAR hanime-play), written by
      // the site's own signed page control.
      await hanimeSetReaction(_source, entry, liked: liked);
    }
    if (_source.kind == StreamingSourceKind.hanimu && _source.isSignedIn) {
      // §1097: heart = account vote, confirmed by
      // the site's 204 before the local heart state
      // below paints; guest has no heart (Bookmarks).
      final String slug = entry.originId.trim().isNotEmpty
          ? entry.originId.trim()
          : Uri.tryParse(entry.url)?.pathSegments.lastOrNull ?? '';
      await hanimuSetLike(cookie: _source.secret, slug: slug, liked: liked);
    }
    if (_source.kind == StreamingSourceKind.ponyFm && _source.isSignedIn) {
      // §1422: heart = account favourite toggle
      // (HAR), confirmed by is_favourited.
      await ponyFmSetFavourite(_source, entry, favourite: liked);
    }
    final List<String> next = List.of(settings.likedStreamingEntries.value);
    if (liked) {
      if (!next.contains(key)) next.add(key);
    } else {
      next.remove(key);
    }
    settings.likedStreamingEntries.value = next;
    if (mounted) setState(() => _likeOverrides[key] = liked);
  }

  Future<void> _toggleLike(StreamingEntry entry) async {
    final bool nowLiked = !_entryLiked(
      entry,
      context.read<Settings>().likedStreamingEntries.value,
    );
    try {
      await _setStreamingLike(entry, nowLiked);
    } on Object catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            // §800: the heart only exists where it syncs
            // with the account; no local-like message.
            _source.kind == StreamingSourceKind.bilibili
                ? (nowLiked
                      ? 'Saved to Bilibili favourites'
                      : 'Removed from Bilibili favourites')
                : _source.kind == StreamingSourceKind.youtube
                ? (nowLiked ? 'Liked on YouTube' : 'Removed YouTube like')
                : _source.kind == StreamingSourceKind.tiktok
                ? (nowLiked ? 'Liked on TikTok' : 'Removed TikTok like')
                : _source.kind == StreamingSourceKind.hanime
                ? (nowLiked ? 'Liked on Hanime' : 'Removed Hanime like')
                : _source.kind == StreamingSourceKind.hanimu
                ? (nowLiked ? 'Liked on Hanimu' : 'Removed Hanimu like')
                : _source.kind == StreamingSourceKind.ponyFm
                ? (nowLiked
                      ? 'Saved to Pony.fm favourites'
                      : 'Removed Pony.fm favourite')
                : 'Liked on Hentai Haven',
          ),
        ),
      ),
    );
  }

  Future<void> _followOrSubscribe(StreamingEntry entry) async {
    // §1097: a signed-in Hanimu series/tag/studio
    // folder follows on the account (PUT
    // /api/library/follows/<target>); anything else
    // keeps the local Subscribe below.
    if (_source.kind == StreamingSourceKind.hanimu && _source.isSignedIn) {
      final Uri? uri = Uri.tryParse(entry.url);
      final List<String> seg =
          uri?.pathSegments.where((segment) => segment.isNotEmpty).toList() ??
          const [];
      final String? target = switch (uri?.host) {
        'series' when seg.isNotEmpty => seg.join('/'),
        'tag' when seg.isNotEmpty => 'tag:${seg.join('/')}',
        'studio' when seg.isNotEmpty => 'studio:${seg.join('/')}',
        _ => null,
      };
      if (target != null) {
        try {
          await hanimuSetFollow(
            cookie: _source.secret,
            target: target,
            follow: true,
          );
        } on Object catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('$e')));
          }
          return;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('Followed on Hanimu'))),
          );
        }
        return;
      }
    }
    if ((_source.kind == StreamingSourceKind.twitch ||
            _source.kind == StreamingSourceKind.kick ||
            _source.kind == StreamingSourceKind.hentaiHaven ||
            // §855/§856/§857: account follow writes
            // proven by HAR (subscribe / relation).
            _source.kind == StreamingSourceKind.youtube ||
            _source.kind == StreamingSourceKind.tiktok ||
            _source.kind == StreamingSourceKind.bilibili) &&
        _source.isSignedIn) {
      try {
        await streamingSetFollow(_source, entry, follow: true);
      } on Object catch (e) {
        if (mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$e')));
        return;
      }
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.tr('Followed creator'))));
      return;
    }
    // Local Subscribe: keep the creator channel in the
    // personal Streaming copies, origin preserved.
    // §779: a series folder subscribes locally too.
    final PlaylistItem? item = streamingPersonalItem(
      StreamingEntry(
        title: entry.isFolder ? entry.title : entry.title.split(' — ').first,
        url: _source.kind == StreamingSourceKind.youtube
            ? _source.baseUrl
            : entry.url,
        thumbnailUrl: entry.thumbnailUrl,
        nsfw: entry.nsfw,
      ),
      source: _source,
      extraTags: const ['subscription'],
    );
    if (item != null) {
      await PlaylistRepository(
        database: context.read<AppStorage>().sqlite,
      ).addItem(item);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            streamingCanFollowCreator(_source)
                ? 'Follow on YouTube from the channel page; subscribed locally here'
                : 'Subscribed locally; Follow stays on the source site',
          ),
        ),
      ),
    );
  }

  Future<void> _sendCreatorToPodcast(StreamingEntry entry) async {
    await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).addItem(
      PlaylistItem(
        title: entry.title.split(' — ').first,
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.podcast,
        artist: _source.name,
        sourceHost: Uri.tryParse(_source.baseUrl)?.host ?? '',
        url: streamingSanitizedUrl(entry.url),
        thumbnailUrl: entry.thumbnailUrl,
        nsfw: entry.nsfw,
        tags: ['podcast', 'streaming', entry.category],
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('Creator sent to Podcast'))),
    );
  }

  /// §674: Send to Videos / Send to Music, explicit
  /// only — browsing never mixes into those sections.
  Future<void> _saveToSection(
    StreamingEntry entry,
    PlaylistMediaKind target,
  ) async {
    final PlaylistItem? item = streamingSectionItem(
      entry,
      source: _source,
      target: target,
    );
    if (item == null) return;
    await PlaylistRepository(
      database: context.read<AppStorage>().sqlite,
    ).addItem(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            target == PlaylistMediaKind.video
                ? 'Sent to Videos'
                : 'Sent to Music',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = nsfwHiddenSwitch.value;
    return Scaffold(
      // §880: plain AppBar + collapsed rail: while a
      // fullscreen hold is active the rail is gone and
      // this page had no hamburger at all (Okami's
      // Twitch Home after fullscreen). The safety ☰
      // appears only then; tapping it restores the menu.
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ListenableBuilder(
          listenable: Listenable.merge([
            drawerCollapsedSwitch,
            fullscreenMenuHiddenCount,
          ]),
          builder: (context, _) => AppBar(
            leading: fullscreenMenuSafetyActive
                ? const FullscreenMenuSafetyButton()
                : null,
            // §1075 (Okami 2026-12-26 11:18 CST): unify
            // with Gallery — on the feed the source
            // button sits in the middle with source ·
            // user, like Gallery Home's centered
            // IdentitySwitcherButton, not at the right
            // edge with the bare source name. A folder
            // or channel page keeps its own title on
            // the left (the series/channel name must
            // stay readable) and the button on the
            // right, now with the same label.
            title: widget.title == null && widget.channel == null
                ? Center(
                    child: MultimediaSourcesButton(
                      category: _source.category,
                      replaceCurrent: true,
                      currentSource: _source,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.title ?? widget.channel ?? _source.name),
                      Text(
                        context.tr(streamingSessionLabel(_source)),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
            actions: [
              if (_mode == StreamingBrowseMode.playlists)
                IconButton(
                  icon: const Icon(Icons.create_new_folder_outlined),
                  tooltip: context.tr('New folder'),
                  onPressed: _createLocalPlaylist,
                ),
              // §709: search bubble below, no top magnifier.
              if (streamingSourceCanSignIn(_source))
                IconButton(
                  icon: const Icon(Icons.login_outlined),
                  tooltip: context.tr('Sign in'),
                  onPressed: _signIn,
                ),
              // §671 Gallery parity: refresh, grid quilt and
              // sort, same controls as Gallery where they apply.
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Refresh'),
                onPressed: _retry,
              ),
              // §701: folder tree beside the tiles button
              // for file sources (WebDAV/Nextcloud/IWIFTP),
              // choosing a folder opens it directly.
              if (_source.kind == StreamingSourceKind.webdav ||
                  _source.kind == StreamingSourceKind.nextcloud)
                IconButton(
                  icon: const Icon(Icons.folder_outlined),
                  tooltip: context.tr('Choose folder'),
                  onPressed: () async {
                    final StreamingSource normalized =
                        normalizedOwnServerSource(_source);
                    final String? chosen = await showFileFolderTreeSheet(
                      context,
                      title: '${_source.name} folders',
                      rootUrl: normalized.baseUrl,
                      username: normalized.username,
                      secret: normalized.secret,
                      currentUrl: widget.path,
                    );
                    if (chosen == null || !context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => StreamingSourceBrowsePage(
                          source: _source,
                          path: chosen == normalized.baseUrl ? null : chosen,
                        ),
                      ),
                    );
                  },
                ),
              const GalleryQuiltToggleButton(),
              PopupMenuButton<bool>(
                icon: const Icon(Icons.sort),
                tooltip: context.tr('Sort by'),
                initialValue: _sortByTitle,
                onSelected: (value) => setState(() => _sortByTitle = value),
                itemBuilder: (context) => [
                  PopupMenuItem(value: false, child: Text(context.tr('New'))),
                  PopupMenuItem(value: true, child: Text(context.tr('Title'))),
                ],
              ),
              // §622: change source from inside the opened
              // source, filtered to its section, visible
              // even when the load fails. §1075: on the
              // feed this button is the centered title;
              // only folder/channel pages keep it here.
              if (widget.title != null || widget.channel != null)
                MultimediaSourcesButton(
                  category: _source.category,
                  replaceCurrent: true,
                  currentSource: _source,
                ),
            ],
          ),
        ),
      ),
      floatingActionButton: MultimediaSearchFab(
        active: _searchQuery.trim().isNotEmpty,
        onPressed: () => setState(() => _searchOpen = !_searchOpen),
      ),
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          // §710: no section chips above the listing;
          // Live/Video/Anime sections live in the side
          // menu (drawer/rail) for the active source.
          if (_searchOpen) ...[
            MultimediaSearchBar(
              controller: _searchController,
              hint: 'Search title or channel',
              onSubmitted: _submitSearch,
              onClear: _clearSearch,
            ),
            // §701: current folder or all folders, only
            // WebDAV/Nextcloud opened inside a folder
            // (Okami 2026-12-18; IWIFTP keeps its tree
            // and whole-archive search).
            if ((_source.kind == StreamingSourceKind.webdav ||
                    _source.kind == StreamingSourceKind.nextcloud) &&
                !isIwiftpHost(_source.baseUrl) &&
                widget.path != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: CenteredChoiceChip(
                        expand: true,
                        icon: Icons.folder_outlined,
                        label: context.tr('This folder'),
                        selected: !_searchAllFolders,
                        onSelected: (_) => setState(() {
                          _searchAllFolders = false;
                          if (_searchQuery.trim().isNotEmpty) {
                            _future = _load();
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CenteredChoiceChip(
                        expand: true,
                        icon: Icons.folder_open_outlined,
                        label: context.tr('All folders'),
                        selected: _searchAllFolders,
                        onSelected: (_) => setState(() {
                          _searchAllFolders = true;
                          if (_searchQuery.trim().isNotEmpty) {
                            _future = _load();
                          }
                        }),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          // §721 top variant buttons, Gallery file-type
          // button design, not side-menu sections.
          if ((_source.kind == StreamingSourceKind.anipm &&
                  _mode == StreamingBrowseMode.newStreams) ||
              // §756: Friends/Favourites top buttons are
              // TikTok Video (§721), never TikTok Live.
              (_source.kind == StreamingSourceKind.tiktok &&
                  !tiktokIsLive(_source) &&
                  (_mode == StreamingBrowseMode.newStreams ||
                      _mode == StreamingBrowseMode.favourites)) ||
              (_source.kind == StreamingSourceKind.twitch &&
                  _mode == StreamingBrowseMode.clips) ||
              // §855-§857: Following / Manage follows
              // top buttons (HAR FEchannels, user/list
              // scene=21, relation/followings).
              (_mode == StreamingBrowseMode.follows &&
                  (_source.kind == StreamingSourceKind.youtube ||
                      _source.kind == StreamingSourceKind.tiktok ||
                      _source.kind == StreamingSourceKind.bilibili ||
                      // §865: Picarto Following / Manage
                      // follows (HAR following list).
                      _source.kind == StreamingSourceKind.picarto)) ||
              // §749: Categories / My Categories on top,
              // never a side-menu button.
              (_mode == StreamingBrowseMode.categories &&
                  streamingHasMyCategories(_source)) ||
              // §859-§861: Watch2gether top buttons
              // (Browse/My Rooms, Rooms/Join by code)
              // and AniPM Weekly Todo/Sub/Dub.
              (_mode == StreamingBrowseMode.watch2gether &&
                  (_source.kind == StreamingSourceKind.anikoto ||
                      _source.kind == StreamingSourceKind.anipm)) ||
              (_mode == StreamingBrowseMode.weekly &&
                  _source.kind == StreamingSourceKind.anipm))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              child: Row(
                children: [
                  for (final (String label, String variant)
                      in _mode == StreamingBrowseMode.categories
                          ? const [
                              ('Categories', ''),
                              ('My Categories', 'myCategories'),
                            ]
                          : switch (_source.kind) {
                              _
                                  when _mode ==
                                          StreamingBrowseMode.watch2gether &&
                                      _source.kind ==
                                          StreamingSourceKind.anikoto =>
                                const [('Browse', ''), ('My Rooms', 'myRooms')],
                              _
                                  when _mode ==
                                      StreamingBrowseMode.watch2gether =>
                                const [
                                  ('Rooms', ''),
                                  ('Join by code', 'joinCode'),
                                ],
                              _ when _mode == StreamingBrowseMode.weekly =>
                                const [
                                  ('All', ''),
                                  ('Sub', 'sub'),
                                  ('Dub', 'dub'),
                                ],
                              StreamingSourceKind.anipm => const [
                                ('Anime', ''),
                                ('Episodes', 'episodes'),
                              ],
                              StreamingSourceKind.twitch => const [
                                ('Videos', 'videos'),
                                ('Clips', ''),
                              ],
                              _ when _mode == StreamingBrowseMode.favourites =>
                                const [
                                  ('Compartidos', 'shared'),
                                  ('Favoritos', 'favourites'),
                                  ('Me gusta', 'liked'),
                                ],
                              _ when _mode == StreamingBrowseMode.follows =>
                                const [
                                  ('Following', ''),
                                  ('Manage follows', 'manageFollows'),
                                ],
                              _ => const [('Home', ''), ('Friends', 'friends')],
                            }) ...[
                    Expanded(
                      child: CenteredChoiceChip(
                        expand: true,
                        label: context.tr(label),
                        selected: _definedVariant == variant,
                        onSelected: (_) {
                          // §860: Join by code is an action,
                          // not a listing variant.
                          if (variant == 'joinCode') {
                            _joinAniPmRoomByCode();
                            return;
                          }
                          setState(() {
                            _definedVariant = variant;
                            _future = _load();
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          // §1457: Pony.fm Songs/Albums/Playlists/
          // Artists/Favoritos above the listing (Okami
          // 2027-01-02 10:13 CST), Gallery button design,
          // sideways scroll when they do not fit.
          if (_source.kind == StreamingSourceKind.ponyFm &&
              widget.path == null &&
              widget.channel == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (String label, String tab) in ponyFmTopTabs) ...[
                      CenteredChoiceChip(
                        icon: switch (tab) {
                          'albums' => Icons.album_outlined,
                          'playlists' => Icons.queue_music_outlined,
                          'artists' => Icons.people_outline,
                          'favourites' => Icons.favorite_border,
                          _ => Icons.music_note_outlined,
                        },
                        label: context.tr(label),
                        selected: _ponyFmTab == tab,
                        onSelected: (_) => setState(() {
                          _ponyFmTab = tab;
                          _mode = tab == 'favourites'
                              ? StreamingBrowseMode.favourites
                              : StreamingBrowseMode.newStreams;
                          _searchQuery = '';
                          _searchController.clear();
                          _searchOpen = false;
                          _future = _load();
                        }),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
          // §866: Picarto Home filters (HAR
          // filter_params): Gaming / Multistream /
          // Commissions toggles; Adult mirrors the app
          // NSFW switch (§721 Contenido adulto).
          if (_source.kind == StreamingSourceKind.picarto &&
              _mode == StreamingBrowseMode.newStreams &&
              widget.path == null &&
              widget.channel == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              child: Row(
                children: [
                  for (final (String label, String filter) in const [
                    ('Gaming', 'gaming'),
                    ('Multistream', 'multistream'),
                    ('Commissions', 'commissions'),
                  ]) ...[
                    Expanded(
                      child: CenteredChoiceChip(
                        expand: true,
                        label: context.tr(label),
                        selected: _picartoFilters.contains(filter),
                        onSelected: (_) => setState(() {
                          if (!_picartoFilters.remove(filter)) {
                            _picartoFilters.add(filter);
                          }
                          _future = _load();
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: CenteredChoiceChip(
                      expand: true,
                      label: context.tr('Adult'),
                      selected: !nsfwHiddenSwitch.value,
                      onSelected: null,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.extentAfter < 900) {
                  _loadMoreCatalogue();
                }
                return false;
              },
              child: FutureBuilder<List<StreamingEntry>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: AutoWebSessionOpener(
                          errorText: friendlySourceError('${snapshot.error}'),
                          openOverride: streamingSourceCanSignIn(_source)
                              ? _signIn
                              : null,
                          keyOverride:
                              'streaming|${_source.baseUrl}|'
                              '${_source.username}|'
                              '${friendlySourceError('${snapshot.error}').hashCode}',
                          child: SessionErrorCard(
                            title: 'Could not browse ${_source.name}',
                            message: friendlySourceError('${snapshot.error}'),
                            // §676: auth/401 asks to sign in
                            // (embedded), Retry is only for
                            // network/server failures.
                            // §677: a wrong own-server address
                            // (404) offers Edit account beside
                            // Retry; never a raw DioException.
                            onRetry:
                                sessionErrorNeedsSignIn(
                                      friendlySourceError('${snapshot.error}'),
                                    ) &&
                                    streamingSourceCanSignIn(_source)
                                ? null
                                : _retry,
                            onSignIn:
                                sessionErrorNeedsSignIn(
                                      friendlySourceError('${snapshot.error}'),
                                    ) &&
                                    streamingSourceCanSignIn(_source)
                                ? _signIn
                                : sessionErrorNeedsEditAccount(
                                    friendlySourceError('${snapshot.error}'),
                                  )
                                ? _editAccount
                                : null,
                            signInLabel:
                                sessionErrorNeedsSignIn(
                                      friendlySourceError('${snapshot.error}'),
                                    ) &&
                                    streamingSourceCanSignIn(_source)
                                ? 'Sign in'
                                : 'Edit account',
                          ),
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: HexagonalLoadingIndicator());
                  }
                  // §665: Streaming shows only videos/live/
                  // episodes by default, like Music/Video show
                  // only their kind. Personal modes already hold
                  // streaming copies.
                  final List<StreamingEntry> entries = [
                    for (final StreamingEntry entry in [
                      ...snapshot.data!,
                      if (_catalogueExtrasFor == _future)
                        ..._catalogueExtras.where(
                          (extra) => !snapshot.data!.any(
                            (first) => first.url == extra.url,
                          ),
                        ),
                    ])
                      if (_source.category !=
                              MultimediaSourceCategory.streaming ||
                          streamingEntryVisible(entry, hideNsfw: hideNsfw) &&
                              (!widget.hideLive || !entry.isLive))
                        if (!hideNsfw || !entry.nsfw) entry,
                  ];
                  if (_sortByTitle) {
                    entries.sort(
                      (a, b) => a.title.toLowerCase().compareTo(
                        b.title.toLowerCase(),
                      ),
                    );
                  }
                  if (entries.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          _searchQuery.trim().isEmpty
                              ? 'Nothing here yet.'
                              : 'No results for this search.',
                        ),
                      ),
                    );
                  }
                  // §705: anime/hentai series and season
                  // folders are portrait cover tiles (the
                  // manga/Comics ElementTile), never Feed
                  // cards — cards are for episodes only.
                  if (streamingKindUsesSeriesFolders(_source.kind) &&
                      entries.every((entry) => entry.isFolder)) {
                    return ValueListenableBuilder<List<String>>(
                      valueListenable: context
                          .read<Settings>()
                          .gridColumnsByMode,
                      builder: (context, _, _) => LayoutBuilder(
                        builder: (context, constraints) {
                          final int chosen = chosenGridColumns(
                            context,
                            context.read<Settings>(),
                          );
                          final int columns = chosen > 0
                              ? chosen
                              : (constraints.maxWidth / 180).floor().clamp(
                                  2,
                                  6,
                                );
                          return GridView.builder(
                            padding: const EdgeInsets.all(8),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                  childAspectRatio: 0.72,
                                ),
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final StreamingEntry entry = entries[index];
                              return ValueListenableBuilder<List<String>>(
                                valueListenable: context
                                    .read<Settings>()
                                    .likedStreamingEntries,
                                builder: (context, liked, _) => ElementTile(
                                  cover:
                                      entry.thumbnailUrl.isNotEmpty &&
                                          !entry.secretUrl
                                      ? Image.network(
                                          entry.thumbnailUrl,
                                          fit: BoxFit.cover,
                                          headers: mediaHttpHeaders(
                                            entry.thumbnailUrl,
                                          ),
                                          errorBuilder: (_, _, _) =>
                                              const Center(
                                                child: Icon(
                                                  Icons.folder_outlined,
                                                  size: 40,
                                                ),
                                              ),
                                        )
                                      : const Center(
                                          child: Icon(
                                            Icons.folder_outlined,
                                            size: 40,
                                          ),
                                        ),
                                  title: entry.title,
                                  subtitle: [
                                    if (entry.category.isNotEmpty)
                                      entry.category,
                                    if (entry.author.isNotEmpty) entry.author,
                                  ].join(' · '),
                                  sectionIcon: Icons.folder_outlined,
                                  // §700 buttons stay on a real
                                  // series folder; a season or
                                  // internal group folder is
                                  // navigation only.
                                  // §800: no local like — the heart
                                  // only where it syncs with the
                                  // account; anime series get the
                                  // Bookmarks button instead.
                                  liked: _entryLiked(entry, liked),
                                  onLike:
                                      entry.isGroupFolder ||
                                          !streamingHeartVisible(_source, entry)
                                      ? null
                                      : () => _toggleLike(entry),
                                  onBookmark:
                                      streamingLikeSyncsWithAccount(_source) ||
                                          (entry.isGroupFolder &&
                                              !streamingEntryCanSetStatus(
                                                entry,
                                                _source.kind,
                                              ))
                                      ? null
                                      : () => _save(
                                          entry,
                                          watchLater: false,
                                          bookmark: true,
                                        ),
                                  onTap: () => _play(entry, visible: entries),
                                  menuWidget: PopupMenuButton<String>(
                                    icon: const Icon(
                                      Icons.more_vert,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    tooltip: context.tr('Options'),
                                    onSelected: (action) => switch (action) {
                                      'createRoom' => _createWatchRoom(entry),
                                      'bookmark' => _save(
                                        entry,
                                        watchLater: false,
                                        bookmark: true,
                                      ),
                                      'subscribe' => _followOrSubscribe(entry),
                                      'playlist' => _save(
                                        entry,
                                        watchLater: false,
                                      ),
                                      'addToPlaylist' => _addToLocalPlaylist(
                                        entry,
                                      ),
                                      'watchLater' => _save(
                                        entry,
                                        watchLater: true,
                                      ),
                                      _ when action.startsWith('status:') =>
                                        _setStatus(
                                          entry,
                                          StreamingWatchStatus.values
                                              .firstWhere(
                                                (status) =>
                                                    status.name ==
                                                    action.substring(7),
                                              ),
                                        ),
                                      'share' => Share.chooseDocument(
                                        context,
                                        title: entry.title,
                                        subtitle: _source.name,
                                        body: entry.exportBody(source: _source),
                                        tags: [entry.playlistSourceKind.name],
                                        url: entry.url,
                                        imageUrls: entry.thumbnailUrl.isEmpty
                                            ? const []
                                            : [entry.thumbnailUrl],
                                      ),
                                      _ => _play(entry, visible: entries),
                                    },
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: 'open',
                                        child: Text(context.tr('Open')),
                                      ),
                                      if (_canCreateWatchRoom(entry))
                                        PopupMenuItem(
                                          value: 'createRoom',
                                          child: Text(
                                            context.tr('Create room'),
                                          ),
                                        ),
                                      if (streamingEntryCanSetStatus(
                                        entry,
                                        _source.kind,
                                      )) ...[
                                        PopupMenuItem(
                                          value: 'bookmark',
                                          child: Text(
                                            context.tr('Add to Bookmarks'),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'subscribe',
                                          child: Text(
                                            context.tr('Subscribe locally'),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'addToPlaylist',
                                          child: Text(
                                            context.tr('Add to playlist'),
                                          ),
                                        ),
                                        for (final StreamingWatchStatus status
                                            in streamingStatusesFor(
                                              _source.kind,
                                            ))
                                          PopupMenuItem(
                                            value: 'status:${status.name}',
                                            child: Text(
                                              context.tr(status.label),
                                            ),
                                          ),
                                      ],
                                      if (!entry.isGroupFolder) ...[
                                        PopupMenuItem(
                                          value: 'playlist',
                                          child: Text(
                                            context.tr(
                                              'Send to personal folder',
                                            ),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'watchLater',
                                          child: Text(
                                            context.tr('Watch Later'),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'addToPlaylist',
                                          child: Text(
                                            context.tr('Add to playlist'),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'share',
                                          child: Text(context.tr('Share')),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    );
                  }
                  // §677: rectangular 16:9 Feed cards,
                  // tablet 3 columns, phone responsive.
                  // Panel width, so splitview stays honest.
                  return ValueListenableBuilder<List<String>>(
                    valueListenable: context.read<Settings>().gridColumnsByMode,
                    builder: (context, _, _) => LayoutBuilder(
                      builder: (context, constraints) {
                        final layout = streamingCardGridLayout(
                          constraints.maxWidth,
                          chosenColumns: chosenGridColumns(
                            context,
                            context.read<Settings>(),
                          ),
                        );
                        return GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: layout.columns,
                                childAspectRatio: layout.aspectRatio,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final StreamingEntry entry = entries[index];
                            // §677: Feed video card design in
                            // Streaming — preview, avatar + title
                            // + author, like/bookmark/menu actions
                            // (Picarto guest cards had no
                            // preview/avatar).
                            // §727 (Okami 2026-12-19 20:06 CST):
                            // canonical card design — the whole
                            // card is cover + translucent strip
                            // (TranslucentCoverStrip, like
                            // Gallery/Feeds) with title, author
                            // and actions inside it, no solid
                            // block below; §726 accent LiveBadge.
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => _play(entry, visible: entries),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    // §730: no real preview -> the
                                    // app's own placeholder with the
                                    // channel avatar, never the
                                    // site's placeholder text.
                                    if (entry.thumbnailUrl.isNotEmpty &&
                                        !entry.secretUrl)
                                      Image.network(
                                        entry.thumbnailUrl,
                                        fit: BoxFit.cover,
                                        headers: mediaHttpHeaders(
                                          entry.thumbnailUrl,
                                        ),
                                        errorBuilder: (_, _, _) =>
                                            _cardPlaceholder(entry),
                                      )
                                    else
                                      _cardPlaceholder(entry),
                                    if (entry.isLive)
                                      const Positioned(
                                        left: 8,
                                        top: 8,
                                        child: LiveBadge(),
                                      ),
                                    if (!entry.isFolder &&
                                        entry.mediaKind ==
                                            PlaylistMediaKind.video)
                                      Center(
                                        child: Icon(
                                          entry.needsSignIn
                                              ? Icons.lock_outline
                                              : Icons.play_circle_outline,
                                          size: 40,
                                        ),
                                      ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: TranslucentCoverStrip(
                                        title: entry.title,
                                        // §698: tapping the author
                                        // opens the channel profile;
                                        // the rest of the card plays.
                                        details: InkWell(
                                          onTap: _channelOf(entry) == null
                                              ? null
                                              : () => _openChannel(entry),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              CircleAvatar(
                                                radius: 10,
                                                backgroundImage:
                                                    entry.avatarUrl.isNotEmpty
                                                    ? NetworkImage(
                                                        entry.avatarUrl,
                                                      )
                                                    : null,
                                                child: entry.avatarUrl.isEmpty
                                                    ? const Icon(
                                                        Icons.person_outline,
                                                        size: 12,
                                                      )
                                                    : null,
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  entry.author.isNotEmpty
                                                      ? entry.author
                                                      : entry.isFolder
                                                      ? 'Folder'
                                                      : _source.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        // §700: anime series cards are
                                        // folders (episode list) and
                                        // still get like/bookmark/
                                        // Watch Later/menu.
                                        trailing:
                                            (!entry.isFolder ||
                                                _source.kind ==
                                                    StreamingSourceKind
                                                        .anikoto ||
                                                _source.kind ==
                                                    StreamingSourceKind
                                                        .animeonsen ||
                                                _source.kind ==
                                                    StreamingSourceKind.anipm ||
                                                _source.kind ==
                                                    StreamingSourceKind
                                                        .animeav1)
                                            ? Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  // §800: no local like —
                                                  // heart only where it
                                                  // syncs with the account;
                                                  // otherwise the Bookmarks
                                                  // button takes its place
                                                  // (live keeps Subscribe
                                                  // locally below).
                                                  if (streamingHeartVisible(
                                                    _source,
                                                    entry,
                                                  ))
                                                    ValueListenableBuilder<
                                                      List<String>
                                                    >(
                                                      valueListenable: context
                                                          .read<Settings>()
                                                          .likedStreamingEntries,
                                                      builder: (context, liked, _) {
                                                        final bool isLiked =
                                                            _entryLiked(
                                                              entry,
                                                              liked,
                                                            );
                                                        return IconButton(
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          constraints:
                                                              const BoxConstraints(
                                                                minWidth: 36,
                                                                minHeight: 36,
                                                              ),
                                                          padding:
                                                              EdgeInsets.zero,
                                                          icon: Icon(
                                                            isLiked
                                                                ? Icons.favorite
                                                                : Icons
                                                                      .favorite_border,
                                                            color: isLiked
                                                                ? Theme.of(
                                                                        context,
                                                                      )
                                                                      .colorScheme
                                                                      .primary
                                                                : Colors.white,
                                                          ),
                                                          tooltip: context.tr(
                                                            'Like',
                                                          ),
                                                          onPressed: () =>
                                                              _toggleLike(
                                                                entry,
                                                              ),
                                                        );
                                                      },
                                                    )
                                                  else if (!entry.isLive)
                                                    IconButton(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      constraints:
                                                          const BoxConstraints(
                                                            minWidth: 36,
                                                            minHeight: 36,
                                                          ),
                                                      padding: EdgeInsets.zero,
                                                      icon: const Icon(
                                                        Icons.bookmark_border,
                                                        color: Colors.white,
                                                      ),
                                                      tooltip: context.tr(
                                                        'Add to Bookmarks',
                                                      ),
                                                      onPressed: () => _save(
                                                        entry,
                                                        watchLater: false,
                                                        bookmark: true,
                                                      ),
                                                    ),
                                                  // §683: bookmark and Watch
                                                  // Later are separate buttons
                                                  // beside like/menu (Okami:
                                                  // Watch Later was missing
                                                  // from Streaming cards; it
                                                  // hid behind the bookmark
                                                  // tooltip/menu). Bookmark
                                                  // sends to the personal
                                                  // folder (live: Subscribe
                                                  // locally); the clock is
                                                  // Watch Later, VOD only —
                                                  // lives stay in Streaming.
                                                  IconButton(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    constraints:
                                                        const BoxConstraints(
                                                          minWidth: 36,
                                                          minHeight: 36,
                                                        ),
                                                    padding: EdgeInsets.zero,
                                                    icon: Icon(
                                                      entry.isLive
                                                          ? Icons
                                                                .bookmark_border
                                                          : Icons
                                                                .folder_outlined,
                                                      color: Colors.white,
                                                    ),
                                                    tooltip: context.tr(
                                                      entry.isLive
                                                          ? 'Subscribe locally'
                                                          : 'Send to personal folder',
                                                    ),
                                                    onPressed: () =>
                                                        entry.isLive
                                                        ? _followOrSubscribe(
                                                            entry,
                                                          )
                                                        : _save(
                                                            entry,
                                                            watchLater: false,
                                                          ),
                                                  ),
                                                  if (!entry.isLive)
                                                    IconButton(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      constraints:
                                                          const BoxConstraints(
                                                            minWidth: 36,
                                                            minHeight: 36,
                                                          ),
                                                      padding: EdgeInsets.zero,
                                                      icon: const Icon(
                                                        Icons
                                                            .watch_later_outlined,
                                                        color: Colors.white,
                                                      ),
                                                      tooltip: context.tr(
                                                        'Watch Later',
                                                      ),
                                                      onPressed: () => _save(
                                                        entry,
                                                        watchLater: true,
                                                      ),
                                                    ),
                                                  PopupMenuButton<String>(
                                                    icon: const Icon(
                                                      Icons.more_vert,
                                                      color: Colors.white,
                                                    ),
                                                    padding: EdgeInsets.zero,
                                                    onSelected: (action) => switch (action) {
                                                      // §495: body/subtitle/tags from
                                                      // the source too; a secret URL
                                                      // and its thumbnail still never
                                                      // travel.
                                                      'share' => Share.chooseDocument(
                                                        context,
                                                        title: entry.title,
                                                        subtitle: _source.name,
                                                        body: entry.exportBody(
                                                          source: _source,
                                                        ),
                                                        tags: [
                                                          entry
                                                              .playlistSourceKind
                                                              .name,
                                                        ],
                                                        url: entry.secretUrl
                                                            ? null
                                                            : entry.url,
                                                        imageUrls:
                                                            entry.secretUrl ||
                                                                entry
                                                                    .thumbnailUrl
                                                                    .isEmpty
                                                            ? const []
                                                            : [
                                                                entry
                                                                    .thumbnailUrl,
                                                              ],
                                                      ),
                                                      'export' =>
                                                        Share.chooseDocument(
                                                          context,
                                                          export: true,
                                                          title: entry.title,
                                                          subtitle:
                                                              _source.name,
                                                          body: entry
                                                              .exportBody(
                                                                source: _source,
                                                              ),
                                                          tags: [
                                                            entry
                                                                .playlistSourceKind
                                                                .name,
                                                          ],
                                                          url: entry.secretUrl
                                                              ? null
                                                              : entry.url,
                                                          imageUrls:
                                                              entry.secretUrl ||
                                                                  entry
                                                                      .thumbnailUrl
                                                                      .isEmpty
                                                              ? const []
                                                              : [
                                                                  entry
                                                                      .thumbnailUrl,
                                                                ],
                                                        ),
                                                      'bookmark' => _save(
                                                        entry,
                                                        watchLater: false,
                                                        bookmark: true,
                                                      ),
                                                      'playlist' => _save(
                                                        entry,
                                                        watchLater: false,
                                                      ),
                                                      'addToPlaylist' =>
                                                        _addToLocalPlaylist(
                                                          entry,
                                                        ),
                                                      'createRoom' =>
                                                        _createWatchRoom(entry),
                                                      'sendVideos' =>
                                                        _saveToSection(
                                                          entry,
                                                          PlaylistMediaKind
                                                              .video,
                                                        ),
                                                      'sendMusic' =>
                                                        _saveToSection(
                                                          entry,
                                                          PlaylistMediaKind
                                                              .audio,
                                                        ),
                                                      'watchLater' => _save(
                                                        entry,
                                                        watchLater: true,
                                                      ),
                                                      'channel' => _openChannel(
                                                        entry,
                                                      ),
                                                      _
                                                          when action
                                                              .startsWith(
                                                                'status:',
                                                              ) =>
                                                        _setStatus(
                                                          entry,
                                                          StreamingWatchStatus
                                                              .values
                                                              .firstWhere(
                                                                (status) =>
                                                                    status
                                                                        .name ==
                                                                    action
                                                                        .substring(
                                                                          7,
                                                                        ),
                                                              ),
                                                        ),
                                                      'follow' =>
                                                        _followOrSubscribe(
                                                          entry,
                                                        ),
                                                      'sendPodcast' =>
                                                        _sendCreatorToPodcast(
                                                          entry,
                                                        ),
                                                      _ => _play(entry, visible: entries),
                                                    },
                                                    itemBuilder: (context) => [
                                                      PopupMenuItem(
                                                        value: 'play',
                                                        child: Text(
                                                          context.tr('Play'),
                                                        ),
                                                      ),
                                                      if (_canCreateWatchRoom(
                                                        entry,
                                                      ))
                                                        PopupMenuItem(
                                                          value: 'createRoom',
                                                          child: Text(
                                                            context.tr(
                                                              'Create room',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive)
                                                        PopupMenuItem(
                                                          value: 'bookmark',
                                                          child: Text(
                                                            context.tr(
                                                              'Add to Bookmarks',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive)
                                                        PopupMenuItem(
                                                          value: 'playlist',
                                                          child: Text(
                                                            context.tr(
                                                              'Send to personal folder',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive)
                                                        PopupMenuItem(
                                                          value:
                                                              'addToPlaylist',
                                                          child: Text(
                                                            context.tr(
                                                              'Add to playlist',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive &&
                                                          !entry.isFolder &&
                                                          entry.mediaKind ==
                                                              PlaylistMediaKind
                                                                  .video)
                                                        PopupMenuItem(
                                                          value: 'sendVideos',
                                                          child: Text(
                                                            context.tr(
                                                              'Send to Videos',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive &&
                                                          !entry.isFolder &&
                                                          entry.mediaKind ==
                                                              PlaylistMediaKind
                                                                  .audio)
                                                        PopupMenuItem(
                                                          value: 'sendMusic',
                                                          child: Text(
                                                            context.tr(
                                                              'Send to Music',
                                                            ),
                                                          ),
                                                        ),
                                                      if (!entry.isLive)
                                                        PopupMenuItem(
                                                          value: 'watchLater',
                                                          child: Text(
                                                            context.tr(
                                                              'Watch Later',
                                                            ),
                                                          ),
                                                        ),
                                                      if (_channelOf(entry) !=
                                                          null)
                                                        PopupMenuItem(
                                                          value: 'channel',
                                                          child: Text(
                                                            context.tr(
                                                              'View channel',
                                                            ),
                                                          ),
                                                        ),
                                                      if (streamingEntryCanSetStatus(
                                                        entry,
                                                        _source.kind,
                                                      ))
                                                        for (final StreamingWatchStatus
                                                            status
                                                            in streamingStatusesFor(
                                                              _source.kind,
                                                            ))
                                                          PopupMenuItem(
                                                            value:
                                                                'status:${status.name}',
                                                            child: Text(
                                                              context.tr(
                                                                status.label,
                                                              ),
                                                            ),
                                                          ),
                                                      if (!entry.isFolder)
                                                        PopupMenuItem(
                                                          value: 'follow',
                                                          child: Text(
                                                            context.tr(
                                                              streamingCanFollowCreator(
                                                                    _source,
                                                                  )
                                                                  ? 'Follow creator'
                                                                  : 'Subscribe locally',
                                                            ),
                                                          ),
                                                        ),
                                                      if (streamingCreatorPodcastCategory(
                                                        entry.category,
                                                      ))
                                                        PopupMenuItem(
                                                          value: 'sendPodcast',
                                                          child: Text(
                                                            context.tr(
                                                              'Send creator to Podcast',
                                                            ),
                                                          ),
                                                        ),
                                                      PopupMenuItem(
                                                        value: 'share',
                                                        child: Text(
                                                          context.tr('Share'),
                                                        ),
                                                      ),
                                                      PopupMenuItem(
                                                        value: 'export',
                                                        child: Text(
                                                          context.tr('Export'),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              )
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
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
        // §1205: selected fill is the accent; label and
        // icons take the readable foreground on it, never
        // the default that can match the fill.
        labelStyle: selected
            ? TextStyle(
                color: onAccentColor(
                  Theme.of(context).colorScheme.primaryContainer,
                ),
              )
            : null,
        label: Row(
          // §466: full-width top row, content centered.
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? onAccentColor(
                      Theme.of(context).colorScheme.primaryContainer,
                    )
                  : null,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Icon(
              Icons.arrow_drop_down,
              size: 18,
              color: selected
                  ? onAccentColor(
                      Theme.of(context).colorScheme.primaryContainer,
                    )
                  : null,
            ),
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
  // §671: search state is this page's own (section +
  // source account + panel/tab), kept per mode so
  // Follows/Subscriptions/Favourites never inherit the
  // New search and another panel never sees it.
  bool _searchOpen = false;
  final Map<MultimediaGalleryMode, String> _searchByMode = {};
  final TextEditingController _searchController = TextEditingController();
  int _loadGeneration = 0;

  String get _searchQuery => _searchByMode[_mode] ?? '';

  // §465/§627: the account this page shows is the picked
  // source, immutable for the page's life. It used to
  // follow later global Gallery account changes, so a
  // split/tab/last-used change could retarget this
  // page's posts, detail and Follow to another account.
  // Changing source goes through the Sources button
  // (§622), which replaces the page.
  Identity get _identity => widget.identity;
  List<Post> _posts = const [];
  // §671 Gallery parity: raw fetched posts kept so the
  // blacklist/clean/NSFW drawer filters can re-apply
  // without refetching or losing blocked posts.
  List<Post> _rawPosts = const [];
  PostFilter? _postFilter;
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
    // §671: Gallery blacklist filter bound to THIS
    // account's client, like Gallery's own page.
    final Client? filterClient = _detailClient();
    if (filterClient != null) {
      _postFilter = PostFilter(filterClient)..addListener(_postFilterChanged);
    }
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
      _posts = _filter(_rawPosts);
    });
    unawaited(_load(reset: true));
  }

  void _postFilterChanged() {
    if (!mounted) return;
    setState(() {
      _posts = _filter(_rawPosts);
    });
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_nsfwChanged);
    _searchController.dispose();
    _postFilter?.removeListener(_postFilterChanged);
    _postFilter?.dispose();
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
    // §671: Gallery blacklist/NSFW/AI filter, tracked so
    // the drawer blocked counts are real.
    final PostFilter? filter = _postFilter;
    return filter == null ? visible : filter.track(this, visible);
  }

  Future<List<Post>> _fetch(int page) async {
    switch (_mode) {
      case MultimediaGalleryMode.newPosts:
        // §456/§457: ask the source for this section's
        // type server-side; unfiltered newest + local
        // filter showed Inkbunny/SoFurry Music empty.
        // §671: the user's tags/terms join that type
        // query against this same account's corpus.
        return _source.fetchIdentityTags(
          identity: _identity,
          tags: multimediaSearchTags(
            multimediaGalleryTypeQuery(_identity.host, music: _music),
            _searchQuery,
          ),
          page: page,
        );
      case MultimediaGalleryMode.hot:
        final String typeQuery = multimediaSearchTags(
          multimediaGalleryTypeQuery(_identity.host, music: _music),
          _searchQuery,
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
            if (_searchQuery.trim().isEmpty ||
                record.post.description.toLowerCase().contains(
                  _searchQuery.trim().toLowerCase(),
                ) ||
                (record.post.uploaderName ?? '').toLowerCase().contains(
                  _searchQuery.trim().toLowerCase(),
                ))
              record.post,
        ];
    }
  }

  Future<void> _load({required bool reset}) async {
    // §671: a slower earlier search/mode load must never
    // paint over the current one.
    final int generation = ++_loadGeneration;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _posts = const [];
        _rawPosts = const [];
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
      if (!mounted || generation != _loadGeneration) return;
      final Set<int> seen = {for (final post in _rawPosts) post.id};
      setState(() {
        _rawPosts = [
          if (!reset) ..._rawPosts,
          for (final post in fetched)
            if (seen.add(post.id)) post,
        ];
        _posts = _filter(_rawPosts);
        _page = page;
        _hasMore =
            _mode != MultimediaGalleryMode.bookmarks && fetched.isNotEmpty;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _setMode(MultimediaGalleryMode mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
      _searchController.text = _searchQuery;
    });
    _load(reset: true);
  }

  // §671: submit searches this source in New (tags/terms
  // per source); clear empties it and returns to New.
  void _submitSearch(String value) {
    setState(() {
      _mode = MultimediaGalleryMode.newPosts;
      _searchByMode[MultimediaGalleryMode.newPosts] = value.trim();
    });
    _load(reset: true);
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchByMode.clear();
      _searchOpen = false;
      _mode = MultimediaGalleryMode.newPosts;
    });
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // §880: same plain-AppBar safety ☰ as Streaming
      // browse while a fullscreen hold hides the rail.
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ListenableBuilder(
          listenable: Listenable.merge([
            drawerCollapsedSwitch,
            fullscreenMenuHiddenCount,
          ]),
          builder: (context, _) => AppBar(
            leading: fullscreenMenuSafetyActive
                ? const FullscreenMenuSafetyButton()
                : null,
            // §1075: same centered source · user button
            // as Gallery Home and the Streaming feed;
            // the category stays in the rail/mode bar.
            title: Center(
              child: MultimediaSourcesButton(
                category: widget.category,
                identity: _identity,
                replaceCurrent: true,
              ),
            ),
            actions: [
              // §709: search bubble below, no top magnifier.
              // §1075: login + refresh, same order as
              // Streaming/Gallery; guest-only sources
              // never offer a login that does not exist.
              if (!sourceGuestOnly(_identity.host))
                IconButton(
                  icon: const Icon(Icons.login_outlined),
                  tooltip: context.tr('Sign in'),
                  onPressed: () async {
                    await openIdentitySignIn(context, _identity);
                    if (mounted) await _load(reset: true);
                  },
                ),
              // §671 Gallery parity: refresh, grid quilt and
              // the filter drawer (blacklist/clean/tags),
              // same controls as Gallery's post page.
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Refresh'),
                onPressed: () => _load(reset: true),
              ),
              const GalleryQuiltToggleButton(),
              const ContextDrawerButton(),
            ],
          ),
        ),
      ),
      drawer: routerDrawerFor(context),
      endDrawer: ContextDrawer(
        title: Text(context.tr('Posts')),
        children: [
          if (_postFilter != null) DrawerDenySwitch(filter: _postFilter),
          DrawerTagCounter(posts: _rawPosts, error: _error),
        ],
      ),
      // §709: yellow search bubble at the bottom,
      // like Gallery; no magnifier on top.
      floatingActionButton: MultimediaSearchFab(
        active: _searchQuery.trim().isNotEmpty,
        onPressed: () => setState(() => _searchOpen = !_searchOpen),
      ),
      body: Column(
        children: [
          MultimediaGalleryModeBar(
            identity: _identity,
            mode: _mode,
            onModeChanged: _setMode,
          ),
          if (_searchOpen)
            MultimediaSearchBar(
              controller: _searchController,
              hint: 'Search tags or terms',
              onSubmitted: _submitSearch,
              onClear: _clearSearch,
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
                      child: AutoWebSessionOpener(
                        errorText: friendlySourceError('$_error'),
                        identity: _identity,
                        onReturn: () => _load(reset: true),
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
                        _searchQuery.trim().isEmpty
                            ? 'No ${_music ? 'music' : 'video'} here yet.'
                            : context.tr('No results for this search.'),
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

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §1080 (Okami 2026-12-26 11:47 CST): «al abrir una
/// nueva pestaña, se puede mostrar una ventana tipo
/// navegador con los iconos de los modos, y los de la
/// sección general del menu en formato grid, como en
/// las paginas de new tab de navegador con los
/// enlaces? Y que incluya una barra de busqueda con
/// el boton de fuente y que al buscar nos lleve a
/// buscar a esa fuente de ese modo?»
///
/// The browser-style new tab, laid out like Muse
/// (Okami 2026-12-26 11:51–11:53 CST): LEFT the
/// icon grids (modes + the menu's general section),
/// CENTER the search bar (mode picker + that mode's
/// source button + field) with the Feeds New
/// Submissions and New Comics sections below it —
/// the very same pages, embedded — and RIGHT, where
/// Muse and the scheduled tasks sit, the recent
/// feeds. Narrow windows stack the same blocks.
/// Searching opens that mode's own search with the
/// query already applied, on the source the button
/// names: Gallery/Manga activate the picked identity
/// in this tab only, Streaming/Multimedia search the
/// picked source, Creator/Fiction/Feeds search their
/// local/subscribed content. [onTabChanged] lets the
/// workspace tab record the mode/route it moved to,
/// so its chip stops saying «New tab» once it leaves.
/// §1081: tablet/PC only, where the tabs/windows
/// system is enabled; on a phone the page refuses.
class NewTabPage extends StatefulWidget {
  const NewTabPage({super.key, this.onTabChanged});

  final void Function(DrawerMode mode, String route)? onTabChanged;

  @override
  State<NewTabPage> createState() => _NewTabPageState();
}

class _NewTabPageState extends State<NewTabPage> {
  final TextEditingController _queryController = TextEditingController();
  DrawerMode? _searchMode;
  int? _streamingSourceId;
  int? _multimediaSourceId;
  bool _multimediaPersonal = true;
  Future<List<Identity>>? _identitiesFuture;
  Future<List<StreamingSource>>? _sourcesFuture;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  DrawerMode get _tabMode =>
      DrawerModeScope.maybeOf(context)?.mode ??
      context.read<Settings>().drawerMode.value;

  DrawerMode get _mode => _searchMode ?? _tabMode;

  Future<List<Identity>> _identities() {
    return _identitiesFuture ??= () async {
      try {
        return dedupeRule34Identities(
          await context.read<IdentityClient>().all(),
        );
      } on Object {
        return const <Identity>[];
      }
    }();
  }

  Future<List<StreamingSource>> _sources() {
    return _sourcesFuture ??= () async {
      try {
        return await StreamingSourcesRepository(
          database: context.read<AppStorage>().sqlite,
        ).all();
      } on Object {
        return const <StreamingSource>[];
      }
    }();
  }

  void _tabChanged(DrawerMode mode, String route) {
    final void Function(DrawerMode, String)? callback = widget.onTabChanged;
    if (callback != null) {
      callback(mode, route);
    } else {
      context.read<Settings>().drawerMode.value = mode;
    }
  }

  void _openMode(DrawerMode mode) {
    _tabChanged(mode, '/');
    // The tab scope rebuilds with the new mode first,
    // so Home builds that mode's Home; replacing the
    // new tab keeps back from landing on it again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pushReplacementNamed('/');
    });
  }

  void _openDestination(NamedRouterDrawerDestination destination) {
    _tabChanged(_tabMode, destination.path);
    Navigator.of(context).pushNamed(destination.path);
  }

  Future<void> _search() async {
    final String query = _queryController.text.trim();
    final DrawerMode mode = _mode;
    Identity? effectiveIdentity;
    if (mode.isGalleryVariant) {
      // Search runs on the source the button names:
      // activate it in this tab only when the tab was
      // still on another variant's source.
      final Identity? effective = await _effectiveIdentity(mode);
      effectiveIdentity = effective;
      if (!mounted) return;
      Identity? current;
      try {
        current = context.read<IdentityClient?>()?.identity;
      } on Object {
        current = null;
      }
      if (effective != null && effective.id != current?.id) {
        activateIdentityForPanel(context, effective.id);
      }
    }
    _tabChanged(mode, '/search');
    final Widget page = switch (mode) {
      // §1454: Manga search on a solo-pools source
      // searches its pools, never loose posts.
      DrawerMode.manga
          when effectiveIdentity != null &&
              isPoolsOnlyDualSource(
                effectiveIdentity.host,
                headers: effectiveIdentity.headers,
              ) =>
        PoolsPage(search: PoolParams(name: query)),
      DrawerMode.viewer ||
      DrawerMode.manga => PostsPage(params: PostParams(tags: query)),
      DrawerMode.creator => CreatorSearchPage(initialQuery: query),
      DrawerMode.characters => CharactersSearchPage(initialQuery: query),
      DrawerMode.feeds => FeedsSearchPage(initialQuery: query),
      DrawerMode.multimedia => await _multimediaSearchPage(query),
      DrawerMode.streaming => StreamingSectionPage(
        mode: StreamingBrowseMode.newStreams,
        searchOpen: true,
        initialSearchQuery: query,
        sourceId: _streamingSourceId,
      ),
    };
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<Widget> _multimediaSearchPage(String query) async {
    final String musicTitle = context.tr('Music');
    if (!_multimediaPersonal && _multimediaSourceId != null) {
      final List<StreamingSource> sources = await _sources();
      final StreamingSource? source = sources
          .where((s) => s.id == _multimediaSourceId)
          .firstOrNull;
      if (source != null) {
        return StreamingSourceBrowsePage(
          source: source,
          initialSearchOpen: true,
          initialSearchQuery: query,
        );
      }
    }
    return PlaylistPage(
      title: musicTitle,
      initialSection: PlaylistSection.audio,
      initialSearchQuery: query,
    );
  }

  @override
  Widget build(BuildContext context) {
    // §1081 (Okami 2026-12-26 12:08 CST): «Esta
    // ventana no se podra usar en telefono, solo en
    // tablet y pc, osea solo en plataformas donde
    // esta habilitado el sistema de pestañas y
    // ventanas». The + only exists in the workspace
    // tab bar, but this route also lives in the
    // primary Navigator (restore, detached window),
    // so the page itself refuses where the
    // tabs/windows system is off — phone, tablet in
    // portrait, narrow PC window — with the menu and
    // a way Home, never the grids/search. Widening
    // or rotating back brings the page back.
    if (!tabsWindowsEnabledForContext(context)) {
      return Scaffold(
        appBar: TransparentAppBar(
          child: DefaultAppBar(
            title: Text(context.tr('New tab')),
            showIdentitySwitcher: false,
          ),
        ),
        drawer: routerDrawerFor(context),
        body: Center(
          key: const ValueKey('new-tab-unavailable'),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tab_outlined, size: 48),
                const SizedBox(height: 16),
                Text(
                  context.tr(
                    'New tab is only available on tablet and PC, where tabs and windows are enabled.',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => _openMode(_tabMode),
                  child: Text(context.tr('Home')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final Settings settings = context.watch<Settings>();
    final List<DrawerMode> modes = settings.enabledDrawerModes;
    final RouterDrawerController? controller = context
        .watch<RouterDrawerController?>();
    final List<NamedRouterDrawerDestination> general = [
      for (final RouterDrawerDestination destination
          in controller?.destinations ?? const <RouterDrawerDestination>[])
        if (destination is NamedRouterDrawerDestination &&
            destination.group == 'settings' &&
            (destination.visible?.call(context) ?? true))
          destination,
    ];
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('New tab')),
          showIdentitySwitcher: false,
        ),
      ),
      drawer: routerDrawerFor(context),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final Widget left = _iconGrids(context, modes, general);
          final Widget center = _centerColumn(context, modes);
          final Widget right = _recentFeeds(context);
          if (constraints.maxWidth < 1100) {
            // Narrow: same blocks stacked — search,
            // grids, New Submissions, New Comics, then
            // recent feeds below.
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
              children: [
                center,
                const SizedBox(height: 36),
                left,
                const SizedBox(height: 36),
                SizedBox(height: 640, child: right),
              ],
            );
          }
          // §1080 Muse layout, three zones: icon
          // grids LEFT, search + New Submissions / New
          // Comics CENTER, recent feeds RIGHT.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.24).clamp(300.0, 380.0),
                child: ListView(
                  key: const ValueKey('new-tab-left-grids'),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                  children: [left],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: ListView(
                  key: const ValueKey('new-tab-center'),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                  children: [center],
                ),
              ),
              const VerticalDivider(width: 1),
              SizedBox(
                width: (constraints.maxWidth * 0.30).clamp(340.0, 460.0),
                child: Padding(
                  key: const ValueKey('new-tab-right-feeds'),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: right,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _hasStorage {
    try {
      context.read<AppStorage>();
      return true;
    } on Object {
      return false;
    }
  }

  /// Left zone: mode icons + general section grid.
  Widget _iconGrids(
    BuildContext context,
    List<DrawerMode> modes,
    List<NamedRouterDrawerDestination> general,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, 'Modes'),
        const SizedBox(height: 12),
        _shortcutGrid(
          context,
          tiles: [
            for (final DrawerMode mode in modes)
              _ShortcutTile(
                key: ValueKey('new-tab-mode-${mode.name}'),
                icon: Icon(mode.icon, size: 28),
                label: context.tr(mode.label),
                selected: mode == _mode,
                onTap: () => _openMode(mode),
              ),
          ],
        ),
        if (general.isNotEmpty) ...[
          const SizedBox(height: 28),
          _sectionTitle(context, 'General'),
          const SizedBox(height: 12),
          _shortcutGrid(
            context,
            tiles: [
              for (final NamedRouterDrawerDestination destination in general)
                _ShortcutTile(
                  key: ValueKey('new-tab-general-${destination.path}'),
                  icon: destination.icon ?? const Icon(Icons.link),
                  label: context.tr(destination.name),
                  onTap: (destination.enabled?.call(context) ?? true)
                      ? () => _openDestination(destination)
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Center zone: search bar, with the Feeds New
  /// Submissions and New Comics below it — the same
  /// pages the Feeds menu opens, embedded (§1080:
  /// «Reutiliza el New Submissions y el New Comics
  /// de feeds»).
  Widget _centerColumn(BuildContext context, List<DrawerMode> modes) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _searchBar(context, modes),
        const SizedBox(height: 28),
        _embeddedSection(
          context,
          title: 'New Submissions',
          route: '/new-submissions',
          child: _hasStorage
              ? const NewSubmissionsPage(embedded: true)
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 28),
        _embeddedSection(
          context,
          title: 'New Comics',
          route: '/feeds/new-comics',
          child: _hasStorage
              ? const NewComicsPage(embedded: true)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// One Feeds section living in the center column,
  /// with its title and a way to open it full-page.
  Widget _embeddedSection(
    BuildContext context, {
    required String title,
    required String route,
    required Widget child,
  }) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _sectionTitle(context, title)),
            IconButton(
              tooltip: context.tr(title),
              icon: const Icon(Icons.open_in_full, size: 20),
              onPressed: () {
                _tabChanged(DrawerMode.feeds, route);
                Navigator.of(context).pushNamed(route);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          height: 460,
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ],
    );
  }

  /// Recent feeds on the right, like Muse's side.
  Widget _recentFeeds(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _sectionTitle(context, 'Recent feeds')),
            IconButton(
              tooltip: context.tr('Feeds'),
              icon: const Icon(Icons.open_in_full, size: 20),
              onPressed: () => _openMode(DrawerMode.feeds),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _hasStorage
              ? const FeedsPage(manage: false, embedded: true)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Text(
      context.tr(title),
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    );
  }

  Widget _shortcutGrid(BuildContext context, {required List<Widget> tiles}) {
    return GridView.extent(
      maxCrossAxisExtent: 104,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      // §1081: at tablet landscape width the left
      // column is at its narrowest and 0.82 clipped
      // the two-line labels; taller tiles fit.
      childAspectRatio: 0.75,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: tiles,
    );
  }

  Widget _searchBar(BuildContext context, List<DrawerMode> modes) {
    final ThemeData theme = Theme.of(context);
    final Widget modePicker = PopupMenuButton<DrawerMode>(
      key: const ValueKey('new-tab-search-mode'),
      tooltip: context.tr('Modes'),
      initialValue: _mode,
      onSelected: (mode) => setState(() => _searchMode = mode),
      itemBuilder: (context) => [
        for (final DrawerMode mode in modes)
          PopupMenuItem<DrawerMode>(
            value: mode,
            child: Row(
              children: [
                Icon(mode.icon, size: 20),
                const SizedBox(width: 10),
                Text(context.tr(mode.label)),
                if (mode == _mode) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check, size: 18),
                ],
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_mode.icon, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                context.tr(_mode.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
          ],
        ),
      ),
    );
    final Widget field = Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('new-tab-search-field'),
            controller: _queryController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: context.tr('Search'),
              border: InputBorder.none,
            ),
            onSubmitted: (_) => _search(),
          ),
        ),
        IconButton(
          key: const ValueKey('new-tab-search-button'),
          tooltip: context.tr('Search'),
          icon: const Icon(Icons.search),
          onPressed: _search,
        ),
      ],
    );
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        // §1080: the left column is chat-width, so the
        // mode + source buttons sit above the field
        // there; a wide bar keeps everything in one row.
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 560
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        modePicker,
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _sourceButton(context),
                          ),
                        ),
                      ],
                    ),
                    field,
                  ],
                )
              : Row(
                  children: [
                    modePicker,
                    _sourceButton(context),
                    Expanded(child: field),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _sourceButton(BuildContext context) {
    return switch (_mode) {
      DrawerMode.viewer || DrawerMode.manga => _gallerySourceButton(context),
      DrawerMode.streaming => _streamingSourceButton(context),
      DrawerMode.multimedia => _multimediaSourceButton(context),
      DrawerMode.characters => const CharactersSourcesButton(),
      DrawerMode.feeds => _pillButton(
        context,
        icon: const Icon(Icons.rss_feed, size: 24),
        label: context.tr('Feeds'),
        tooltip: context.tr('Sources'),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const FeedsPage())),
      ),
      DrawerMode.creator => _pillButton(
        context,
        icon: const Icon(Icons.folder_outlined, size: 24),
        label: context.tr('Local'),
        tooltip: context.tr('Local'),
        onTap: null,
      ),
    };
  }

  Widget _pillButton(
    BuildContext context, {
    required Widget icon,
    required String label,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onTap != null)
                const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
            ],
          ),
        ),
      ),
    );
  }

  Future<Identity?> _effectiveIdentity(DrawerMode mode) async {
    final Settings settings = context.read<Settings>();
    Identity? current;
    try {
      current = context.read<IdentityClient?>()?.identity;
    } on Object {
      current = null;
    }
    final bool manga = mode == DrawerMode.manga;
    final List<Identity> visible = [
      for (final Identity identity in await _identities())
        if (galleryVariantSourceVisible(
              identity.host,
              headers: identity.headers,
              mangaMode: manga,
            ) &&
            (settings.aiEnabled.value || !sourceAiChecked(identity.host)) &&
            (!sourceHiddenWhenNsfwOff(identity.host) ||
                !settings.hideNsfwPublished.value))
          identity,
    ];
    return visible.where((i) => i.id == current?.id).firstOrNull ??
        visible.firstOrNull ??
        current;
  }

  /// Gallery/Manga: the exact identity the search will
  /// run on — the tab's own when it belongs to this
  /// variant, else the first source of the variant —
  /// picked through the shared switcher sheet scoped
  /// to the search mode, so Manga never lists Gallery
  /// sources or the other way round (§707).
  Widget _gallerySourceButton(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    Identity? current;
    try {
      current = context.watch<IdentityClient?>()?.identity;
    } on Object {
      current = null;
    }
    return FutureBuilder<List<Identity>>(
      future: _identities(),
      builder: (context, snapshot) {
        final bool manga = _mode == DrawerMode.manga;
        final List<Identity> visible = [
          for (final Identity identity in snapshot.data ?? const <Identity>[])
            if (galleryVariantSourceVisible(
                  identity.host,
                  headers: identity.headers,
                  mangaMode: manga,
                ) &&
                (settings.aiEnabled.value || !sourceAiChecked(identity.host)) &&
                (!sourceHiddenWhenNsfwOff(identity.host) ||
                    !settings.hideNsfwPublished.value))
              identity,
        ];
        final Identity? effective =
            visible.where((i) => i.id == current?.id).firstOrNull ??
            visible.firstOrNull ??
            current;
        if (effective == null) {
          return _pillButton(
            context,
            icon: Icon(_mode.icon, size: 24),
            label: context.tr(_mode.label),
            tooltip: context.tr('Sources'),
            onTap: null,
          );
        }
        return _pillButton(
          context,
          icon: IdentityStatusBadgeForIdentity(
            identity: effective,
            child: SiteFavicon(url: effective.host, size: 24),
          ),
          label: identitySwitcherLabel(effective),
          tooltip: context.tr('Sources'),
          onTap: () async {
            final DrawerModeScope? outer = DrawerModeScope.maybeOf(context);
            await showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (sheetContext) => DrawerModeScope(
                mode: _mode,
                isSecondaryPanel: outer?.isSecondaryPanel ?? false,
                hasInlineMenu: outer?.hasInlineMenu ?? false,
                identityId: outer?.identityId ?? effective.id,
                onIdentityChanged: outer?.onIdentityChanged,
                onModeChanged: (mode) => setState(() => _searchMode = mode),
                child: IdentitySwitcherSheet(parentContext: context),
              ),
            );
            // Picking in the sheet activates that identity
            // in this tab; refresh the list behind it.
            if (mounted) {
              setState(() => _identitiesFuture = null);
            }
          },
        );
      },
    );
  }

  Widget _streamingSourceButton(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return FutureBuilder<List<StreamingSource>>(
      future: _sources(),
      builder: (context, snapshot) {
        final List<StreamingSource> sources = [
          for (final StreamingSource source
              in snapshot.data ?? const <StreamingSource>[])
            if (source.category == MultimediaSourceCategory.streaming &&
                (!settings.hideNsfwPublished.value || !source.nsfw))
              source,
        ];
        final StreamingSource? effective =
            sources.where((s) => s.id == _streamingSourceId).firstOrNull ??
            streamingHomeSource(
              sources,
              settings.activeStreamingSource.value,
              hideNsfw: settings.hideNsfwPublished.value,
            );
        // Keep the searched source the one the button
        // names, even before the user picks another.
        if (effective?.id != null && _streamingSourceId != effective!.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _streamingSourceId = effective.id);
            }
          });
        }
        return _pillButton(
          context,
          icon: effective == null
              ? const Icon(Icons.live_tv, size: 24)
              : SiteFavicon(
                  url: effective.baseUrl,
                  size: 24,
                  networkFallback: true,
                ),
          label: effective == null
              ? context.tr('Streaming')
              : streamingSourceSwitcherLabel(effective),
          tooltip: context.tr('Sources'),
          onTap: () => _pickSource(
            context,
            sources: sources,
            selectedId: effective?.id,
            onPick: (source) => setState(() => _streamingSourceId = source?.id),
          ),
        );
      },
    );
  }

  Widget _multimediaSourceButton(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return FutureBuilder<List<StreamingSource>>(
      future: _sources(),
      builder: (context, snapshot) {
        final List<StreamingSource> sources = [
          for (final StreamingSource source
              in snapshot.data ?? const <StreamingSource>[])
            if (source.category != MultimediaSourceCategory.streaming &&
                (!settings.hideNsfwPublished.value || !source.nsfw))
              source,
        ];
        final StreamingSource? effective = _multimediaPersonal
            ? null
            : sources.where((s) => s.id == _multimediaSourceId).firstOrNull;
        return _pillButton(
          context,
          icon: effective == null
              ? const Icon(Icons.folder_outlined, size: 24)
              : SiteFavicon(
                  url: effective.baseUrl,
                  size: 24,
                  networkFallback: true,
                ),
          label: effective == null
              ? context.tr('Personal')
              : streamingSourceSwitcherLabel(effective),
          tooltip: context.tr('Sources'),
          onTap: () => _pickSource(
            context,
            sources: sources,
            selectedId: effective?.id,
            personalLabel: context.tr('Personal'),
            onPick: (source) => setState(() {
              _multimediaPersonal = source == null;
              _multimediaSourceId = source?.id;
            }),
          ),
        );
      },
    );
  }

  Future<void> _pickSource(
    BuildContext context, {
    required List<StreamingSource> sources,
    required int? selectedId,
    required ValueChanged<StreamingSource?> onPick,
    String? personalLabel,
  }) async {
    final (bool, StreamingSource?)? pick =
        await showModalBottomSheet<(bool, StreamingSource?)>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                if (personalLabel != null)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(personalLabel),
                    trailing: selectedId == null
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop((true, null)),
                  ),
                for (final StreamingSource source in sources)
                  ListTile(
                    leading: SiteFavicon(
                      url: source.baseUrl,
                      size: 28,
                      networkFallback: true,
                    ),
                    title: Text(streamingSourceSwitcherLabel(source)),
                    subtitle: Text(context.tr(source.category.label)),
                    trailing: source.id == selectedId
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop((true, source)),
                  ),
                if (sources.isEmpty && personalLabel == null)
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(context.tr('Add streaming sources')),
                    onTap: () => Navigator.of(sheetContext).pop((false, null)),
                  ),
              ],
            ),
          ),
        );
    if (!mounted || !context.mounted || pick == null) return;
    if (!pick.$1) {
      // No Streaming source yet: the shared sheet adds
      // one; searching afterwards names it.
      await showMultimediaSourcesSheet(
        context,
        category: MultimediaSourceCategory.streaming,
        allowedCategories: streamingModeCategories,
      );
      if (mounted) setState(() => _sourcesFuture = null);
      return;
    }
    onPick(pick.$2);
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          decoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 2,
                  ),
                )
              : null,
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: theme.colorScheme.primary.withValues(
                  alpha: 0.14,
                ),
                foregroundColor: theme.colorScheme.primary,
                child: icon,
              ),
              const SizedBox(height: 6),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

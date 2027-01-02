import 'dart:async';
import 'dart:math' as math;

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

/// §605/606: source is independent per split panel.
/// Switching in the secondary panel only sets its own
/// source; switching in the primary panel pins the
/// secondary to its current source first when it was
/// sharing, so neither panel moves the other. Like/
/// bookmark then act with the panel's exact account
/// (its own IdentityClient/Client providers).
void activateIdentityForPanel(BuildContext context, int identityId) {
  final Settings settings = context.read<Settings>();
  final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
  // §650: capture this panel's Navigator, route stack and
  // account store before switching. The section open here
  // stays open on the new source; only a section the new
  // source does not have falls back to Home (never to
  // whatever section was restored at app start).
  final NavigatorState? navigator =
      MenuNavigatorScope.maybeOf(context) ?? Navigator.maybeOf(context);
  AnyRouteObserver? observer;
  RouterDrawerController? controller;
  IdentityClient? identities;
  try {
    observer = context.read<AnyRouteObserver?>();
  } on Object catch (_) {
    observer = null;
  }
  try {
    controller = context.read<RouterDrawerController?>();
  } on Object catch (_) {
    controller = null;
  }
  try {
    identities = context.read<IdentityClient?>();
  } on Object catch (_) {
    identities = null;
  }
  final String? section = observer?.currentSection(
    controller?.routes.keys.toSet() ?? const {},
  );
  if (scope?.onIdentityChanged != null) {
    scope!.onIdentityChanged!(identityId);
  } else if (scope?.isSecondaryPanel ?? false) {
    settings.splitViewIdentity.value = identityId;
  } else {
    if (settings.splitViewEnabled.value &&
        settings.splitViewIdentity.value == 0 &&
        settings.identity.value != 0 &&
        settings.identity.value != identityId) {
      settings.splitViewIdentity.value = settings.identity.value;
    }
    unawaited(context.read<IdentityClient>().activate(identityId));
  }
  if (navigator == null ||
      identities == null ||
      section == null ||
      section == '/') {
    return;
  }
  unawaited(() async {
    final Identity? target = await identities!.getOrNull(identityId);
    if (target == null || !navigator.mounted) return;
    if (gallerySectionAvailableForSource(
      section,
      host: target.host,
      username: target.username,
      headers: target.headers,
      hideNsfw: settings.hideNsfwPublished.value,
    )) {
      return;
    }
    // After the switcher sheet closes, so the reset does
    // not eat the sheet's own pop.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator.mounted) resetNavigatorTo(navigator, '/');
    });
  }());
}

/// The colored setup-state dot shown on an identity's favicon.
class IdentityStatusDot extends StatelessWidget {
  const IdentityStatusDot({super.key, required this.status, this.size = 10});

  final IdentityStatus status;
  final double size;

  Color get color => switch (status) {
    IdentityStatus.ok => Colors.green,
    // Same amber as the web-session warning in the drawer.
    IdentityStatus.warning => Colors.amber[700]!,
    IdentityStatus.error => Colors.red,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).canvasColor, width: 1.5),
      ),
    );
  }
}

/// The status badge for an identity, reflecting the last
/// availability check when this is the active identity: a Twitter
/// identity whose Nitter instance did not answer shows amber
/// instead of green (see `identityStatusWithAvailability` and
/// `AccountClient.nitterAvailable`), and a FurAffinity identity
/// whose probe reported an expired session or a challenge shows
/// amber the same way (see `AccountClient.furAffinityAvailable`).
/// Other identities — which have no client and no check result —
/// show their local [identityStatus], and so does the active
/// identity until its first check runs.
class IdentityStatusBadgeForIdentity extends StatelessWidget {
  const IdentityStatusBadgeForIdentity({
    super.key,
    required this.identity,
    required this.child,
  });

  final Identity identity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Client? client;
    try {
      client = context.watch<Client?>();
    } on Object catch (_) {
      client = null;
    }
    bool isActive;
    try {
      isActive = context.watch<IdentityClient?>()?.identity.id == identity.id;
    } on Object catch (_) {
      isActive = false;
    }
    if (client == null || !isActive) {
      return IdentityStatusBadge(
        status: identityStatus(identity),
        child: child,
      );
    }
    if (isTwitterHost(identity.host)) {
      final Client activeClient = client;
      return ValueListenableBuilder<bool?>(
        valueListenable: activeClient.accounts.nitterAvailable,
        builder: (context, nitterAvailable, child) =>
            ValueListenableBuilder<bool?>(
              valueListenable: activeClient.accounts.fxTwitterAvailable,
              builder: (context, fxTwitterAvailable, child) =>
                  IdentityStatusBadge(
                    status: identityStatusWithAvailability(
                      identity,
                      nitterAvailable: nitterAvailable,
                      fxTwitterAvailable: fxTwitterAvailable,
                    ),
                    child: child!,
                  ),
              child: child,
            ),
        child: child,
      );
    }
    if (isFurAffinityHost(identity.host)) {
      return ValueListenableBuilder<bool?>(
        valueListenable: client.accounts.furAffinityAvailable,
        builder: (context, furAffinityAvailable, child) => IdentityStatusBadge(
          status: identityStatusWithAvailability(
            identity,
            furAffinityAvailable: furAffinityAvailable,
          ),
          child: child!,
        ),
        child: child,
      );
    }
    if (isBlueskyHost(identity.host)) {
      return ValueListenableBuilder<bool?>(
        valueListenable: client.accounts.blueskyAvailable,
        builder: (context, blueskyAvailable, child) => IdentityStatusBadge(
          status: identityStatusWithAvailability(
            identity,
            blueskyAvailable: blueskyAvailable,
          ),
          child: child!,
        ),
        child: child,
      );
    }
    if (isPixivHost(identity.host)) {
      return ValueListenableBuilder<bool?>(
        valueListenable: client.accounts.pixivAvailable,
        builder: (context, pixivAvailable, child) => IdentityStatusBadge(
          status: identityStatusWithAvailability(
            identity,
            pixivAvailable: pixivAvailable,
          ),
          child: child!,
        ),
        child: child,
      );
    }
    if (isRedditHost(identity.host)) {
      return ValueListenableBuilder<bool?>(
        valueListenable: client.accounts.redditAvailable,
        builder: (context, redditAvailable, child) => IdentityStatusBadge(
          status: identityStatusWithAvailability(
            identity,
            redditAvailable: redditAvailable,
          ),
          child: child!,
        ),
        child: child,
      );
    }
    if (isFursuitDbHost(identity.host)) {
      return ValueListenableBuilder<bool?>(
        valueListenable: client.accounts.fursuitDbAvailable,
        builder: (context, fursuitDbAvailable, child) => IdentityStatusBadge(
          status: identityStatusWithAvailability(
            identity,
            fursuitDbAvailable: fursuitDbAvailable,
          ),
          child: child!,
        ),
        child: child,
      );
    }
    return IdentityStatusBadge(status: identityStatus(identity), child: child);
  }
}

/// Overlays an [IdentityStatusDot] on the top-right corner of
/// [child] (§361: bottom-right is the DEV badge on account
/// avatars).
class IdentityStatusBadge extends StatelessWidget {
  const IdentityStatusBadge({
    super.key,
    required this.status,
    required this.child,
  });

  final IdentityStatus status;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -2,
          top: -2,
          child: IdentityStatusDot(status: status),
        ),
      ],
    );
  }
}

/// Label shown next to the source favicon on desktop/wide
/// layouts: source name (preset name, or the host for a custom
/// source) and username, `Anonymous` when there is none.
/// §1209 (Okami 2026-12-30 13:18 CST, HentaiDB Manga header
/// «Anonymous» with no sign-in anywhere): a guest-only source
/// really has no sign-in on the site (§1038), so say that in
/// the header instead of a bare Anonymous that reads like a
/// missing login option.
String identitySwitcherLabel(Identity identity) {
  final String source =
      sourcePresetForHost(identity.host)?.name ?? linkToDisplay(identity.host);
  final String? username = identity.username?.trim();
  final String user = username != null && username.isNotEmpty
      ? username
      : sourceGuestOnly(identity.host)
      ? 'Guest (no sign-in)'
      : 'Anonymous';
  return '$source · $user';
}

/// The source switcher button: the current source's favicon with its
/// status dot and a chevron. Opens the [IdentitySwitcherSheet].
///
/// Used as the Home page's app-bar title (where the app icon used to
/// be) and as an app-bar action on the other pages (see
/// [DefaultAppBar.showIdentitySwitcher]).
class IdentitySwitcherButton extends StatefulWidget {
  const IdentitySwitcherButton({super.key});

  @override
  State<IdentitySwitcherButton> createState() => _IdentitySwitcherButtonState();
}

class _IdentitySwitcherButtonState extends State<IdentitySwitcherButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    Identity? identity;
    try {
      identity = context.watch<IdentityClient?>()?.identity;
    } on Object catch (_) {
      identity = null;
    }
    if (identity == null) return const SizedBox.shrink();
    final bool showLabel =
        Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width >= 600;
    final String label = identitySwitcherLabel(identity);
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          // §611: tooltip names the action, below the bar,
          // never covering the button.
          message: context.tr('Sources'),
          preferBelow: true,
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: InkWell(
              key: const Key('identity-switcher-button'),
              // §611: the whole icon+text+chevron zone is
              // clickable, but the faint hover circle is
              // centered on the source icon/avatar only —
              // InkResponse centered it on the whole wide
              // button, landing over the text (blep.art).
              hoverColor: Colors.transparent,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              onTap: () => showIdentitySwitcherSheet(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 76, minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          key: const Key('identity-switcher-hover-circle'),
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _hovered
                                ? theme.colorScheme.onSurface.withValues(
                                    alpha: 0.08,
                                  )
                                : Colors.transparent,
                          ),
                          alignment: Alignment.center,
                          child: IdentityStatusBadgeForIdentity(
                            identity: identity,
                            child: SiteFavicon(url: identity.host, size: 26),
                          ),
                        ),
                        if (showLabel) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 240),
                            child: Text(
                              // §1209: translate the guest suffix;
                              // source/username stay as-is.
                              label
                                  .replaceAll(
                                    'Guest (no sign-in)',
                                    context.tr('Guest (no sign-in)'),
                                  )
                                  .replaceAll(
                                    'Anonymous',
                                    context.tr('Anonymous'),
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        const SizedBox(width: 2),
                        const Dimmed(
                          child: Icon(Icons.keyboard_arrow_down, size: 18),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isRedditHost(identity.host))
          RedditSubredditSwitcherButton(identity: identity),
      ],
    );
  }
}

/// Global NSFW + AI switches shared by Sources sheet and the
/// user menu; both write the same Settings values.
class GlobalContentSwitches extends StatelessWidget {
  const GlobalContentSwitches({
    super.key,
    this.showAi = true,
    this.showCustomHosts = true,
  });

  final bool showAi;
  final bool showCustomHosts;

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    // Rebuild when the language changes in the initial setup
    // step itself, not only on the next navigation.
    return ValueListenableBuilder<String>(
      valueListenable: settings.interfaceLanguage,
      builder: (context, language, child) => _build(context, settings),
    );
  }

  Widget _build(BuildContext context, Settings settings) {
    // Task 9: these switches are part of the initial setup,
    // so their strings follow the chosen interface language
    // (task 14) like the language and Dev Tools strings.
    final bool es = settings.normalizedInterfaceLanguage == 'es';
    String t(String en, String esText) => es ? esText : en;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: settings.hideNsfwPublished,
          builder: (context, hide, _) => SwitchListTile(
            secondary: const Icon(Icons.explicit),
            title: const Text('NSFW'),
            subtitle: Text(
              hide
                  ? t(
                      'Adult content hidden everywhere',
                      'Contenido adulto oculto en todas partes',
                    )
                  : t('Show adult content', 'Mostrar contenido adulto'),
            ),
            value: !hide,
            onChanged: (value) => settings.hideNsfwPublished.value = !value,
          ),
        ),
        if (showAi && showCustomHosts)
          ValueListenableBuilder<bool>(
            valueListenable: settings.customHostsEnabled,
            builder: (context, enabled, _) => SwitchListTile(
              secondary: const Icon(Icons.language),
              title: Text(context.tr('Enable custom hosts')),
              subtitle: Text(
                context.tr('Allow adding compatible sites by host'),
              ),
              value: enabled,
              onChanged: (value) => settings.customHostsEnabled.value = value,
            ),
          ),
        if (showAi)
          ValueListenableBuilder<bool>(
            valueListenable: settings.aiEnabled,
            builder: (context, enabled, _) => SwitchListTile(
              secondary: const Icon(Icons.smart_toy),
              title: Text(t('AI sources and tags', 'Fuentes y tags IA')),
              subtitle: Text(
                enabled
                    ? t(
                        'Allow AI sources (blep.art, Tantabus) '
                            'and AI-tagged content',
                        'Permitir fuentes IA (blep.art, '
                            'Tantabus) y contenido con tags IA',
                      )
                    : t(
                        'AI sources hidden; AI tags blocked '
                            'in DeviantArt, Bluesky and other '
                            'sources',
                        'Fuentes IA ocultas; tags IA '
                            'bloqueados en DeviantArt, Bluesky '
                            'y demás fuentes',
                      ),
              ),
              value: enabled,
              onChanged: (value) => settings.aiEnabled.value = value,
            ),
          ),
      ],
    );
  }
}

/// Add-source selector (Okami 2026-12-08): the + / Add source
/// action first opens this Gallery-style source window; picking
/// a source continues to its add/sign-in/guest form. Custom
/// Host stays manual (no preset/recommendation).
Future<void> showAddSourceSheet(BuildContext context) {
  final Settings settings = context.read<Settings>();
  // §418: from the menu header there is no Navigator
  // ancestor; open the sheet on the menu's Navigator.
  // §570: capture the Navigator (and every string) now:
  // opening the sheet rolls the unrolled menu back to the
  // rail and unmounts the header that opened it, so the
  // opener's context is defunct by the time a preset is
  // tapped and navigating through it silently did
  // nothing (Add source from the collapsed menu, while
  // the source button — whose context stays mounted —
  // worked).
  final NavigatorState? navigator = MenuNavigatorScope.maybeOf(context);
  final BuildContext sheetHost = navigator?.context ?? context;
  final String addSourceTitle = context.tr('Add source');
  final String customHostTitle = context.tr('Custom host');
  final String customHostSubtitle = context.tr(
    'Add a compatible site by its host URL',
  );
  final DrawerMode addMode =
      DrawerModeScope.maybeOf(context)?.mode ?? settings.drawerMode.value;
  final bool mangaMode = addMode == DrawerMode.manga;
  final List<SourcePreset> presets = sourcePresets
      .where(
        (preset) =>
            // §707: Gallery = community sources only;
            // Manga/Series = publishers/series only.
            // §992 dual sources list in both variants.
            galleryVariantSourceVisible(preset.host, mangaMode: mangaMode) &&
            (settings.aiEnabled.value || !sourceAiChecked(preset.host)) &&
            // Sources with the NSFW checkbox on (default or
            // by hand) only appear while NSFW is on
            // (§111/§119).
            (!sourceHiddenWhenNsfwOff(preset.host) ||
                !settings.hideNsfwPublished.value),
      )
      .toList();
  return showModalBottomSheet<void>(
    context: sheetHost,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SourceMenuSheet(
      title: addSourceTitle,
      children: [
        // Same categories as Accounts (Okami 2026-12-12), each
        // source labelled with its default classification:
        // NSFW, AI or Mixed (§108).
        for (final SourceCategory category in SourceCategory.values)
          if (presets.any(
            (preset) => sourceCategoryForHost(preset.host) == category,
          )) ...[
            SourceMenuSection(category.label),
            for (final SourcePreset preset in presets.where(
              (preset) => sourceCategoryForHost(preset.host) == category,
            ))
              SourceMenuTile(
                leading: SiteFavicon(url: preset.host, size: 32),
                title: preset.name,
                subtitleWidget: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      linkToDisplay(preset.host),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      // §1454: solo-pools dual sources say
                      // so in Manga/Series; Gallery keeps
                      // the plain classification.
                      mangaMode && isPoolsOnlyDualSource(preset.host)
                          ? '${sourceDefaultClassLabel(preset.host)}'
                                ' · ${sheetContext.tr('Pools only')}'
                          : sourceDefaultClassLabel(preset.host),
                      style: Theme.of(sheetContext).textTheme.labelSmall
                          ?.copyWith(
                            color: Theme.of(sheetContext).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  (navigator ?? Navigator.of(sheetContext)).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          IdentityPage(initialHost: preset.host),
                    ),
                  );
                },
              ),
          ],
        // §674: Komga Gallery preset — own server URL +
        // API key, series/books reader, no guest/Submit.
        if (mangaMode) ...[
          const Divider(),
          const SourceMenuSection('My servers'),
          SourceMenuTile(
            leading: const Icon(Icons.menu_book_outlined, size: 32),
            title: 'Komga',
            subtitle: 'Your own server · URL + API key',
            onTap: () {
              Navigator.of(sheetContext).pop();
              (navigator ?? Navigator.of(sheetContext)).push(
                MaterialPageRoute(
                  builder: (context) => const IdentityPage(initialKomga: true),
                ),
              );
            },
          ),
        ],
        if (settings.customHostsEnabled.value) ...[
          const Divider(),
          // §252 (Okami 2026-12-13): recommended links of
          // compatible Custom Hosts may appear here.
          // §992: in Manga/Series only the dual community
          // manga/comic Custom Hosts (E-Hentai, ExHentai,
          // Tailspace) appear; the rest stay Gallery-only
          // and no other Custom Host leaks into Manga.
          const SourceMenuSection('Compatible Custom Hosts'),
          // §482: Sheezy.Art is a preset above, not a
          // compatible Custom Host link.
          // §660: NSFW Custom Hosts (E-Hentai/ExHentai) hide
          // silently while NSFW is off, like NSFW presets —
          // no sign, no tile.
          for (final CustomHostSource source
              in offeredCustomHostGallerySources.where(
                (source) =>
                    source.id != CustomHostSourceId.sheezy &&
                    (!mangaMode ||
                        isDualGalleryMangaSource(source.baseUrl) ||
                        isPoolsOnlyDualSource(source.baseUrl)) &&
                    (!sourceHiddenWhenNsfwOff(source.baseUrl) ||
                        !settings.hideNsfwPublished.value),
              ))
            SourceMenuTile(
              leading: SiteFavicon(url: source.baseUrl, size: 32),
              title: source.name,
              subtitle: source.host,
              onTap: () {
                Navigator.of(sheetContext).pop();
                (navigator ?? Navigator.of(sheetContext)).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        IdentityPage(initialHost: source.baseUrl),
                  ),
                );
              },
            ),
          // §992: Tailspace has no registry entry (its
          // adapter is dedicated), so its Manga tile is
          // named here; Gallery keeps the manual Custom
          // Host route below, unchanged.
          if (mangaMode &&
              (!sourceHiddenWhenNsfwOff('https://tailspace.com') ||
                  !settings.hideNsfwPublished.value))
            SourceMenuTile(
              leading: const SiteFavicon(
                url: 'https://tailspace.com',
                size: 32,
              ),
              title: 'Tailspace',
              subtitle: 'tailspace.com',
              onTap: () {
                Navigator.of(sheetContext).pop();
                (navigator ?? Navigator.of(sheetContext)).push(
                  MaterialPageRoute(
                    builder: (context) => const IdentityPage(
                      initialHost: 'https://tailspace.com',
                    ),
                  ),
                );
              },
            ),
          if (!mangaMode)
            SourceMenuTile(
              leading: const Icon(Icons.language),
              title: customHostTitle,
              subtitle: customHostSubtitle,
              onTap: () {
                Navigator.of(sheetContext).pop();
                (navigator ?? Navigator.of(sheetContext)).push(
                  MaterialPageRoute(builder: (context) => const IdentityPage()),
                );
              },
            ),
        ],
      ],
    ),
  );
}

/// Opens the source switcher sheet for [context].
Future<void> showIdentitySwitcherSheet(BuildContext context) {
  // §418: swap arrows in the menu header live above the
  // Navigator; open the selector on the menu's Navigator.
  final BuildContext sheetHost =
      MenuNavigatorScope.maybeOf(context)?.context ?? context;
  return showModalBottomSheet<void>(
    context: sheetHost,
    showDragHandle: true,
    // The builder's context is the sheet's own context — the sheet
    // needs the opener's context to navigate after it closes, so
    // the outer [context] is passed through explicitly.
    builder: (sheetContext) => IdentitySwitcherSheet(parentContext: context),
  );
}

/// §674: the exact Gallery sources-menu design, shared
/// — not copied — by Gallery and every Multimedia
/// section (Streaming included, Okami 2026-12-17):
/// Sources title, NSFW/custom-hosts/AI switches, the
/// section's own rows, then Add and Manage tiles in
/// Gallery's exact shape. Only the rows and the
/// Add/Manage labels change per section.
class GallerySourcesSheet extends StatelessWidget {
  const GallerySourcesSheet({
    super.key,
    required this.body,
    required this.addLabel,
    required this.onAdd,
    required this.manageLabel,
    required this.onManage,
    this.addTrailing,
    this.afterAdd = const [],
    this.extraActions = const [],
  });

  final List<Widget> body;
  final String addLabel;
  final VoidCallback onAdd;
  final String manageLabel;
  final VoidCallback onManage;
  final Widget? addTrailing;
  final List<Widget> afterAdd;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    return SourceMenuSheet(
      title: context.tr('Sources'),
      children: [
        const GlobalContentSwitches(),
        const Divider(),
        ...body,
        const Divider(),
        SourceMenuTile(
          leading: const Icon(Icons.add),
          title: context.tr(addLabel),
          trailing: addTrailing,
          onTap: onAdd,
        ),
        ...afterAdd,
        SourceMenuTile(
          leading: const Icon(Icons.manage_accounts),
          title: context.tr(manageLabel),
          onTap: onManage,
        ),
        ...extraActions,
      ],
    );
  }
}

/// The source switcher sheet: the saved identities with their status
/// dots, pinned sources first, and entries to add a source or manage
/// the accounts.
class IdentitySwitcherSheet extends StatelessWidget {
  const IdentitySwitcherSheet({super.key, required this.parentContext});

  /// The context that opened the sheet; used to open the add/manage
  /// pages after the sheet itself is closed.
  final BuildContext parentContext;

  void _togglePin(Settings settings, int id) =>
      settings.toggleIdentityPinned(id);

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    // §444: pinning/unpinning updates this open sheet at
    // once (Pinned section + icon), without closing it.
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.pinnedIdentities,
      builder: (context, pinIds, _) {
        final Set<String> pins = pinIds.toSet();
        return ValueListenableBuilder<int>(
          valueListenable: ContentMarks.instance.version,
          builder: (context, _, _) => SubStream(
            create: () => context.watch<IdentityClient>().all().stream,
            builder: (context, snapshot) {
              final List<Identity>? identities = snapshot.data == null
                  ? null
                  : dedupeRule34Identities(snapshot.data!);
              return GallerySourcesSheet(
                body: [
                  if (identities == null)
                    const Center(child: HexagonalLoadingIndicator())
                  else if (snapshot.hasError)
                    IconMessage(
                      icon: Icon(Icons.warning_amber),
                      title: Text(context.tr('Failed to load identities')),
                    )
                  else
                    ..._groupedTiles(context, settings, pins, identities),
                ],
                addLabel: 'Add source',
                onAdd: () {
                  // §570: never navigate through
                  // parentContext here — opened from the
                  // menu header it is already unmounted
                  // (the menu rolled back to the rail
                  // when this sheet opened), so Add
                  // source closed the sheet and did
                  // nothing. The sheet's Navigator stays
                  // mounted.
                  final NavigatorState navigator = Navigator.of(context);
                  navigator.pop();
                  showAddSourceSheet(navigator.context);
                },
                manageLabel: 'Manage accounts',
                onManage: () {
                  final NavigatorState navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  /// §273: a Pinned section above everything (pin order),
  /// then the same category order as Manage accounts
  /// (Okami 2026-12-12): Furry, Brony, Commissions / Shop,
  /// Characters, General. Pinned sources are not repeated
  /// in their category. AI sources and Pixiv R-18 stay
  /// hidden while their switches are off.
  List<Widget> _groupedTiles(
    BuildContext context,
    Settings settings,
    Set<String> pins,
    List<Identity> identities,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) IdentityAvatarRefresh.ensure(context, identities);
    });
    final DrawerMode listMode =
        DrawerModeScope.maybeOf(context)?.mode ?? settings.drawerMode.value;
    final List<Identity> visible = identities
        .where(
          (identity) =>
              // §707: switcher lists only this variant's
              // sources (community vs Manga/Series);
              // §992 dual sources list in both.
              (!listMode.isGalleryVariant ||
                  galleryVariantSourceVisible(
                    identity.host,
                    headers: identity.headers,
                    mangaMode: listMode == DrawerMode.manga,
                  )) &&
              (settings.aiEnabled.value || !sourceAiChecked(identity.host)) &&
              (!sourceHiddenWhenNsfwOff(identity.host) ||
                  !settings.hideNsfwPublished.value),
        )
        .toList();
    final List<Identity> pinned = [
      for (final String id in settings.pinnedIdentities.value)
        ...visible.where((identity) => identity.id.toString() == id),
    ];
    final grouped = groupIdentitiesByCategory([
      for (final Identity identity in visible)
        if (!pins.contains(identity.id.toString())) identity,
    ]);
    return [
      if (pinned.isNotEmpty) ...[
        const SourceMenuSection('Pinned'),
        for (final Identity identity in pinned)
          _tile(context, settings, pins, identity),
      ],
      for (final MapEntry(key: category, value: hosts) in grouped.entries) ...[
        SourceMenuSection(category.label),
        for (final Identity identity in [
          for (final group in hosts.values) ...group,
        ])
          _tile(context, settings, pins, identity),
      ],
    ];
  }

  Widget _tile(
    BuildContext context,
    Settings settings,
    Set<String> pins,
    Identity identity,
  ) {
    // §627: selected = this panel's account only.
    final bool selected =
        context.watch<IdentityClient>().identity.id == identity.id;
    final bool pinned = pins.contains(identity.id.toString());
    // §1454: solo-pools dual sources carry the label
    // only in the Manga/Series list; the same identity
    // in Gallery is complete and unlabelled.
    final DrawerMode tileMode =
        DrawerModeScope.maybeOf(context)?.mode ?? settings.drawerMode.value;
    final bool poolsOnly =
        tileMode == DrawerMode.manga &&
        isPoolsOnlyDualSource(identity.host, headers: identity.headers);
    return SourceMenuTile(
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
              if (identitySourceKind(identity) case final kind?) ...[
                const SizedBox(width: 6),
                DevSourceLabel(kind: kind),
              ],
            ],
          ),
          Text(
            poolsOnly
                ? '${sourceDefaultClassLabel(identity.host)}'
                      ' · ${context.tr('Pools only')}'
                : sourceDefaultClassLabel(identity.host),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      selected: selected,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IdentitySessionWarning(identity: identity),
          IconButton(
            icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            tooltip: pinned ? 'Unpin' : 'Pin at top',
            onPressed: () => _togglePin(settings, identity.id),
          ),
        ],
      ),
      onTap: () {
        activateIdentityForPanel(context, identity.id);
        Navigator.of(context).pop();
      },
      // §363: long-press a source to pin a home-screen /
      // desktop shortcut that opens this exact account.
      onLongPress: () => createSourceShortcut(context, identity),
    );
  }
}

/// The second dropdown for a Reddit identity: the selected
/// saved subreddit (`r/<name>`), opening
/// [showRedditSubredditSheet]. Shown next to the source
/// switcher wherever that appears.
class RedditSubredditSwitcherButton extends StatelessWidget {
  const RedditSubredditSwitcherButton({super.key, required this.identity});

  final Identity identity;

  @override
  Widget build(BuildContext context) {
    final String selected = redditConfiguredSubreddit(identity.headers);
    return DropdownZoneButton(
      minWidth: 64,
      onTap: () => showRedditSubredditSheet(context, identity),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(
              'r/$selected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 2),
          const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }
}

/// Opens the saved-subreddits sheet for [identity]: pick one to
/// read, delete one, or add another (with the optional NSFW
/// mark). Every change writes the identity headers through
/// [IdentityClient.replace], so the live client rebuilds on the
/// new home subreddit.
Future<void> showRedditSubredditSheet(BuildContext context, Identity identity) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) =>
        _RedditSubredditSheet(parentContext: context, identity: identity),
  );
}

class _RedditSubredditSheet extends StatefulWidget {
  const _RedditSubredditSheet({
    required this.parentContext,
    required this.identity,
  });

  final BuildContext parentContext;
  final Identity identity;

  @override
  State<_RedditSubredditSheet> createState() => _RedditSubredditSheetState();
}

class _RedditSubredditSheetState extends State<_RedditSubredditSheet> {
  late Identity _identity = widget.identity;
  String? _error;
  bool _busy = false;

  Future<void> _apply(Map<String, String> headers) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Identity updated = _identity.copyWith(headers: headers);
      await widget.parentContext.read<IdentityClient>().replace(updated);
      if (!mounted) return;
      setState(() {
        _identity = updated;
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save the subreddit change: $error';
      });
    }
  }

  Future<void> _select(RedditSavedSubreddit entry) async {
    try {
      await _apply(redditSelectSavedSubreddit(_identity.headers, entry.name));
      if (mounted) Navigator.of(context).pop();
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _remove(RedditSavedSubreddit entry) async {
    try {
      await _apply(redditRemoveSavedSubreddit(_identity.headers, entry.name));
    } on FormatException catch (error) {
      // Exact guard message (e.g. removing the last saved
      // subreddit) — shown in the sheet, never silent.
      setState(() => _error = error.message);
    }
  }

  Future<void> _add() async {
    final ({String name, bool nsfw})? added =
        await showDialog<({String name, bool nsfw})>(
          context: context,
          builder: (context) => const _AddSubredditDialog(),
        );
    if (added == null || !mounted) return;
    try {
      await _apply(
        redditAddSavedSubreddit(
          _identity.headers,
          name: added.name,
          nsfw: added.nsfw,
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<RedditSavedSubreddit> saved = redditSavedSubreddits(
      _identity.headers,
    );
    final String selected = redditConfiguredSubreddit(_identity.headers);
    return SourceMenuSheet(
      title: 'Subreddits',
      children: [
        const GlobalContentSwitches(showAi: false),
        const Divider(),
        for (final RedditSavedSubreddit entry in saved)
          ListTile(
            leading: Icon(
              entry.name.toLowerCase() == selected.toLowerCase()
                  ? Icons.check_circle
                  : Icons.circle_outlined,
            ),
            title: Text('r/${entry.name}'),
            subtitle: entry.nsfw ? const Text('NSFW') : null,
            trailing: IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Remove r/${entry.name}',
              onPressed: _busy ? null : () => _remove(entry),
            ),
            onTap: _busy ? null : () => _select(entry),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(context.tr('Add subreddit')),
          onTap: _busy ? null : _add,
        ),
      ],
    );
  }
}

/// Add-a-subreddit dialog: the name plus the optional NSFW
/// checkbox. Validation is exact and shown in the dialog; the
/// caller stores the result.
class _AddSubredditDialog extends StatefulWidget {
  const _AddSubredditDialog();

  @override
  State<_AddSubredditDialog> createState() => _AddSubredditDialogState();
}

class _AddSubredditDialogState extends State<_AddSubredditDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _nsfw = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String? name = normalizeRedditSubreddit(_controller.text);
    if (name == null) {
      setState(
        () => _error =
            'Enter a subreddit name (2-21 letters, numbers or '
            'underscores), e.g. furry.',
      );
      return;
    }
    Navigator.of(context).pop((name: name, nsfw: _nsfw));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add subreddit')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Subreddit',
              prefixText: 'r/',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('NSFW'),
            subtitle: Text(context.tr('Mark this subreddit as adult content.')),
            value: _nsfw,
            onChanged: (value) => setState(() => _nsfw = value ?? false),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _submit, child: Text(context.tr('Add'))),
      ],
    );
  }
}

/// §364 vector warning mark, drawn in the app/theme style —
/// never a literal emoji. Rounded triangle, exclamation,
/// theme primary outline on a soft amber fill.
class SessionWarningIcon extends StatelessWidget {
  const SessionWarningIcon({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size.square(size),
      painter: _SessionWarningPainter(
        fill: Colors.amber.withValues(alpha: 0.22),
        stroke: scheme.primary,
        mark: scheme.onSurface,
      ),
    );
  }
}

class _SessionWarningPainter extends CustomPainter {
  const _SessionWarningPainter({
    required this.fill,
    required this.stroke,
    required this.mark,
  });

  final Color fill;
  final Color stroke;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path triangle = Path()
      ..moveTo(w * 0.5, h * 0.08)
      ..lineTo(w * 0.94, h * 0.86)
      ..quadraticBezierTo(w * 0.97, h * 0.94, w * 0.88, h * 0.94)
      ..lineTo(w * 0.12, h * 0.94)
      ..quadraticBezierTo(w * 0.03, h * 0.94, w * 0.06, h * 0.86)
      ..close();
    canvas.drawPath(triangle, Paint()..color = fill);
    canvas.drawPath(
      triangle,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, w * 0.07)
        ..strokeJoin = StrokeJoin.round,
    );
    final Paint markPaint = Paint()
      ..color = mark
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.6, w * 0.09);
    canvas.drawLine(
      Offset(w * 0.5, h * 0.38),
      Offset(w * 0.5, h * 0.66),
      markPaint,
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.80),
      w * 0.045,
      Paint()..color = mark,
    );
  }

  @override
  bool shouldRepaint(_SessionWarningPainter old) =>
      fill != old.fill || stroke != old.stroke || mark != old.mark;
}

/// §364 warning + direct Sign in for an account whose
/// session is missing/incomplete. Guest and read-only
/// sources render nothing (no false alert).
class IdentitySessionWarning extends StatelessWidget {
  const IdentitySessionWarning({super.key, required this.identity});

  final Identity identity;

  @override
  Widget build(BuildContext context) {
    if (identitySessionIssue(identity) == IdentitySessionIssue.none) {
      return const SizedBox.shrink();
    }
    final String message = identitySessionIssueMessage(identity);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: message,
          child: Semantics(label: message, child: const SessionWarningIcon()),
        ),
        TextButton(
          onPressed: () => openIdentitySignIn(context, identity),
          child: Text(context.tr(identitySessionActionLabel(identity))),
        ),
      ],
    );
  }
}

/// §364 direct sign-in, without going through Edit:
/// website-session sources open their capture page right
/// away; credential sources open the form already in
/// Sign in mode.
Future<void> openIdentitySignIn(BuildContext context, Identity identity) {
  final bool webSession =
      isFurAffinityHost(identity.host) ||
      isPhilomenaHost(identity.host) ||
      isPixivHost(identity.host) ||
      isBoothHost(identity.host) ||
      isSoFurryHost(identity.host) ||
      isRedditHost(identity.host) ||
      isTailspaceHost(identity.host) ||
      isCustomHostWebsiteSessionHost(identity.host) ||
      isFListHost(identity.host) ||
      isRule34Host(identity.host) ||
      isWildDreamHost(identity.host) ||
      isItakuHost(identity.host) ||
      isHanimeHost(identity.host) ||
      isPawchiveHost(identity.host) ||
      isSheezyHost(identity.host) ||
      isTumblrHost(identity.host) ||
      isNewgroundsHost(identity.host) ||
      isPawpalzHost(identity.host) ||
      isWeasylHost(identity.host) ||
      // §1136: itch.io/Danbooru website session opens its
      // capture directly (auto-opener §1132 included),
      // like Inkbunny/Weasyl sisters.
      isItchHost(identity.host) ||
      isDanbooruUploadHost(identity.host) ||
      isInkbunnyHost(identity.host);
  final bool named = identity.username?.trim().isNotEmpty ?? false;
  if (webSession && (named || isRule34Host(identity.host))) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => hostSessionCapturePage(context, identity),
      ),
    );
  }
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => IdentityPage(identity: identity, signInOnly: true),
    ),
  );
}

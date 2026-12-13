import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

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

/// Overlays an [IdentityStatusDot] on the bottom-right corner of
/// [child] (usually the identity's site favicon).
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
          bottom: -2,
          child: IdentityStatusDot(status: status),
        ),
      ],
    );
  }
}

/// Label shown next to the source favicon on desktop/wide
/// layouts: source name (preset name, or the host for a custom
/// source) and username, `Anonymous` when there is none.
String identitySwitcherLabel(Identity identity) {
  final String source =
      sourcePresetForHost(identity.host)?.name ?? linkToDisplay(identity.host);
  final String? username = identity.username?.trim();
  final String user = username == null || username.isEmpty
      ? 'Anonymous'
      : username;
  return '$source · $user';
}

/// The source switcher button: the current source's favicon with its
/// status dot and a chevron. Opens the [IdentitySwitcherSheet].
///
/// Used as the Home page's app-bar title (where the app icon used to
/// be) and as an app-bar action on the other pages (see
/// [DefaultAppBar.showIdentitySwitcher]).
class IdentitySwitcherButton extends StatelessWidget {
  const IdentitySwitcherButton({super.key});

  @override
  Widget build(BuildContext context) {
    Identity? identity;
    try {
      identity = context.watch<IdentityClient?>()?.identity;
    } on Object catch (_) {
      identity = null;
    }
    if (identity == null) return const SizedBox.shrink();
    // Desktop/wide: name the source and user next to the icon
    // (Okami 2026-12-08); narrow/mobile keeps icon-only so the
    // app bar does not saturate. The label ellipsizes instead
    // of overflowing the actions row.
    final bool showLabel =
        Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width >= 600;
    final String label = identitySwitcherLabel(identity);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: label,
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            onTap: () => showIdentitySwitcherSheet(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IdentityStatusBadgeForIdentity(
                    identity: identity,
                    child: SiteFavicon(url: identity.host, size: 26),
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        label,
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
        // Reddit is not a single source: which subreddit it
        // reads varies, so a second dropdown next to the source
        // switcher picks among the saved subreddits (add with an
        // optional NSFW mark, delete per entry).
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
              title: const Text('Enable custom hosts'),
              subtitle: const Text('Allow adding compatible sites by host'),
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
  final List<SourcePreset> presets = sourcePresets
      .where(
        (preset) =>
            (settings.aiEnabled.value || !sourceAiChecked(preset.host)) &&
            // Sources with the NSFW checkbox on (default or
            // by hand) only appear while NSFW is on
            // (§111/§119).
            (!sourceHiddenWhenNsfwOff(preset.host) ||
                !settings.hideNsfwPublished.value),
      )
      .toList();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SourceMenuSheet(
      title: 'Add source',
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
                      sourceDefaultClassLabel(preset.host),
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
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          IdentityPage(initialHost: preset.host),
                    ),
                  );
                },
              ),
          ],
        if (settings.customHostsEnabled.value) ...[
          const Divider(),
          // §252 (Okami 2026-12-13): recommended links of
          // compatible Custom Hosts may appear here.
          const SourceMenuSection('Compatible Custom Hosts'),
          for (final CustomHostSource source in customHostGallerySources)
            SourceMenuTile(
              leading: SiteFavicon(url: source.baseUrl, size: 32),
              title: source.name,
              subtitle: source.host,
              onTap: () {
                Navigator.of(sheetContext).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        IdentityPage(initialHost: source.baseUrl),
                  ),
                );
              },
            ),
          SourceMenuTile(
            leading: const Icon(Icons.language),
            title: 'Custom host',
            subtitle: 'Add a compatible site by its host URL',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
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
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // The builder's context is the sheet's own context — the sheet
    // needs the opener's context to navigate after it closes, so
    // the outer [context] is passed through explicitly.
    builder: (sheetContext) => IdentitySwitcherSheet(parentContext: context),
  );
}

/// The source switcher sheet: the saved identities with their status
/// dots, pinned sources first, and entries to add a source or manage
/// the accounts.
class IdentitySwitcherSheet extends StatelessWidget {
  const IdentitySwitcherSheet({super.key, required this.parentContext});

  /// The context that opened the sheet; used to open the add/manage
  /// pages after the sheet itself is closed.
  final BuildContext parentContext;

  void _togglePin(Settings settings, int id) {
    final List<String> pins = List.of(settings.pinnedIdentities.value);
    final String key = id.toString();
    if (pins.contains(key)) {
      pins.remove(key);
    } else {
      pins.add(key);
    }
    settings.pinnedIdentities.value = pins;
  }

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    final Set<String> pins = settings.pinnedIdentities.value.toSet();
    return ValueListenableBuilder<int>(
      valueListenable: ContentMarks.instance.version,
      builder: (context, _, _) => SubStream(
        create: () => context.watch<IdentityClient>().all().stream,
        builder: (context, snapshot) {
          final List<Identity>? identities = snapshot.data;
          return SourceMenuSheet(
            title: 'Sources',
            children: [
              const GlobalContentSwitches(),
              const Divider(),
              if (identities == null)
                const Center(child: HexagonalLoadingIndicator())
              else if (snapshot.hasError)
                const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load identities'),
                )
              else
                ..._groupedTiles(context, settings, pins, identities),
              const Divider(),
              SourceMenuTile(
                leading: const Icon(Icons.add),
                title: 'Add source',
                onTap: () {
                  Navigator.of(context).pop();
                  showAddSourceSheet(parentContext);
                },
              ),
              SourceMenuTile(
                leading: const Icon(Icons.manage_accounts),
                title: 'Manage accounts',
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(parentContext).push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// Same category order as Manage accounts (Okami
  /// 2026-12-12): Furry, Brony, Commissions / Shop,
  /// Characters, General; pinned first inside each category,
  /// then alphabetical by source/user. AI sources and Pixiv
  /// R-18 stay hidden while their switches are off.
  List<Widget> _groupedTiles(
    BuildContext context,
    Settings settings,
    Set<String> pins,
    List<Identity> identities,
  ) {
    final List<Identity> visible = identities
        .where(
          (identity) =>
              (settings.aiEnabled.value || !sourceAiChecked(identity.host)) &&
              (!sourceHiddenWhenNsfwOff(identity.host) ||
                  !settings.hideNsfwPublished.value),
        )
        .toList();
    final grouped = groupIdentitiesByCategory(visible);
    return [
      for (final MapEntry(key: category, value: hosts) in grouped.entries) ...[
        SourceMenuSection(category.label),
        for (final Identity identity in _pinnedFirst([
          for (final group in hosts.values) ...group,
        ], pins))
          _tile(context, settings, pins, identity),
      ],
    ];
  }

  List<Identity> _pinnedFirst(List<Identity> identities, Set<String> pins) {
    final List<Identity> pinned = [];
    final List<Identity> rest = [];
    for (final Identity identity in identities) {
      if (pins.contains(identity.id.toString())) {
        pinned.add(identity);
      } else {
        rest.add(identity);
      }
    }
    return [...pinned, ...rest];
  }

  Widget _tile(
    BuildContext context,
    Settings settings,
    Set<String> pins,
    Identity identity,
  ) {
    final bool selected = context.watch<IdentityClient>().identity == identity;
    final bool pinned = pins.contains(identity.id.toString());
    return SourceMenuTile(
      leading: IdentityStatusBadgeForIdentity(
        identity: identity,
        child: SiteFavicon(url: identity.host, size: 32),
      ),
      title: identitySwitcherLabel(identity),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            linkToDisplay(identity.host),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            sourceDefaultClassLabel(identity.host),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      selected: selected,
      trailing: IconButton(
        icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
        tooltip: pinned ? 'Unpin source' : 'Pin source',
        onPressed: () => _togglePin(settings, identity.id),
      ),
      onTap: () {
        context.read<IdentityClient>().activate(identity.id);
        Navigator.of(context).pop();
      },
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
    return InkWell(
      borderRadius: const BorderRadius.all(Radius.circular(4)),
      onTap: () => showRedditSubredditSheet(context, identity),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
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
          title: const Text('Add subreddit'),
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
      title: const Text('Add subreddit'),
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
            subtitle: const Text('Mark this subreddit as adult content.'),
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
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}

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
    return InkWell(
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
            const SizedBox(width: 2),
            const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
          ],
        ),
      ),
    );
  }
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
    return SubStream(
      create: () => context.watch<IdentityClient>().all().stream,
      builder: (context, snapshot) {
        final List<Identity>? identities = snapshot.data;
        return ListView(
          shrinkWrap: true,
          padding: defaultActionListPadding,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Sources',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (identities == null)
              const Center(child: HexagonalLoadingIndicator())
            else if (snapshot.hasError)
              const IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text('Failed to load identities'),
              )
            else
              ..._sorted(
                identities,
                pins,
              ).map((identity) => _tile(context, settings, pins, identity)),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add source'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(parentContext).push(
                  MaterialPageRoute(builder: (context) => const IdentityPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.manage_accounts),
              title: const Text('Manage accounts'),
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
    );
  }

  /// Pinned identities first, keeping the stored order inside each
  /// group; a pinned id left behind by a removed identity is
  /// simply never matched.
  List<Identity> _sorted(List<Identity> identities, Set<String> pins) {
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
    return ListTile(
      leading: IdentityStatusBadgeForIdentity(
        identity: identity,
        child: SiteFavicon(url: identity.host, size: 32),
      ),
      title: Text(identity.usernameOrAnon),
      subtitle: Text(linkToDisplay(identity.host)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected)
            Icon(Icons.check, color: Theme.of(context).colorScheme.primary),
          IconButton(
            icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            tooltip: pinned ? 'Unpin source' : 'Pin source',
            onPressed: () => _togglePin(settings, identity.id),
          ),
        ],
      ),
      onTap: () {
        context.read<IdentityClient>().activate(identity.id);
        Navigator.of(context).pop();
      },
    );
  }
}

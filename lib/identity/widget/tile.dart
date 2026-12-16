import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

class IdentityTile extends StatelessWidget {
  const IdentityTile({
    super.key,
    required this.identity,
    this.trailing,
    this.onTap,
  });

  final Identity identity;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: ValueKey(identity.id),
      title: Text(identity.usernameOrAnon),
      subtitle: Row(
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
      leading: IdentityAvatar(identity),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class CurrentIdentityTile extends StatelessWidget {
  const CurrentIdentityTile({super.key});

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    // §465: inside a Multimedia Gallery source the menu
    // marks that account (Bluesky), not the Gallery one
    // (FurAffinity).
    return ValueListenableBuilder<Identity?>(
      valueListenable: multimediaCurrentIdentity,
      builder: (context, multimedia, _) {
        final Identity identity = multimedia ?? active;
        return IntrinsicHeight(
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                  // §418: header lives above the Navigator in
                  // the unrolled menu; navigate via its scope.
                  onTap: identity.username != null
                      ? () => MenuNavigatorScope.maybeOf(context)?.push(
                          MaterialPageRoute(
                            builder: (context) =>
                                UserLoadingPage.name(identity.username!),
                          ),
                        )
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        IdentityAvatar(identity, radius: 32),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                identity.usernameOrAnon,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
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
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                  if (identitySourceKind(identity)
                                      case final kind?) ...[
                                    const SizedBox(width: 6),
                                    DevSourceLabel(kind: kind),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              InkWell(
                borderRadius: const BorderRadius.all(Radius.circular(4)),
                // §418: swap arrows open the source selector
                // (they pushed Accounts through a Navigator
                // that does not exist above the menu: no-op).
                onTap: () => showIdentitySwitcherSheet(context),
                child: const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Icon(Icons.swap_horiz),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// §361 DEV/CUSTOM label beside the host URL.
class DevSourceLabel extends StatelessWidget {
  const DevSourceLabel({super.key, this.kind = IdentitySourceKind.dev});

  final IdentitySourceKind kind;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        kind.label,
        style: TextStyle(
          color: scheme.onPrimary,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          height: 1.1,
        ),
      ),
    );
  }
}

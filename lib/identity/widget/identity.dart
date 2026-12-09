import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class IdentityPage extends StatelessWidget {
  const IdentityPage({
    super.key,
    this.identity,
    this.initialHost,
    this.activateOnCreate = true,
  });

  final Identity? identity;
  final String? initialHost;
  final bool activateOnCreate;

  /// After the form is submitted, go back — except when a new
  /// Philomena or FurAffinity account with a username was just
  /// created: Philomena likes and votes need a website session, and
  /// FurAffinity needs one for everything, and the option to
  /// connect one otherwise only appears once the account is edited,
  /// so offer the website sign-in right away instead. The capture
  /// page can be closed without signing in; the account still works
  /// (Philomena) or shows the sign-in warning (FurAffinity), and
  /// the session can be connected later from Edit account. The
  /// page replaces the Add page, so closing it lands back where
  /// the Add page came from. On desktop the sign-in opens in a
  /// native browser window instead of the embedded WebView (see
  /// [philomenaDesktopWebView]).
  void _onSubmitted(BuildContext context) {
    context.read<Settings>().noSourceSelected.value = false;
    if (identity == null && activateOnCreate) {
      final Identity active = context.read<IdentityClient>().identity;
      if (philomenaWebViewSupported && active.username != null) {
        if (isPhilomenaHost(active.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? PhilomenaDesktopSessionCapturePage(identity: active)
                  : philomenaWebSessionCapturePage(context, active),
            ),
          );
          return;
        }
        if (isPixivHost(active.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? PixivDesktopSessionCapturePage(identity: active)
                  : pixivWebSessionCapturePage(context, active),
            ),
          );
          return;
        }
        if (isFurAffinityHost(active.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? FurAffinityDesktopSessionCapturePage(identity: active)
                  : furAffinityWebSessionCapturePage(context, active),
            ),
          );
          return;
        }
        if (isRedditHost(active.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? RedditDesktopSessionCapturePage(identity: active)
                  : redditWebSessionCapturePage(context, active),
            ),
          );
          return;
        }
        if (isCustomHostWebsiteSessionHost(active.host) ||
            isFListHost(active.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? CustomHostDesktopSessionCapturePage(identity: active)
                  : customHostWebSessionCapturePage(context, active),
            ),
          );
          return;
        }
      }
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    String defaultHost = context
        .read<ClientFactory>()
        .createDefaultIdentity()
        .host;
    // Local copy: widget fields are not promoted by flow analysis,
    // so the null check below would not apply to `identity` itself.
    final Identity? editedIdentity = identity;
    return KeyboardDismisser(
      child: Scaffold(
        appBar: const DefaultAppBar(
          leading: PageCloseButton(),
          elevation: 0,
          showIdentitySwitcher: false,
        ),
        body: LimitedWidthLayout.builder(
          maxWidth: 520,
          builder: (context) => Center(
            child: ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Text(
                    identity == null ? 'Add account' : 'Edit account',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: AccountForm(
                    identity: identity,
                    initialHost: identity == null
                        ? (initialHost ?? defaultHost)
                        : null,
                    onSubmitted: () => _onSubmitted(context),
                    activateOnCreate: activateOnCreate,
                  ),
                ),
                if (editedIdentity != null &&
                    isPhilomenaHost(editedIdentity.host) &&
                    editedIdentity.username != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: PhilomenaWebSessionSection(identity: editedIdentity),
                  ),
                if (editedIdentity != null &&
                    isFurAffinityHost(editedIdentity.host) &&
                    editedIdentity.username != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FurAffinityWebSessionSection(
                      identity: editedIdentity,
                    ),
                  ),
                if (editedIdentity != null && isPixivHost(editedIdentity.host))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: PixivWebSessionSection(identity: editedIdentity),
                  ),
                if (editedIdentity != null && isRedditHost(editedIdentity.host))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: RedditWebSessionSection(identity: editedIdentity),
                  ),
                if (editedIdentity != null &&
                    (isCustomHostWebsiteSessionHost(editedIdentity.host) ||
                        isFListHost(editedIdentity.host)))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: CustomHostWebSessionSection(
                      identity: editedIdentity,
                    ),
                  ),
                if (editedIdentity != null &&
                    isBlueskyHost(editedIdentity.host))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: BlueskySessionSection(identity: editedIdentity),
                  ),
                if (editedIdentity != null &&
                    isDeviantArtHost(editedIdentity.host))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: DeviantArtSessionSection(identity: editedIdentity),
                  ),
                if (editedIdentity != null &&
                    isSoFurryHost(editedIdentity.host))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: SoFurrySessionSection(identity: editedIdentity),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

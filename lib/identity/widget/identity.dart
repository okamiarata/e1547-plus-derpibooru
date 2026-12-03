import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class IdentityPage extends StatelessWidget {
  const IdentityPage({super.key, this.identity});

  final Identity? identity;

  /// After the form is submitted, go back — except when a new
  /// Philomena account with a username was just created: likes and
  /// votes need a website session, and the option to connect one
  /// otherwise only appears once the account is edited, so offer
  /// the website sign-in right away instead. The capture page can
  /// be closed without signing in; the account still works, and
  /// the session can be connected later from Edit account. The
  /// page replaces the Add page, so closing it lands back where
  /// the Add page came from. On desktop the sign-in opens in a
  /// native browser window instead of the embedded WebView (see
  /// [philomenaDesktopWebView]).
  void _onSubmitted(BuildContext context) {
    if (identity == null) {
      final Identity active = context.read<IdentityClient>().identity;
      if (philomenaWebViewSupported &&
          isPhilomenaHost(active.host) &&
          active.username != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => philomenaDesktopWebView
                ? PhilomenaDesktopSessionCapturePage(identity: active)
                : philomenaWebSessionCapturePage(context, active),
          ),
        );
        return;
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
          leading: CloseButton(),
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
                    initialHost: identity == null ? defaultHost : null,
                    onSubmitted: () => _onSubmitted(context),
                  ),
                ),
                if (editedIdentity != null &&
                    isPhilomenaHost(editedIdentity.host) &&
                    editedIdentity.username != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: PhilomenaWebSessionSection(identity: editedIdentity),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
